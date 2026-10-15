import 'dart:typed_data';

import 'package:qbola/core/codec/byte_utils.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/value_types.dart';

/// Etiqueta de **enrutamiento** del sobre (ver [Envelope.kind]).
///
/// NO forma parte del formato cableado ni del cifrado: es metadata que el relay
/// usa para decidir el aviso push (`msg` = mensaje, `call` = llamada). El relay
/// sigue ciego al contenido.
const String kEnvelopeKindMessage = 'msg';
const String kEnvelopeKindCall = 'call';

/// Envelope: la única unidad que ve la capa de transporte.
///
/// Modela el **Header del `Provisional E2EE Envelope v1`** aplanado junto con
/// `ciphertext` y `signature` (ver `docs/p1-1-envelope-v1.md` §1).
///
/// Es opaco para el transporte: contiene ciphertext, nunca contenido en claro.
/// `ephemeralPublicKey` y `nonce` se añadieron en P1.2; por defecto quedan vacíos
/// para no romper a los consumidores de transporte que solo enrutan por
/// `recipientHint` (p. ej. `LoopbackTransport`). El codec v1 exige que estén
/// presentes y con la longitud correcta.
final class Envelope {
  Envelope({
    required this.version,
    required this.id,
    required this.recipientHint,
    required this.senderHint,
    required this.createdAt,
    required this.ttl,
    required this.hopLimit,
    required Uint8List ciphertext,
    Uint8List? signature,
    Uint8List? ephemeralPublicKey,
    Uint8List? nonce,
    this.kind = kEnvelopeKindMessage,
  }) : _ciphertext = Uint8List.fromList(ciphertext),
       _signature = Uint8List.fromList(signature ?? Uint8List(0)),
       _ephemeralPublicKey = Uint8List.fromList(
         ephemeralPublicKey ?? Uint8List(0),
       ),
       _nonce = Uint8List.fromList(nonce ?? Uint8List(0)),
       assert(hopLimit >= 0, 'hopLimit no puede ser negativo');

  final int version;
  final EnvelopeId id;
  final EnvelopeHint recipientHint;

  /// Pista del remitente. Obligatoria en v1 (`docs/p1-1-envelope-v1.md` §4.1).
  final EnvelopeHint senderHint;

  final DateTime createdAt;
  final Duration ttl;
  final int hopLimit;

  /// Etiqueta de enrutamiento (`msg` | `call`). Metadata del relay: **no** se
  /// codifica en el cableado ni participa de la identidad criptográfica del
  /// sobre, así que no entra en `==`/`hashCode`.
  final String kind;

  final Uint8List _ciphertext;
  final Uint8List _signature;
  final Uint8List _ephemeralPublicKey;
  final Uint8List _nonce;

  Uint8List get ciphertext => Uint8List.fromList(_ciphertext);

  Uint8List get signature => Uint8List.fromList(_signature);

  /// Clave pública X25519 efímera del emisor (32 bytes).
  Uint8List get ephemeralPublicKey => Uint8List.fromList(_ephemeralPublicKey);

  /// Nonce XChaCha20-Poly1305 (24 bytes).
  Uint8List get nonce => Uint8List.fromList(_nonce);

  /// Instante de expiración derivado de [createdAt] + [ttl].
  DateTime get expiresAt => createdAt.add(ttl);

  bool isExpired(DateTime now) => !now.isBefore(expiresAt);

  Envelope copyWith({
    int? hopLimit,
    Uint8List? ciphertext,
    Uint8List? signature,
    Uint8List? ephemeralPublicKey,
    Uint8List? nonce,
    String? kind,
  }) => Envelope(
    version: version,
    id: id,
    recipientHint: recipientHint,
    senderHint: senderHint,
    createdAt: createdAt,
    ttl: ttl,
    hopLimit: hopLimit ?? this.hopLimit,
    ciphertext: ciphertext ?? _ciphertext,
    signature: signature ?? _signature,
    ephemeralPublicKey: ephemeralPublicKey ?? _ephemeralPublicKey,
    nonce: nonce ?? _nonce,
    kind: kind ?? this.kind,
  );

  @override
  bool operator ==(Object other) =>
      other is Envelope &&
      other.version == version &&
      other.id == id &&
      other.recipientHint == recipientHint &&
      other.senderHint == senderHint &&
      other.createdAt == createdAt &&
      other.ttl == ttl &&
      other.hopLimit == hopLimit &&
      bytesEqual(other._ciphertext, _ciphertext) &&
      bytesEqual(other._signature, _signature) &&
      bytesEqual(other._ephemeralPublicKey, _ephemeralPublicKey) &&
      bytesEqual(other._nonce, _nonce);

  @override
  int get hashCode => Object.hash(
    version,
    id,
    recipientHint,
    senderHint,
    createdAt,
    ttl,
    hopLimit,
    bytesHash(_ciphertext),
    bytesHash(_signature),
    bytesHash(_ephemeralPublicKey),
    bytesHash(_nonce),
  );

  @override
  String toString() =>
      'Envelope($id, to: ${recipientHint.value}, hopLimit: $hopLimit)';
}
