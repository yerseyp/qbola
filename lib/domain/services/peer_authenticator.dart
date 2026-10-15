// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals

import 'dart:typed_data';

import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/peer_auth_challenge.dart';
import 'package:qbola/domain/models/value_types.dart';

/// Resultado de verificar la respuesta a un desafío de autenticación.
enum PeerAuthStatus {
  /// La firma es correcta, el desafío era válido y no se había usado.
  valid,

  /// La firma no corresponde a la clave esperada (o está mal formada).
  invalidSignature,

  /// El desafío caducó.
  expired,

  /// El desafío no lo emitió este nodo (o ya se purgó).
  unknownChallenge,

  /// El desafío ya se había consumido: **replay**.
  replayed,

  /// La versión de protocolo del desafío no es la soportada.
  unsupportedVersion,
}

/// Autenticación criptográfica de peers por **desafío-respuesta** (C9.16-B).
///
/// Demuestra la posesión de la clave privada Ed25519 de una identidad conocida
/// sin revelarla y sin introducir secretos nuevos. El retador emite un desafío
/// (nonce + identidades + tiempos), el retado lo firma y el retador verifica con
/// la clave pública **esperada** ([verify] recibe la clave que el llamador ya
/// conoce por el contacto, no la que afirme el mensaje).
///
/// Propiedades:
/// - **Frescura**: nonce aleatorio por desafío.
/// - **Contexto**: liga identidad del retador y del retado + tiempos.
/// - **Anti-replay**: cada desafío se consume una sola vez y caduca.
/// - **Recursos**: número acotado de desafíos pendientes y de consumidos.
///
/// Lógica **pura**: usa el [CryptoProvider] del proyecto; no persiste ni envía.
final class PeerAuthenticator {
  PeerAuthenticator({
    required CryptoProvider crypto,
    required Clock clock,
    Duration challengeTtl = const Duration(seconds: 30),
    int maxPending = 32,
  }) : _crypto = crypto,
       _clock = clock,
       _challengeTtl = challengeTtl,
       _maxPending = maxPending;

  final CryptoProvider _crypto;
  final Clock _clock;
  final Duration _challengeTtl;
  final int _maxPending;

  final Map<String, PeerAuthChallenge> _pending = <String, PeerAuthChallenge>{};
  final Map<String, DateTime> _consumed = <String, DateTime>{};

  /// Desafíos actualmente pendientes (diagnóstico/tests).
  int get pendingCount => _pending.length;

  /// Emite un desafío nuevo hacia [responderId].
  ///
  /// Acota el número de pendientes: al superar el tope se descarta el más
  /// antiguo (los desafíos son efímeros).
  PeerAuthChallenge createChallenge({
    required IdentityId challengerId,
    required IdentityId responderId,
  }) {
    _prune();
    while (_pending.length >= _maxPending) {
      _evictOldest();
    }
    final DateTime now = _clock.now();
    final PeerAuthChallenge challenge = PeerAuthChallenge(
      id: _crypto.secureRandomBytes(kPeerAuthChallengeIdBytes),
      nonce: _crypto.secureRandomBytes(kPeerAuthNonceBytes),
      challengerId: challengerId,
      responderId: responderId,
      createdAt: now,
      expiresAt: now.add(_challengeTtl),
    );
    _pending[challenge.idHex] = challenge;
    return challenge;
  }

  /// Firma la respuesta al desafío (lado del **retado**).
  Uint8List signResponse({
    required PeerAuthChallenge challenge,
    required Uint8List responderSecretKey,
  }) => _crypto.sign(
    message: challenge.signingBytes(),
    secretKey: responderSecretKey,
  );

  /// Verifica la [signature] de [challenge] contra la clave pública **esperada**
  /// [responderKey] (la del contacto; nunca una que afirme el propio mensaje).
  PeerAuthStatus verify({
    required PeerAuthChallenge challenge,
    required PublicSigningKey responderKey,
    required Uint8List signature,
  }) {
    // No se poda antes: un desafío caducado debe poder distinguirse de uno
    // desconocido (se comprueba y se retira a continuación).
    if (_consumed.containsKey(challenge.idHex)) {
      return PeerAuthStatus.replayed;
    }
    final PeerAuthChallenge? stored = _pending[challenge.idHex];
    if (stored == null) {
      return PeerAuthStatus.unknownChallenge;
    }
    if (stored.isExpired(_clock.now())) {
      _pending.remove(challenge.idHex);
      return PeerAuthStatus.expired;
    }
    if (stored.protocolVersion != kPeerAuthProtocolVersion) {
      return PeerAuthStatus.unsupportedVersion;
    }
    // Se verifica lo que **emitimos** (no lo que llegó), así una modificación del
    // desafío no cambia el resultado.
    final bool ok;
    try {
      ok = _crypto.verify(
        message: stored.signingBytes(),
        signature: signature,
        publicKey: responderKey,
      );
    } on Object {
      return PeerAuthStatus.invalidSignature;
    }
    if (!ok) {
      return PeerAuthStatus.invalidSignature;
    }
    _pending.remove(challenge.idHex);
    _consumed[challenge.idHex] = stored.expiresAt;
    _pruneConsumed();
    return PeerAuthStatus.valid;
  }

  void _prune() {
    final DateTime now = _clock.now();
    _pending.removeWhere((_, PeerAuthChallenge c) => c.isExpired(now));
    _pruneConsumed();
  }

  void _pruneConsumed() {
    final DateTime now = _clock.now();
    _consumed.removeWhere((_, DateTime expiresAt) => !now.isBefore(expiresAt));
  }

  void _evictOldest() {
    String? oldestKey;
    DateTime? oldest;
    _pending.forEach((String key, PeerAuthChallenge c) {
      if (oldest == null || c.createdAt.isBefore(oldest!)) {
        oldest = c.createdAt;
        oldestKey = key;
      }
    });
    if (oldestKey != null) {
      _pending.remove(oldestKey);
    }
  }
}
