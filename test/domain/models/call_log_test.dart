import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/domain/call/call_state_machine.dart';
import 'package:qbola/domain/models/call_log.dart';

void main() {
  group('callOutcomeFrom', () {
    test('estados terminales explícitos', () {
      expect(
        callOutcomeFrom(
          state: CallState.rejected,
          outgoing: true,
          wasConnected: false,
        ),
        CallOutcome.rejected,
      );
      expect(
        callOutcomeFrom(
          state: CallState.busy,
          outgoing: true,
          wasConnected: false,
        ),
        CallOutcome.busy,
      );
      expect(
        callOutcomeFrom(
          state: CallState.failed,
          outgoing: false,
          wasConnected: false,
        ),
        CallOutcome.failed,
      );
      expect(
        callOutcomeFrom(
          state: CallState.timeout,
          outgoing: true,
          wasConnected: false,
        ),
        CallOutcome.noAnswer,
      );
    });

    test('ended conectada es hablada', () {
      expect(
        callOutcomeFrom(
          state: CallState.ended,
          outgoing: true,
          wasConnected: true,
        ),
        CallOutcome.completed,
      );
    });

    test('ended sin conectar: cancelada si saliente, perdida si entrante', () {
      expect(
        callOutcomeFrom(
          state: CallState.ended,
          outgoing: true,
          wasConnected: false,
        ),
        CallOutcome.canceled,
      );
      expect(
        callOutcomeFrom(
          state: CallState.ended,
          outgoing: false,
          wasConnected: false,
        ),
        CallOutcome.missed,
      );
    });
  });

  group('formatCallDuration', () {
    test('m:ss sin horas', () {
      expect(formatCallDuration(const Duration(seconds: 5)), '0:05');
      expect(formatCallDuration(const Duration(seconds: 65)), '1:05');
      expect(formatCallDuration(const Duration(minutes: 12, seconds: 3)), '12:03');
    });

    test('h:mm:ss con horas', () {
      expect(
        formatCallDuration(const Duration(hours: 1, minutes: 2, seconds: 3)),
        '1:02:03',
      );
    });
  });

  group('CallOutcome', () {
    test('wasConnected solo para completed', () {
      expect(CallOutcome.completed.wasConnected, isTrue);
      expect(CallOutcome.missed.wasConnected, isFalse);
      expect(CallOutcome.canceled.wasConnected, isFalse);
    });

    test('isMissed marca las no atendidas', () {
      expect(CallOutcome.missed.isMissed, isTrue);
      expect(CallOutcome.noAnswer.isMissed, isTrue);
      expect(CallOutcome.rejected.isMissed, isTrue);
      expect(CallOutcome.completed.isMissed, isFalse);
      expect(CallOutcome.busy.isMissed, isFalse);
    });
  });

  group('CallLogEntry.description', () {
    CallLogEntry build({
      CallDirection direction = CallDirection.outgoing,
      CallOutcome outcome = CallOutcome.completed,
      Duration duration = Duration.zero,
    }) => CallLogEntry(
      id: 'c1',
      contactId: 'c1',
      alias: 'Ana',
      direction: direction,
      outcome: outcome,
      at: DateTime.utc(2026, 5, 1),
      duration: duration,
    );

    test('hablada saliente incluye el sentido y la duración', () {
      expect(
        build(duration: const Duration(seconds: 91)).description,
        'Llamada saliente · 1:31',
      );
    });

    test('hablada entrante', () {
      expect(
        build(
          direction: CallDirection.incoming,
          duration: const Duration(seconds: 10),
        ).description,
        'Llamada entrante · 0:10',
      );
    });

    test('perdida muestra solo el resultado', () {
      expect(
        build(outcome: CallOutcome.missed).description,
        'Llamada perdida',
      );
    });

    test('rechazada distingue el sentido', () {
      expect(
        build(outcome: CallOutcome.rejected).description,
        'Llamada rechazada',
      );
      expect(
        build(
          direction: CallDirection.incoming,
          outcome: CallOutcome.rejected,
        ).description,
        'Llamada rechazada por ti',
      );
    });
  });
}
