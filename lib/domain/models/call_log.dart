/// **Registro de llamadas** (bitácora local).
///
/// Una entrada por llamada terminada, con su sentido, resultado y duración. Se
/// guarda **solo en el dispositivo** y se muestra en la conversación (como una
/// línea de sistema) y en la pestaña Llamadas.
///
/// Ver `docs/call-log.md`.
library;

import 'package:qbola/domain/call/call_state_machine.dart';

/// Sentido de la llamada.
enum CallDirection { outgoing, incoming }

/// Resultado de una llamada terminada.
enum CallOutcome {
  /// Hablada (media establecida).
  completed('Llamada'),

  /// Perdida: entrante que no atendimos.
  missed('Llamada perdida'),

  /// Rechazada (por nosotros o por la otra persona).
  rejected('Llamada rechazada'),

  /// La otra persona estaba en otra llamada.
  busy('Ocupado'),

  /// Saliente cancelada antes de que atendieran.
  canceled('Llamada cancelada'),

  /// Nadie atendió a tiempo.
  noAnswer('Sin respuesta'),

  /// Falló la conexión o la negociación.
  failed('Llamada fallida');

  const CallOutcome(this.label);

  /// Texto base para mostrar (sin duración).
  final String label;

  /// `true` si la llamada llegó a estar conectada.
  bool get wasConnected => this == CallOutcome.completed;

  /// `true` si el usuario debería verla destacada (no atendida).
  bool get isMissed =>
      this == CallOutcome.missed ||
      this == CallOutcome.noAnswer ||
      this == CallOutcome.rejected;
}

/// Entrada del registro de llamadas.
final class CallLogEntry {
  const CallLogEntry({
    required this.id,
    required this.contactId,
    required this.alias,
    required this.direction,
    required this.outcome,
    required this.at,
    this.duration = Duration.zero,
  });

  /// Identificador estable (se usa para deduplicar en la vista del chat).
  final String id;

  /// Identidad del contacto con el que fue la llamada.
  final String contactId;

  /// Nombre del contacto **en el momento** de la llamada (snapshot).
  final String alias;

  final CallDirection direction;
  final CallOutcome outcome;

  /// Instante en que terminó la llamada.
  final DateTime at;

  /// Duración hablada (cero si nunca se conectó).
  final Duration duration;

  /// `true` si fue saliente.
  bool get isOutgoing => direction == CallDirection.outgoing;

  /// Descripción legible: "Llamada saliente · 2:31" o "Llamada perdida".
  String get description {
    if (outcome.wasConnected) {
      final String sense = isOutgoing ? 'saliente' : 'entrante';
      return 'Llamada $sense · ${formatCallDuration(duration)}';
    }
    if (outcome == CallOutcome.rejected) {
      return isOutgoing ? 'Llamada rechazada' : 'Llamada rechazada por ti';
    }
    return outcome.label;
  }
}

/// Deriva el [CallOutcome] de una llamada a partir de su [state] terminal,
/// su sentido y si llegó a **conectar** (media establecida).
CallOutcome callOutcomeFrom({
  required CallState state,
  required bool outgoing,
  required bool wasConnected,
}) {
  return switch (state) {
    CallState.rejected => CallOutcome.rejected,
    CallState.busy => CallOutcome.busy,
    CallState.failed => CallOutcome.failed,
    CallState.timeout => CallOutcome.noAnswer,
    // `ended`: hablada si llegó a conectar; si no, cancelada (saliente) o
    // perdida (entrante: el otro colgó antes de atender).
    _ => wasConnected
        ? CallOutcome.completed
        : (outgoing ? CallOutcome.canceled : CallOutcome.missed),
  };
}

/// Formatea una duración de llamada como `m:ss` o `h:mm:ss`.
String formatCallDuration(Duration duration) {
  final int totalSeconds = duration.inSeconds;
  final int hours = totalSeconds ~/ 3600;
  final int minutes = (totalSeconds % 3600) ~/ 60;
  final int seconds = totalSeconds % 60;
  final String mm = minutes.toString().padLeft(hours > 0 ? 2 : 1, '0');
  final String ss = seconds.toString().padLeft(2, '0');
  return hours > 0 ? '$hours:$mm:$ss' : '$mm:$ss';
}
