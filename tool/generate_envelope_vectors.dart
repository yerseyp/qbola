// Genera `test/vectors/envelope_v1_golden.dart` con vectores congelados del
// `Provisional E2EE Envelope v1`. Uso: `dart run tool/generate_envelope_vectors.dart`.
//
// Determinista: usa seeds fijas y efímera/nonce inyectados. Su valor es de
// REGRESIÓN: si una primitiva o dependencia cambia el resultado, el test falla.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/core/codec/base32.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/codec/envelope_codec_v1.dart';
import 'package:qbola/infra/codec/envelope_service.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';

String _hex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

Uint8List _seed(int base, [int length = 32]) =>
    Uint8List.fromList(List.generate(length, (i) => (base + i) & 0xFF));

String? _resolveLibsodiumPath() {
  final env = Platform.environment['QBOLA_LIBSODIUM_PATH'];
  if (env != null && env.isNotEmpty) return env;
  if (Platform.isWindows) {
    for (final candidate in const [
      'tool/libsodium/windows/Release/v143/libsodium.dll',
      'tool/libsodium/windows/Release/v142/libsodium.dll',
    ]) {
      if (File(candidate).existsSync()) return File(candidate).absolute.path;
    }
  }
  return null;
}

Future<void> main() async {
  final sodium = await loadSodiumSumo(libraryPath: _resolveLibsodiumPath());
  final crypto = LibsodiumCryptoProvider(sodium);
  final clock = FakeClock(DateTime.utc(2026, 1, 1, 12));
  final service = EnvelopeService(crypto: crypto, clock: clock);
  final codec = EnvelopeCodecV1();

  final aSign = crypto.signingKeyPairFromSeed(_seed(1));
  final bSign = crypto.signingKeyPairFromSeed(_seed(2));
  final bX = crypto.exchangeKeyPairFromSeed(_seed(102));
  final aPub = PublicSigningKey(aSign.publicKey);
  final bPub = PublicSigningKey(bSign.publicKey);
  final messageId = MessageId(crockfordBase32Encode(_seed(50, 16)));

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
    ephemeralSecretKey: _seed(201),
    nonce: _seed(202, 24),
  );

  final buffer = StringBuffer()
    ..writeln('// GENERADO por tool/generate_envelope_vectors.dart — NO editar a mano.')
    ..writeln('// Escenario fijo; ver tool/generate_envelope_vectors.dart.')
    ..writeln()
    ..writeln("const String kGoldenSenderSigningKeySeed = '${_hex(_seed(1))}';")
    ..writeln("const String kGoldenRecipientSigningKeySeed = '${_hex(_seed(2))}';")
    ..writeln("const String kGoldenRecipientExchangeSeed = '${_hex(_seed(102))}';")
    ..writeln("const String kGoldenMessageIdBytesSeed = '${_hex(_seed(50, 16))}';")
    ..writeln("const String kGoldenEphemeralSeed = '${_hex(_seed(201))}';")
    ..writeln("const String kGoldenNonce = '${_hex(_seed(202, 24))}';")
    ..writeln()
    ..writeln("const String kGoldenSenderHint = '${service.hintFor(aPub).value}';")
    ..writeln("const String kGoldenRecipientHint = '${service.hintFor(bPub).value}';")
    ..writeln("const String kGoldenEnvelopeId = '${envelope.id.value}';")
    ..writeln(
      "const String kGoldenConversationId = '${service.deriveConversationId(aPub, bPub).value}';",
    )
    ..writeln()
    ..writeln("const String kGoldenCiphertextHex = '${_hex(envelope.ciphertext)}';")
    ..writeln("const String kGoldenSignatureHex = '${_hex(envelope.signature)}';")
    ..writeln("const String kGoldenEnvelopeHex = '${_hex(codec.encode(envelope))}';");

  final file = File('test/vectors/envelope_v1_golden.dart');
  file.writeAsStringSync(buffer.toString());
  stdout.writeln('Escritos vectores golden en ${file.path}');
}
