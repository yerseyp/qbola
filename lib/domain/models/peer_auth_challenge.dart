import 'dart:convert';
import 'dart:typed_data';

import 'package:qbola/domain/models/identifiers.dart';

/// Separación de dominio del desafío de autenticación de peer (C9.16).
const String kPeerAuthDomain = 'qbl-peer-auth1';

/// Versión del protocolo de autenticación de peer (C9.17).
///
/// Va **dentro** de los bytes firmados (protección frente a downgrade) y el
/// códec de frames rechaza versiones desconocidas antes de verificar.
const int kPeerAuthProtocolVersion = 1;

/// Bytes del nonce del desafío (frescura).
const int kPeerAuthNonceBytes = 32;

/// Bytes del identificador del desafío.
const int kPeerAuthChallengeIdBytes = 16;

/// Bytes de la firma Ed25519 que responde a un desafío.
const int kPeerAuthSignatureBytes = 64;

/// Desafío de autenticación de peer (C9.16, Fase B).
///
/// Demuestra que quien responde **posee la clave privada Ed25519** de una
/// identidad Qbolá conocida. No basta con anunciar un ID por UDP ni con que el
/// checksum del ID sea válido: eso solo prueba que el ID está bien formado.
///
/// El reto liga, con separación de dominio, la **identidad del retador**, la del
/// **retado**, un **nonce aleatorio** (frescura) y las **marcas de tiempo**; la
/// respuesta es la firma Ed25519 de [signingBytes] con la clave privada del
/// retado.
final class PeerAuthChallenge {
  PeerAuthChallenge({
    required Uint8List id,
    required Uint8List nonce,
    required this.challengerId,
    required this.responderId,
    required this.createdAt,
    required this.expiresAt,
    this.protocolVersion = kPeerAuthProtocolVersion,
  }) : _id = Uint8List.fromList(id),
       _nonce = Uint8List.fromList(nonce);

  /// Versión del protocolo de autenticación (firmada).
  final int protocolVersion;

  final Uint8List _id;
  final Uint8List _nonce;

  /// Identidad de quien lanza el desafío.
  final IdentityId challengerId;

  /// Identidad de quien debe responder (la que se quiere autenticar).
  final IdentityId responderId;

  final DateTime createdAt;
  final DateTime expiresAt;

  Uint8List get id => Uint8List.fromList(_id);
  Uint8List get nonce => Uint8List.fromList(_nonce);

  /// Identificador del desafío en hexadecimal (clave de seguimiento local).
  String get idHex =>
      _id.map((int b) => b.toRadixString(16).padLeft(2, '0')).join();

  bool isExpired(DateTime now) => !now.isBefore(expiresAt);

  /// Bytes canónicos que firma el retado.
  ///
  /// `"qbl-peer-auth1" || version(1) || id || nonce || challengerId || responderId || createdAtMs || expiresAtMs`,
  /// con `0x00` como separador entre identificadores textuales.
  Uint8List signingBytes() {
    final Uint8List times = Uint8List(16);
    final ByteData view = ByteData.sublistView(times);
    view
      ..setUint64(0, createdAt.toUtc().millisecondsSinceEpoch, Endian.big)
      ..setUint64(8, expiresAt.toUtc().millisecondsSinceEpoch, Endian.big);
    return (BytesBuilder(copy: false)
          ..add(utf8.encode(kPeerAuthDomain))
          ..addByte(protocolVersion)
          ..add(_id)
          ..add(_nonce)
          ..addByte(0)
          ..add(utf8.encode(challengerId.value))
          ..addByte(0)
          ..add(utf8.encode(responderId.value))
          ..addByte(0)
          ..add(times))
        .toBytes();
  }

  @override
  String toString() =>
      'PeerAuthChallenge($idHex, $challengerId → $responderId)';
}
