import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/domain/models/call_signal.dart';

void main() {
  group('CallSignal', () {
    test('round-trip JSON de offer', () {
      const CallSignal offer = CallSignal(
        type: CallSignalType.offer,
        callId: 'c1',
        sdp: 'v=0\r\no=- 1 1 IN IP4 127.0.0.1\r\n',
      );
      final CallSignal back = CallSignal.fromJson(offer.toJson());
      expect(back.type, CallSignalType.offer);
      expect(back.callId, 'c1');
      expect(back.sdp, offer.sdp);
      expect(back.candidate, isNull);
    });

    test('round-trip JSON de candidato ICE', () {
      const CallSignal ice = CallSignal(
        type: CallSignalType.ice,
        callId: 'c1',
        candidate: 'candidate:1 1 udp 1 10.0.0.1 1 typ host',
        sdpMid: '0',
        sdpMLineIndex: 0,
      );
      final CallSignal back = CallSignal.fromJson(ice.toJson());
      expect(back.type, CallSignalType.ice);
      expect(back.candidate, ice.candidate);
      expect(back.sdpMid, '0');
      expect(back.sdpMLineIndex, 0);
    });

    test('hangup conserva el motivo', () {
      const CallSignal end = CallSignal.hangup('c9', reason: 'rechazada');
      final CallSignal back = CallSignal.fromJson(end.toJson());
      expect(back.type, CallSignalType.hangup);
      expect(back.callId, 'c9');
      expect(back.reason, 'rechazada');
    });

    test('tipo desconocido degrada a hangup (se ignora la señal)', () {
      final CallSignal back = CallSignal.fromJson(<String, dynamic>{
        't': 'desconocido',
        'id': 'c1',
      });
      expect(back.type, CallSignalType.hangup);
    });
  });
}
