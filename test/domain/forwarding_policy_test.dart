// C9.19 · Política de elegibilidad de forwarding (pura, sin efectos).
//
// Responde de forma determinista si se puede reenviar un sobre por un transporte,
// usando el origen y la identidad **autenticada por el transporte** (nunca datos
// del sobre), la audiencia del usuario y el estado de dedup/saltos.

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/core/codec/base32.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/envelope_constants.dart' show kEnvelopeVersionV1;
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/nearby_authorization.dart';
import 'package:qbola/domain/models/received_envelope.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/domain/policy/forwarding_policy.dart';

Uint8List _bytes(int length, int value) =>
    Uint8List.fromList(List<int>.filled(length, value));

String _crocknow(int value) => crockfordBase32Encode(_bytes(16, value));

final IdentityId _aliceId = IdentityId('qbl1:alice');
final IdentityId _carolId = IdentityId('qbl1:carol');

PublicSigningKey _key(int value) => PublicSigningKey(_bytes(32, value));

Contact _contact(IdentityId id, PublicSigningKey key, ContactStatus status) =>
    Contact(
      id: ContactId(id.value),
      alias: Alias('x'),
      signingKey: key,
      exchangeKey: PublicExchangeKey(_bytes(32, 9)),
      fingerprint: Fingerprint('AAAA-BBBB-CCCC-DDDD'),
      status: status,
      source: ContactSource.qr,
      addedAt: DateTime.utc(2026, 1, 1),
      verifiedAt: DateTime.utc(2026, 1, 1),
    );

Envelope _envelope({
  required EnvelopeHint to,
  required EnvelopeHint from,
  DateTime? createdAt,
  Duration ttl = const Duration(hours: 1),
}) => Envelope(
  version: kEnvelopeVersionV1,
  id: EnvelopeId(_crocknow(7)),
  recipientHint: to,
  senderHint: from,
  createdAt: createdAt ?? DateTime.utc(2026, 1, 1, 12),
  ttl: ttl,
  hopLimit: 8,
  ciphertext: _bytes(64, 3),
  signature: _bytes(64, 4),
  ephemeralPublicKey: _bytes(32, 5),
  nonce: _bytes(24, 6),
);

void main() {
  late FakeClock clock;
  const ForwardingPolicy policy = ForwardingPolicy();
  final EnvelopeHint ownHint = EnvelopeHint(_crocknow(1));
  final EnvelopeHint otherHint = EnvelopeHint(_crocknow(2));

  setUp(() => clock = FakeClock(DateTime.utc(2026, 1, 1, 12)));

  ForwardingDecision decide({
    TransportKind origin = TransportKind.localNet,
    TransportKind outbound = TransportKind.relay,
    IdentityId? authenticatedPeerId,
    bool authenticated = true,
    EnvelopeHint? to,
    bool alreadyForwarded = false,
    bool hasOutboundRoute = true,
    bool hasHopBudget = true,
    RelayAudience relayAudience = RelayAudience.contacts,
    List<Contact>? contacts,
    List<NearbyPeerAuthorization> authorizations = const <NearbyPeerAuthorization>[],
    Duration ttl = const Duration(hours: 1),
  }) => policy.decide(
    received: ReceivedEnvelope(
      envelope: _envelope(to: to ?? otherHint, from: ownHint, ttl: ttl),
      origin: origin,
      authenticatedPeerId: authenticated ? (authenticatedPeerId ?? _aliceId) : null,
    ),
    outbound: outbound,
    ownHint: ownHint,
    contacts: contacts ?? <Contact>[_contact(_aliceId, _key(1), ContactStatus.accepted)],
    authorizations: authorizations,
    relayAudience: relayAudience,
    alreadyForwarded: alreadyForwarded,
    hasOutboundRoute: hasOutboundRoute,
    hasHopBudget: hasHopBudget,
    now: clock.now(),
  );

  test('1. sobre para mí → addressedToMe', () {
    expect(decide(to: ownHint).verdict, ForwardingVerdict.addressedToMe);
  });

  test('2. sobre expirado → expired', () {
    clock.advance(const Duration(hours: 2));
    expect(decide().verdict, ForwardingVerdict.expired);
  });

  test('1. duplicado (LAN ya recibido por Supabase) → duplicate', () {
    expect(
      decide(alreadyForwarded: true).verdict,
      ForwardingVerdict.duplicate,
    );
  });

  test('2. mensaje relay que vuelve → loopPrevented (relay → relay)', () {
    expect(
      decide(origin: TransportKind.relay, outbound: TransportKind.relay).verdict,
      ForwardingVerdict.loopPrevented,
    );
  });

  test('origen no LAN (loopback) → wrongOrigin', () {
    expect(
      decide(origin: TransportKind.loopback).verdict,
      ForwardingVerdict.wrongOrigin,
    );
  });

  test('origen LAN sin identidad autenticada → unauthenticatedOrigin', () {
    expect(
      decide(authenticated: false).verdict,
      ForwardingVerdict.unauthenticatedOrigin,
    );
  });

  test('peer autenticado desconocido → unknownPeer', () {
    expect(decide(contacts: <Contact>[]).verdict, ForwardingVerdict.unknownPeer);
  });

  test('6. peer autenticado pero audiencia nobody → notAuthorized', () {
    expect(
      decide(relayAudience: RelayAudience.nobody).verdict,
      ForwardingVerdict.notAuthorized,
    );
  });

  test('7. audiencia contacts con contacto aceptado → forward', () {
    expect(decide(relayAudience: RelayAudience.contacts).verdict, ForwardingVerdict.forward);
  });

  test('7. audiencia approved sin autorización → notAuthorized', () {
    expect(
      decide(relayAudience: RelayAudience.approved).verdict,
      ForwardingVerdict.notAuthorized,
    );
  });

  test('7. audiencia approved con autorización allowRelay → forward', () {
    final grants = <NearbyPeerAuthorization>[
      NearbyPeerAuthorization(
        peerId: _aliceId,
        signingKey: _key(1),
        allowRelay: true,
        createdAt: DateTime.utc(2026, 1, 1),
      ),
    ];
    expect(
      decide(relayAudience: RelayAudience.approved, authorizations: grants).verdict,
      ForwardingVerdict.forward,
    );
  });

  test('7. audiencia ownDevices → notAuthorized (no es dispositivo propio)', () {
    expect(
      decide(relayAudience: RelayAudience.ownDevices).verdict,
      ForwardingVerdict.notAuthorized,
    );
  });

  test('8. sin ruta de salida → noOutboundRoute', () {
    expect(
      decide(hasOutboundRoute: false).verdict,
      ForwardingVerdict.noOutboundRoute,
    );
  });

  test('sin presupuesto de saltos → hopLimitReached', () {
    expect(
      decide(hasHopBudget: false).verdict,
      ForwardingVerdict.hopLimitReached,
    );
  });

  test('contacto bloqueado → notAuthorized', () {
    expect(
      decide(
        contacts: <Contact>[_contact(_aliceId, _key(1), ContactStatus.blocked)],
      ).verdict,
      ForwardingVerdict.notAuthorized,
    );
  });

  test('la identidad del sobre (senderHint) no autentica al origen', () {
    // El peer autenticado es carol (desconocido); el `senderHint` apunta a alice.
    // La política debe resolver por la identidad autenticada, no por el sobre.
    final Envelope forged = _envelope(
      to: otherHint,
      from: EnvelopeHint(_crocknow(1)),
    );
    final ForwardingDecision decision = policy.decide(
      received: ReceivedEnvelope(
        envelope: forged,
        origin: TransportKind.localNet,
        authenticatedPeerId: _carolId,
      ),
      outbound: TransportKind.relay,
      ownHint: ownHint,
      contacts: <Contact>[_contact(_aliceId, _key(1), ContactStatus.accepted)],
      authorizations: const <NearbyPeerAuthorization>[],
      relayAudience: RelayAudience.contacts,
      alreadyForwarded: false,
      hasOutboundRoute: true,
      hasHopBudget: true,
      now: clock.now(),
    );
    expect(decision.verdict, ForwardingVerdict.unknownPeer);
  });
}
