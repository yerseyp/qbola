import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/nearby_authorization.dart';
import 'package:qbola/domain/models/received_envelope.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/domain/policy/nearby_authorization_policy.dart';

/// Veredicto de elegibilidad para **reenviar** un sobre (C9.19).
enum ForwardingVerdict {
  /// Elegible: se puede reenviar por el transporte de salida.
  forward,

  /// El sobre es para este nodo: lo entrega el camino normal, no se reenvía.
  addressedToMe,

  /// El sobre ya expiró.
  expired,

  /// Ya se reenvió este sobre (anti-bucle / anti-duplicado).
  duplicate,

  /// Reenviarlo por [outbound] crearía un ciclo (mismo transporte de entrada y
  /// salida): p. ej. relay → relay.
  loopPrevented,

  /// El transporte de entrada no es elegible (p. ej. el gateway solo reenvía lo
  /// que llega por LAN/Nearby).
  wrongOrigin,

  /// El origen no trae una identidad **autenticada por el transporte** (LAN sin
  /// handshake): no se puede autorizar y no se reenvía.
  unauthenticatedOrigin,

  /// La identidad autenticada no es un peer conocido.
  unknownPeer,

  /// El peer está autenticado pero la audiencia configurada no permite usar este
  /// nodo como relay.
  notAuthorized,

  /// No hay ruta/transporte de salida disponible para el destino.
  noOutboundRoute,

  /// Se agotó el presupuesto de saltos (mesh).
  hopLimitReached,
}

/// Decisión de forwarding: veredicto + motivo legible (auditable).
final class ForwardingDecision {
  const ForwardingDecision(this.verdict, this.reason);

  final ForwardingVerdict verdict;

  /// Motivo legible (diagnóstico/auditoría). No contiene datos sensibles.
  final String reason;

  /// `true` solo si el veredicto permite reenviar.
  bool get allowed => verdict == ForwardingVerdict.forward;

  @override
  bool operator ==(Object other) =>
      other is ForwardingDecision &&
      other.verdict == verdict &&
      other.reason == reason;

  @override
  int get hashCode => Object.hash(verdict, reason);

  @override
  String toString() => 'ForwardingDecision(${verdict.name}: $reason)';
}

/// Política **pura** de elegibilidad para reenviar un sobre (C9.19).
///
/// Responde de forma determinista: «¿está permitido reenviar este sobre por
/// `outbound`, teniendo en cuenta de dónde vino, quién lo envió (identidad
/// **autenticada por el transporte**) y si ya se reenvió?».
///
/// **Sin efectos secundarios**: no consulta la red, no muta dedup ni persiste.
/// El estado de deduplicación se aporta ya resuelto ([alreadyForwarded]); la
/// reserva atómica la hace el camino de forwarding (ver `NearbyGateway`).
///
/// Reglas de seguridad:
/// - **nunca** se autentica al origen por `senderHint`, IP ni datos del sobre:
///   se usa [ReceivedEnvelope.authenticatedPeerId] (prueba del handshake LAN);
/// - no se reenvía al **mismo** transporte de entrada (evita relay → relay y
///   LAN → LAN en bucle);
/// - solo se reenvía lo que llega por LAN/Nearby (el gateway es LAN → relay);
/// - el peer debe estar **autorizado** según [relayAudience] y la política de
///   autorización de Nearby (reutilizada, no reinventada).
final class ForwardingPolicy {
  const ForwardingPolicy();

  ForwardingDecision decide({
    required ReceivedEnvelope received,
    required TransportKind outbound,
    required EnvelopeHint ownHint,
    required List<Contact> contacts,
    required List<NearbyPeerAuthorization> authorizations,
    required RelayAudience relayAudience,
    required bool alreadyForwarded,
    required bool hasOutboundRoute,
    required bool hasHopBudget,
    required DateTime now,
  }) {
    // 1) Si es para mí, no soy gateway.
    if (received.envelope.recipientHint == ownHint) {
      return const ForwardingDecision(
        ForwardingVerdict.addressedToMe,
        'el sobre es para este nodo',
      );
    }
    // 2) Expirado: no se reenvía.
    if (received.envelope.isExpired(now)) {
      return const ForwardingDecision(
        ForwardingVerdict.expired,
        'el sobre expiró',
      );
    }
    // 3) Anti-duplicado / anti-bucle por estado de forwarding (no es la dedup de
    //    persistencia: son mecanismos distintos).
    if (alreadyForwarded) {
      return const ForwardingDecision(
        ForwardingVerdict.duplicate,
        'este sobre ya se reenvió',
      );
    }
    // 4) Nunca por el mismo transporte de entrada (evita relay → relay).
    if (received.origin == outbound) {
      return ForwardingDecision(
        ForwardingVerdict.loopPrevented,
        'no se reenvía al mismo transporte de entrada (${outbound.name})',
      );
    }
    // 5) El gateway solo reenvía lo que llega por LAN/Nearby.
    if (received.origin != TransportKind.localNet) {
      return ForwardingDecision(
        ForwardingVerdict.wrongOrigin,
        'origen no elegible (${received.origin.name})',
      );
    }
    // 6) Identidad **autenticada por el transporte** (nunca del sobre).
    final IdentityId? peerId = received.authenticatedPeerId;
    if (peerId == null) {
      return const ForwardingDecision(
        ForwardingVerdict.unauthenticatedOrigin,
        'origen sin identidad autenticada por el handshake',
      );
    }
    final PublicSigningKey? peerKey = _signingKeyFor(
      peerId,
      contacts,
      authorizations,
    );
    if (peerKey == null) {
      return const ForwardingDecision(
        ForwardingVerdict.unknownPeer,
        'peer autenticado desconocido',
      );
    }
    // 7) Autorización por audiencia (política de Nearby reutilizada).
    final NearbyAuthorizationResult auth = NearbyAuthorizationPolicy(
      relayAudience: relayAudience,
    ).decide(
      peerSigningKey: peerKey,
      contacts: contacts,
      authorizations: authorizations,
    );
    if (!auth.relayAllowed) {
      return ForwardingDecision(
        ForwardingVerdict.notAuthorized,
        'la audiencia de relay no permite a este peer: ${auth.reason}',
      );
    }
    // 8) Ruta/presupuesto.
    if (!hasOutboundRoute) {
      return const ForwardingDecision(
        ForwardingVerdict.noOutboundRoute,
        'sin ruta de salida conocida',
      );
    }
    if (!hasHopBudget) {
      return const ForwardingDecision(
        ForwardingVerdict.hopLimitReached,
        'presupuesto de saltos agotado',
      );
    }
    return const ForwardingDecision(
      ForwardingVerdict.forward,
      'elegible para reenvío',
    );
  }

  /// Clave pública de [peerId] según contactos o autorizaciones conocidas.
  PublicSigningKey? _signingKeyFor(
    IdentityId peerId,
    List<Contact> contacts,
    List<NearbyPeerAuthorization> authorizations,
  ) {
    for (final Contact contact in contacts) {
      if (contact.id.value == peerId.value) {
        return contact.signingKey;
      }
    }
    for (final NearbyPeerAuthorization grant in authorizations) {
      if (grant.peerId.value == peerId.value) {
        return grant.signingKey;
      }
    }
    return null;
  }
}
