// C9.15-A/B · Runtime Nearby: descubrimiento → directorio, solo identidades
// conocidas, y direccionamiento de contacto.

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/domain/identity/identity_factory.dart';
import 'package:qbola/domain/identity/identity_material.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/codec/envelope_codec_v1.dart';
import 'package:qbola/infra/codec/envelope_service.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';
import 'package:qbola/infra/discovery/datagram_channel.dart';
import 'package:qbola/infra/discovery/lan_discovery_service.dart';
import 'package:qbola/infra/nearby/nearby_runtime.dart';
import 'package:qbola/infra/storage/in_memory_peer_authorization_store.dart';

import '../../support/crypto_test_support.dart';

Uint8List _seed(int base) => Uint8List.fromList(
  List<int>.generate(kIdentityRootSeedBytes, (int i) => (base + i) & 0xFF),
);

final class _FakeChannel implements DatagramChannel {
  final StreamController<DatagramPacket> _incoming =
      StreamController<DatagramPacket>.broadcast();
  bool closed = false;
  final List<Uint8List> sent = <Uint8List>[];

  @override
  Stream<DatagramPacket> get datagrams => _incoming.stream;

  @override
  Future<void> send(
    Uint8List data, {
    required String host,
    required int port,
  }) async {
    sent.add(data);
  }

  void receive(Uint8List data, {String address = '192.168.0.9'}) {
    _incoming.add(DatagramPacket(address: address, port: 40000, data: data));
  }

  @override
  Future<void> close() async {
    closed = true;
    if (!_incoming.isClosed) {
      await _incoming.close();
    }
  }
}

void main() {
  late LibsodiumCryptoProvider crypto;
  late FakeClock clock;
  late IdentityFactory factory;
  late IdentityMaterial alice;
  late IdentityMaterial bob;
  late EnvelopeService envelopes;
  late List<Contact> contacts;
  const LanAnnounceCodec announceCodec = LanAnnounceCodec();

  setUpAll(() async {
    final sodium = await loadSodiumSumo(libraryPath: resolveLibsodiumPath());
    crypto = LibsodiumCryptoProvider(sodium);
  });

  setUp(() {
    clock = FakeClock(DateTime.utc(2026, 1, 1, 12));
    factory = IdentityFactory(crypto: crypto, clock: clock);
    alice = factory.fromRootSeed(rootSeed: _seed(1), alias: Alias('alice'));
    bob = factory.fromRootSeed(rootSeed: _seed(100), alias: Alias('bob'));
    envelopes = EnvelopeService(crypto: crypto, clock: clock);
    contacts = <Contact>[
      Contact(
        id: ContactId(bob.identity.id.value),
        alias: Alias('bob'),
        signingKey: bob.identity.signingKey,
        exchangeKey: bob.identity.exchangeKey,
        fingerprint: Fingerprint('AAAA-BBBB-CCCC-DDDD'),
        status: ContactStatus.accepted,
        source: ContactSource.qr,
        addedAt: DateTime.utc(2026, 1, 1),
      ),
    ];
  });

  Future<NearbyRuntime> runtime(_FakeChannel channel) => NearbyRuntime.create(
    crypto: crypto,
    clock: clock,
    envelopes: envelopes,
    codec: EnvelopeCodecV1(),
    localIdentity: alice.identity,
    signingSecretKey: () => alice.signingSecretKey,
    contacts: () => contacts,
    authorizationStore: InMemoryPeerAuthorizationStore(),
    channel: channel,
    announceInterval: const Duration(hours: 1),
  );

  Uint8List announceOf(IdentityMaterial m, {int port = 5555}) =>
      announceCodec.encode(
        LanAnnounce(publicIdentityId: m.identity.id.value, listenPort: port),
      );

  test('create + start arranca el descubrimiento y difunde el anuncio', () async {
    final channel = _FakeChannel();
    final r = await runtime(channel);
    expect(r.isRunning, isFalse);

    await r.start();
    expect(r.isRunning, isTrue);
    expect(channel.sent, hasLength(1));

    await r.dispose();
    expect(channel.closed, isTrue);
  });

  test('el gateway permanece desactivado por defecto (sin relayClient)', () async {
    final channel = _FakeChannel();
    final r = await runtime(channel);
    // C9.19: no se activa el gateway en producción.
    expect(r.gateway, isNull);
    await r.dispose();
  });

  test('un anuncio de un contacto conocido entra en el directorio', () async {
    final channel = _FakeChannel();
    final r = await runtime(channel);
    await r.start();

    channel.receive(announceOf(bob, port: 6666));
    await Future<void>.delayed(Duration.zero);

    final resolved = r.directory.resolve(IdentityId(bob.identity.id.value));
    expect(resolved, isNotNull);
    expect(resolved!.transportAddress, '192.168.0.9:6666');

    await r.dispose();
  });

  test('un anuncio de una identidad desconocida se ignora', () async {
    final channel = _FakeChannel();
    final r = await runtime(channel);
    await r.start();

    final carol = factory.fromRootSeed(
      rootSeed: _seed(200),
      alias: Alias('carol'),
    );
    channel.receive(announceOf(carol));
    await Future<void>.delayed(Duration.zero);

    expect(r.directory.resolve(IdentityId(carol.identity.id.value)), isNull);
    await r.dispose();
  });

  test('addressForHint resuelve a un contacto cercano y no a un desconocido', () async {
    final channel = _FakeChannel();
    final r = await runtime(channel);
    await r.start();

    channel.receive(announceOf(bob, port: 6666));
    await Future<void>.delayed(Duration.zero);

    final bobHint = envelopes.deriveHint(bob.identity.signingKey);
    expect(r.addressForHint(bobHint), '192.168.0.9:6666');

    final carol = factory.fromRootSeed(
      rootSeed: _seed(200),
      alias: Alias('carol'),
    );
    expect(r.addressForHint(envelopes.deriveHint(carol.identity.signingKey)), isNull);

    await r.dispose();
  });

  test('un contacto revocado deja de resolverse (aunque siga en el directorio)', () async {
    final channel = _FakeChannel();
    final r = await runtime(channel);
    await r.start();

    channel.receive(announceOf(bob, port: 6666));
    await Future<void>.delayed(Duration.zero);
    expect(r.addressForHint(envelopes.deriveHint(bob.identity.signingKey)), '192.168.0.9:6666');

    // El contacto se elimina mientras Nearby está activo (C9.16-C, prueba 6).
    contacts.clear();
    expect(r.addressForHint(envelopes.deriveHint(bob.identity.signingKey)), isNull);

    await r.dispose();
  });
}
