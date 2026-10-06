import 'dart:typed_data';

import 'package:qbola/core/codec/base32.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/contracts/envelope_codec.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/envelope_constants.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/value_types.dart';

/// Cabecera decodificada de `Envelope v1` (bytes en crudo).
typedef DecodedEnvelopeHeaderV1 = ({
  int version,
  Uint8List envelopeId,
  Uint8List recipientIdHint,
  Uint8List senderIdHint,
  Uint8List ephemeralPublicKey,
  Uint8List nonce,
  int createdAtMs,
  int ttlSeconds,
  int hopLimit,
});

/// Codec de la cabecera (124 bytes) de `Envelope v1`.
///
/// Se expone por separado porque el servicio lo necesita para construir el
/// **AAD exacto** (= header) antes de que exista el ciphertext.
final class EnvelopeHeaderCodecV1 {
  const EnvelopeHeaderCodecV1();

  Uint8List encode({
    required Uint8List envelopeId,
    required Uint8List recipientIdHint,
    required Uint8List senderIdHint,
    required Uint8List ephemeralPublicKey,
    required Uint8List nonce,
    required int createdAtMs,
    required int ttlSeconds,
    required int hopLimit,
  }) {
    _requireLength(envelopeId, kEnvelopeIdBytes, 'envelopeId');
    _requireLength(recipientIdHint, kHintBytes, 'recipientIdHint');
    _requireLength(senderIdHint, kHintBytes, 'senderIdHint');
    _requireLength(
      ephemeralPublicKey,
      kEphemeralPublicKeyBytes,
      'ephemeralPublicKey',
    );
    _requireLength(nonce, kNonceBytes, 'nonce');
    if (createdAtMs < 0) {
      throw const InvalidEnvelope('createdAtMs no puede ser negativo');
    }
    if (ttlSeconds < kTtlMinSeconds || ttlSeconds > kTtlMaxSeconds) {
      throw InvalidEnvelope('ttlSeconds fuera de rango: $ttlSeconds');
    }
    if (hopLimit < 0 || hopLimit > kHopLimitMax) {
      throw InvalidEnvelope('hopLimit fuera de rango: $hopLimit');
    }

    final out = Uint8List(kEnvelopeHeaderBytesV1);
    final view = ByteData.sublistView(out);
    out[0] = kEnvelopeVersionV1;
    out[1] = kEnvelopeHeaderBytesV1;
    view.setUint16(2, kEnvelopeFlagsV1, Endian.big);
    out.setRange(4, 20, envelopeId);
    out.setRange(20, 36, recipientIdHint);
    out.setRange(36, 52, senderIdHint);
    out.setRange(52, 84, ephemeralPublicKey);
    out.setRange(84, 108, nonce);
    view.setUint64(108, createdAtMs, Endian.big);
    view.setUint32(116, ttlSeconds, Endian.big);
    out[120] = hopLimit;
    // bytes 121..123 (reserved) quedan a cero.
    return out;
  }

  DecodedEnvelopeHeaderV1 decode(Uint8List header) {
    if (header.length != kEnvelopeHeaderBytesV1) {
      throw InvalidEnvelope(
        'la cabecera debe tener $kEnvelopeHeaderBytesV1 bytes',
      );
    }
    final view = ByteData.sublistView(header);
    if (header[0] != kEnvelopeVersionV1) {
      throw UnsupportedVersion('version ${header[0]} no soportada');
    }
    if (header[1] != kEnvelopeHeaderBytesV1) {
      throw InvalidEnvelope('headerLength ${header[1]} no válido en v1');
    }
    if (view.getUint16(2, Endian.big) != kEnvelopeFlagsV1) {
      throw const UnsupportedFlags('flags debe ser 0 en v1');
    }
    if (header[121] != 0 || header[122] != 0 || header[123] != 0) {
      throw const InvalidEnvelope('reserved debe ser 0 en v1');
    }
    final createdAtMs = view.getUint64(108, Endian.big);
    // ~año 9999-12-31: evita desbordes de DateTime al decodificar entradas no confiables.
    if (createdAtMs > 253402300799999) {
      throw const InvalidEnvelope('createdAtMs fuera de rango');
    }
    final ttlSeconds = view.getUint32(116, Endian.big);
    if (ttlSeconds < kTtlMinSeconds || ttlSeconds > kTtlMaxSeconds) {
      throw InvalidEnvelope('ttlSeconds fuera de rango: $ttlSeconds');
    }
    final hopLimit = header[120];
    if (hopLimit > kHopLimitMax) {
      throw InvalidEnvelope('hopLimit fuera de rango: $hopLimit');
    }
    return (
      version: kEnvelopeVersionV1,
      envelopeId: Uint8List.sublistView(header, 4, 20),
      recipientIdHint: Uint8List.sublistView(header, 20, 36),
      senderIdHint: Uint8List.sublistView(header, 36, 52),
      ephemeralPublicKey: Uint8List.sublistView(header, 52, 84),
      nonce: Uint8List.sublistView(header, 84, 108),
      createdAtMs: createdAtMs,
      ttlSeconds: ttlSeconds,
      hopLimit: hopLimit,
    );
  }

  static void _requireLength(Uint8List value, int expected, String field) {
    if (value.length != expected) {
      throw InvalidEnvelope('$field debe tener $expected bytes');
    }
  }
}

/// Codec del `Provisional E2EE Envelope v1`: `Header(124) || Ciphertext || Signature(64)`.
final class EnvelopeCodecV1 implements EnvelopeCodec {
  EnvelopeCodecV1({EnvelopeHeaderCodecV1? headerCodec})
    : _headerCodec = headerCodec ?? const EnvelopeHeaderCodecV1();

  final EnvelopeHeaderCodecV1 _headerCodec;

  @override
  int get formatVersion => kEnvelopeVersionV1;

  @override
  Uint8List encode(Envelope envelope) {
    if (envelope.version != kEnvelopeVersionV1) {
      throw UnsupportedVersion('version ${envelope.version} no soportada');
    }
    final envelopeId = _idToBytes(envelope.id.value, kEnvelopeIdBytes, 'envelopeId');
    final recipientHint = _idToBytes(
      envelope.recipientHint.value,
      kHintBytes,
      'recipientIdHint',
    );
    final senderHint = _idToBytes(
      envelope.senderHint.value,
      kHintBytes,
      'senderIdHint',
    );
    final ciphertext = envelope.ciphertext;
    final signature = envelope.signature;
    if (ciphertext.length < kAeadTagBytes) {
      throw const InvalidEnvelope('ciphertext más corto que el tag AEAD');
    }
    if (signature.length != kEd25519SignatureBytes) {
      throw InvalidEnvelope(
        'signature debe tener $kEd25519SignatureBytes bytes',
      );
    }
    final total = kEnvelopeHeaderBytesV1 + ciphertext.length + signature.length;
    if (total > kMaxEnvelopeBytes) {
      throw EnvelopeTooLarge('envelope de $total bytes excede el máximo');
    }

    final header = _headerCodec.encode(
      envelopeId: envelopeId,
      recipientIdHint: recipientHint,
      senderIdHint: senderHint,
      ephemeralPublicKey: envelope.ephemeralPublicKey,
      nonce: envelope.nonce,
      createdAtMs: envelope.createdAt.toUtc().millisecondsSinceEpoch,
      ttlSeconds: envelope.ttl.inSeconds,
      hopLimit: envelope.hopLimit,
    );

    final out = Uint8List(total);
    out.setRange(0, kEnvelopeHeaderBytesV1, header);
    out.setRange(kEnvelopeHeaderBytesV1, kEnvelopeHeaderBytesV1 + ciphertext.length, ciphertext);
    out.setRange(kEnvelopeHeaderBytesV1 + ciphertext.length, total, signature);
    return out;
  }

  @override
  Envelope decode(Uint8List bytes) {
    if (bytes.length < kMinEnvelopeBytes) {
      throw InvalidEnvelope('envelope de ${bytes.length} bytes < mínimo');
    }
    if (bytes.length > kMaxEnvelopeBytes) {
      throw EnvelopeTooLarge('envelope de ${bytes.length} bytes excede el máximo');
    }
    final header = _headerCodec.decode(
      Uint8List.sublistView(bytes, 0, kEnvelopeHeaderBytesV1),
    );
    final ciphertextLength =
        bytes.length - kEnvelopeHeaderBytesV1 - kEd25519SignatureBytes;
    if (ciphertextLength < kAeadTagBytes) {
      throw const InvalidEnvelope('ciphertext más corto que el tag AEAD');
    }
    return Envelope(
      version: kEnvelopeVersionV1,
      id: EnvelopeId(crockfordBase32Encode(header.envelopeId)),
      recipientHint: EnvelopeHint(
        crockfordBase32Encode(header.recipientIdHint),
      ),
      senderHint: EnvelopeHint(crockfordBase32Encode(header.senderIdHint)),
      ephemeralPublicKey: Uint8List.fromList(header.ephemeralPublicKey),
      nonce: Uint8List.fromList(header.nonce),
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        header.createdAtMs,
        isUtc: true,
      ),
      ttl: Duration(seconds: header.ttlSeconds),
      hopLimit: header.hopLimit,
      ciphertext: Uint8List.fromList(
        Uint8List.sublistView(
          bytes,
          kEnvelopeHeaderBytesV1,
          kEnvelopeHeaderBytesV1 + ciphertextLength,
        ),
      ),
      signature: Uint8List.fromList(
        Uint8List.sublistView(bytes, bytes.length - kEd25519SignatureBytes),
      ),
    );
  }

  static Uint8List _idToBytes(String value, int expected, String field) {
    try {
      return crockfordBase32Decode(value, expectedBytes: expected);
    } on FormatException catch (e) {
      throw InvalidEnvelope('$field no es Crockford canónico: ${e.message}');
    }
  }
}
