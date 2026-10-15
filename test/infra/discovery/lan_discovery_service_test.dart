// C9.2 · Descubrimiento de peers en la red local.
//
// Se ejercita `LanDiscoveryService` con un canal de datagramas **falso**: sin
// sockets, sin red y sin temporizadores reales. Se demuestra que:
//  - al arrancar se difunde el propio anuncio;
//  - un anuncio válido de otro peer se emite como `DiscoveredPeer`;
//  - el eco propio y los anuncios malformados o con ID no válido se ignoran.

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/domain/identity/identity_factory.dart';
import 'package:qbola/domain/identity/identity_material.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/peer_ref.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';
import 'package:qbola/infra/discovery/datagram_channel.dart';
import 'package:qbola/infra/discovery/lan_discovery_service.dart';

import '../../support/crypto_test_support.dart';

Uint8List _seed(int base) => Uint8List.fromList(
  List<int>.generate(kIdentityRootSeedBytes, (int i) => (base + i) & 0xFF),
);

/// Canal de datagramas en memoria: registra lo enviado y permite inyectar
/// datagramas entrantes.
final class _FakeChannel implements DatagramChannel {
  final StreamController<DatagramPacket> _incoming =
      StreamController<DatagramPacket>.broadcast();
  final List<Uint8List> sent = <Uint8List>[];
  final List<String> sentHosts = <String>[];
  final List<int> sentPorts = <int>[];

  @override
  Stream<DatagramPacket> get datagrams => _incoming.stream;

  @override
  Future<void> send(
    Uint8List data, {
    required String host,
    required int port,
  }) async {
    sent.add(data);
    sentHosts.add(host);
    sentPorts.add(port);
  }

  void receive({
    required String address,
    required Uint8List data,
    int port = 40000,
  }) {
    _incoming.add(
      DatagramPacket(address: address, port: port, data: data),
    );
  }

  @override
  Future<void> close() async {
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
  const LanAnnounceCodec codec = LanAnnounceCodec();

  setUpAll(() async {
    final sodium = await loadSodiumSumo(libraryPath: resolveLibsodiumPath());
    crypto = LibsodiumCryptoProvider(sodium);
  });

  setUp(() {
    clock = FakeClock(DateTime.utc(2026, 1, 1, 12));
    factory = IdentityFactory(crypto: crypto, clock: clock);
    alice = factory.fromRootSeed(rootSeed: _seed(1), alias: Alias('alice'));
    bob = factory.fromRootSeed(rootSeed: _seed(100), alias: Alias('bob'));
  });

  LanDiscoveryService service(_FakeChannel channel, IdentityMaterial local) =>
      LanDiscoveryService(
        channel: channel,
        crypto: crypto,
        localIdentityId: local.identity.id,
        listenPort: 5555,
        clock: clock,
        // Intervalo largo: en los tests solo cuenta el anuncio inicial.
        announceInterval: const Duration(hours: 1),
        peerTtl: const Duration(seconds: 15),
      );

  test('al arrancar difunde el propio anuncio con el ID y el puerto', () async {
    final channel = _FakeChannel();
    final s = service(channel, alice);
    await s.start();

    expect(channel.sent, hasLength(1));
    expect(channel.sentHosts.single, kLanBroadcastAddress);
    expect(channel.sentPorts.single, kLanDiscoveryPort);

    final LanAnnounce? announce = codec.decode(channel.sent.single);
    expect(announce, isNotNull);
    expect(announce!.publicIdentityId, alice.identity.id.value);
    expect(announce.listenPort, 5555);

    await s.dispose();
  });

  test('un anuncio válido de otro peer se emite como DiscoveredPeer', () async {
    final channel = _FakeChannel();
    final s = service(channel, alice);
    final List<DiscoveredPeer> found = <DiscoveredPeer>[];
    final subscription = s.discovered.listen(found.add);
    await s.start();

    channel.receive(
      address: '192.168.0.9',
      data: codec.encode(
        LanAnnounce(publicIdentityId: bob.identity.id.value, listenPort: 6666),
      ),
    );
    await Future<void>.delayed(Duration.zero);

    expect(found, hasLength(1));
    final DiscoveredPeer peer = found.single;
    expect(peer.transport, TransportKind.localNet);
    expect(peer.peer.transportAddress, '192.168.0.9:6666');
    expect(peer.peer.identityId?.value, bob.identity.id.value);
    expect(peer.peer.kind, TransportKind.localNet);
    expect(peer.seenAt, clock.now());
    expect(peer.expiresAt, clock.now().add(const Duration(seconds: 15)));
    expect(peer.metadata['host'], '192.168.0.9');

    await subscription.cancel();
    await s.dispose();
  });

  test('el eco del propio anuncio se ignora', () async {
    final channel = _FakeChannel();
    final s = service(channel, alice);
    final List<DiscoveredPeer> found = <DiscoveredPeer>[];
    final subscription = s.discovered.listen(found.add);
    await s.start();

    channel.receive(
      address: '127.0.0.1',
      data: codec.encode(
        LanAnnounce(publicIdentityId: alice.identity.id.value, listenPort: 5555),
      ),
    );
    await Future<void>.delayed(Duration.zero);

    expect(found, isEmpty);
    await subscription.cancel();
    await s.dispose();
  });

  test('un ID con checksum inválido se ignora', () async {
    final channel = _FakeChannel();
    final s = service(channel, alice);
    final List<DiscoveredPeer> found = <DiscoveredPeer>[];
    final subscription = s.discovered.listen(found.add);
    await s.start();

    final String corrupted = 'qbl1:${'A' * 52}${'B' * 4}';
    channel.receive(
      address: '192.168.0.9',
      data: codec.encode(LanAnnounce(publicIdentityId: corrupted, listenPort: 1)),
    );
    await Future<void>.delayed(Duration.zero);

    expect(found, isEmpty);
    await subscription.cancel();
    await s.dispose();
  });

  test('un datagrama con firma incorrecta se ignora', () async {
    final channel = _FakeChannel();
    final s = service(channel, alice);
    final List<DiscoveredPeer> found = <DiscoveredPeer>[];
    final subscription = s.discovered.listen(found.add);
    await s.start();

    channel.receive(
      address: '192.168.0.9',
      data: Uint8List.fromList(<int>[9, 9, 9, 9, 1, 0, 0, 1, 3, 65, 66, 67]),
    );
    await Future<void>.delayed(Duration.zero);

    expect(found, isEmpty);
    await subscription.cancel();
    await s.dispose();
  });

  group('LanAnnounceCodec', () {
    test('roundtrip', () {
      final LanAnnounce original = LanAnnounce(
        publicIdentityId: bob.identity.id.value,
        listenPort: 4321,
      );
      final LanAnnounce? decoded = codec.decode(codec.encode(original));
      expect(decoded!.publicIdentityId, original.publicIdentityId);
      expect(decoded.listenPort, original.listenPort);
    });

    test('rechaza truncados, versión desconocida y puerto cero', () {
      expect(codec.decode(Uint8List(4)), isNull);

      final Uint8List wrongVersion =
          codec.encode(
            LanAnnounce(publicIdentityId: bob.identity.id.value, listenPort: 1),
          )..[4] = 2;
      expect(codec.decode(wrongVersion), isNull);

      final Uint8List zeroPort =
          codec.encode(
            LanAnnounce(publicIdentityId: bob.identity.id.value, listenPort: 1),
          );
      zeroPort[6] = 0;
      zeroPort[7] = 0;
      expect(codec.decode(zeroPort), isNull);
    });
  });
}
