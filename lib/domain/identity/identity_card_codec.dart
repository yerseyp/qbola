import 'dart:convert';
import 'dart:typed_data';

import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/identity/identity_fingerprint.dart';
import 'package:qbola/domain/identity/public_identity_id.dart';
import 'package:qbola/domain/models/identity.dart';
import 'package:qbola/domain/models/value_types.dart';

/// Versión del esquema de la tarjeta.
const int kIdentityCardSchemaVersionV1 = 1;

/// Bytes de la firma Ed25519 de la tarjeta.
const int kIdentityCardSignatureBytes = 64;

/// Codec binario de [IdentityCard] (P1.3, DTO-2; ver `docs/p1-3-identidad.md` §4).
///
/// ```
/// Card := version(1) || signingPub(32) || exchangePub(32) || aliasLen(1) || alias(UTF-8) || selfSignature(64)
/// ```
/// `id` y `fingerprint` se **derivan** de `signingPub` al decodificar.
final class IdentityCardCodec {
  const IdentityCardCodec();

  /// Bytes canónicos que firma `selfSignature` (todo menos la firma).
  Uint8List signingInput({
    required PublicSigningKey signingKey,
    required PublicExchangeKey exchangeKey,
    required Alias alias,
  }) {
    if (signingKey.length != 32) {
      throw const InvalidIdentity('signingKey debe tener 32 bytes');
    }
    if (exchangeKey.length != 32) {
      throw const InvalidIdentity('exchangeKey debe tener 32 bytes');
    }
    final aliasBytes = Uint8List.fromList(utf8.encode(alias.value));
    if (aliasBytes.length > Alias.maxLength) {
      throw const InvalidIdentity('el alias excede la longitud máxima');
    }
    final out = Uint8List(1 + 32 + 32 + 1 + aliasBytes.length);
    out[0] = kIdentityCardSchemaVersionV1;
    out.setRange(1, 33, signingKey.bytes);
    out.setRange(33, 65, exchangeKey.bytes);
    out[65] = aliasBytes.length;
    out.setRange(66, 66 + aliasBytes.length, aliasBytes);
    return out;
  }

  /// Construye y firma la tarjeta.
  IdentityCard buildCard({
    required PublicSigningKey signingKey,
    required PublicExchangeKey exchangeKey,
    required Alias alias,
    required Uint8List signingSecretKey,
    required CryptoProvider crypto,
  }) {
    final signature = crypto.sign(
      message: signingInput(
        signingKey: signingKey,
        exchangeKey: exchangeKey,
        alias: alias,
      ),
      secretKey: signingSecretKey,
    );
    return IdentityCard(
      schemaVersion: kIdentityCardSchemaVersionV1,
      id: buildPublicIdentityId(signingKey: signingKey, crypto: crypto),
      alias: alias,
      signingKey: signingKey,
      exchangeKey: exchangeKey,
      fingerprint: computeIdentityFingerprint(
        signingKey: signingKey,
        crypto: crypto,
      ),
      selfSignature: signature,
    );
  }

  Uint8List encode(IdentityCard card) {
    final input = signingInput(
      signingKey: card.signingKey,
      exchangeKey: card.exchangeKey,
      alias: card.alias,
    );
    final signature = card.selfSignature;
    if (signature.length != kIdentityCardSignatureBytes) {
      throw const InvalidIdentity(
        'selfSignature debe tener $kIdentityCardSignatureBytes bytes',
      );
    }
    final out = Uint8List(input.length + kIdentityCardSignatureBytes);
    out.setRange(0, input.length, input);
    out.setRange(input.length, out.length, signature);
    return out;
  }

  /// Decodifica y **verifica** `selfSignature`; lanza [InvalidIdentity] si falla.
  IdentityCard decode({
    required Uint8List bytes,
    required CryptoProvider crypto,
  }) {
    const minLength = 1 + 32 + 32 + 1 + kIdentityCardSignatureBytes;
    if (bytes.length < minLength) {
      throw const InvalidIdentity('tarjeta truncada');
    }
    final version = bytes[0];
    if (version != kIdentityCardSchemaVersionV1) {
      throw InvalidIdentity('schemaVersion $version no soportada');
    }
    final signingKey = PublicSigningKey(Uint8List.sublistView(bytes, 1, 33));
    final exchangeKey = PublicExchangeKey(Uint8List.sublistView(bytes, 33, 65));
    final aliasLength = bytes[65];
    if (aliasLength > Alias.maxLength) {
      throw const InvalidIdentity('aliasLength fuera de rango');
    }
    if (bytes.length != 66 + aliasLength + kIdentityCardSignatureBytes) {
      throw const InvalidIdentity('longitud de tarjeta inconsistente');
    }

    final Alias alias;
    try {
      alias = Alias(
        utf8.decode(Uint8List.sublistView(bytes, 66, 66 + aliasLength)),
      );
    } on Object {
      throw const InvalidIdentity('alias no válido');
    }

    final signature = Uint8List.sublistView(
      bytes,
      66 + aliasLength,
      66 + aliasLength + kIdentityCardSignatureBytes,
    );
    final signedInput = Uint8List.sublistView(bytes, 0, 66 + aliasLength);
    if (!crypto.verify(
      message: signedInput,
      signature: signature,
      publicKey: signingKey,
    )) {
      throw const InvalidIdentity('selfSignature no verifica');
    }

    return IdentityCard(
      schemaVersion: version,
      id: buildPublicIdentityId(signingKey: signingKey, crypto: crypto),
      alias: alias,
      signingKey: signingKey,
      exchangeKey: exchangeKey,
      fingerprint: computeIdentityFingerprint(
        signingKey: signingKey,
        crypto: crypto,
      ),
      selfSignature: signature,
    );
  }
}
