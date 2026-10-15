// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals
import 'package:flutter/foundation.dart';
import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/contracts/username_service.dart';
import 'package:qbola/domain/identity/identity_card_codec.dart';
import 'package:qbola/domain/models/identity.dart';
import 'package:qbola/domain/models/username.dart';
import 'package:qbola/domain/username/username_policy.dart';
import 'package:qbola/infra/username/username_cache.dart';

/// Estado del `@username` propio y resolución de los ajenos (FASE 3).
///
/// Capa fina sobre [UsernameService] que añade:
///   · el estado que consume la UI (mi username + descubribilidad);
///   · la **caché** `username → tarjeta` con TTL y **re-verificación de firma**
///     (si la tarjeta cacheada no verifica, se descarta y se vuelve a resolver);
///   · la invalidación al cambiar/liberar el propio username.
///
/// No conoce UI ni protocolo: la identidad se aporta por callbacks para que este
/// controlador no custodie material secreto.
/// Ver `docs/username-discovery.md`.
final class UsernameController extends ChangeNotifier {
  UsernameController({
    required UsernameService service,
    required UsernameCache cache,
    required IdentityCard Function() card,
    required Uint8List Function() signingSecretKey,
    required CryptoProvider crypto,
  }) : _service = service,
       _cache = cache,
       _card = card,
       _signingSecretKey = signingSecretKey,
       _crypto = crypto;

  final UsernameService _service;
  final UsernameCache _cache;
  final IdentityCard Function() _card;
  final Uint8List Function() _signingSecretKey;
  final CryptoProvider _crypto;

  static const IdentityCardCodec _cardCodec = IdentityCardCodec();

  OwnUsername? _own;
  bool _syncing = false;
  String? _error;
  bool _disposed = false;

  /// Mi `@username` normalizado, o `null` si todavía no tengo.
  String? get username => _own?.username;

  /// Si otras personas pueden encontrarme por mi `@username`.
  bool get discoverable => _own?.discoverable ?? false;

  /// `true` si tengo username.
  bool get hasUsername => _own != null;

  /// `true` mientras se consulta el servidor.
  bool get syncing => _syncing;

  /// Último error legible, o `null`.
  String? get error => _error;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  /// Relee mi `@username` del servidor (barato: una RPC que solo devuelve lo mío).
  Future<void> refresh() async {
    _syncing = true;
    _notify();
    try {
      final OwnUsername? own = await _service.mine();
      _own = own;
      _error = null;
    } on Object {
      // Sin conexión: se conserva el último estado conocido en memoria.
      _error = 'No se pudo consultar tu @usuario.';
    } finally {
      _syncing = false;
      _notify();
    }
  }

  /// Crea, cambia o actualiza mi `@username` (con [discoverable]).
  ///
  /// Devuelve el estado del servidor para que la UI explique el resultado.
  Future<UsernameActionStatus> publish(
    String raw, {
    required bool discoverable,
  }) async {
    final String normalized = normalizeUsername(raw);
    final UsernamePolicyError? policyError = usernamePolicyError(normalized);
    if (policyError != null) {
      _error = _messageFor(policyError);
      _notify();
      return UsernameActionStatus.usernameInvalid;
    }

    _error = null;
    final String? previous = _own?.username;
    final UsernameActionStatus status = await _service.publish(
      username: normalized,
      card: _card(),
      discoverable: discoverable,
      signingSecretKey: _signingSecretKey(),
    );
    if (status == UsernameActionStatus.ok) {
      _own = OwnUsername(username: normalized, discoverable: discoverable);
      await _cache.ensureLoaded();
      await _cache.put(normalized, _cardCodec.encode(_card()));
      if (previous != null && previous != normalized) {
        // El nombre anterior deja de ser mío: que nadie lo resuelva a mi tarjeta.
        await _cache.remove(previous);
      }
    } else {
      _error = messageForStatus(status);
    }
    _notify();
    return status;
  }

  /// Libera mi `@username` (la identidad, contactos y chats no se tocan).
  Future<UsernameActionStatus> release() async {
    final String? current = _own?.username;
    if (current == null) {
      return UsernameActionStatus.notFound;
    }
    _error = null;
    final UsernameActionStatus status = await _service.release(
      username: current,
      card: _card(),
      signingSecretKey: _signingSecretKey(),
    );
    if (status == UsernameActionStatus.ok) {
      _own = null;
      await _cache.ensureLoaded();
      await _cache.remove(current);
    } else {
      _error = messageForStatus(status);
    }
    _notify();
    return status;
  }

  /// Resuelve un `@username` **exacto** (caché primero; luego remoto).
  ///
  /// Solo los aciertos se cachean: un "no encontrado" **no** se recuerda, porque
  /// la otra persona puede activar su descubribilidad más tarde.
  Future<UsernameLookup> resolve(String raw) async {
    final String normalized = normalizeUsername(raw);
    if (!isValidUsername(normalized)) {
      return const UsernameLookup.notFound();
    }

    await _cache.ensureLoaded();
    final UsernameCacheEntry? cached = _cache.get(normalized);
    if (cached != null) {
      try {
        final IdentityCard card = _cardCodec.decode(
          bytes: cached.cardBytes,
          crypto: _crypto,
        );
        return UsernameLookup.found(
          UsernameResolution(username: normalized, card: card),
        );
      } on Object {
        // Caché manipulada o corrupta: se descarta y se resuelve en remoto.
        await _cache.remove(normalized);
      }
    }

    final UsernameLookup lookup = await _service.resolve(normalized);
    final UsernameResolution? resolution = lookup.resolution;
    if (resolution != null) {
      await _cache.put(normalized, _cardCodec.encode(resolution.card));
    }
    return lookup;
  }

  /// Olvida la resolución cacheada de [raw] (p. ej. al bloquear a ese contacto).
  Future<void> invalidate(String raw) async {
    await _cache.ensureLoaded();
    await _cache.remove(normalizeUsername(raw));
  }

  /// Mensaje legible para un problema de política local.
  static String _messageFor(UsernamePolicyError error) => switch (error) {
    UsernamePolicyError.empty => 'Escribí un @usuario.',
    UsernamePolicyError.tooShort =>
      'El @usuario debe tener al menos $kUsernameMinLength caracteres.',
    UsernamePolicyError.tooLong =>
      'El @usuario no puede superar $kUsernameMaxLength caracteres.',
    UsernamePolicyError.invalidCharacters =>
      'Solo se permiten letras, números y «_» (sin empezar ni terminar en «_»).',
    UsernamePolicyError.digitsOnly =>
      'El @usuario no puede ser solo números.',
    UsernamePolicyError.reserved => 'Ese @usuario está reservado.',
  };

  /// Adopta un estado que **otra capa ya aplicó en el servidor** (p. ej. el
  /// cambio de nombre atómico de [OnboardingController], que re-firma la
  /// identidad y publica en una sola operación). Refresca la caché y notifica.
  Future<void> adopt(String username, {required bool discoverable}) async {
    final String normalized = normalizeUsername(username);
    final String? previous = _own?.username;
    _own = OwnUsername(username: normalized, discoverable: discoverable);
    _error = null;
    await _cache.ensureLoaded();
    await _cache.put(normalized, _cardCodec.encode(_card()));
    if (previous != null && previous != normalized) {
      await _cache.remove(previous);
    }
    _notify();
  }

  /// Mensaje legible para un rechazo del servidor.
  static String messageForStatus(UsernameActionStatus status) =>
      switch (status) {
        UsernameActionStatus.ok => '',
        UsernameActionStatus.usernameInvalid => 'Ese @usuario no es válido.',
        UsernameActionStatus.usernameTaken => 'Ese @usuario ya está en uso.',
        UsernameActionStatus.usernameUnavailable =>
          'Ese @usuario está reservado temporalmente. Probá con otro.',
        UsernameActionStatus.tooManyChanges =>
          'Cambiaste de @usuario demasiadas veces. Probá más adelante.',
        UsernameActionStatus.signatureInvalid =>
          'No se pudo verificar tu identidad.',
        UsernameActionStatus.keyMismatch ||
        UsernameActionStatus.cardInvalid =>
          'Tu identidad no coincide con la registrada.',
        UsernameActionStatus.deviceNotEnrolled =>
          'Este dispositivo todavía no está registrado en el relay.',
        UsernameActionStatus.noSession => 'Sin conexión con el relay.',
        UsernameActionStatus.notFound => 'No tenías un @usuario guardado.',
        UsernameActionStatus.unavailable => 'No se pudo completar. Reintentá.',
      };
}
