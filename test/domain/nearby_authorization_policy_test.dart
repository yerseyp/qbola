// C9.3 · Política de autorización de peers cercanos.
//
// Lógica pura: se decide a partir de contactos y autorizaciones explícitas, y
// se comprueba que la identidad se toma de la clave pública (nunca del nombre o
// la dirección) y que el permiso de relay respeta la audiencia configurada.

import 'dart:typed_data';

import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/nearby_authorization.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/domain/policy/nearby_authorization_policy.dart';
import 'package:test/test.dart';

Uint8List _key(int seed) =>
    Uint8List.fromList(List<int>.generate(32, (int i) => (seed + i) & 0xFF));

final DateTime _t0 = DateTime.utc(2026, 1, 1);

Contact _contact({
  required PublicSigningKey signingKey,
  required ContactStatus status,
}) => Contact(
  id: ContactId('qbl1:${signingKey.hashCode}'),
  alias: Alias('peer'),
  signingKey: signingKey,
  exchangeKey: PublicExchangeKey(_key(200)),
  fingerprint: Fingerprint('AAAA-BBBB-CCCC-DDDD'),
  status: status,
  source: ContactSource.qr,
  addedAt: _t0,
  verifiedAt: status == ContactStatus.accepted ? _t0 : null,
);

NearbyPeerAuthorization _grant({
  required PublicSigningKey signingKey,
  bool allowConnect = true,
  bool allowRelay = false,
}) => NearbyPeerAuthorization(
  peerId: IdentityId('qbl1:${signingKey.hashCode}'),
  signingKey: signingKey,
  allowConnect: allowConnect,
  allowRelay: allowRelay,
  createdAt: _t0,
);

void main() {
  final PublicSigningKey peerKey = PublicSigningKey(_key(1));

  NearbyAuthorizationResult decide(
    NearbyAuthorizationPolicy policy, {
    List<Contact> contacts = const <Contact>[],
    List<NearbyPeerAuthorization> grants = const <NearbyPeerAuthorization>[],
    bool ownDevice = false,
  }) => policy.decide(
    peerSigningKey: peerKey,
    contacts: contacts,
    authorizations: grants,
    peerIsOwnDevice: ownDevice,
  );

  test('contacto bloqueado → deny, sin relay', () {
    const policy = NearbyAuthorizationPolicy();
    final result = decide(
      policy,
      contacts: <Contact>[
        _contact(signingKey: peerKey, status: ContactStatus.blocked),
      ],
    );
    expect(result.decision, NearbyAuthorizationDecision.deny);
    expect(result.relayAllowed, isFalse);
  });

  test('peer desconocido → request, sin relay', () {
    const policy = NearbyAuthorizationPolicy(
      relayAudience: RelayAudience.contacts,
    );
    final result = decide(policy);
    expect(result.decision, NearbyAuthorizationDecision.request);
    expect(result.relayAllowed, isFalse);
  });

  test('contacto aceptado → allow; relay solo si la audiencia lo permite', () {
    final contacts = <Contact>[
      _contact(signingKey: peerKey, status: ContactStatus.accepted),
    ];

    const nobody = NearbyAuthorizationPolicy();
    expect(decide(nobody, contacts: contacts).decision, NearbyAuthorizationDecision.allow);
    expect(decide(nobody, contacts: contacts).relayAllowed, isFalse);

    const toContacts = NearbyAuthorizationPolicy(
      relayAudience: RelayAudience.contacts,
    );
    expect(decide(toContacts, contacts: contacts).relayAllowed, isTrue);

    // approved sin autorización explícita → sin relay.
    const toApproved = NearbyAuthorizationPolicy(
      relayAudience: RelayAudience.approved,
    );
    expect(decide(toApproved, contacts: contacts).relayAllowed, isFalse);
  });

  test('autorización explícita permite relay según audiencia approved', () {
    const policy = NearbyAuthorizationPolicy(relayAudience: RelayAudience.approved);
    final result = decide(
      policy,
      grants: <NearbyPeerAuthorization>[
        _grant(signingKey: peerKey, allowRelay: true),
      ],
    );
    expect(result.decision, NearbyAuthorizationDecision.allow);
    expect(result.relayAllowed, isTrue);
  });

  test('autorización con allowConnect=false no autoriza a un desconocido', () {
    const policy = NearbyAuthorizationPolicy(relayAudience: RelayAudience.approved);
    final result = decide(
      policy,
      grants: <NearbyPeerAuthorization>[
        _grant(signingKey: peerKey, allowConnect: false, allowRelay: true),
      ],
    );
    expect(result.decision, NearbyAuthorizationDecision.request);
    expect(result.relayAllowed, isFalse);
  });

  test('dispositivo propio: allow, y relay solo con audiencia ownDevices', () {
    const ownDevices = NearbyAuthorizationPolicy(
      relayAudience: RelayAudience.ownDevices,
    );
    final own = decide(ownDevices, ownDevice: true);
    expect(own.decision, NearbyAuthorizationDecision.allow);
    expect(own.relayAllowed, isTrue);

    const nobody = NearbyAuthorizationPolicy();
    final notRelay = decide(nobody, ownDevice: true);
    expect(notRelay.decision, NearbyAuthorizationDecision.allow);
    expect(notRelay.relayAllowed, isFalse);
  });

  test('la identidad se toma de la clave, no del ID', () {
    const policy = NearbyAuthorizationPolicy(
      relayAudience: RelayAudience.contacts,
    );
    // Contacto con OTRA clave pública → no debe considerarse el mismo peer.
    final result = decide(
      policy,
      contacts: <Contact>[
        _contact(signingKey: PublicSigningKey(_key(99)), status: ContactStatus.accepted),
      ],
    );
    expect(result.decision, NearbyAuthorizationDecision.request);
  });
}
