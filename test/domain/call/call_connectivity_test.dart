import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/domain/call/call_connectivity.dart';
import 'package:qbola/domain/call/call_state_machine.dart';
import 'package:qbola/domain/models/call_signal.dart';

void main() {
  group('parseIceConnectionPhase', () {
    test('mapea los estados de WebRTC', () {
      expect(
        parseIceConnectionPhase('RTCIceConnectionStateChecking'),
        IceConnectionPhase.checking,
      );
      expect(
        parseIceConnectionPhase('RTCIceConnectionStateConnected'),
        IceConnectionPhase.connected,
      );
      expect(
        parseIceConnectionPhase('RTCIceConnectionStateCompleted'),
        IceConnectionPhase.completed,
      );
      expect(
        parseIceConnectionPhase('RTCIceConnectionStateFailed'),
        IceConnectionPhase.failed,
      );
      expect(
        parseIceConnectionPhase('RTCIceConnectionStateDisconnected'),
        IceConnectionPhase.disconnected,
      );
      expect(
        parseIceConnectionPhase('RTCIceConnectionStateClosed'),
        IceConnectionPhase.closed,
      );
      expect(
        parseIceConnectionPhase('RTCIceConnectionStateCount'),
        isNull,
      );
    });
  });

  group('tipos de candidato y protocolo', () {
    test('parseCandidateType', () {
      expect(parseCandidateType('host'), IceCandidateType.host);
      expect(parseCandidateType('srflx'), IceCandidateType.srflx);
      expect(parseCandidateType('prflx'), IceCandidateType.prflx);
      expect(parseCandidateType('relay'), IceCandidateType.relay);
      expect(parseCandidateType(null), IceCandidateType.unknown);
      expect(parseCandidateType('otro'), IceCandidateType.unknown);
    });

    test('parseTransportProtocol', () {
      expect(parseTransportProtocol('udp'), IceTransportProtocol.udp);
      expect(parseTransportProtocol('tcp'), IceTransportProtocol.tcp);
      expect(parseTransportProtocol(null), IceTransportProtocol.unknown);
    });
  });

  group('parseSelectedPair', () {
    final List<Map<Object?, Object?>> stats = <Map<Object?, Object?>>[
      <Object?, Object?>{
        'type': 'candidate-pair',
        'id': 'cp1',
        'state': 'succeeded',
        'nominated': true,
        'localCandidateId': 'l1',
        'remoteCandidateId': 'r1',
        'currentRoundTripTime': 0.042,
      },
      <Object?, Object?>{
        'type': 'local-candidate',
        'id': 'l1',
        'candidateType': 'srflx',
        'protocol': 'udp',
        'address': '203.0.113.9',
        'port': 5000,
      },
      <Object?, Object?>{
        'type': 'remote-candidate',
        'id': 'r1',
        'candidateType': 'relay',
        'protocol': 'udp',
        'address': '198.51.100.4',
        'port': 6000,
      },
    ];

    test('resuelve tipos, protocolo y RTT del par seleccionado', () {
      final IceSelectedPair? pair = parseSelectedPair(stats);
      expect(pair, isNotNull);
      expect(pair!.localType, IceCandidateType.srflx);
      expect(pair.remoteType, IceCandidateType.relay);
      expect(pair.protocol, IceTransportProtocol.udp);
      expect(pair.roundTripMillis, 42);
      expect(pair.nominated, isTrue);
      expect(pair.usesRelay, isTrue);
    });

    test('el informe no filtra direcciones IP', () {
      final IceSelectedPair pair = parseSelectedPair(stats)!;
      final String text = pair.toString();
      expect(text.contains('203.0.113.9'), isFalse);
      expect(text.contains('198.51.100.4'), isFalse);
    });

    test('sin candidate-pair válido devuelve null', () {
      expect(parseSelectedPair(const <Map<Object?, Object?>>[]), isNull);
      expect(
        parseSelectedPair(<Map<Object?, Object?>>[
          <Object?, Object?>{'type': 'candidate-pair', 'state': 'failed'},
        ]),
        isNull,
      );
    });

    test('prefiere el par con nominated', () {
      final IceSelectedPair? pair = parseSelectedPair(<Map<Object?, Object?>>[
        <Object?, Object?>{
          'type': 'candidate-pair',
          'state': 'succeeded',
          'nominated': false,
          'localCandidateId': 'l1',
        },
        <Object?, Object?>{
          'type': 'candidate-pair',
          'state': 'succeeded',
          'nominated': true,
          'localCandidateId': 'l2',
          'currentRoundTripTime': 0.01,
        },
        <Object?, Object?>{'type': 'local-candidate', 'id': 'l1',
          'candidateType': 'host', 'protocol': 'udp'},
        <Object?, Object?>{'type': 'local-candidate', 'id': 'l2',
          'candidateType': 'srflx', 'protocol': 'udp'},
      ]);
      expect(pair!.nominated, isTrue);
      expect(pair.localType, IceCandidateType.srflx);
      expect(pair.roundTripMillis, 10);
    });
  });

  group('hasInboundAudio (media efectiva)', () {
    test('true con bytes/packets de audio entrante > 0', () {
      expect(
        hasInboundAudio(<Map<Object?, Object?>>[
          <Object?, Object?>{
            'type': 'inbound-rtp',
            'kind': 'audio',
            'bytesReceived': 120,
          },
        ]),
        isTrue,
      );
      expect(
        hasInboundAudio(<Map<Object?, Object?>>[
          <Object?, Object?>{
            'type': 'inbound-rtp',
            'mediaType': 'audio',
            'packetsReceived': 5,
          },
        ]),
        isTrue,
      );
    });

    test('false sin media o solo vídeo', () {
      expect(hasInboundAudio(const <Map<Object?, Object?>>[]), isFalse);
      expect(
        hasInboundAudio(<Map<Object?, Object?>>[
          <Object?, Object?>{
            'type': 'inbound-rtp',
            'kind': 'audio',
            'bytesReceived': 0,
          },
        ]),
        isFalse,
      );
      expect(
        hasInboundAudio(<Map<Object?, Object?>>[
          <Object?, Object?>{
            'type': 'inbound-rtp',
            'kind': 'video',
            'bytesReceived': 999,
          },
        ]),
        isFalse,
      );
    });
  });

  group('timeouts separados (C3)', () {
    test('cada estado usa su fase de timeout', () {
      expect(
        callTimeoutKind(CallState.outgoing, iceReached: false),
        CallTimeoutKind.signaling,
      );
      expect(
        callTimeoutKind(CallState.ringing, iceReached: false),
        CallTimeoutKind.ringing,
      );
      expect(
        callTimeoutKind(CallState.connecting, iceReached: false),
        CallTimeoutKind.ice,
      );
      expect(
        callTimeoutKind(CallState.connecting, iceReached: true),
        CallTimeoutKind.media,
      );
      expect(
        callTimeoutKind(CallState.connected, iceReached: true),
        CallTimeoutKind.none,
      );
      expect(
        callTimeoutKind(CallState.idle, iceReached: false),
        CallTimeoutKind.none,
      );
    });

    test('las duraciones no son todas el mismo valor', () {
      expect(callTimeoutDuration(CallTimeoutKind.signaling), kCallSignalingTimeout);
      expect(callTimeoutDuration(CallTimeoutKind.ringing), kCallRingTimeout);
      expect(callTimeoutDuration(CallTimeoutKind.ice), kCallIceTimeout);
      expect(callTimeoutDuration(CallTimeoutKind.media), kCallMediaTimeout);
      final Set<Duration> durations = <Duration>{
        kCallSignalingTimeout,
        kCallRingTimeout,
        kCallIceTimeout,
        kCallMediaTimeout,
      };
      expect(durations.length, 4, reason: 'no deben compartir un único valor');
    });
  });

  group('flattenStats (C4: el `id` resuelve los tipos)', () {
    test('propaga id y valores; el par seleccionado resuelve tipos', () {
      final List<Map<Object?, Object?>> maps = flattenStats(<StatsEntry>[
        (
          id: 'cp1',
          type: 'candidate-pair',
          values: <Object?, Object?>{
            'state': 'succeeded',
            'nominated': true,
            'localCandidateId': 'l1',
            'remoteCandidateId': 'r1',
            'currentRoundTripTime': 0.029,
          },
        ),
        (
          id: 'l1',
          type: 'local-candidate',
          values: <Object?, Object?>{
            'candidateType': 'host',
            'protocol': 'udp',
          },
        ),
        (
          id: 'r1',
          type: 'remote-candidate',
          values: <Object?, Object?>{
            'candidateType': 'prflx',
            'protocol': 'udp',
          },
        ),
      ]);
      final IceSelectedPair? pair = parseSelectedPair(maps);
      expect(pair, isNotNull);
      expect(pair!.localType, IceCandidateType.host);
      expect(pair.remoteType, IceCandidateType.prflx);
      expect(pair.protocol, IceTransportProtocol.udp);
      expect(pair.roundTripMillis, 29);
    });

    test('sin `id` en los informes, los tipos quedan unknown (regresión)', () {
      // Simula el bug original del monitor: informes sin `id`.
      final List<Map<Object?, Object?>> maps = <Map<Object?, Object?>>[
        <Object?, Object?>{
          'type': 'candidate-pair',
          'state': 'succeeded',
          'nominated': true,
          'localCandidateId': 'l1',
          'remoteCandidateId': 'r1',
        },
        <Object?, Object?>{
          'type': 'local-candidate',
          'candidateType': 'host',
          'protocol': 'udp',
        },
      ];
      final IceSelectedPair pair = parseSelectedPair(maps)!;
      expect(pair.localType, IceCandidateType.unknown);
    });
  });

  group('IceCandidateBuffer (C4)', () {
    CallSignal ice(String callId, String candidate) => CallSignal(
      type: CallSignalType.ice,
      callId: callId,
      candidate: candidate,
      sdpMid: '0',
      sdpMLineIndex: 0,
    );

    test('antes del SDP remoto: se retiene y no se aplica', () {
      final IceCandidateBuffer buffer = IceCandidateBuffer();
      expect(
        buffer.accept(ice('c1', 'cand-a')),
        IceCandidateDisposition.buffered,
      );
      expect(
        buffer.accept(ice('c1', 'cand-b')),
        IceCandidateDisposition.buffered,
      );
      expect(buffer.pendingCount('c1'), 2);
    });

    test('después del SDP remoto: se aplica directo', () {
      final IceCandidateBuffer buffer = IceCandidateBuffer();
      buffer.markRemoteReady();
      expect(
        buffer.accept(ice('c1', 'cand-a')),
        IceCandidateDisposition.apply,
      );
      expect(buffer.pendingCount('c1'), 0);
    });

    test('flush entrega los retenidos en orden y deja de retenerlos', () {
      final IceCandidateBuffer buffer = IceCandidateBuffer();
      buffer.accept(ice('c1', 'primero'));
      buffer.accept(ice('c1', 'segundo'));
      buffer.markRemoteReady();
      final List<CallSignal> flushed = buffer.flush('c1');
      expect(
        flushed.map((CallSignal s) => s.candidate),
        <String>['primero', 'segundo'],
      );
      expect(buffer.pendingCount('c1'), 0);
      expect(buffer.flush('c1'), isEmpty);
    });

    test('no duplica un mismo candidato (ni retenido ni aplicado)', () {
      final IceCandidateBuffer buffer = IceCandidateBuffer();
      expect(
        buffer.accept(ice('c1', 'x')),
        IceCandidateDisposition.buffered,
      );
      expect(
        buffer.accept(ice('c1', 'x')),
        IceCandidateDisposition.duplicate,
      );
      buffer.markRemoteReady();
      expect(
        buffer.accept(ice('c1', 'x')),
        IceCandidateDisposition.duplicate,
      );
      expect(buffer.flush('c1').length, 1);
    });

    test('candidatos de llamadas distintas no se mezclan', () {
      final IceCandidateBuffer buffer = IceCandidateBuffer();
      buffer.accept(ice('c1', 'a'));
      buffer.accept(ice('c2', 'b'));
      buffer.markRemoteReady();
      expect(buffer.flush('c1').single.candidate, 'a');
      expect(buffer.pendingCount('c2'), 1);
    });

    test('candidato temprano (retenido) y tardío (directo) conviven', () {
      final IceCandidateBuffer buffer = IceCandidateBuffer();
      expect(
        buffer.accept(ice('c1', 'temprano')),
        IceCandidateDisposition.buffered,
      );
      buffer.markRemoteReady();
      expect(
        buffer.accept(ice('c1', 'tarde')),
        IceCandidateDisposition.apply,
      );
      expect(
        buffer.flush('c1').map((CallSignal s) => s.candidate),
        <String>['temprano'],
      );
    });

    test('reset descarta el buffer (la llamada terminó)', () {
      final IceCandidateBuffer buffer = IceCandidateBuffer();
      buffer.accept(ice('c1', 'a'));
      buffer.markRemoteReady();
      buffer.reset();
      expect(buffer.pendingCount('c1'), 0);
      // Tras reset vuelve a retener: no sobrevive a la llamada anterior.
      expect(
        buffer.accept(ice('c1', 'b')),
        IceCandidateDisposition.buffered,
      );
    });
  });
}
