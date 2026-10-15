import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/quarantined_envelope.dart';

/// Persistencia de la **cuarentena local** de sobres (P0.2).
///
/// Contrato mínimo: el motor [EnvelopeQuarantine] aplica las políticas (límites,
/// cupos, rate limit, TTL) sobre una colección pequeña (≤ 64 elementos), así que
/// esta interfaz puede ser simple y no necesita agregados en SQL.
abstract class QuarantineRepository {
  /// Guarda o reemplaza [item] por su `envelopeId`.
  Future<void> save(QuarantinedEnvelope item);

  /// Ídem [save], para actualizar metadatos de reintento.
  Future<void> update(QuarantinedEnvelope item);

  /// Todos los elementos custodiados (sin orden garantizado).
  Future<List<QuarantinedEnvelope>> all();

  /// Elimina el elemento [id].
  Future<void> delete(EnvelopeId id);

  /// Elimina los elementos cuyo `quarantineExpiresAt` ya pasó.
  Future<void> deleteExpired(DateTime now);

  /// Vacía la cuarentena por completo.
  Future<void> clear();
}
