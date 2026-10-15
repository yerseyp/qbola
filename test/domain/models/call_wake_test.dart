import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/models/call_wake.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/value_types.dart';

void main() {
  group('CallWake (C8.2)', () {
    test('encode/decode conserva los campos (round-trip)', () {
      const CallWake wake = CallWake(
        callId: 'ABC123',
        timestampMs: 1728000000000,
      );

      final CallWake back = CallWake.decode(wake.encode());

      expect(back, wake);
      expect(back.type, kCallWakeTypeRing);
      expect(back.version, kCallWakeVersionV1);
    });

    test('lleva solo {v,t,id,ts}: nada de SDP/ICE', () {
      const CallWake wake = CallWake(callId: 'CALL-1', timestampMs: 1);

      final Map<String, dynamic> json =
          jsonDecode(utf8.decode(wake.encode())) as Map<String, dynamic>;

      expect(json.keys.toSet(), <String>{'v', 't', 'id', 'ts'});
    });

    test('rechaza JSON malformado, incompleto o de versión desconocida', () {
      expect(
        () => CallWake.decode(Uint8List.fromList(utf8.encode('no-json'))),
        throwsA(isA<InvalidPayload>()),
      );
      expect(
        () => CallWake.decode(Uint8List.fromList(utf8.encode('{"v":1}'))),
        throwsA(isA<InvalidPayload>()),
      );
      expect(
        () => CallWake.decode(
          Uint8List.fromList(
            utf8.encode('{"v":9,"t":"ring","id":"x","ts":1}'),
          ),
        ),
        throwsA(isA<UnsupportedVersion>()),
      );
    });

    test('la vida útil del despertar es corta', () {
      expect(kCallWakeTtl.inSeconds, lessThanOrEqualTo(60));
    });
  });

  group('Envelope.kind (metadata de enrutamiento)', () {
    Envelope build() => Envelope(
      version: 1,
      id: const EnvelopeId('AAAAAAAAAAAAAAAAAAAAAAAAAA'),
      recipientHint: EnvelopeHint('BBBBBBBBBBBBBBBBBBBBBBBBBB'),
      senderHint: EnvelopeHint('CCCCCCCCCCCCCCCCCCCCCCCCCC'),
      createdAt: DateTime.utc(2026),
      ttl: const Duration(hours: 1),
      hopLimit: 4,
      ciphertext: Uint8List(1),
    );

    test('por defecto es msg (mensaje)', () {
      expect(build().kind, kEnvelopeKindMessage);
    });

    test('copyWith puede cambiar el kind a call', () {
      expect(build().copyWith(kind: kEnvelopeKindCall).kind, kEnvelopeKindCall);
    });
  });
}
