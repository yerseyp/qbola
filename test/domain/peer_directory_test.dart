// C9.5 · Directorio de peers descubiertos (identidad → dirección de transporte).

import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/peer_ref.dart';
import 'package:qbola/domain/routing/peer_directory.dart';
import 'package:test/test.dart';

DiscoveredPeer _peer({
  required String id,
  String address = '192.168.0.9:5555',
  required DateTime seenAt,
  required Duration ttl,
}) => DiscoveredPeer(
  peer: PeerRef(
    transportAddress: address,
    identityId: IdentityId(id),
    kind: TransportKind.localNet,
  ),
  transport: TransportKind.localNet,
  seenAt: seenAt,
  expiresAt: seenAt.add(ttl),
);

void main() {
  late FakeClock clock;
  late PeerDirectory directory;
  const IdentityId peerId = IdentityId('qbl1:peer-a');

  setUp(() {
    clock = FakeClock(DateTime.utc(2026, 1, 1, 12));
    directory = PeerDirectory(clock: clock);
  });

  test('resolve devuelve la dirección del peer observado', () {
    directory.observe(
      _peer(id: peerId.value, seenAt: clock.now(), ttl: const Duration(seconds: 15)),
    );
    final resolved = directory.resolve(peerId);
    expect(resolved, isNotNull);
    expect(resolved!.transportAddress, '192.168.0.9:5555');
    expect(directory.length, 1);
  });

  test('resolve devuelve null para una identidad desconocida', () {
    expect(directory.resolve(peerId), isNull);
  });

  test('un peer sin identidad se ignora', () {
    directory.observe(
      DiscoveredPeer(
        peer: const PeerRef(transportAddress: '192.168.0.9:5555'),
        transport: TransportKind.localNet,
        seenAt: clock.now(),
        expiresAt: clock.now().add(const Duration(seconds: 15)),
      ),
    );
    expect(directory.length, 0);
  });

  test('un peer expirado no se resuelve y se poda', () {
    directory.observe(
      _peer(id: peerId.value, seenAt: clock.now(), ttl: const Duration(seconds: 15)),
    );
    clock.advance(const Duration(seconds: 30));
    expect(directory.resolve(peerId), isNull);
    expect(directory.length, 0);
  });

  test('no retrocede a un avistamiento más antiguo', () {
    final DateTime t0 = clock.now();
    directory.observe(
      _peer(id: peerId.value, address: '10.0.0.5:1111', seenAt: t0, ttl: const Duration(minutes: 1)),
    );
    directory.observe(
      _peer(
        id: peerId.value,
        address: '10.0.0.5:2222',
        seenAt: t0.subtract(const Duration(seconds: 5)),
        ttl: const Duration(minutes: 1),
      ),
    );
    expect(directory.resolve(peerId)!.transportAddress, '10.0.0.5:1111');
  });

  test('clear vacía el directorio', () {
    directory.observe(
      _peer(id: peerId.value, seenAt: clock.now(), ttl: const Duration(seconds: 15)),
    );
    directory.clear();
    expect(directory.resolve(peerId), isNull);
  });
}
