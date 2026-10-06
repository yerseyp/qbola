import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/core/codec/base32.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/codec/envelope_codec_v1.dart';
import 'package:qbola/infra/codec/envelope_service.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';

import '../../support/crypto_test_support.dart';
import '../../vectors/envelope_v1_golden.dart';

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

void main() {
  test('golden vectors de Envelope v1 (regresión)', () async {
    final sodium = await loadSodiumSumo(libraryPath: resolveLibsodiumPath());
    final crypto = LibsodiumCryptoProvider(sodium);
    final clock = FakeClock(DateTime.utc(2026, 1, 1, 12));
    final service = EnvelopeService(crypto: crypto, clock: clock);
    final codec = EnvelopeCodecV1();

    final aSign = crypto.signingKeyPairFromSeed(
      hexToBytes(kGoldenSenderSigningKeySeed),
    );
    final bSign = crypto.signingKeyPairFromSeed(
      hexToBytes(kGoldenRecipientSigningKeySeed),
    );
    final bX = crypto.exchangeKeyPairFromSeed(
      hexToBytes(kGoldenRecipientExchangeSeed),
    );
    final aPub = PublicSigningKey(aSign.publicKey);
    final bPub = PublicSigningKey(bSign.publicKey);

    // Hints y conversationId congelados.
    expect(service.hintFor(aPub).value, kGoldenSenderHint);
    expect(service.hintFor(bPub).value, kGoldenRecipientHint);
    expect(
      service.deriveConversationId(aPub, bPub).value,
      kGoldenConversationId,
    );

    final messageId = MessageId(
      crockfordBase32Encode(hexToBytes(kGoldenMessageIdBytesSeed)),
    );

    final envelope = service.seal(
      senderSigningKey: aPub,
      senderSigningSecretKey: aSign.secretKey,
      recipientSigningKey: bPub,
      recipientExchangeKey: PublicExchangeKey(bX.publicKey),
      messageId: messageId,
      conversationId: service.deriveConversationId(aPub, bPub),
      contentType: MessageContentType.text,
      body: Uint8List.fromList(utf8.encode('hola B')),
      seq: 1,
      ephemeralSecretKey: hexToBytes(kGoldenEphemeralSeed),
      nonce: hexToBytes(kGoldenNonce),
    );

    expect(envelope.id.value, kGoldenEnvelopeId);
    expect(_hex(envelope.ciphertext), kGoldenCiphertextHex);
    expect(_hex(envelope.signature), kGoldenSignatureHex);
    expect(_hex(codec.encode(envelope)), kGoldenEnvelopeHex);
  });
}
