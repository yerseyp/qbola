import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/identifiers.dart';

/// Entrada de la cola de salida (outbox).
///
/// La máquina de estados vive en [OutboxState]. `attempts` y `nextAttemptAt`
/// soportan reintentos con backoff; `expiresAt` limita la vigencia.
final class OutboxEntry {
  OutboxEntry({
    required this.messageId,
    required this.state,
    this.attempts = 0,
    this.priority = 0,
    this.nextAttemptAt,
    this.expiresAt,
  }) : assert(attempts >= 0, 'attempts no puede ser negativo');

  final MessageId messageId;
  final OutboxState state;
  final int attempts;

  /// Prioridad de envío (mayor = antes). Señalización/texto > audio > media.
  final int priority;

  /// Próximo instante en el que se puede reintentar. `null` = ya elegible.
  final DateTime? nextAttemptAt;

  final DateTime? expiresAt;

  OutboxEntry copyWith({
    OutboxState? state,
    int? attempts,
    int? priority,
    DateTime? nextAttemptAt,
    bool clearNextAttemptAt = false,
    DateTime? expiresAt,
  }) => OutboxEntry(
    messageId: messageId,
    state: state ?? this.state,
    attempts: attempts ?? this.attempts,
    priority: priority ?? this.priority,
    nextAttemptAt: clearNextAttemptAt
        ? null
        : (nextAttemptAt ?? this.nextAttemptAt),
    expiresAt: expiresAt ?? this.expiresAt,
  );

  @override
  bool operator ==(Object other) =>
      other is OutboxEntry &&
      other.messageId == messageId &&
      other.state == state &&
      other.attempts == attempts &&
      other.priority == priority &&
      other.nextAttemptAt == nextAttemptAt &&
      other.expiresAt == expiresAt;

  @override
  int get hashCode => Object.hash(
    messageId,
    state,
    attempts,
    priority,
    nextAttemptAt,
    expiresAt,
  );

  @override
  String toString() => 'OutboxEntry($messageId, $state, attempts: $attempts)';
}
