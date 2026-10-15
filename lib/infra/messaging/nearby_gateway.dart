// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals

import 'dart:typed_data';

import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/contracts/relay_client.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/envelope_constants.dart'
    show kEd25519SignatureBytes;
import 'package:qbola/domain/models/nearby_authorization.dart';
import 'package:qbola/domain/models/received_envelope.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/domain/policy/forwarding_policy.dart';
import 'package:qbola/domain/policy/nearby_authorization_policy.dart';
import 'package:qbola/domain/services/mesh_dedup.dart';
import 'package:qbola/infra/codec/envelope_codec_v1.dart';
import 'package:qbola/infra/codec/envelope_service.dart';

/// Resultado de intentar actuar como **gateway** hacia Internet (C9.6/C9.19).
enum NearbyGatewayOutcome {
  /// El sobre es para mí: no soy gateway, lo procesa el camino normal.
  addressedToMe,

  /// Reenviado al relay de Internet.
  forwarded,

  /// Ya se había reenviado este sobre (reserva de forwarding vigente).
  duplicate,

  /// El sobre no es elegible para reenviar (origen, bucle, expiración…).
  notEligible,

  /// El emisor no está autorizado a usar mi relay.
  notAuthorized,

  /// El sobre es inválido (expirado, firma incorrecta o malformado).
  invalid,

  /// El relay de Internet no está disponible en este momento.
  unavailable,
}

/// **Relay híbrido ciego** (spec §15): un nodo con Internet reenvía al relay los
/// sobres cifrados que recibió de un peer cercano y que **no son para él**.
///
/// Garantías:
/// - **no descifra**: el sobre viaja E2E; el gateway solo mueve bytes;
/// - **no modifica** el sobre (el header es AAD del AEAD y va firmado);
/// - **autentica al emisor** sin descifrar: resuelve su clave pública por el
///   `senderHint` contra los contactos y **verifica la firma Ed25519**;
/// - **autoriza por identidad autenticada** (C9.19): decide con la identidad que
///   probó el handshake LAN ([ReceivedEnvelope.authenticatedPeerId]), **nunca**
///   con datos declarados por el sobre; y aplica la política de relay
///   (`RelayAudience`, por defecto `nobody` → sin acceso abierto);
/// - **anti-bucle/anti-duplicado**: reserva el `envelopeId` en un [MeshDedup]
///   **antes** de reenviar y lo libera si el reenvío falla (reintento seguro).
///
/// El estado de deduplicación de **forwarding** es independiente de la
/// deduplicación transaccional por `messageId` que protege la persistencia local.
/// Este gateway está **desactivado en producción** hasta verificación física.
final class NearbyGateway {
  NearbyGateway({
    required CryptoProvider crypto,
    required EnvelopeCodecV1 codec,
    required EnvelopeService envelopes,
    required PublicSigningKey localSigningKey,
    required RelayClient relay,
    required List<Contact> Function() contacts,
    required List<NearbyPeerAuthorization> Function() authorizations,
    required NearbyAuthorizationPolicy policy,
    required Clock clock,
    MeshDedup? dedup,
    ForwardingPolicy forwardingPolicy = const ForwardingPolicy(),
  }) : _crypto = crypto,
       _codec = codec,
       _envelopes = envelopes,
       _localSigningKey = localSigningKey,
       _relay = relay,
       _contacts = contacts,
       _authorizations = authorizations,
       _policy = policy,
       _clock = clock,
       _dedup = dedup,
       _forwarding = forwardingPolicy;

  final CryptoProvider _crypto;
  final EnvelopeCodecV1 _codec;
  final EnvelopeService _envelopes;
  final PublicSigningKey _localSigningKey;
  final RelayClient _relay;
  final List<Contact> Function() _contacts;
  final List<NearbyPeerAuthorization> Function() _authorizations;
  final NearbyAuthorizationPolicy _policy;
  final Clock _clock;

  /// Registro anti-duplicado **del forwarding** (no persiste mensajes).
  final MeshDedup? _dedup;

  /// Política pura de elegibilidad (C9.19).
  final ForwardingPolicy _forwarding;

  /// **Decisión de elegibilidad, sin efectos secundarios** (auditable).
  ///
  /// No muta la dedup ni deposita nada: solo responde si [received] se puede
  /// reenviar al relay y por qué.
  ForwardingDecision evaluate(
    ReceivedEnvelope received, {
    bool hasOutboundRoute = true,
  }) => _forwarding.decide(
    received: received,
    outbound: TransportKind.relay,
    ownHint: _envelopes.hintFor(_localSigningKey),
    contacts: _contacts(),
    authorizations: _authorizations(),
    relayAudience: _policy.relayAudience,
    alreadyForwarded: _dedup?.hasSeen(received.envelope.id) ?? false,
    hasOutboundRoute: hasOutboundRoute,
    hasHopBudget: true,
    now: _clock.now(),
  );

  /// Decide e intenta reenviar [received] al relay de Internet.
  ///
  /// Orden: elegibilidad (política) → verificación de firma del autor →
  /// **reserva** anti-duplicado → depósito → libera la reserva si el depósito no
  /// se acepta (para no perder un mensaje legítimo).
  Future<NearbyGatewayOutcome> forward(ReceivedEnvelope received) async {
    final ForwardingDecision decision = evaluate(received);
    if (!decision.allowed) {
      return _outcomeFor(decision.verdict);
    }
    final Envelope envelope = received.envelope;
    // El emisor debe ser un contacto conocido por su `senderHint` y la firma
    // Ed25519 del sobre debe ser válida (autentica al **autor**, no al peer LAN).
    final Contact? author = _senderFor(envelope);
    if (author == null || !_hasValidSignature(envelope, author.signingKey)) {
      return NearbyGatewayOutcome.invalid;
    }
    final MeshDedup? dedup = _dedup;
    if (dedup != null && !dedup.markSeen(envelope.id)) {
      // Otra ruta ya reservó/reenvió este sobre (carrera resuelta de forma atómica).
      return NearbyGatewayOutcome.duplicate;
    }
    final RelayDepositOutcome outcome;
    try {
      outcome = await _relay.deposit(envelope);
    } on Object {
      dedup?.forget(envelope.id);
      return NearbyGatewayOutcome.unavailable;
    }
    if (outcome == RelayDepositOutcome.accepted) {
      return NearbyGatewayOutcome.forwarded;
    }
    // Depósito no aceptado: se libera la reserva para permitir el reintento.
    dedup?.forget(envelope.id);
    return outcome == RelayDepositOutcome.unavailable
        ? NearbyGatewayOutcome.unavailable
        : NearbyGatewayOutcome.invalid;
  }

  NearbyGatewayOutcome _outcomeFor(ForwardingVerdict verdict) => switch (verdict) {
    ForwardingVerdict.addressedToMe => NearbyGatewayOutcome.addressedToMe,
    ForwardingVerdict.expired => NearbyGatewayOutcome.invalid,
    ForwardingVerdict.duplicate => NearbyGatewayOutcome.duplicate,
    ForwardingVerdict.notAuthorized ||
    ForwardingVerdict.unknownPeer => NearbyGatewayOutcome.notAuthorized,
    ForwardingVerdict.forward => NearbyGatewayOutcome.forwarded,
    _ => NearbyGatewayOutcome.notEligible,
  };

  /// Resuelve el contacto emisor por el `senderHint` del sobre.
  Contact? _senderFor(Envelope envelope) {
    for (final Contact contact in _contacts()) {
      if (_envelopes.hintFor(contact.signingKey).value ==
          envelope.senderHint.value) {
        return contact;
      }
    }
    return null;
  }

  /// Verifica la firma Ed25519 del sobre (`header || ciphertext`) **sin**
  /// descifrarlo, usando la clave pública del emisor.
  bool _hasValidSignature(Envelope envelope, PublicSigningKey senderKey) {
    final Uint8List encoded;
    try {
      encoded = _codec.encode(envelope);
    } on Object {
      return false;
    }
    final int messageLength = encoded.length - kEd25519SignatureBytes;
    final Uint8List message = Uint8List.sublistView(encoded, 0, messageLength);
    final Uint8List signature = Uint8List.sublistView(encoded, messageLength);
    try {
      return _crypto.verify(
        message: message,
        signature: signature,
        publicKey: senderKey,
      );
    } on Object {
      return false;
    }
  }
}
