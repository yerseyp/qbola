// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals

import 'dart:convert';
import 'dart:typed_data';

import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/peer_auth_challenge.dart';

/// Tamaño máximo de un frame de control del handshake.
///
/// Cota calculada sobre el mensaje más grande (`reply`): dos desafíos
/// (`68 + 2·idLen` cada uno) + una firma (64 B). Con `idLen` ≤
/// [kLanHandshakeMaxIdBytes] el máximo real es muy inferior a este tope.
const int kLanHandshakeMaxFrame = 640;

/// Longitud máxima admitida de un ID textual en el handshake.
const int kLanHandshakeMaxIdBytes = 96;

/// E/S de **frames** del handshake (cada frame ya viene delimitado).
///
/// Se abstrae del socket para poder probar el protocolo **en memoria**; la
/// implementación real (`lan_transport.dart`) usa el framing del socket y
/// limita el tamaño ([kLanHandshakeMaxFrame]) y el tiempo.
abstract interface class HandshakeIo {
  /// Devuelve el siguiente frame de **handshake**, o `null` si la conexión se
  /// cerró, hubo timeout, o el frame no es de control (p. ej. un sobre enviado
  /// antes de autenticar).
  Future<Uint8List?> readFrame();

  /// Escribe un frame de control.
  Future<void> writeFrame(Uint8List payload);
}

/// Códec binario de los frames del handshake LAN (C9.17).
///
/// Protocolo de autenticación **mutua** de 3 mensajes:
/// 1. `challenge` (iniciador → respondedor): un [PeerAuthChallenge].
/// 2. `reply` (respondedor → iniciador): `challengeI || firmaR(64) || challengeR`.
/// 3. `response` (iniciador → respondedor): `firmaI(64)`.
///
/// Layout de un desafío:
/// `version(1) | idLen(1) | id(16) | nonce(32) | challengerLen(1) | challengerId |
/// responderLen(1) | responderId | createdAtMs(8) | expiresAtMs(8)`
///
/// Todos los `decode` devuelven `null` ante cualquier inconsistencia (longitud,
/// truncado, bytes sobrantes o carácter no codificable) y rechazan frames
/// mayores que [kLanHandshakeMaxFrame].
final class LanHandshakeCodec {
  const LanHandshakeCodec();

  Uint8List encodeChallenge(PeerAuthChallenge c) {
    final List<int> challenger = utf8.encode(c.challengerId.value);
    final List<int> responder = utf8.encode(c.responderId.value);
    final Uint8List times = Uint8List(16);
    final ByteData view = ByteData.sublistView(times);
    view
      ..setUint64(0, c.createdAt.toUtc().millisecondsSinceEpoch, Endian.big)
      ..setUint64(8, c.expiresAt.toUtc().millisecondsSinceEpoch, Endian.big);
    return (BytesBuilder(copy: false)
          ..addByte(c.protocolVersion)
          ..addByte(kPeerAuthChallengeIdBytes)
          ..add(c.id)
          ..add(c.nonce)
          ..addByte(challenger.length)
          ..add(challenger)
          ..addByte(responder.length)
          ..add(responder)
          ..add(times))
        .toBytes();
  }

  /// `challengeI || firmaR(64) || challengeR`.
  Uint8List encodeReply(
    PeerAuthChallenge challengeI,
    Uint8List signatureR,
    PeerAuthChallenge challengeR,
  ) => (BytesBuilder(copy: false)
        ..add(encodeChallenge(challengeI))
        ..add(signatureR)
        ..add(encodeChallenge(challengeR)))
      .toBytes();

  /// `firmaI(64)`.
  Uint8List encodeResponse(Uint8List signatureI) =>
      Uint8List.fromList(signatureI);

  /// Decodifica un desafío; `null` si es inválido o trae bytes sobrantes.
  PeerAuthChallenge? decodeChallenge(Uint8List payload) {
    final (PeerAuthChallenge, int)? parsed = _decodeChallenge(payload);
    if (parsed == null || parsed.$2 != payload.length) {
      return null;
    }
    return parsed.$1;
  }

  /// Decodifica la respuesta del servidor: `(challengeI, firmaR, challengeR)`.
  (PeerAuthChallenge, Uint8List, PeerAuthChallenge)? decodeReply(
    Uint8List payload,
  ) {
    if (payload.length > kLanHandshakeMaxFrame) {
      return null;
    }
    final (PeerAuthChallenge, int)? first = _decodeChallenge(payload);
    if (first == null) {
      return null;
    }
    final int signatureStart = first.$2;
    final int restStart = signatureStart + kPeerAuthSignatureBytes;
    if (restStart > payload.length) {
      return null;
    }
    final (PeerAuthChallenge, int)? second = _decodeChallenge(
      Uint8List.sublistView(payload, restStart),
    );
    if (second == null || restStart + second.$2 != payload.length) {
      return null;
    }
    return (
      first.$1,
      Uint8List.sublistView(payload, signatureStart, restStart),
      second.$1,
    );
  }

  /// Decodifica la respuesta del cliente (solo firma).
  Uint8List? decodeResponse(Uint8List payload) {
    if (payload.length != kPeerAuthSignatureBytes) {
      return null;
    }
    return Uint8List.fromList(payload);
  }

  /// Devuelve `(challenge, bytesConsumidos)`, o `null` si es inválido.
  (PeerAuthChallenge, int)? _decodeChallenge(Uint8List bytes) {
    const int head = 1 + 1 + kPeerAuthChallengeIdBytes + kPeerAuthNonceBytes;
    if (bytes.length > kLanHandshakeMaxFrame || bytes.length < head) {
      return null;
    }
    int offset = 0;
    final int version = bytes[offset++];
    final int idLen = bytes[offset++];
    if (idLen != kPeerAuthChallengeIdBytes) {
      return null;
    }
    final Uint8List id = Uint8List.sublistView(bytes, offset, offset + idLen);
    offset += idLen;
    final Uint8List nonce = Uint8List.sublistView(
      bytes,
      offset,
      offset + kPeerAuthNonceBytes,
    );
    offset += kPeerAuthNonceBytes;
    final (String, int)? challenger = _readId(bytes, offset);
    if (challenger == null) {
      return null;
    }
    offset = challenger.$2;
    final (String, int)? responder = _readId(bytes, offset);
    if (responder == null) {
      return null;
    }
    offset = responder.$2;
    if (offset + 16 > bytes.length) {
      return null;
    }
    final ByteData view = ByteData.sublistView(bytes, offset, offset + 16);
    return (
      PeerAuthChallenge(
        id: id,
        nonce: nonce,
        challengerId: IdentityId(challenger.$1),
        responderId: IdentityId(responder.$1),
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          view.getUint64(0, Endian.big),
          isUtc: true,
        ),
        expiresAt: DateTime.fromMillisecondsSinceEpoch(
          view.getUint64(8, Endian.big),
          isUtc: true,
        ),
        protocolVersion: version,
      ),
      offset + 16,
    );
  }

  (String, int)? _readId(Uint8List bytes, int offset) {
    if (offset >= bytes.length) {
      return null;
    }
    final int length = bytes[offset];
    if (length == 0 || length > kLanHandshakeMaxIdBytes) {
      return null;
    }
    if (offset + 1 + length > bytes.length) {
      return null;
    }
    final String id;
    try {
      id = utf8.decode(
        Uint8List.sublistView(bytes, offset + 1, offset + 1 + length),
      );
    } on FormatException {
      return null;
    }
    return (id, offset + 1 + length);
  }
}
