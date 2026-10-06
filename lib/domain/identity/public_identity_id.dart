import 'dart:convert';
import 'dart:typed_data';

import 'package:qbola/core/codec/base32.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/value_types.dart';

/// Formato del ID público (P1.3, DTO-1). Ver `docs/p1-3-identidad.md` §2.
///
/// `qbl1:<payload><checksum>`, donde `payload` son los 32 bytes de la clave
/// pública Ed25519 en Crockford Base32 y `checksum` los 2 primeros bytes de
/// `BLAKE2b-256("qbl1-id" || signingPub)`.

/// Versión del esquema del ID público.
const String kPublicIdPrefix = 'qbl1';

/// Separador entre versión y cuerpo.
const String kPublicIdSeparator = ':';

/// Bytes de la clave pública de firma contenidos en el ID.
const int kPublicIdKeyBytes = 32;

/// Separación de dominio del checksum del ID.
const String kPublicIdChecksumDomain = 'qbl1-id';

/// Bytes del checksum.
const int kPublicIdChecksumBytes = 2;

/// Caracteres Crockford del payload (32 B → 52 chars).
const int kPublicIdPayloadChars = 52;

/// Caracteres Crockford del checksum (2 B → 4 chars).
const int kPublicIdChecksumChars = 4;

/// Construye el ID público a partir de la clave pública de firma.
IdentityId buildPublicIdentityId({
  required PublicSigningKey signingKey,
  required CryptoProvider crypto,
}) {
  if (signingKey.length != kPublicIdKeyBytes) {
    throw InvalidIdentity(
      'la clave de firma debe tener $kPublicIdKeyBytes bytes',
    );
  }
  final payload = crockfordBase32Encode(signingKey.bytes);
  return IdentityId(
    '$kPublicIdPrefix$kPublicIdSeparator$payload${_checksum(signingKey, crypto)}',
  );
}

/// Recupera y valida la clave Ed25519 contenida en un ID público.
///
/// Lanza [InvalidIdentity] si el prefijo, la longitud, la codificación o el
/// checksum no son válidos.
PublicSigningKey publicIdToSigningKey({
  required IdentityId id,
  required CryptoProvider crypto,
}) {
  final raw = id.value;
  final separator = raw.indexOf(kPublicIdSeparator);
  if (separator < 0) {
    throw const InvalidIdentity('el ID no contiene separador de versión');
  }
  final prefix = raw.substring(0, separator);
  if (prefix != kPublicIdPrefix) {
    throw InvalidIdentity('versión de ID no soportada: $prefix');
  }
  final body = raw.substring(separator + 1);
  if (body.length != kPublicIdPayloadChars + kPublicIdChecksumChars) {
    throw InvalidIdentity('longitud de ID inválida: ${body.length}');
  }
  final payloadChars = body.substring(0, kPublicIdPayloadChars);
  final checksumChars = body.substring(kPublicIdPayloadChars);

  final Uint8List keyBytes;
  try {
    keyBytes = crockfordBase32Decode(
      payloadChars,
      expectedBytes: kPublicIdKeyBytes,
    );
  } on FormatException catch (e) {
    throw InvalidIdentity('payload no canónico: ${e.message}');
  }
  final signingKey = PublicSigningKey(keyBytes);
  if (_checksum(signingKey, crypto) != checksumChars.toUpperCase()) {
    throw const InvalidIdentity('checksum del ID no coincide');
  }
  return signingKey;
}

/// Valida el formato completo del ID público (lanza [InvalidIdentity] si falla).
void validatePublicIdentityId({
  required IdentityId id,
  required CryptoProvider crypto,
}) {
  publicIdToSigningKey(id: id, crypto: crypto);
}

String _checksum(PublicSigningKey signingKey, CryptoProvider crypto) {
  final digest = crypto.genericHash(
    message: Uint8List.fromList(<int>[
      ...utf8.encode(kPublicIdChecksumDomain),
      ...signingKey.bytes,
    ]),
    outputLength: 32,
  );
  return crockfordBase32Encode(
    Uint8List.sublistView(
      Uint8List.fromList(digest),
      0,
      kPublicIdChecksumBytes,
    ),
  );
}
