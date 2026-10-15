// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals

import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/domain/models/envelope_constants.dart'
    show kMaxDedupRetention;
import 'package:qbola/domain/models/identifiers.dart';

/// Registro de envelopes ya vistos, con retención temporal (C9.10).
///
/// En un mesh, un mismo sobre puede llegar por varios caminos: cada nodo debe
/// poder responder "¿ya vi este envelope?" para **no reenviarlo en bucle**
/// (spec §13). El `envelopeId` es determinista, así que sirve de clave estable.
///
/// La retención evita que el registro crezca sin límite: pasada
/// [retention] (por defecto [kMaxDedupRetention], 7 días) una entrada deja de
/// contar. Además se acota el número de entradas ([maxEntries]) descartando las
/// más antiguas.
final class MeshDedup {
  MeshDedup({
    required Clock clock,
    Duration retention = kMaxDedupRetention,
    int maxEntries = 4096,
  }) : _clock = clock,
       _retention = retention,
       _maxEntries = maxEntries;

  final Clock _clock;
  final Duration _retention;
  final int _maxEntries;

  final Map<String, DateTime> _seen = <String, DateTime>{};

  /// Número de entradas vigentes (poda antes de contar).
  int get length {
    prune();
    return _seen.length;
  }

  /// `true` si [id] ya se vio y su entrada sigue vigente.
  bool hasSeen(EnvelopeId id) {
    final DateTime? seenAt = _seen[id.value];
    if (seenAt == null) {
      return false;
    }
    if (_isExpired(seenAt)) {
      _seen.remove(id.value);
      return false;
    }
    return true;
  }

  /// Marca [id] como visto. Devuelve `true` si era **nuevo** (no estaba visto).
  ///
  /// Es una **reserva atómica** (Dart es monohilo, así que la comprobación y la
  /// inserción no se intercalan): si dos eventos concurrentes intentan reenviar
  /// el mismo sobre, solo el primero obtiene `true`. Si el reenvío falla, el
  /// llamador debe [forget] para permitir el reintento (C9.19).
  bool markSeen(EnvelopeId id) {
    if (hasSeen(id)) {
      return false;
    }
    _seen[id.value] = _clock.now();
    _evictIfNeeded();
    return true;
  }

  /// Olvida [id]: libera una reserva de reenvío que **no** llegó a completarse.
  ///
  /// Se usa para no perder un mensaje legítimo por haber marcado como visto un
  /// reenvío que nunca se produjo (C9.19). No afecta a la deduplicación
  /// transaccional por `messageId` que protege la persistencia local.
  void forget(EnvelopeId id) => _seen.remove(id.value);

  /// Elimina las entradas caducadas.
  void prune() {
    final DateTime now = _clock.now();
    _seen.removeWhere(
      (_, DateTime seenAt) => now.difference(seenAt) >= _retention,
    );
  }

  /// Vacía el registro.
  void clear() => _seen.clear();

  bool _isExpired(DateTime seenAt) =>
      _clock.now().difference(seenAt) >= _retention;

  void _evictIfNeeded() {
    while (_seen.length > _maxEntries) {
      String? oldestKey;
      DateTime? oldest;
      _seen.forEach((String key, DateTime value) {
        if (oldest == null || value.isBefore(oldest!)) {
          oldest = value;
          oldestKey = key;
        }
      });
      if (oldestKey == null) {
        return;
      }
      _seen.remove(oldestKey);
    }
  }
}
