import 'dart:typed_data';

import 'package:qbola/core/codec/byte_utils.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/value_types.dart';

/// Identidad local del usuario.
///
/// La identidad técnica son las claves; [alias] es solo su representación
/// humana y nunca la sustituye.
final class Identity {
  Identity({
    required this.id,
    required this.alias,
    required this.signingKey,
    required this.exchangeKey,
    required this.createdAt,
    required this.version,
  });

  final IdentityId id;
  final Alias alias;
  final PublicSigningKey signingKey;
  final PublicExchangeKey exchangeKey;
  final DateTime createdAt;
  final IdentityVersion version;

  Identity copyWith({Alias? alias}) => Identity(
    id: id,
    alias: alias ?? this.alias,
    signingKey: signingKey,
    exchangeKey: exchangeKey,
    createdAt: createdAt,
    version: version,
  );

  @override
  bool operator ==(Object other) =>
      other is Identity &&
      other.id == id &&
      other.alias == alias &&
      other.signingKey == signingKey &&
      other.exchangeKey == exchangeKey &&
      other.createdAt == createdAt &&
      other.version == version;

  @override
  int get hashCode =>
      Object.hash(id, alias, signingKey, exchangeKey, createdAt, version);

  @override
  String toString() => 'Identity($id, ${alias.value})';
}

/// Tarjeta de identidad compartible (QR o código).
///
/// Incluye `selfSignature`: una firma del resto de campos con la propia clave
/// de firma, para impedir manipulación de la tarjeta.
final class IdentityCard {
  IdentityCard({
    required this.schemaVersion,
    required this.id,
    required this.alias,
    required this.signingKey,
    required this.exchangeKey,
    required this.fingerprint,
    required Uint8List selfSignature,
  }) : _selfSignature = Uint8List.fromList(selfSignature);

  final int schemaVersion;
  final IdentityId id;
  final Alias alias;
  final PublicSigningKey signingKey;
  final PublicExchangeKey exchangeKey;
  final Fingerprint fingerprint;
  final Uint8List _selfSignature;

  Uint8List get selfSignature => Uint8List.fromList(_selfSignature);

  @override
  bool operator ==(Object other) =>
      other is IdentityCard &&
      other.schemaVersion == schemaVersion &&
      other.id == id &&
      other.alias == alias &&
      other.signingKey == signingKey &&
      other.exchangeKey == exchangeKey &&
      other.fingerprint == fingerprint &&
      bytesEqual(other._selfSignature, _selfSignature);

  @override
  int get hashCode => Object.hash(
    schemaVersion,
    id,
    alias,
    signingKey,
    exchangeKey,
    fingerprint,
    bytesHash(_selfSignature),
  );

  @override
  String toString() => 'IdentityCard($id, ${alias.value})';
}
