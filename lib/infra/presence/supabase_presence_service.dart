// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals
import 'dart:typed_data';

import 'package:qbola/domain/contracts/presence_service.dart';
import 'package:supabase/supabase.dart';

/// Implementación de [PresenceService] sobre el **relay de Supabase**.
///
/// Reutiliza el **mismo** [SupabaseClient] que el relay: la sesión anónima ya
/// enrolada es la que autoriza el latido y las consultas. Las dos operaciones
/// son RPC `security definer` que **no** exponen la tabla `devices`.
///
/// Ver `supabase/migrations/0035_relay_presence.sql` y `docs/presence.md`.
final class SupabasePresenceService implements PresenceService {
  SupabasePresenceService({required SupabaseClient supabase})
    : _supabase = supabase;

  final SupabaseClient _supabase;

  static bool _hasSession(SupabaseClient client) =>
      client.auth.currentUser?.id != null;

  @override
  Future<void> ping({required String visibility}) async {
    if (!_hasSession(_supabase)) {
      return;
    }
    try {
      await _supabase.rpc<void>(
        'presence_ping',
        params: <String, dynamic>{'p_visibility': visibility},
      );
    } on Object {
      // Best-effort: la presencia no puede romper la mensajería.
    }
  }

  @override
  Future<List<PresenceSnapshot?>> ofMany(List<Uint8List> hints) async {
    if (hints.isEmpty || !_hasSession(_supabase)) {
      return List<PresenceSnapshot?>.filled(hints.length, null);
    }
    try {
      final dynamic result = await _supabase.rpc<dynamic>(
        'presence_of_many',
        params: <String, dynamic>{
          'p_hints': hints.map(_pgBytea).toList(),
        },
      );
      final List<Object?> rows = result is List
          ? result
          : const <Object?>[];
      // El relay devuelve `hint` como `\x` + hex (igual que [_pgBytea]), así que
      // se puede indexar directamente por la misma clave.
      final Map<String, PresenceSnapshot> byHint = <String, PresenceSnapshot>{};
      for (final Object? row in rows) {
        if (row is! Map) {
          continue;
        }
        final Object? hint = row['hint'];
        if (hint is! String) {
          continue;
        }
        final Object? seen = row['seen_at'];
        byHint[hint.toLowerCase()] = PresenceSnapshot(
          shares: row['shares'] == true,
          lastSeenAt: seen is String ? DateTime.tryParse(seen)?.toUtc() : null,
        );
      }
      return hints.map((Uint8List h) => byHint[_pgBytea(h)]).toList();
    } on Object {
      return List<PresenceSnapshot?>.filled(hints.length, null);
    }
  }

  /// PostgREST representa `bytea` como `\x` + hex.
  static String _pgBytea(List<int> bytes) =>
      '\\x${bytes.map((int b) => b.toRadixString(16).padLeft(2, '0')).join()}';
}
