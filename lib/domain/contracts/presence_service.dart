import 'dart:typed_data';

/// Presencia de un contacto tal como la expone el relay.
///
/// Es **metadato**, no contenido: el relay solo conoce un latido por
/// dispositivo y la visibilidad que su dueño declaró. No toca el protocolo E2E.
final class PresenceSnapshot {
  const PresenceSnapshot({required this.shares, this.lastSeenAt});

  /// `true` si el contacto publica su presencia (visibilidad ≠ «Nadie»).
  final bool shares;

  /// Último latido conocido, en UTC. `null` si nunca se publicó.
  final DateTime? lastSeenAt;
}

/// Puerto del servicio de **presencia** (en línea / última vez).
///
/// Ver `supabase/migrations/0035_relay_presence.sql` y `docs/presence.md`.
abstract class PresenceService {
  /// Publica (o retira, con `nobody`) la presencia propia.
  ///
  /// [visibility] ∈ `everyone` | `contacts` | `nobody`.
  Future<void> ping({required String visibility});

  /// Presencia de varios contactos por sus **hints** (16 B cada uno).
  ///
  /// Devuelve una lista **de la misma longitud y en el mismo orden** que
  /// [hints]: `null` en las posiciones sin datos. Es una sola consulta al relay
  /// (ahorro de datos: antes era una petición por contacto).
  Future<List<PresenceSnapshot?>> ofMany(List<Uint8List> hints);
}

/// Implementación nula (tests y escritorio sin relay).
final class NoopPresenceService implements PresenceService {
  const NoopPresenceService();

  @override
  Future<void> ping({required String visibility}) async {}

  @override
  Future<List<PresenceSnapshot?>> ofMany(List<Uint8List> hints) async =>
      List<PresenceSnapshot?>.filled(hints.length, null);
}
