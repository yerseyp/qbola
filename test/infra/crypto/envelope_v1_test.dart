import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/core/codec/base32.dart';
import 'package:qbola/core/codec/byte_utils.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/message_payload.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/codec/envelope_codec_v1.dart';
import 'package:qbola/infra/codec/envelope_service.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';

import '../../support/crypto_test_support.dart';

Uint8List _seed(int base, [int length = 32]) =>
    Uint8List.fromList(List.generate(length, (i) => (base + i) & 0xFF));

void main() {
  late LibsodiumCryptoProvider crypto;
  late EnvelopeService service;
  late FakeClock clock;
  late EnvelopeCodecV1 codec;

  late PublicSigningKey aPub;
  late Uint8List aSec;
  late PublicSigningKey bPub;
  late PublicExchangeKey bXPub;
  late Uint8List bXSec;

  late PublicSigningKey cPub;
  late Uint8List cXSec;

  late MessageId messageId;
  late ConversationId conversationId;

  setUpAll(() async {
    final sodium = await loadSodiumSumo(libraryPath: resolveLibsodiumPath());
    crypto = LibsodiumCryptoProvider(sodium);
    clock = FakeClock(DateTime.utc(2026, 1, 1, 12));
    service = EnvelopeService(crypto: crypto, clock: clock);
    codec = EnvelopeCodecV1();

    final aSign = crypto.signingKeyPairFromSeed(_seed(1));
    aPub = PublicSigningKey(aSign.publicKey);
    aSec = aSign.secretKey;
    final bSign = crypto.signingKeyPairFromSeed(_seed(2));
    bPub = PublicSigningKey(bSign.publicKey);
    final bX = crypto.exchangeKeyPairFromSeed(_seed(102));
    bXPub = PublicExchangeKey(bX.publicKey);
    bXSec = bX.secretKey;

    final cSign = crypto.signingKeyPairFromSeed(_seed(3));
    cPub = PublicSigningKey(cSign.publicKey);
    final cX = crypto.exchangeKeyPairFromSeed(_seed(103));
    cXSec = cX.secretKey;

    messageId = MessageId(crockfordBase32Encode(_seed(50, 16)));
    conversationId = service.deriveConversationId(aPub, bPub);
  });

  Envelope sealFromA({
    Uint8List? nonce,
    DateTime? createdAt,
    Duration? ttl,
  }) => service.seal(
    senderSigningKey: aPub,
    senderSigningSecretKey: aSec,
    recipientSigningKey: bPub,
    recipientExchangeKey: bXPub,
    messageId: messageId,
    conversationId: conversationId,
    contentType: MessageContentType.text,
    body: Uint8List.fromList(utf8.encode('hola B')),
    seq: 1,
    createdAt: createdAt,
    ttl: ttl,
    ephemeralSecretKey: _seed(201),
    nonce: nonce ?? _seed(202, 24),
  );

  MessagePayload openAtB(
    Envelope envelope, {
    bool Function(Uint8List)? isEnvelopeSeen,
    bool Function(MessageId)? isMessageSeen,
    Uint8List? Function(Uint8List)? resolver,
  }) => service.open(
    envelope: envelope,
    ownSigningKey: bPub,
    ownExchangeSecretKey: bXSec,
    resolveSenderSigningKey:
        resolver ??
        (hint) =>
            bytesEqual(hint, service.deriveHint(aPub)) ? aPub.bytes : null,
    isEnvelopeSeen: isEnvelopeSeen,
    isMessageSeen: isMessageSeen,
  );

  test('ciclo completo A→B: sellar, abrir y recuperar el payload', () {
    final envelope = sealFromA();
    final payload = openAtB(envelope);

    expect(payload.messageId, messageId);
    expect(payload.envelopeId, envelope.id);
    expect(payload.conversationId, conversationId);
    expect(payload.senderSigningKey, aPub);
    expect(payload.contentType, MessageContentType.text);
    expect(utf8.decode(payload.body), 'hola B');
  });

  test('determinismo con efímera y nonce inyectados', () {
    final first = codec.encode(sealFromA());
    final second = codec.encode(sealFromA());
    expect(first, second);
  });

  test('el envelope sobrevive un round-trip por el codec', () {
    final envelope = sealFromA();
    final decoded = codec.decode(codec.encode(envelope));
    expect(utf8.decode(openAtB(decoded).body), 'hola B');
  });

  test('tampering de cada campo del header, ciphertext y signature falla', () {
    final bytes = codec.encode(sealFromA());
    final offsets = <String, int>{
      'version': 0,
      'headerLength': 1,
      'flags': 2,
      'envelopeId': 4,
      'recipientIdHint': 20,
      'senderIdHint': 36,
      'ephemeralPublicKey': 52,
      'nonce': 84,
      'createdAtMs': 108,
      'ttlSeconds': 116,
      'hopLimit': 120,
      'reserved': 121,
      'ciphertext': 124,
      'signature': bytes.length - 1,
    };
    offsets.forEach((name, offset) {
      final tampered = Uint8List.fromList(bytes)..[offset] ^= 0x01;
      expect(
        () => openAtB(codec.decode(tampered)),
        throwsA(isA<DomainError>()),
        reason: 'no falló al tamperar $name',
      );
    });
  });

  test('transplante a otro destinatario → NotAddressedToMe', () {
    final envelope = sealFromA();
    expect(
      () => service.open(
        envelope: envelope,
        ownSigningKey: cPub,
        ownExchangeSecretKey: cXSec,
        resolveSenderSigningKey: (_) => aPub.bytes,
      ),
      throwsA(isA<NotAddressedToMe>()),
    );
  });

  test('remitente sin binding confiable → UnknownSender', () {
    final envelope = sealFromA();
    expect(
      () => openAtB(envelope, resolver: (_) => null),
      throwsA(isA<UnknownSender>()),
    );
  });

  test('replay y mensaje duplicado son estados distintos', () {
    final envelope = sealFromA();
    expect(
      () => openAtB(envelope, isEnvelopeSeen: (_) => true),
      throwsA(isA<DuplicateEnvelope>()),
    );
    expect(
      () => openAtB(envelope, isMessageSeen: (_) => true),
      throwsA(isA<DuplicateMessage>()),
    );
  });

  test('envelope expirado → EnvelopeExpired', () {
    final envelope = sealFromA(ttl: const Duration(seconds: 60));
    clock.set(DateTime.utc(2026, 1, 1, 12, 1, 1));
    expect(() => openAtB(envelope), throwsA(isA<EnvelopeExpired>()));
  });

  test('createdAt en el futuro más allá del skew → ClockSkewExceeded', () {
    final envelope = sealFromA(
      createdAt: DateTime.utc(2026, 1, 1, 13),
    );
    expect(() => openAtB(envelope), throwsA(isA<ClockSkewExceeded>()));
  });
}
