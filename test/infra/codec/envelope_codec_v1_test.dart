import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/codec/base32.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/envelope_constants.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/message_payload.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/codec/envelope_codec_v1.dart';
import 'package:qbola/infra/codec/message_payload_codec_v1.dart';

Uint8List _bytes(int length, int seed) =>
    Uint8List.fromList(List.generate(length, (i) => (seed + i) & 0xFF));

String _id16(int seed) => crockfordBase32Encode(_bytes(16, seed));

Envelope _envelope() => Envelope(
  version: kEnvelopeVersionV1,
  id: EnvelopeId(_id16(1)),
  recipientHint: EnvelopeHint(_id16(40)),
  senderHint: EnvelopeHint(_id16(80)),
  ephemeralPublicKey: _bytes(32, 7),
  nonce: _bytes(24, 9),
  createdAt: DateTime.fromMillisecondsSinceEpoch(1700000000000, isUtc: true),
  ttl: const Duration(hours: 1),
  hopLimit: 8,
  ciphertext: _bytes(40, 3),
  signature: _bytes(64, 5),
);

void main() {
  group('Base32 Crockford', () {
    test('encode/decode de 16 bytes es biyectivo', () {
      final bytes = _bytes(16, 17);
      final text = crockfordBase32Encode(bytes);
      expect(text.length, 26);
      expect(crockfordBase32Decode(text, expectedBytes: 16), bytes);
    });

    test('rechaza alias no canónicos (I/L/O/U) y longitud incorrecta', () {
      expect(() => crockfordBase32Decode('ILL'), throwsFormatException);
      expect(
        () => crockfordBase32Decode(crockfordBase32Encode(_bytes(16, 1)), expectedBytes: 8),
        throwsFormatException,
      );
    });
  });

  group('EnvelopeHeaderCodecV1', () {
    test('encode produce 124 bytes y decode es inverso', () {
      const codec = EnvelopeHeaderCodecV1();
      final header = codec.encode(
        envelopeId: _bytes(16, 1),
        recipientIdHint: _bytes(16, 40),
        senderIdHint: _bytes(16, 80),
        ephemeralPublicKey: _bytes(32, 7),
        nonce: _bytes(24, 9),
        createdAtMs: 1700000000000,
        ttlSeconds: 3600,
        hopLimit: 8,
      );
      expect(header.length, kEnvelopeHeaderBytesV1);
      expect(header[0], kEnvelopeVersionV1);
      expect(header[1], kEnvelopeHeaderBytesV1);

      final decoded = codec.decode(header);
      expect(decoded.envelopeId, _bytes(16, 1));
      expect(decoded.recipientIdHint, _bytes(16, 40));
      expect(decoded.senderIdHint, _bytes(16, 80));
      expect(decoded.ephemeralPublicKey, _bytes(32, 7));
      expect(decoded.nonce, _bytes(24, 9));
      expect(decoded.createdAtMs, 1700000000000);
      expect(decoded.ttlSeconds, 3600);
      expect(decoded.hopLimit, 8);
    });

    test('rechaza version, headerLength, flags y reserved inválidos', () {
      const codec = EnvelopeHeaderCodecV1();
      final header = codec.encode(
        envelopeId: _bytes(16, 1),
        recipientIdHint: _bytes(16, 40),
        senderIdHint: _bytes(16, 80),
        ephemeralPublicKey: _bytes(32, 7),
        nonce: _bytes(24, 9),
        createdAtMs: 1,
        ttlSeconds: 3600,
        hopLimit: 8,
      );
      expect(
        () => codec.decode(Uint8List.fromList(header)..[0] = 2),
        throwsA(isA<UnsupportedVersion>()),
      );
      expect(
        () => codec.decode(Uint8List.fromList(header)..[1] = 125),
        throwsA(isA<InvalidEnvelope>()),
      );
      expect(
        () => codec.decode(Uint8List.fromList(header)..[2] = 1),
        throwsA(isA<UnsupportedFlags>()),
      );
      expect(
        () => codec.decode(Uint8List.fromList(header)..[121] = 1),
        throwsA(isA<InvalidEnvelope>()),
      );
    });
  });

  group('EnvelopeCodecV1', () {
    final codec = EnvelopeCodecV1();

    test('formatVersion = 1', () => expect(codec.formatVersion, 1));

    test('encode/decode round-trip', () {
      final original = _envelope();
      final bytes = codec.encode(original);
      expect(bytes.length, kEnvelopeHeaderBytesV1 + 40 + 64);
      expect(codec.decode(bytes), original);
    });

    test('rechaza truncamiento y envelope demasiado corto', () {
      final bytes = codec.encode(_envelope());
      // Un recorte grande deja el envelope por debajo del mínimo estructural.
      expect(
        () => codec.decode(Uint8List.sublistView(bytes, 0, bytes.length - 80)),
        throwsA(isA<InvalidEnvelope>()),
      );
      expect(
        () => codec.decode(bytes.sublist(0, 10)),
        throwsA(isA<InvalidEnvelope>()),
      );
    });
  });

  group('MessagePayloadCodecV1', () {
    const codec = MessagePayloadCodecV1();

    test('encode/decode round-trip (text)', () {
      final payload = MessagePayload(
        contentType: MessageContentType.text,
        envelopeId: EnvelopeId(_id16(1)),
        messageId: MessageId(_id16(2)),
        conversationId: ConversationId(_id16(3)),
        senderSigningKey: PublicSigningKey(_bytes(32, 5)),
        seq: 7,
        createdAt: DateTime.fromMillisecondsSinceEpoch(1700000000000, isUtc: true),
        body: Uint8List.fromList(utf8.encode('hola')),
      );
      final bytes = codec.encode(payload);
      expect(bytes.length, kPayloadFixedBytesV1 + 4);
      expect(codec.decode(bytes), payload);
    });

    test('mapa contentType: 1..7 y 8 (receipt) válidos; 0 y 9..255 inválidos', () {
      expect(messageContentTypeToWire(MessageContentType.text), 1);
      expect(messageContentTypeToWire(MessageContentType.contact), 6);
      expect(messageContentTypeToWire(MessageContentType.call), 7);
      expect(messageContentTypeToWire(MessageContentType.receipt), 8);
      expect(messageContentTypeFromWire(1), MessageContentType.text);
      expect(messageContentTypeFromWire(7), MessageContentType.call);
      expect(messageContentTypeFromWire(8), MessageContentType.receipt);
      expect(() => messageContentTypeFromWire(0), throwsA(isA<InvalidPayload>()));
      expect(() => messageContentTypeFromWire(9), throwsA(isA<InvalidPayload>()));
      expect(() => messageContentTypeFromWire(255), throwsA(isA<InvalidPayload>()));
    });
  });
}
