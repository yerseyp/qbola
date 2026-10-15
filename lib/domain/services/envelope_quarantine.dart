// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:typed_data';

import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/domain/contracts/quarantine_repository.dart';
import 'package:qbola/domain/models/envelope_constants.dart' show kMaxEnvelopeBytes;
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/quarantined_envelope.dart';

// --- Política congelada de la cuarentena (P0.2) ---------------------------------
//
// Valores iniciales aprobados; constantes fáciles de ajustar con métricas reales.

/// Máximo de elementos custodiados (global).
const int kQuarantineMaxItems = 64;

/// Máximo de bytes custodiados (global).
const int kQuarantineMaxBytes = 4 * 1024 * 1024; // 4 MiB

/// Máximo de elementos por emisor.
const int kQuarantineMaxItemsPerSender = 8;

/// Máximo de bytes por emisor.
const int kQuarantineMaxBytesPerSender = 1 * 1024 * 1024; // 1 MiB

/// Máximo de entradas nuevas por hora (guarda de tasa anti-tormenta).
const int kQuarantineMaxNewPerHour = 16;

/// Retención máxima, además del TTL propio del sobre.
const Duration kQuarantineMaxRetention = Duration(days: 7);

/// Resultado de reprocesar un elemento durante una revalidación.
enum QuarantineRetryOutcome {
  /// Ya se entrega (se descifró y persistió): se borra de la cuarentena.
  recovered,

  /// Fallo estructural definitivo (clase de ACK): ya no es entregable → borrar.
  dead,

  /// Sigue fallando (cuarentena o ambiguo): se conserva.
  keep,
}

/// Reprocesa un elemento en cuarentena. Lo aporta la capa de cableado (conoce
/// codec + mensajería) para que el motor siga sin conocer cripto.
typedef QuarantineReprocessor =
    Future<QuarantineRetryOutcome> Function(QuarantinedEnvelope item);

/// Instantánea de métricas (agregada, sin contenido).
final class QuarantineStats {
  const QuarantineStats({
    required this.current,
    required this.bytes,
    required this.perReason,
  });

  final int current;
  final int bytes;
  final Map<String, int> perReason;
}

/// Resultado de una pasada de revalidación.
final class QuarantineRevalidationReport {
  const QuarantineRevalidationReport({
    required this.attempted,
    required this.recovered,
    required this.dead,
    required this.kept,
  });

  final int attempted;
  final int recovered;
  final int dead;
  final int kept;
}

/// Motor de **cuarentena local** de sobres entrantes (P0.2).
///
/// Traslada la custodia del relay al dispositivo: si el sobre no se puede
/// entregar hoy pero podría entregarse después (firma/descifrado/versión/skew),
/// se guarda **cifrado** localmente y solo entonces se acusa el relay.
///
/// Reglas de oro:
/// - **Sin evicción destructiva**: si no hay cupo, [put] devuelve `false` → el
///   sobre **no** se custodia → **no** se acusa → permanece en el relay. Nunca
///   se borra material custodiado para hacer sitio.
/// - **Sin reprocesamiento automático**: [revalidate] es explícito y acotado;
///   cada elemento se reintenta como mucho una vez por actualización.
/// - **Aislamiento por identidad**: solo se reintentan los elementos de la
///   identidad activa; los de una identidad anterior quedan aislados y se purgan
///   por TTL, no de inmediato.
final class EnvelopeQuarantine {
  EnvelopeQuarantine({
    required QuarantineRepository repository,
    required Clock clock,
    required int appBuild,
    required String identityFingerprint,
  }) : _repository = repository,
       _clock = clock,
       _appBuild = appBuild,
       _identityFingerprint = identityFingerprint;

  final QuarantineRepository _repository;
  final Clock _clock;
  final int _appBuild;
  final String _identityFingerprint;

  /// Cerrojo de serialización para las operaciones que mutan la cuarentena
  /// ([put], [revalidate]). Sin él, una **ráfaga** de sobres en un mismo ciclo de
  /// polling ejecutaría varios `put` concurrentes y el chequeo de cupo/rate
  /// (leer → decidir → guardar) no sería atómico: podrían pasar más de los
  /// permitidos. Serializar restaura la garantía de los límites.
  Future<void> _tail = Future<void>.value();

  Future<T> _serialize<T>(Future<T> Function() action) async {
    final Completer<void> release = Completer<void>();
    final Future<void> previous = _tail;
    _tail = release.future;
    await previous;
    try {
      return await action();
    } finally {
      release.complete();
    }
  }

  // Contadores (diagnóstico sin datos sensibles).
  int _quarantinedTotal = 0;
  int _rejectedNoSpace = 0;
  int _rateLimited = 0;
  int _expiredPurged = 0;
  int _retriedTotal = 0;
  int _recoveredTotal = 0;
  int _retryFailedTotal = 0;

  int get quarantinedTotal => _quarantinedTotal;
  int get rejectedNoSpace => _rejectedNoSpace;
  int get rateLimited => _rateLimited;
  int get expiredPurged => _expiredPurged;
  int get retriedTotal => _retriedTotal;
  int get recoveredTotal => _recoveredTotal;
  int get retryFailedTotal => _retryFailedTotal;

  /// Guarda un sobre en cuarentena. Devuelve `true` **solo** si la custodia
  /// quedó confirmada (y por tanto el llamador puede acusar el relay).
  ///
  /// Devuelve `false` si no hay cupo (cantidad/bytes, global o por emisor), si se
  /// supera el límite de entradas por hora, o ante **cualquier** fallo de
  /// almacenamiento. En todos esos casos, el sobre debe permanecer en el relay.
  Future<bool> put({
    required EnvelopeId id,
    required Uint8List payload,
    required String reason,
    String? senderHint,
    DateTime? envelopeExpiresAt,
  }) => _serialize(
    () => _putLocked(
      id: id,
      payload: payload,
      reason: reason,
      senderHint: senderHint,
      envelopeExpiresAt: envelopeExpiresAt,
    ),
  );

  /// Cuerpo de [put], ya dentro del cerrojo ([_serialize]).
  Future<bool> _putLocked({
    required EnvelopeId id,
    required Uint8List payload,
    required String reason,
    String? senderHint,
    DateTime? envelopeExpiresAt,
  }) async {
    // Un sobre vacío o fuera de protocolo no es custodiable.
    if (payload.isEmpty || payload.length > kMaxEnvelopeBytes) {
      return false;
    }
    try {
      final DateTime now = _clock.now();
      await purgeExpired();
      final List<QuarantinedEnvelope> items = await _repository.all();

      // Guarda de tasa: máximo de entradas nuevas por hora.
      final DateTime hourAgo = now.subtract(const Duration(hours: 1));
      final int recent = items
          .where((QuarantinedEnvelope i) => !i.firstSeenAt.isBefore(hourAgo))
          .length;
      if (recent >= kQuarantineMaxNewPerHour) {
        _rateLimited++;
        return false;
      }

      // Cupo global (sin evicción: si no cabe, no se guarda).
      final int totalBytes = items.fold<int>(
        0,
        (int sum, QuarantinedEnvelope i) => sum + i.sizeBytes,
      );
      if (items.length + 1 > kQuarantineMaxItems ||
          totalBytes + payload.length > kQuarantineMaxBytes) {
        _rejectedNoSpace++;
        return false;
      }

      // Cupo por emisor (contiene a un único remitente abusivo).
      if (senderHint != null) {
        final Iterable<QuarantinedEnvelope> mine = items.where(
          (QuarantinedEnvelope i) => i.senderHint == senderHint,
        );
        final int mineBytes = mine.fold<int>(
          0,
          (int sum, QuarantinedEnvelope i) => sum + i.sizeBytes,
        );
        if (mine.length + 1 > kQuarantineMaxItemsPerSender ||
            mineBytes + payload.length > kQuarantineMaxBytesPerSender) {
          _rejectedNoSpace++;
          return false;
        }
      }

      await _repository.save(
        QuarantinedEnvelope(
          id: id,
          payload: Uint8List.fromList(payload),
          reason: reason,
          senderHint: senderHint,
          envelopeExpiresAt: envelopeExpiresAt,
          firstSeenAt: now,
          lastAttemptAt: now,
          attempts: 0,
          appBuild: _appBuild,
          lastRetryBuild: _appBuild,
          identityFingerprint: _identityFingerprint,
          quarantineExpiresAt: _retentionFor(now, envelopeExpiresAt),
        ),
      );
      _quarantinedTotal++;
      return true;
    } catch (_) {
      // Cualquier fallo (DB no inicializada, cerrada, disco…) → no custodió.
      return false;
    }
  }

  /// Retención: el TTL propio del sobre, sin superar [kQuarantineMaxRetention]
  /// desde ahora (protege de fechas absurdas, p. ej. `ClockSkewExceeded`).
  DateTime _retentionFor(DateTime now, DateTime? envelopeExpiresAt) {
    final DateTime cap = now.add(kQuarantineMaxRetention);
    if (envelopeExpiresAt == null) {
      return cap;
    }
    return envelopeExpiresAt.isBefore(cap) ? envelopeExpiresAt : cap;
  }

  /// Elimina automáticamente los elementos expirados. Silencioso ante fallos.
  Future<void> purgeExpired() async {
    try {
      final DateTime now = _clock.now();
      final List<QuarantinedEnvelope> items = await _repository.all();
      final int removed = items
          .where(
            (QuarantinedEnvelope i) => !i.quarantineExpiresAt.isAfter(now),
          )
          .length;
      if (removed > 0) {
        await _repository.deleteExpired(now);
        _expiredPurged += removed;
      }
    } catch (_) {
      // Best-effort: se reintenta en la próxima purga.
    }
  }

  /// Lista los elementos custodiados (inspección/diagnóstico). Sin UI.
  Future<List<QuarantinedEnvelope>> list({int limit = kQuarantineMaxItems}) async {
    final List<QuarantinedEnvelope> items = await _repository.all();
    return items.take(limit).toList(growable: false);
  }

  /// Métricas agregadas (sin contenido).
  Future<QuarantineStats> stats() async {
    final List<QuarantinedEnvelope> items = await _repository.all();
    final Map<String, int> perReason = <String, int>{};
    var bytes = 0;
    for (final QuarantinedEnvelope i in items) {
      bytes += i.sizeBytes;
      perReason[i.reason] = (perReason[i.reason] ?? 0) + 1;
    }
    return QuarantineStats(
      current: items.length,
      bytes: bytes,
      perReason: perReason,
    );
  }

  /// Elimina un elemento concreto (p. ej. tras recuperarlo).
  Future<void> remove(EnvelopeId id) => _repository.delete(id);

  /// Vacía la cuarentena (p. ej. cambio de identidad con motivo técnico).
  Future<void> clear() async {
    await _repository.clear();
  }

  /// Revalidación **explícita y acotada** de los elementos elegibles.
  ///
  /// Solo considera los de la identidad activa cuyo `lastRetryBuild` es anterior
  /// al build actual (una vez por actualización). Los de otra identidad quedan
  /// aislados y **no** se reintentan ni se borran aquí (se purgan por TTL).
  Future<QuarantineRevalidationReport> revalidate(
    QuarantineReprocessor reprocess,
  ) => _serialize(() => _revalidateLocked(reprocess));

  /// Cuerpo de [revalidate], ya dentro del cerrojo ([_serialize]).
  Future<QuarantineRevalidationReport> _revalidateLocked(
    QuarantineReprocessor reprocess,
  ) async {
    await purgeExpired();
    final List<QuarantinedEnvelope> items = await _repository.all();
    final List<QuarantinedEnvelope> eligible = items
        .where(
          (QuarantinedEnvelope i) =>
              i.identityFingerprint == _identityFingerprint &&
              i.lastRetryBuild < _appBuild,
        )
        .take(kQuarantineMaxItems)
        .toList(growable: false);

    var recovered = 0;
    var dead = 0;
    var kept = 0;
    for (final QuarantinedEnvelope item in eligible) {
      _retriedTotal++;
      QuarantineRetryOutcome outcome;
      try {
        outcome = await reprocess(item);
      } catch (_) {
        outcome = QuarantineRetryOutcome.keep;
      }
      try {
        switch (outcome) {
          case QuarantineRetryOutcome.recovered:
            recovered++;
            await _repository.delete(item.id);
          case QuarantineRetryOutcome.dead:
            dead++;
            await _repository.delete(item.id);
          case QuarantineRetryOutcome.keep:
            kept++;
            _retryFailedTotal++;
            await _repository.update(
              item.copyWith(
                lastAttemptAt: _clock.now(),
                attempts: item.attempts + 1,
                lastRetryBuild: _appBuild,
              ),
            );
        }
      } catch (_) {
        // Fallo de almacenamiento al actualizar: no rompe la pasada.
        kept++;
      }
    }
    _recoveredTotal += recovered;
    return QuarantineRevalidationReport(
      attempted: eligible.length,
      recovered: recovered,
      dead: dead,
      kept: kept,
    );
  }
}
