// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals
import 'dart:convert';
import 'dart:typed_data';

import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/contracts/username_service.dart';
import 'package:qbola/domain/identity/identity_card_codec.dart';
import 'package:qbola/domain/models/identity.dart';
import 'package:qbola/domain/models/username.dart';
import 'package:qbola/domain/username/username_policy.dart';
import 'package:supabase/supabase.dart';

/// Implementación del [UsernameService] sobre el **relay de Supabase**.
///
/// Reutiliza el **mismo** [SupabaseClient] que el relay: la sesión anónima y el
/// dispositivo enrolado (T4) son los que autorizan las operaciones. El servidor
/// verifica la firma Ed25519 con `pgsodium` y exige que la tarjeta corresponda a
/// la identidad enrolada de esa sesión.
///
/// No toca el protocolo E2E ni el cifrado: el `@username` es solo descubrimiento.
/// Ver `docs/username-discovery.md` §19.
final class SupabaseUsernameService implements UsernameService {
  SupabaseUsernameService({
    required SupabaseClient supabase,
    required CryptoProvider crypto,
  }) : _supabase = supabase,
       _crypto = crypto;

  final SupabaseClient _supabase;
  final CryptoProvider _crypto;

  static const IdentityCardCodec _cardCodec = IdentityCardCodec();

  @override
  Future<OwnUsername?> mine() async {
    if (_supabase.auth.currentUser?.id == null) {
      return null;
    }
    try {
      final dynamic result = await _supabase.rpc<dynamic>('username_mine');
      final Object? row = (result is List) ? (result.isEmpty ? null : result[0]) : result;
      if (row is! Map) {
        return null;
      }
      final Object? username = row['username'];
      if (username is! String || username.isEmpty) {
        return null;
      }
      return OwnUsername(
        username: username,
        discoverable: row['discoverable'] == true,
      );
    } on Object {
      return null;
    }
  }

  @override
  Future<UsernameActionStatus> publish({
    required String username,
    required IdentityCard card,
    required bool discoverable,
    required Uint8List signingSecretKey,
  }) async {
    final String? uid = _supabase.auth.currentUser?.id;
    if (uid == null) {
      return UsernameActionStatus.noSession;
    }
    final String normalized = normalizeUsername(username);
    if (!isValidUsername(normalized)) {
      return UsernameActionStatus.usernameInvalid;
    }

    final Uint8List message = _publishMessage(
      normalized: normalized,
      signingPubkey: card.signingKey.bytes,
      uid: uid,
    );
    final Uint8List signature = _crypto.sign(
      message: message,
      secretKey: signingSecretKey,
    );

    try {
      final dynamic result = await _supabase.rpc<dynamic>(
        'username_publish',
        params: <String, dynamic>{
          // Se envía el NORMALIZADO: así el mensaje firmado y el que recalcula
          // el servidor coinciden.
          'p_username': normalized,
          'p_card': _pgBytea(_cardCodec.encode(card)),
          'p_discoverable': discoverable,
          'p_signature': _pgBytea(signature),
        },
      );
      return _actionStatus(result);
    } on PostgrestException {
      return UsernameActionStatus.unavailable;
    } on Object {
      return UsernameActionStatus.unavailable;
    }
  }

  @override
  Future<UsernameActionStatus> release({
    required String username,
    required IdentityCard card,
    required Uint8List signingSecretKey,
  }) async {
    final String? uid = _supabase.auth.currentUser?.id;
    if (uid == null) {
      return UsernameActionStatus.noSession;
    }
    final String normalized = normalizeUsername(username);
    final Uint8List message = _releaseMessage(
      normalized: normalized,
      signingPubkey: card.signingKey.bytes,
      uid: uid,
    );
    final Uint8List signature = _crypto.sign(
      message: message,
      secretKey: signingSecretKey,
    );

    try {
      final dynamic result = await _supabase.rpc<dynamic>(
        'username_release',
        params: <String, dynamic>{
          'p_username': normalized,
          'p_signature': _pgBytea(signature),
        },
      );
      return _actionStatus(result);
    } on PostgrestException {
      return UsernameActionStatus.unavailable;
    } on Object {
      return UsernameActionStatus.unavailable;
    }
  }

  @override
  Future<UsernameLookup> resolve(String username) async {
    final String normalized = normalizeUsername(username);
    if (!isValidUsername(normalized)) {
      // Un nombre imposible no existe: misma respuesta que "no encontrado".
      return const UsernameLookup.notFound();
    }

    try {
      final FunctionResponse response = await _supabase.functions.invoke(
        'username-resolve',
        body: <String, dynamic>{'username': normalized},
      );
      final Object? data = response.data;
      if (data is! Map) {
        return const UsernameLookup.unavailable();
      }
      if (data['found'] != true) {
        return const UsernameLookup.notFound();
      }
      final Object? cardHex = data['card'];
      if (cardHex is! String) {
        return const UsernameLookup.unavailable();
      }
      final IdentityCard card = _cardCodec.decode(
        bytes: _bytesFromHex(cardHex),
        crypto: _crypto,
      );
      return UsernameLookup.found(
        UsernameResolution(username: normalized, card: card),
      );
    } on FunctionsHttpException catch (error) {
      if (error.status == 429) {
        return const UsernameLookup.limited();
      }
      return const UsernameLookup.unavailable();
    } on Object {
      return const UsernameLookup.unavailable();
    }
  }

  // ---------------------------------------------------------------------------
  // Mensajes canónicos (idénticos a los de `0031_username_discovery.sql`)
  // ---------------------------------------------------------------------------

  /// `"qbl1-username|v1|" ‖ normalized ‖ "|" ‖ hex(pub) ‖ "|" ‖ uid`
  static Uint8List _publishMessage({
    required String normalized,
    required Uint8List signingPubkey,
    required String uid,
  }) => Uint8List.fromList(
    utf8.encode(
      'qbl1-username|v1|$normalized|${_hex(signingPubkey)}|$uid',
    ),
  );

  /// `"qbl1-username-release|v1|" ‖ normalized ‖ "|" ‖ hex(pub) ‖ "|" ‖ uid`
  static Uint8List _releaseMessage({
    required String normalized,
    required Uint8List signingPubkey,
    required String uid,
  }) => Uint8List.fromList(
    utf8.encode(
      'qbl1-username-release|v1|$normalized|${_hex(signingPubkey)}|$uid',
    ),
  );

  /// Traduce el `status` del servidor al enum de dominio.
  static UsernameActionStatus _actionStatus(Object? result) {
    final Object? status = (result is Map) ? result['status'] : null;
    return switch (status) {
      'ok' => UsernameActionStatus.ok,
      'username_invalid' => UsernameActionStatus.usernameInvalid,
      'username_taken' => UsernameActionStatus.usernameTaken,
      'username_unavailable' => UsernameActionStatus.usernameUnavailable,
      'too_many_changes' => UsernameActionStatus.tooManyChanges,
      'signature_invalid' => UsernameActionStatus.signatureInvalid,
      'key_mismatch' => UsernameActionStatus.keyMismatch,
      'card_invalid' => UsernameActionStatus.cardInvalid,
      'device_not_enrolled' => UsernameActionStatus.deviceNotEnrolled,
      'no_session' => UsernameActionStatus.noSession,
      'not_found' => UsernameActionStatus.notFound,
      _ => UsernameActionStatus.unavailable,
    };
  }

  static String _hex(List<int> bytes) =>
      bytes.map((int b) => b.toRadixString(16).padLeft(2, '0')).join();

  /// PostgREST representa `bytea` como `\x` + hex.
  static String _pgBytea(List<int> bytes) => '\\x${_hex(bytes)}';

  static Uint8List _bytesFromHex(String hex) {
    final String clean = hex.startsWith(r'\x') ? hex.substring(2) : hex;
    if (clean.length.isOdd) {
      throw const FormatException('hex de longitud impar');
    }
    final Uint8List out = Uint8List(clean.length ~/ 2);
    for (int i = 0; i < out.length; i++) {
      out[i] = int.parse(clean.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }
}
