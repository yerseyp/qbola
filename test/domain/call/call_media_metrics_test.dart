import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/domain/call/call_media_metrics.dart';

void main() {
  group('callQualityOf (umbrales, peor de los tres)', () {
    test('sin datos no penaliza → excelente', () {
      expect(callQualityOf(), CallQuality.excellent);
    });

    test('pérdida de paquetes', () {
      expect(callQualityOf(packetLossPercent: 0), CallQuality.excellent);
      expect(callQualityOf(packetLossPercent: 0.9), CallQuality.excellent);
      expect(callQualityOf(packetLossPercent: 2), CallQuality.good);
      expect(callQualityOf(packetLossPercent: 4), CallQuality.fair);
      expect(callQualityOf(packetLossPercent: 6), CallQuality.poor);
    });

    test('jitter', () {
      expect(callQualityOf(jitterMs: 20), CallQuality.excellent);
      expect(callQualityOf(jitterMs: 40), CallQuality.good);
      expect(callQualityOf(jitterMs: 60), CallQuality.fair);
      expect(callQualityOf(jitterMs: 90), CallQuality.poor);
    });

    test('RTT', () {
      expect(callQualityOf(roundTripMs: 4), CallQuality.excellent);
      expect(callQualityOf(roundTripMs: 105), CallQuality.excellent);
      expect(callQualityOf(roundTripMs: 200), CallQuality.good);
      expect(callQualityOf(roundTripMs: 400), CallQuality.fair);
      expect(callQualityOf(roundTripMs: 600), CallQuality.poor);
    });

    test('toma el PEOR indicador', () {
      expect(
        callQualityOf(packetLossPercent: 0.1, jitterMs: 5, roundTripMs: 400),
        CallQuality.fair,
      );
      expect(
        callQualityOf(packetLossPercent: 10, roundTripMs: 4),
        CallQuality.poor,
      );
    });
  });

  group('CallMediaMetrics', () {
    CallMediaMetrics metrics({
      double? loss,
      double? jitter,
      int? rtt,
    }) => CallMediaMetrics(
      elapsed: const Duration(seconds: 10),
      packetLossPercent: loss,
      jitterMs: jitter,
      roundTripMs: rtt,
    );

    test('quality = veredicto de los umbrales', () {
      expect(metrics(rtt: 105, jitter: 19, loss: 0).quality, CallQuality.excellent);
      expect(metrics(rtt: 250).quality, CallQuality.good);
      expect(metrics(loss: 4).quality, CallQuality.fair);
      expect(metrics(loss: 9).quality, CallQuality.poor);
    });
  });

  group('parseMediaCounters', () {
    List<Map<Object?, Object?>> withPair({
      required String localType,
      required String remoteType,
    }) => <Map<Object?, Object?>>[
      <Object?, Object?>{
        'id': 'cp1',
        'type': 'candidate-pair',
        'state': 'succeeded',
        'nominated': true,
        'localCandidateId': 'lc',
        'remoteCandidateId': 'rc',
        'currentRoundTripTime': 0.105,
        'availableOutgoingBitrate': 120000,
      },
      <Object?, Object?>{
        'id': 'lc',
        'type': 'local-candidate',
        'candidateType': localType,
        'protocol': 'udp',
      },
      <Object?, Object?>{
        'id': 'rc',
        'type': 'remote-candidate',
        'candidateType': remoteType,
        'protocol': 'udp',
      },
      <Object?, Object?>{
        'type': 'inbound-rtp',
        'kind': 'audio',
        'bytesReceived': 163300,
        'packetsReceived': 3060,
        'packetsLost': 0,
        'jitter': 0.019,
      },
      <Object?, Object?>{
        'type': 'outbound-rtp',
        'kind': 'audio',
        'bytesSent': 187100,
        'packetsSent': 3060,
      },
    ];

    test('extrae contadores de audio y del par (directo)', () {
      final CallMediaCounters c = parseMediaCounters(
        withPair(localType: 'host', remoteType: 'srflx'),
      );
      expect(c.inBytes, 163300);
      expect(c.outBytes, 187100);
      expect(c.inPackets, 3060);
      expect(c.outPackets, 3060);
      expect(c.lostPackets, 0);
      expect(c.jitterMs, closeTo(19, 0.001));
      expect(c.roundTripMs, 105);
      expect(c.availableOutgoingBps, 120000);
      expect(c.usesRelay, isFalse);
    });

    test('detecta el camino por relay (TURN)', () {
      final CallMediaCounters c = parseMediaCounters(
        withPair(localType: 'relay', remoteType: 'srflx'),
      );
      expect(c.usesRelay, isTrue);
    });

    test('sin informes devuelve ceros y nulos', () {
      final CallMediaCounters c = parseMediaCounters(
        const <Map<Object?, Object?>>[],
      );
      expect(c.inBytes, 0);
      expect(c.outBytes, 0);
      expect(c.jitterMs, isNull);
      expect(c.roundTripMs, isNull);
      expect(c.usesRelay, isFalse);
    });
  });
}
