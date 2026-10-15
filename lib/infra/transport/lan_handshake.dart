// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals

import 'dart:typed_data';

import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/contracts/peer_auth_provider.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/peer_auth_challenge.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/domain/services/peer_authenticator.dart';
import 'package:qbola/infra/transport/lan_handshake_codec.dart';

/// Resultado del handshake LAN (C9.17).
enum LanHandshakeStatus {
  /// Ambas identidades quedaron probadas criptográficamente.
  authenticated,

  /// El peer (o su clave esperada) no es conocido: no se autentica.
  peerUnknown,

  /// Desafío malformado o no dirigido a este extremo.
  invalidChallenge,

  /// La versión de protocolo no es la soportada (downgrade).
  unsupportedVersion,

  /// La prueba criptográfica no es válida (firma, replay o caducidad).
  invalidProof,

  /// Autenticado pero la política de autorización deniega la operación.
  notAuthorized,

  /// Sin respuesta, timeout, frame de tipo incorrecto o desconexión.
  ioFailure,
}

/// Resultado de un handshake: estado + identidad autenticada si tuvo éxito.
final class LanHandshakeResult {
  const LanHandshakeResult._(this.status, this.peerId, this.peerKey);

  /// Falla sin identidad asociada.
  const LanHandshakeResult.failure(LanHandshakeStatus status)
    : this._(status, null, null);

  /// Éxito: identidad y clave pública del peer **verificadas**.
  const LanHandshakeResult.authenticated({
    required IdentityId peerId,
    required PublicSigningKey peerKey,
  }) : this._(LanHandshakeStatus.authenticated, peerId, peerKey);

  final LanHandshakeStatus status;

  /// Identidad del peer autenticado (`null` si falló).
  final IdentityId? peerId;

  /// Clave pública de firma **verificada** del peer (`null` si falló).
  final PublicSigningKey? peerKey;

  bool get isAuthenticated => status == LanHandshakeStatus.authenticated;

  @override
  String toString() =>
      'LanHandshakeResult(${status.name}${peerId == null ? '' : ', $peerId'})';
}

/// Handshake de autenticación **mutua** para el transporte LAN (C9.17).
///
/// Se ejecuta en la capa de **transporte**, antes de aceptar cualquier sobre
/// E2E. Reutiliza la primitiva de desafío-respuesta ([PeerAuthenticator] y
/// [PeerAuthChallenge]) como **dos autenticaciones cruzadas** dentro del mismo
/// intercambio:
///
/// - el **iniciador** (cliente TCP) lanza `challengeI` y prueba poseer su clave
///   privada firmando `challengeR`;
/// - el **respondedor** (servidor TCP) prueba poseer su clave privada firmando
///   `challengeI` y lanza `challengeR`.
///
/// Cada firma liga, con separación de dominio y **versión de protocolo**, ambas
/// identidades, ambos nonces, el rol de cada extremo y las marcas de tiempo.
/// La firma del handshake prueba **identidad**, no aporta confidencialidad: el
/// canal TCP no se cifra aquí (eso sería un protocolo nuevo). El secreto del
/// contenido sigue siendo el sobre E2E.
///
/// Las claves se verifican siempre contra la clave **esperada** que aporta el
/// [PeerAuthProvider] (el contacto conocido), nunca contra una clave recibida
/// por la conexión: un anuncio UDP no basta para autenticar.
final class LanHandshake {
  LanHandshake({
    required CryptoProvider crypto,
    required Clock clock,
    required PeerAuthProvider auth,
    LanHandshakeCodec codec = const LanHandshakeCodec(),
  }) : _crypto = crypto,
       _clock = clock,
       _auth = auth,
       _codec = codec;

  final CryptoProvider _crypto;
  final Clock _clock;
  final PeerAuthProvider _auth;
  final LanHandshakeCodec _codec;

  /// Ejecuta el handshake como **iniciador** (cliente TCP) hacia [expectedPeerId].
  Future<LanHandshakeResult> runInitiator(
    HandshakeIo io, {
    required IdentityId expectedPeerId,
  }) async {
    final PublicSigningKey? expectedKey = _auth.expectedSigningKey(
      expectedPeerId,
    );
    if (expectedKey == null) {
      return const LanHandshakeResult.failure(LanHandshakeStatus.peerUnknown);
    }
    // Autorización previa: si la política local deniega al peer, no se emite
    // tráfico alguno (evita conexiones con contactos bloqueados).
    if (!_auth.isAuthorized(expectedKey)) {
      return const LanHandshakeResult.failure(LanHandshakeStatus.notAuthorized);
    }

    // Autenticador propio: emitimos `challengeI` y verificamos su respuesta.
    final PeerAuthenticator authenticator = PeerAuthenticator(
      crypto: _crypto,
      clock: _clock,
    );
    final PeerAuthChallenge challengeI = authenticator.createChallenge(
      challengerId: _auth.localIdentityId,
      responderId: expectedPeerId,
    );
    if (!await _write(io, _codec.encodeChallenge(challengeI))) {
      return const LanHandshakeResult.failure(LanHandshakeStatus.ioFailure);
    }

    final Uint8List? replyBytes = await io.readFrame();
    if (replyBytes == null) {
      return const LanHandshakeResult.failure(LanHandshakeStatus.ioFailure);
    }
    final (PeerAuthChallenge, Uint8List, PeerAuthChallenge)? reply =
        _codec.decodeReply(replyBytes);
    if (reply == null) {
      return const LanHandshakeResult.failure(
        LanHandshakeStatus.invalidChallenge,
      );
    }
    final (PeerAuthChallenge challengeBack, Uint8List signatureR, PeerAuthChallenge challengeR) =
        reply;

    // El respondedor debe devolvernos **nuestro** desafío (no otro).
    if (challengeBack.idHex != challengeI.idHex) {
      return const LanHandshakeResult.failure(
        LanHandshakeStatus.invalidChallenge,
      );
    }
    // Y debe presentarnos un desafío dirigido a nosotros desde él.
    if (challengeR.challengerId != expectedPeerId ||
        challengeR.responderId != _auth.localIdentityId) {
      return const LanHandshakeResult.failure(
        LanHandshakeStatus.invalidChallenge,
      );
    }
    if (challengeR.protocolVersion != kPeerAuthProtocolVersion) {
      return const LanHandshakeResult.failure(
        LanHandshakeStatus.unsupportedVersion,
      );
    }

    // Prueba de que el respondedor posee la clave de la identidad esperada.
    final PeerAuthStatus proof = authenticator.verify(
      challenge: challengeI,
      responderKey: expectedKey,
      signature: signatureR,
    );
    if (proof != PeerAuthStatus.valid) {
      return const LanHandshakeResult.failure(LanHandshakeStatus.invalidProof);
    }

    // Respondemos al desafío del peer: probamos poseer NUESTRA clave privada.
    final Uint8List signatureI = authenticator.signResponse(
      challenge: challengeR,
      responderSecretKey: _auth.localSigningSecretKey,
    );
    if (!await _write(io, _codec.encodeResponse(signatureI))) {
      return const LanHandshakeResult.failure(LanHandshakeStatus.ioFailure);
    }

    return LanHandshakeResult.authenticated(
      peerId: expectedPeerId,
      peerKey: expectedKey,
    );
  }

  /// Ejecuta el handshake como **respondedor** (servidor TCP).
  Future<LanHandshakeResult> runResponder(HandshakeIo io) async {
    final Uint8List? firstBytes = await io.readFrame();
    if (firstBytes == null) {
      return const LanHandshakeResult.failure(LanHandshakeStatus.ioFailure);
    }
    final PeerAuthChallenge? challengeI = _codec.decodeChallenge(firstBytes);
    if (challengeI == null) {
      return const LanHandshakeResult.failure(
        LanHandshakeStatus.invalidChallenge,
      );
    }
    if (challengeI.protocolVersion != kPeerAuthProtocolVersion) {
      return const LanHandshakeResult.failure(
        LanHandshakeStatus.unsupportedVersion,
      );
    }
    if (challengeI.responderId != _auth.localIdentityId) {
      return const LanHandshakeResult.failure(
        LanHandshakeStatus.invalidChallenge,
      );
    }
    if (challengeI.isExpired(_clock.now())) {
      return const LanHandshakeResult.failure(
        LanHandshakeStatus.invalidChallenge,
      );
    }
    // No se firma a desconocidos: la identidad del retador debe ser conocida.
    final IdentityId initiatorId = challengeI.challengerId;
    final PublicSigningKey? initiatorKey = _auth.expectedSigningKey(
      initiatorId,
    );
    if (initiatorKey == null) {
      return const LanHandshakeResult.failure(LanHandshakeStatus.peerUnknown);
    }

    final PeerAuthenticator authenticator = PeerAuthenticator(
      crypto: _crypto,
      clock: _clock,
    );
    // Firmamos el desafío recibido (prueba de nuestra identidad) y lanzamos el
    // nuestro para probar la del iniciador.
    final Uint8List signatureR = authenticator.signResponse(
      challenge: challengeI,
      responderSecretKey: _auth.localSigningSecretKey,
    );
    final PeerAuthChallenge challengeR = authenticator.createChallenge(
      challengerId: _auth.localIdentityId,
      responderId: initiatorId,
    );
    final Uint8List reply = _codec.encodeReply(
      challengeI,
      signatureR,
      challengeR,
    );
    if (!await _write(io, reply)) {
      return const LanHandshakeResult.failure(LanHandshakeStatus.ioFailure);
    }

    final Uint8List? responseBytes = await io.readFrame();
    if (responseBytes == null) {
      return const LanHandshakeResult.failure(LanHandshakeStatus.ioFailure);
    }
    final Uint8List? signatureI = _codec.decodeResponse(responseBytes);
    if (signatureI == null) {
      return const LanHandshakeResult.failure(
        LanHandshakeStatus.invalidChallenge,
      );
    }
    final PeerAuthStatus proof = authenticator.verify(
      challenge: challengeR,
      responderKey: initiatorKey,
      signature: signatureI,
    );
    if (proof != PeerAuthStatus.valid) {
      return const LanHandshakeResult.failure(LanHandshakeStatus.invalidProof);
    }
    // Autenticado: ahora la política decide si se autoriza la operación.
    if (!_auth.isAuthorized(initiatorKey)) {
      return const LanHandshakeResult.failure(LanHandshakeStatus.notAuthorized);
    }
    return LanHandshakeResult.authenticated(
      peerId: initiatorId,
      peerKey: initiatorKey,
    );
  }

  Future<bool> _write(HandshakeIo io, Uint8List payload) async {
    try {
      await io.writeFrame(payload);
      return true;
    } on Object {
      return false;
    }
  }
}
