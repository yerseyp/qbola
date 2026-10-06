import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/models/enums.dart';

/// Tablas wire de los enums persistidos por el almacén local (P2).
///
/// Mismo criterio que P1.5a (DTO-6, `contact_wire.dart`): el valor `0` está
/// **reservado** (inválido) para detectar filas mal inicializadas, y **nunca**
/// se deriva de `.index` del enum.
///
/// `MessageContentType` ya tiene su tabla congelada en `envelope_constants.dart`
/// (Anexo G.1) y se reutiliza desde ahí: aquí no se duplica.

int outboxStateToWire(OutboxState state) => switch (state) {
  OutboxState.pending => 1,
  OutboxState.queued => 2,
  OutboxState.sending => 3,
  OutboxState.waitingAck => 4,
  OutboxState.delivered => 5,
  OutboxState.read => 6,
  OutboxState.retryWait => 7,
  OutboxState.expired => 8,
  OutboxState.failed => 9,
};

OutboxState outboxStateFromWire(int value) => switch (value) {
  1 => OutboxState.pending,
  2 => OutboxState.queued,
  3 => OutboxState.sending,
  4 => OutboxState.waitingAck,
  5 => OutboxState.delivered,
  6 => OutboxState.read,
  7 => OutboxState.retryWait,
  8 => OutboxState.expired,
  9 => OutboxState.failed,
  _ => throw StorageFailure('OutboxState no soportado: $value'),
};

int transportKindToWire(TransportKind kind) => switch (kind) {
  TransportKind.loopback => 1,
  TransportKind.localNet => 2,
  TransportKind.ble => 3,
  TransportKind.internet => 4,
  TransportKind.relay => 5,
};

TransportKind transportKindFromWire(int value) => switch (value) {
  1 => TransportKind.loopback,
  2 => TransportKind.localNet,
  3 => TransportKind.ble,
  4 => TransportKind.internet,
  5 => TransportKind.relay,
  _ => throw StorageFailure('TransportKind no soportado: $value'),
};

int trustEventTypeToWire(TrustEventType type) => switch (type) {
  TrustEventType.identityChange => 1,
  TrustEventType.verified => 2,
  TrustEventType.blocked => 3,
  TrustEventType.unblocked => 4,
};

TrustEventType trustEventTypeFromWire(int value) => switch (value) {
  1 => TrustEventType.identityChange,
  2 => TrustEventType.verified,
  3 => TrustEventType.blocked,
  4 => TrustEventType.unblocked,
  _ => throw StorageFailure('TrustEventType no soportado: $value'),
};

/// `PRAGMA user_version` inicial del esquema local (P2, M5).
const int kLocalStoreSchemaVersion = 1;
