import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/nearby_authorization.dart';
import 'package:qbola/domain/models/value_types.dart';

/// Resultado de autorizar (o no) a un peer cercano.
enum NearbyAuthorizationDecision {
  /// Se autoriza la interacción sin intervención del usuario.
  allow,

  /// Requiere aprobación explícita del usuario ("¿Yersey quiere conectarse?").
  request,

  /// Se rechaza (p. ej. contacto bloqueado).
  deny,
}

/// Decisión de autorización con su motivo y el permiso de relay resultante.
final class NearbyAuthorizationResult {
  const NearbyAuthorizationResult({
    required this.decision,
    required this.relayAllowed,
    required this.reason,
  });

  final NearbyAuthorizationDecision decision;

  /// Si el peer puede usar este dispositivo como relay hacia Internet.
  final bool relayAllowed;

  /// Motivo legible de la decisión (diagnóstico/UI).
  final String reason;

  bool get isAllowed => decision == NearbyAuthorizationDecision.allow;

  @override
  bool operator ==(Object other) =>
      other is NearbyAuthorizationResult &&
      other.decision == decision &&
      other.relayAllowed == relayAllowed &&
      other.reason == reason;

  @override
  int get hashCode => Object.hash(decision, relayAllowed, reason);

  @override
  String toString() =>
      'NearbyAuthorizationResult(${decision.name}, relay: $relayAllowed, $reason)';
}

/// Política de autorización de peers cercanos (spec §6–§8).
///
/// Lógica **pura**: no persiste ni descubre; decide a partir de la lista de
/// contactos y de las autorizaciones explícitas ya guardadas. La identidad se
/// toma de la **clave pública de firma**, nunca del nombre ni de la dirección.
///
/// Reglas:
/// - contacto **bloqueado** → `deny`;
/// - **dispositivo propio** → `allow`;
/// - autorización explícita con `allowConnect` → `allow`;
/// - contacto **aceptado** → `allow`;
/// - cualquier otro → `request` (aprobación manual).
///
/// El permiso de relay se concede **además** según [relayAudience] y nunca si la
/// interacción no quedó autorizada.
final class NearbyAuthorizationPolicy {
  const NearbyAuthorizationPolicy({this.relayAudience = RelayAudience.nobody});

  /// Quién puede usar este dispositivo como relay (spec §7).
  final RelayAudience relayAudience;

  NearbyAuthorizationResult decide({
    required PublicSigningKey peerSigningKey,
    required List<Contact> contacts,
    required List<NearbyPeerAuthorization> authorizations,
    bool peerIsOwnDevice = false,
  }) {
    final Contact? contact = _contactFor(peerSigningKey, contacts);
    if (contact != null && contact.status == ContactStatus.blocked) {
      return const NearbyAuthorizationResult(
        decision: NearbyAuthorizationDecision.deny,
        relayAllowed: false,
        reason: 'contacto bloqueado',
      );
    }

    final bool isContact =
        contact != null && contact.status == ContactStatus.accepted;
    final NearbyPeerAuthorization? grant = _grantFor(
      peerSigningKey,
      authorizations,
    );

    final NearbyAuthorizationDecision decision;
    final String reason;
    if (peerIsOwnDevice) {
      decision = NearbyAuthorizationDecision.allow;
      reason = 'dispositivo propio';
    } else if (grant != null && grant.allowConnect) {
      decision = NearbyAuthorizationDecision.allow;
      reason = 'peer autorizado';
    } else if (isContact) {
      decision = NearbyAuthorizationDecision.allow;
      reason = 'contacto verificado';
    } else {
      decision = NearbyAuthorizationDecision.request;
      reason = 'peer desconocido: requiere autorización';
    }

    final bool relayAllowed =
        decision == NearbyAuthorizationDecision.allow &&
        _relayAllowed(
          isContact: isContact,
          grant: grant,
          peerIsOwnDevice: peerIsOwnDevice,
        );

    return NearbyAuthorizationResult(
      decision: decision,
      relayAllowed: relayAllowed,
      reason: reason,
    );
  }

  bool _relayAllowed({
    required bool isContact,
    required NearbyPeerAuthorization? grant,
    required bool peerIsOwnDevice,
  }) => switch (relayAudience) {
    RelayAudience.nobody => false,
    RelayAudience.ownDevices => peerIsOwnDevice,
    RelayAudience.contacts => isContact,
    RelayAudience.approved => grant?.allowRelay ?? false,
  };

  Contact? _contactFor(PublicSigningKey key, List<Contact> contacts) {
    for (final Contact contact in contacts) {
      if (contact.signingKey == key) {
        return contact;
      }
    }
    return null;
  }

  NearbyPeerAuthorization? _grantFor(
    PublicSigningKey key,
    List<NearbyPeerAuthorization> authorizations,
  ) {
    for (final NearbyPeerAuthorization grant in authorizations) {
      if (grant.signingKey == key) {
        return grant;
      }
    }
    return null;
  }
}
