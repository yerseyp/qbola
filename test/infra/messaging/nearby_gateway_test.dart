// C9.6 · Relay híbrido (gateway ciego hacia Internet).
//
// Un nodo con Internet reenvía al relay los sobres E2E de un peer cercano que
// no son para él, solo si el emisor está autenticado por firma y autorizado por
// la política de relay.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/core/codec/base32.dart';
import 'package:qbola/domain/contracts/relay_client.dart';
import 'package:qbola/domain/identity/identity_factory.dart';
import 'package:qbola/domain/identity/identity_material.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/envelope_constants.dart' show kMessageIdBytes;
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/nearby_authorization.dart';
import 'package:qbola/domain/models/received_envelope.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/domain/policy/forwarding_policy.dart';
import 'package:qbola/domain/policy/nearby_authorization_policy.dart';
import 'package:qbola/domain/services/mesh_dedup.dart';
import 'package:qbola/infra/codec/envelope_codec_v1.dart';
import 'package:qbola/infra/codec/envelope_service.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';
import 'package:qbola/infra/messaging/nearby_gateway.dart';

import '../../support/crypto_test_support.dart';

Uint8List _seed(int base) => Uint8List.fromList(
  List<int>.generate(kIdentityRootSeedBytes, (int i) => (base + i) & 0xFF),
);

final class _FakeRelay implements RelayClient {
  @override
  Future<void> prepareSession() async {}
  _FakeRelay({this.outcome = RelayDepositOutcome.accepted});

  RelayDepositOutcome outcome;
  final List<Envelope> deposits = <Envelope>[];

  final StreamController<Envelope> _incoming =
      StreamController<Envelope>.broadcast();
  final StreamController<EnvelopeHint> _peers =
      StreamController<EnvelopeHint>.broadcast();

  @override
  Stream<Envelope> get incoming => _incoming.stream;

  @override
  Stream<EnvelopeHint> get peers => _peers.stream;

  @override
  Future<void> start() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {
    await _incoming.close();
    await _peers.close();
  }

  @override
  Future<RelayDepositOutcome> deposit(Envelope envelope) async {
    deposits.add(envelope);
    return outcome;
  }

  @override
  Future<List<Envelope>> fetch() async => const <Envelope>[];

  @override
  Future<void> ack(EnvelopeId envelopeId) async {}

  @override
  Future<void> registerPushToken(String? token) async {}
}

/// Relay que **bloquea** el depósito hasta que se libera (para probar carreras).
final class _GateRelay implements RelayClient {
  @override
  Future<void> prepareSession() async {}
  final Completer<void> _gate = Completer<void>();
  final List<Envelope> deposits = <Envelope>[];

  final StreamController<Envelope> _incoming =
      StreamController<Envelope>.broadcast();
  final StreamController<EnvelopeHint> _peers =
      StreamController<EnvelopeHint>.broadcast();

  void release() {
    if (!_gate.isCompleted) {
      _gate.complete();
    }
  }

  @override
  Stream<Envelope> get incoming => _incoming.stream;

  @override
  Stream<EnvelopeHint> get peers => _peers.stream;

  @override
  Future<void> start() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {
    await _incoming.close();
    await _peers.close();
  }

  @override
  Future<RelayDepositOutcome> deposit(Envelope envelope) async {
    await _gate.future;
    deposits.add(envelope);
    return RelayDepositOutcome.accepted;
  }

  @override
  Future<List<Envelope>> fetch() async => const <Envelope>[];

  @override
  Future<void> ack(EnvelopeId envelopeId) async {}

  @override
  Future<void> registerPushToken(String? token) async {}
}

void main() {
  late LibsodiumCryptoProvider crypto;
  late FakeClock clock;
  late IdentityFactory factory;
  late IdentityMaterial alice;
  late IdentityMaterial bob;
  late IdentityMaterial carol;
  late EnvelopeService envelopes;
  final EnvelopeCodecV1 codec = EnvelopeCodecV1();

  setUpAll(() async {
    final sodium = await loadSodiumSumo(libraryPath: resolveLibsodiumPath());
    crypto = LibsodiumCryptoProvider(sodium);
  });

  setUp(() {
    clock = FakeClock(DateTime.utc(2026, 1, 1, 12));
    factory = IdentityFactory(crypto: crypto, clock: clock);
    alice = factory.fromRootSeed(rootSeed: _seed(1), alias: Alias('alice'));
    bob = factory.fromRootSeed(rootSeed: _seed(100), alias: Alias('bob'));
    carol = factory.fromRootSeed(rootSeed: _seed(200), alias: Alias('carol'));
    envelopes = EnvelopeService(crypto: crypto, clock: clock);
  });

  Contact contactOf(IdentityMaterial m) => Contact(
    id: ContactId(m.identity.id.value),
    alias: Alias('x'),
    signingKey: m.identity.signingKey,
    exchangeKey: m.identity.exchangeKey,
    fingerprint: Fingerprint('AAAA-BBBB-CCCC-DDDD'),
    status: ContactStatus.accepted,
    source: ContactSource.qr,
    addedAt: DateTime.utc(2026, 1, 1),
    verifiedAt: DateTime.utc(2026, 1, 1),
  );

  Envelope seal({
    required IdentityMaterial from,
    required IdentityMaterial to,
    Duration ttl = const Duration(hours: 1),
  }) => envelopes.seal(
    senderSigningKey: from.identity.signingKey,
    senderSigningSecretKey: from.signingSecretKey,
    recipientSigningKey: to.identity.signingKey,
    recipientExchangeKey: to.identity.exchangeKey,
    senderExchangeKey: from.identity.exchangeKey,
    senderAlias: from.identity.alias.value,
    messageId: MessageId(
      crockfordBase32Encode(crypto.secureRandomBytes(kMessageIdBytes)),
    ),
    conversationId: envelopes.deriveConversationId(
      from.identity.signingKey,
      to.identity.signingKey,
    ),
    contentType: MessageContentType.text,
    body: Uint8List.fromList(utf8.encode('hola')),
    seq: 1,
    createdAt: clock.now(),
    ttl: ttl,
  );

  NearbyGateway gateway({
    required RelayClient relay,
    required NearbyAuthorizationPolicy policy,
    List<Contact> Function()? contacts,
    List<NearbyPeerAuthorization> Function()? authorizations,
    MeshDedup? dedup,
  }) => NearbyGateway(
    crypto: crypto,
    codec: codec,
    envelopes: envelopes,
    // Bob es el nodo gateway.
    localSigningKey: bob.identity.signingKey,
    relay: relay,
    contacts: contacts ?? () => <Contact>[contactOf(alice)],
    authorizations: authorizations ?? () => const <NearbyPeerAuthorization>[],
    policy: policy,
    clock: clock,
    dedup: dedup,
  );

  /// Recepción por LAN con la identidad autenticada del handshake.
  ReceivedEnvelope fromLan(
    Envelope envelope, {
    required IdentityMaterial peer,
    TransportKind origin = TransportKind.localNet,
    IdentityId? authenticatedPeerId,
  }) => ReceivedEnvelope(
    envelope: envelope,
    origin: origin,
    authenticatedPeerId: authenticatedPeerId ?? peer.identity.id,
  );

  test('un sobre para mí no se reenvía (no soy gateway)', () async {
    final relay = _FakeRelay();
    final g = gateway(
      relay: relay,
      policy: const NearbyAuthorizationPolicy(
        relayAudience: RelayAudience.contacts,
      ),
    );
    final outcome = await g.forward(fromLan(seal(from: alice, to: bob), peer: alice));
    expect(outcome, NearbyGatewayOutcome.addressedToMe);
    expect(relay.deposits, isEmpty);
  });

  test('sobre de un contacto autorizado hacia un tercero se reenvía', () async {
    final relay = _FakeRelay();
    final g = gateway(
      relay: relay,
      policy: const NearbyAuthorizationPolicy(
        relayAudience: RelayAudience.contacts,
      ),
    );
    final Envelope envelope = seal(from: alice, to: carol);
    final outcome = await g.forward(fromLan(envelope, peer: alice));

    expect(outcome, NearbyGatewayOutcome.forwarded);
    expect(relay.deposits, hasLength(1));
    expect(relay.deposits.single, same(envelope));
  });

  test('emisor desconocido → noAutorizado (no se reenvía)', () async {
    final relay = _FakeRelay();
    final g = gateway(
      relay: relay,
      policy: const NearbyAuthorizationPolicy(
        relayAudience: RelayAudience.contacts,
      ),
      contacts: () => <Contact>[],
    );
    final outcome = await g.forward(fromLan(seal(from: alice, to: carol), peer: alice));
    expect(outcome, NearbyGatewayOutcome.notAuthorized);
    expect(relay.deposits, isEmpty);
  });

  test('sin permiso de relay (audience nobody) → noAutorizado', () async {
    final relay = _FakeRelay();
    final g = gateway(
      relay: relay,
      policy: const NearbyAuthorizationPolicy(),
    );
    final outcome = await g.forward(fromLan(seal(from: alice, to: carol), peer: alice));
    expect(outcome, NearbyGatewayOutcome.notAuthorized);
    expect(relay.deposits, isEmpty);
  });

  test('firma manipulada → inválido (no se reenvía)', () async {
    final relay = _FakeRelay();
    final g = gateway(
      relay: relay,
      policy: const NearbyAuthorizationPolicy(
        relayAudience: RelayAudience.contacts,
      ),
    );
    final Envelope sealed = seal(from: alice, to: carol);
    final Uint8List ciphertext = sealed.ciphertext;
    ciphertext[0] = ciphertext[0] ^ 0xFF;

    final outcome = await g.forward(
      fromLan(sealed.copyWith(ciphertext: ciphertext), peer: alice),
    );
    expect(outcome, NearbyGatewayOutcome.invalid);
    expect(relay.deposits, isEmpty);
  });

  test('sobre expirado → inválido', () async {
    final relay = _FakeRelay();
    final g = gateway(
      relay: relay,
      policy: const NearbyAuthorizationPolicy(
        relayAudience: RelayAudience.contacts,
      ),
    );
    final Envelope envelope = seal(
      from: alice,
      to: carol,
      ttl: const Duration(seconds: 60),
    );
    clock.advance(const Duration(minutes: 5));

    final outcome = await g.forward(fromLan(envelope, peer: alice));
    expect(outcome, NearbyGatewayOutcome.invalid);
    expect(relay.deposits, isEmpty);
  });

  test('relay no disponible → unavailable', () async {
    final relay = _FakeRelay(outcome: RelayDepositOutcome.unavailable);
    final g = gateway(
      relay: relay,
      policy: const NearbyAuthorizationPolicy(
        relayAudience: RelayAudience.contacts,
      ),
    );
    final outcome = await g.forward(fromLan(seal(from: alice, to: carol), peer: alice));
    expect(outcome, NearbyGatewayOutcome.unavailable);
  });

  // ---------------------------------------------------------------------------
  // C9.19 · Política de forwarding, dedup y carreras
  // ---------------------------------------------------------------------------

  test('origen relay → no elegible (no se reenvía relay → relay)', () async {
    final relay = _FakeRelay();
    final g = gateway(
      relay: relay,
      policy: const NearbyAuthorizationPolicy(
        relayAudience: RelayAudience.contacts,
      ),
    );
    final outcome = await g.forward(
      fromLan(
        seal(from: alice, to: carol),
        peer: alice,
        origin: TransportKind.relay,
      ),
    );
    expect(outcome, NearbyGatewayOutcome.notEligible);
    expect(relay.deposits, isEmpty);
  });

  test('origen sin identidad autenticada → no elegible', () async {
    final relay = _FakeRelay();
    final g = gateway(
      relay: relay,
      policy: const NearbyAuthorizationPolicy(
        relayAudience: RelayAudience.contacts,
      ),
    );
    final outcome = await g.forward(
      ReceivedEnvelope(
        envelope: seal(from: alice, to: carol),
        origin: TransportKind.localNet,
      ),
    );
    expect(outcome, NearbyGatewayOutcome.notEligible);
    expect(relay.deposits, isEmpty);
  });

  test('evaluate es pura: no muta la dedup ni deposita', () async {
    final relay = _FakeRelay();
    final dedup = MeshDedup(clock: clock);
    final g = gateway(
      relay: relay,
      policy: const NearbyAuthorizationPolicy(
        relayAudience: RelayAudience.contacts,
      ),
      dedup: dedup,
    );
    final received = fromLan(seal(from: alice, to: carol), peer: alice);
    final first = g.evaluate(received);
    final second = g.evaluate(received);
    expect(first.verdict, ForwardingVerdict.forward);
    expect(second, equals(first));
    expect(dedup.hasSeen(received.envelope.id), isFalse);
    expect(relay.deposits, isEmpty);
  });

  test('dos intentos concurrentes: solo uno reenvía', () async {
    final relay = _GateRelay();
    final dedup = MeshDedup(clock: clock);
    final g = gateway(
      relay: relay,
      policy: const NearbyAuthorizationPolicy(
        relayAudience: RelayAudience.contacts,
      ),
      dedup: dedup,
    );
    final received = fromLan(seal(from: alice, to: carol), peer: alice);

    final Future<NearbyGatewayOutcome> first = g.forward(received);
    final Future<NearbyGatewayOutcome> second = g.forward(received);
    relay.release();
    final List<NearbyGatewayOutcome> results =
        await Future.wait(<Future<NearbyGatewayOutcome>>[first, second]);

    expect(
      results.where((NearbyGatewayOutcome o) => o == NearbyGatewayOutcome.forwarded),
      hasLength(1),
    );
    expect(
      results.where((NearbyGatewayOutcome o) => o == NearbyGatewayOutcome.duplicate),
      hasLength(1),
    );
    expect(relay.deposits, hasLength(1));
  });

  test('reenvío fallido libera la reserva → reintento seguro', () async {
    final relay = _FakeRelay(outcome: RelayDepositOutcome.unavailable);
    final dedup = MeshDedup(clock: clock);
    final g = gateway(
      relay: relay,
      policy: const NearbyAuthorizationPolicy(
        relayAudience: RelayAudience.contacts,
      ),
      dedup: dedup,
    );
    final received = fromLan(seal(from: alice, to: carol), peer: alice);

    expect(await g.forward(received), NearbyGatewayOutcome.unavailable);
    expect(
      dedup.hasSeen(received.envelope.id),
      isFalse,
      reason: 'la reserva de un reenvío fallido debe liberarse',
    );

    relay.outcome = RelayDepositOutcome.accepted;
    expect(await g.forward(received), NearbyGatewayOutcome.forwarded);
    expect(relay.deposits, hasLength(2));
  });

  test('sobre ya reenviado → duplicate (no vuelve a depositar)', () async {
    final relay = _FakeRelay();
    final dedup = MeshDedup(clock: clock);
    final g = gateway(
      relay: relay,
      policy: const NearbyAuthorizationPolicy(
        relayAudience: RelayAudience.contacts,
      ),
      dedup: dedup,
    );
    final received = fromLan(seal(from: alice, to: carol), peer: alice);

    expect(await g.forward(received), NearbyGatewayOutcome.forwarded);
    expect(await g.forward(received), NearbyGatewayOutcome.duplicate);
    expect(relay.deposits, hasLength(1));
  });
}
