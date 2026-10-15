import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/domain/call/call_glare.dart';
import 'package:qbola/domain/call/call_state_machine.dart';

/// Clave de firma sintética: el primer byte ordena (`key(1) < key(2)`).
Uint8List key(int first) =>
    Uint8List.fromList(<int>[first, ...List<int>.filled(31, 0)]);

void main() {
  group('resolveGlare (mayor gana, determinista)', () {
    test('clave local mayor → win', () {
      expect(
        resolveGlare(localSigningKey: key(2), remoteSigningKey: key(1)),
        GlareDecision.win,
      );
    });

    test('clave remota mayor → lose', () {
      expect(
        resolveGlare(localSigningKey: key(1), remoteSigningKey: key(2)),
        GlareDecision.lose,
      );
    });

    test('claves iguales → none (no se decide arbitrariamente)', () {
      expect(
        resolveGlare(localSigningKey: key(7), remoteSigningKey: key(7)),
        GlareDecision.none,
      );
    });

    test('glare en ambos sentidos: decisiones complementarias', () {
      // Dos dispositivos con el mismo par de claves vistas desde cada lado.
      final GlareDecision a = resolveGlare(
        localSigningKey: key(1),
        remoteSigningKey: key(2),
      );
      final GlareDecision b = resolveGlare(
        localSigningKey: key(2),
        remoteSigningKey: key(1),
      );
      expect(a, GlareDecision.lose);
      expect(b, GlareDecision.win);
      // Se cumple que exactamente uno pierde (abandona) y el otro gana.
      expect(a == GlareDecision.lose, isNot(b == GlareDecision.lose));
    });

    test('compara byte a byte y no por longitud ni signo', () {
      expect(
        resolveGlare(
          localSigningKey: Uint8List.fromList(<int>[0xFF]),
          remoteSigningKey: Uint8List.fromList(<int>[0x00, 0x00]),
        ),
        GlareDecision.win,
      );
    });
  });

  group('resolveInvitation (política por estado)', () {
    InvitationAction decide(
      CallState state, {
      bool sameCallId = false,
      int local = 2,
      int remote = 1,
    }) => resolveInvitation(
      state: state,
      sameCallId: sameCallId,
      localSigningKey: key(local),
      remoteSigningKey: key(remote),
    );

    test('idle → adopta (llamada entrante normal)', () {
      expect(decide(CallState.idle), InvitationAction.adopt);
    });

    test('outgoing + otro callId + clave local mayor → gana e ignora', () {
      expect(
        decide(CallState.outgoing, local: 2, remote: 1),
        InvitationAction.ignoreKeepOutgoing,
      );
    });

    test('outgoing + otro callId + clave remota mayor → pierde y adopta', () {
      expect(
        decide(CallState.outgoing, local: 1, remote: 2),
        InvitationAction.abandonAndAdopt,
      );
    });

    test('outgoing + mismo callId → busy (eco, no es glare)', () {
      expect(
        decide(CallState.outgoing, sameCallId: true),
        InvitationAction.busy,
      );
    });

    test('claves iguales en outgoing → ignora (caso imposible, sin decisión)', () {
      expect(
        decide(CallState.outgoing, local: 5, remote: 5),
        InvitationAction.ignoreKeepOutgoing,
      );
    });

    test('ringing/connecting/connected/ending + otro callId → busy', () {
      for (final CallState state in <CallState>[
        CallState.ringing,
        CallState.connecting,
        CallState.connected,
        CallState.ending,
      ]) {
        expect(
          decide(state),
          InvitationAction.busy,
          reason: 'estado $state no es reemplazable',
        );
      }
    });

    test('estado terminal → adopta (es una llamada nueva)', () {
      for (final CallState state in <CallState>[
        CallState.ended,
        CallState.rejected,
        CallState.busy,
        CallState.failed,
        CallState.timeout,
      ]) {
        expect(
          decide(state),
          InvitationAction.adopt,
          reason: 'terminal $state admite una llamada nueva',
        );
      }
    });
  });

  group('CallStateMachine · abortOutgoing (C17)', () {
    test('outgoing → idle (cancela el intento saliente)', () {
      final CallStateMachine machine = CallStateMachine()..fire(
        CallEvent.startOutgoing,
      );
      expect(machine.state, CallState.outgoing);
      expect(
        machine.fire(CallEvent.abortOutgoing),
        CallTransitionResult.applied,
      );
      expect(machine.state, CallState.idle);
    });

    test('no aplica fuera de outgoing', () {
      final CallStateMachine machine = CallStateMachine();
      expect(
        machine.fire(CallEvent.abortOutgoing),
        CallTransitionResult.rejected,
      );
      expect(machine.state, CallState.idle);
    });

    test('una vez en idle, adoptar la entrante funciona (→ ringing)', () {
      final CallStateMachine machine = CallStateMachine()
        ..fire(CallEvent.startOutgoing)
        ..fire(CallEvent.abortOutgoing);
      expect(machine.fire(CallEvent.incomingOffer), CallTransitionResult.applied);
      expect(machine.state, CallState.ringing);
    });
  });
}
