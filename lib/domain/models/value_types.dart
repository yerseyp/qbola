import 'dart:typed_data';

import 'package:qbola/core/codec/base32.dart';
import 'package:qbola/core/codec/byte_utils.dart';

/// Alias visible para el usuario.
///
/// Es una representación humana: **no** sustituye a la identidad criptográfica.
final class Alias {
  Alias(String raw) : value = _validate(raw);

  /// Longitud máxima permitida.
  static const int maxLength = 64;

  final String value;

  static String _validate(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(raw, 'Alias', 'no puede estar vacío');
    }
    if (trimmed.length > maxLength) {
      throw ArgumentError.value(
        raw,
        'Alias',
        'supera la longitud máxima ($maxLength)',
      );
    }
    return trimmed;
  }

  @override
  bool operator ==(Object other) => other is Alias && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => value;
}

/// Huella verificable de una identidad, para comparación humana.
///
/// Su formato definitivo (base32/hex, longitud, agrupación) queda pendiente de
/// formalización antes de congelar D6.
final class Fingerprint {
  Fingerprint(String raw) : value = _validate(raw);

  /// Construye un fingerprint a partir de un [digest], aplicando truncamiento a
  /// [length] bytes y codificación Base32 Crockford agrupada.
  ///
  /// Ver [computeIdentityFingerprint] para la definición completa del algoritmo.
  factory Fingerprint.fromDigest(Uint8List digest, {int length = 20}) {
    if (length <= 0 || length > digest.length) {
      throw ArgumentError.value(
        length,
        'length',
        'debe estar entre 1 y ${digest.length}',
      );
    }
    final encoded = crockfordBase32Encode(
      Uint8List.sublistView(digest, 0, length),
    );
    return Fingerprint(groupText(encoded));
  }

  final String value;

  static String _validate(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(raw, 'Fingerprint', 'no puede estar vacío');
    }
    return trimmed;
  }

  @override
  bool operator ==(Object other) =>
      other is Fingerprint && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => value;
}

/// Versión del esquema de identidad.
final class IdentityVersion {
  IdentityVersion(this.value) {
    if (value < 1) {
      throw ArgumentError.value(value, 'IdentityVersion', 'debe ser >= 1');
    }
  }

  final int value;

  @override
  bool operator ==(Object other) =>
      other is IdentityVersion && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => 'v$value';
}

/// Clave pública de firma (Ed25519). Material público, no secreto.
final class PublicSigningKey {
  PublicSigningKey(Uint8List bytes) : _bytes = Uint8List.fromList(bytes);

  final Uint8List _bytes;

  /// Copia defensiva de los bytes de la clave.
  Uint8List get bytes => Uint8List.fromList(_bytes);

  int get length => _bytes.length;

  @override
  bool operator ==(Object other) =>
      other is PublicSigningKey && bytesEqual(other._bytes, _bytes);

  @override
  int get hashCode => bytesHash(_bytes);

  @override
  String toString() => 'PublicSigningKey(${_bytes.length} bytes)';
}

/// Clave pública de intercambio (X25519). Material público, no secreto.
final class PublicExchangeKey {
  PublicExchangeKey(Uint8List bytes) : _bytes = Uint8List.fromList(bytes);

  final Uint8List _bytes;

  /// Copia defensiva de los bytes de la clave.
  Uint8List get bytes => Uint8List.fromList(_bytes);

  int get length => _bytes.length;

  @override
  bool operator ==(Object other) =>
      other is PublicExchangeKey && bytesEqual(other._bytes, _bytes);

  @override
  int get hashCode => bytesHash(_bytes);

  @override
  String toString() => 'PublicExchangeKey(${_bytes.length} bytes)';
}

/// Referencia a un blob cifrado almacenado localmente.
///
/// Contiene solo metadatos de localización; el contenido nunca se expone aquí.
final class BlobRef {
  BlobRef({
    required this.id,
    required this.contentType,
    required this.sizeBytes,
  });

  final String id;
  final String contentType;
  final int sizeBytes;

  @override
  bool operator ==(Object other) =>
      other is BlobRef &&
      other.id == id &&
      other.contentType == contentType &&
      other.sizeBytes == sizeBytes;

  @override
  int get hashCode => Object.hash(id, contentType, sizeBytes);

  @override
  String toString() => 'BlobRef($id, $contentType, $sizeBytes bytes)';
}

/// Resultado de un sellado AEAD: nonce + ciphertext.
final class SealedPayload {
  SealedPayload({required Uint8List nonce, required Uint8List ciphertext})
    : _nonce = Uint8List.fromList(nonce),
      _ciphertext = Uint8List.fromList(ciphertext);

  final Uint8List _nonce;
  final Uint8List _ciphertext;

  Uint8List get nonce => Uint8List.fromList(_nonce);

  Uint8List get ciphertext => Uint8List.fromList(_ciphertext);

  @override
  bool operator ==(Object other) =>
      other is SealedPayload &&
      bytesEqual(other._nonce, _nonce) &&
      bytesEqual(other._ciphertext, _ciphertext);

  @override
  int get hashCode => Object.hash(bytesHash(_nonce), bytesHash(_ciphertext));

  @override
  String toString() => 'SealedPayload(${_ciphertext.length} bytes)';
}

/// Indicación de destinatario/remitente visible para el transporte.
///
/// En v1 es un valor opaco derivado de la identidad (posiblemente truncado).
/// NOTA: el remitente en claro es una fuga de metadata conocida (D15, PROVISIONAL).
final class EnvelopeHint {
  EnvelopeHint(String raw) : value = _validate(raw);

  final String value;

  static String _validate(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(raw, 'EnvelopeHint', 'no puede estar vacío');
    }
    return trimmed;
  }

  @override
  bool operator ==(Object other) =>
      other is EnvelopeHint && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => value;
}
