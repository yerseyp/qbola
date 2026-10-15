import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/domain/call/call_state_machine.dart';

void main() {
  CallStateMachine machine() => CallStateMachine();

  /// Aplica [events] en orden y comprueba que todas se aceptan.
  CallStateMachine run(List<CallEvent> events) {
    final CallStateMachine m = machine();
    for (final CallEvent event in events) {
      expect(
        m.fire(event),
        CallTransitionResult.applied,
        reason: 'se esperaba aceptar $event desde ${m.state}',
      );
    }
    return m;
  }

  /// Secuencia hasta `connected` (requiere `mediaConnected`, no solo ICE).
  List<CallEvent> toConnected() => <CallEvent>[
    CallEvent.startOutgoing,
    CallEvent.remoteAccept,
    CallEvent.iceConnected, // ICE listo: sigue en `connecting`
    CallEvent.mediaConnected, // media confirmada: → `connected`
  ];

  group('Estados y clasificación', () {
    test('idle no es activo ni terminal', () {
      expect(CallState.idle.isActive, isFalse);
      expect(CallState.idle.isTerminal, isFalse);
    });

    test('los estados terminales no son activos', () {
      for (final CallState s in <CallState>[
        CallState.ended,
        CallState.rejected,
        CallState.busy,
        CallState.failed,
        CallState.timeout,
      ]) {
        expect(s.isTerminal, isTrue, reason: '$s debería ser terminal');
        expect(s.isActive, isFalse, reason: '$s no debería ser activo');
      }
    });

    test('los estados vivos son activos y no terminales', () {
      for (final CallState s in <CallState>[
        CallState.outgoing,
        CallState.ringing,
        CallState.connecting,
        CallState.connected,
        CallState.ending,
      ]) {
        expect(s.isActive, isTrue, reason: '$s debería ser activo');
        expect(s.isTerminal, isFalse, reason: '$s no debería ser terminal');
      }
    });
  });

  group('Transiciones válidas (tabla completa)', () {
    const Map<CallState, Map<CallEvent, CallState>> table =
        <CallState, Map<CallEvent, CallState>>{
          CallState.idle: <CallEvent, CallState>{
            CallEvent.startOutgoing: CallState.outgoing,
            CallEvent.incomingOffer: CallState.ringing,
          },
          CallState.outgoing: <CallEvent, CallState>{
            CallEvent.remoteAccept: CallState.connecting,
            CallEvent.remoteReject: CallState.rejected,
            CallEvent.remoteBusy: CallState.busy,
            CallEvent.hangup: CallState.ending,
            CallEvent.remoteHangup: CallState.ending,
            CallEvent.timeout: CallState.timeout,
            CallEvent.error: CallState.failed,
          },
          CallState.ringing: <CallEvent, CallState>{
            CallEvent.accept: CallState.connecting,
            CallEvent.reject: CallState.rejected,
            CallEvent.hangup: CallState.ending,
            CallEvent.remoteHangup: CallState.ending,
            CallEvent.timeout: CallState.timeout,
            CallEvent.error: CallState.failed,
          },
          CallState.connecting: <CallEvent, CallState>{
            // C3: ICE conectado NO equivale a `connected`.
            CallEvent.iceConnected: CallState.connecting,
            CallEvent.mediaConnected: CallState.connected,
            CallEvent.hangup: CallState.ending,
            CallEvent.remoteHangup: CallState.ending,
            CallEvent.timeout: CallState.timeout,
            CallEvent.error: CallState.failed,
          },
          CallState.connected: <CallEvent, CallState>{
            CallEvent.hangup: CallState.ending,
            CallEvent.remoteHangup: CallState.ending,
            CallEvent.error: CallState.failed,
          },
          CallState.ending: <CallEvent, CallState>{
            CallEvent.finish: CallState.ended,
          },
          CallState.ended: <CallEvent, CallState>{
            CallEvent.reset: CallState.idle,
          },
          CallState.rejected: <CallEvent, CallState>{
            CallEvent.reset: CallState.idle,
          },
          CallState.busy: <CallEvent, CallState>{
            CallEvent.reset: CallState.idle,
          },
          CallState.failed: <CallEvent, CallState>{
            CallEvent.reset: CallState.idle,
          },
          CallState.timeout: <CallEvent, CallState>{
            CallEvent.reset: CallState.idle,
          },
        };

    for (final MapEntry<CallState, Map<CallEvent, CallState>> row
        in table.entries) {
      for (final MapEntry<CallEvent, CallState> move in row.value.entries) {
        test('${row.key.name} + ${move.key.name} → ${move.value.name}', () {
          final CallStateMachine m = CallStateMachine(row.key);
          expect(m.fire(move.key), CallTransitionResult.applied);
          expect(m.state, move.value);
        });
      }
    }
  });

  group('C3 · iceConnected no es connected', () {
    test('ICE conectado mantiene la llamada en connecting', () {
      final CallStateMachine m = run(<CallEvent>[
        CallEvent.startOutgoing,
        CallEvent.remoteAccept,
        CallEvent.iceConnected,
      ]);
      expect(m.state, CallState.connecting);
      expect(m.state, isNot(CallState.connected));
    });

    test('solo mediaConnected lleva a connected', () {
      final CallStateMachine m = run(<CallEvent>[
        CallEvent.startOutgoing,
        CallEvent.remoteAccept,
        CallEvent.iceConnected,
        CallEvent.mediaConnected,
      ]);
      expect(m.state, CallState.connected);
    });
  });

  group('Camino feliz', () {
    test('saliente: idle→outgoing→connecting→(ice)→connected→ending→ended→idle', () {
      final CallStateMachine m = machine();
      for (final CallEvent event in <CallEvent>[
        ...toConnected(),
        CallEvent.hangup,
        CallEvent.finish,
        CallEvent.reset,
      ]) {
        expect(m.fire(event), CallTransitionResult.applied);
      }
      expect(m.state, CallState.idle);
    });

    test('entrante: idle→ringing→connecting→connected→ending→ended', () {
      final CallStateMachine m = run(<CallEvent>[
        CallEvent.incomingOffer,
        CallEvent.accept,
        CallEvent.iceConnected,
        CallEvent.mediaConnected,
        CallEvent.remoteHangup,
        CallEvent.finish,
      ]);
      expect(m.state, CallState.ended);
    });
  });

  group('Transiciones inválidas se rechazan', () {
    test('no se puede aceptar ni conectar desde idle', () {
      final CallStateMachine m = machine();
      expect(m.fire(CallEvent.accept), CallTransitionResult.rejected);
      expect(m.fire(CallEvent.iceConnected), CallTransitionResult.rejected);
      expect(m.fire(CallEvent.mediaConnected), CallTransitionResult.rejected);
      expect(m.fire(CallEvent.hangup), CallTransitionResult.rejected);
      expect(m.state, CallState.idle);
    });

    test('una llamada conectada no vuelve a aceptar ofertas', () {
      final CallStateMachine m = run(toConnected());
      expect(m.fire(CallEvent.remoteAccept), CallTransitionResult.rejected);
      expect(m.state, CallState.connected);
    });

    test('una llamada entrante no se acepta dos veces (FASE 2)', () {
      // Aceptar desde la notificación y aceptar de nuevo en la pantalla (o un
      // doble toque) no debe crear dos sesiones ni un estado incoherente.
      final CallStateMachine m = run(<CallEvent>[
        CallEvent.incomingOffer,
        CallEvent.accept,
      ]);
      expect(m.state, CallState.connecting);
      expect(m.fire(CallEvent.accept), CallTransitionResult.rejected);
      expect(m.state, CallState.connecting);
    });
  });

  group('Gate 1 · doble llamada', () {
    test('con una llamada conectada, una oferta entrante se rechaza', () {
      final CallStateMachine m = run(toConnected());
      expect(m.fire(CallEvent.incomingOffer), CallTransitionResult.rejected);
      expect(m.state, CallState.connected);
    });
  });

  group('Gate 2 · timeout', () {
    test('outgoing/ringing/connecting pueden expirar', () {
      expect(
        run(<CallEvent>[CallEvent.startOutgoing, CallEvent.timeout]).state,
        CallState.timeout,
      );
      expect(
        run(<CallEvent>[CallEvent.incomingOffer, CallEvent.timeout]).state,
        CallState.timeout,
      );
      expect(
        run(<CallEvent>[
          CallEvent.startOutgoing,
          CallEvent.remoteAccept,
          CallEvent.timeout,
        ]).state,
        CallState.timeout,
      );
      // ICE conectado pero sin media: sigue en `connecting` y puede expirar.
      expect(
        run(<CallEvent>[
          CallEvent.startOutgoing,
          CallEvent.remoteAccept,
          CallEvent.iceConnected,
          CallEvent.timeout,
        ]).state,
        CallState.timeout,
      );
    });

    test('una llamada ya conectada no expira', () {
      final CallStateMachine m = run(toConnected());
      expect(m.fire(CallEvent.timeout), CallTransitionResult.rejected);
      expect(m.state, CallState.connected);
    });
  });

  group('Gate 3 · hangup idempotente', () {
    test('dos hangup seguidos no rompen el estado', () {
      final CallStateMachine m = run(<CallEvent>[...toConnected(), CallEvent.hangup]);
      expect(m.state, CallState.ending);
      expect(m.fire(CallEvent.hangup), CallTransitionResult.rejected);
      expect(m.state, CallState.ending);
      expect(m.fire(CallEvent.finish), CallTransitionResult.applied);
      expect(m.state, CallState.ended);
      // Un tercer hangup tras terminar tampoco cambia nada.
      expect(m.fire(CallEvent.hangup), CallTransitionResult.rejected);
      expect(m.state, CallState.ended);
    });
  });

  group('Gate 4 · señales tardías', () {
    test('tras ended, ninguna señal revive la llamada', () {
      final CallStateMachine m = run(<CallEvent>[
        ...toConnected(),
        CallEvent.hangup,
        CallEvent.finish,
      ]); // ended
      for (final CallEvent late in <CallEvent>[
        CallEvent.remoteAccept,
        CallEvent.iceConnected,
        CallEvent.mediaConnected,
        CallEvent.incomingOffer,
        CallEvent.remoteBusy,
        CallEvent.remoteHangup,
        CallEvent.hangup,
      ]) {
        expect(
          m.fire(late),
          CallTransitionResult.rejected,
          reason: '$late no debe aplicarse desde ended',
        );
      }
      expect(m.state, CallState.ended);
    });

    test('todo estado terminal solo acepta reset', () {
      for (final CallState terminal in <CallState>[
        CallState.ended,
        CallState.rejected,
        CallState.busy,
        CallState.failed,
        CallState.timeout,
      ]) {
        final CallStateMachine m = CallStateMachine(terminal);
        for (final CallEvent event in CallEvent.values) {
          if (event == CallEvent.reset) {
            expect(m.fire(event), CallTransitionResult.applied);
          } else {
            expect(
              m.fire(event),
              CallTransitionResult.rejected,
              reason: '$terminal + $event debe rechazarse',
            );
          }
        }
      }
    });
  });

  group('Gate 5 · una sola llamada activa', () {
    test('no se puede iniciar una saliente ni aceptar una entrante si hay llamada', () {
      final CallStateMachine m = run(toConnected());
      expect(m.fire(CallEvent.startOutgoing), CallTransitionResult.rejected);
      expect(m.fire(CallEvent.incomingOffer), CallTransitionResult.rejected);
      expect(m.state, CallState.connected);
    });
  });
}
