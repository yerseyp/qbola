// C9.1 · Contrato del `TransportManager`.
//
// Se ejercita la coordinación de varios transportes sin radios ni red:
// agregación de `incoming`, arranque/parada conjunta y elección de camino en
// `dispatch` (prioriza el transporte que no depende de Internet y cae al
// siguiente solo cuando el preferido no está alcanzable).

import 'dart:async';
import 'dart:typed_data';

import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/domain/contracts/transport.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/peer_ref.dart';
import 'package:qbola/domain/models/received_envelope.dart';
import 'package:qbola/domain/models/transport.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/domain/routing/peer_directory.dart';
import 'package:qbola/infra/transport/transport_manager.dart';
import 'package:test/test.dart';

Envelope _envelope({String to = 'B', String id = 'env-1'}) => Envelope(
  version: 1,
  id: EnvelopeId(id),
  recipientHint: EnvelopeHint(to),
  senderHint: EnvelopeHint('A'),
  createdAt: DateTime.utc(2026, 1, 1, 12),
  ttl: const Duration(hours: 1),
  hopLimit: 8,
  ciphertext: Uint8List.fromList(<int>[1, 2, 3]),
);

/// Transporte de prueba: registra envíos y permite programar el resultado.
final class _FakeTransport implements Transport {
  _FakeTransport({
    required this.id,
    required this.kind,
    this.requiresInternet = false,
    this.addressesByRecipientHint = true,
    this.result = const SendAccepted(),
  });

  @override
  final String id;

  @override
  final TransportKind kind;

  final bool requiresInternet;
  final bool addressesByRecipientHint;
  SendResult result;

  final List<Envelope> sent = <Envelope>[];
  final List<PeerRef> peers = <PeerRef>[];
  bool started = false;

  final StreamController<ReceivedEnvelope> _incoming =
      StreamController<ReceivedEnvelope>.broadcast();
  final StreamController<TransportLink> _links =
      StreamController<TransportLink>.broadcast();

  @override
  TransportCapabilities get capabilities => TransportCapabilities(
    maxEnvelopeSizeBytes: 64 * 1024,
    requiresInternet: requiresInternet,
    addressesByRecipientHint: addressesByRecipientHint,
  );

  @override
  Stream<ReceivedEnvelope> get incoming => _incoming.stream;

  @override
  Stream<TransportLink> get links => _links.stream;

  void emit(Envelope envelope) =>
      _incoming.add(ReceivedEnvelope(envelope: envelope, origin: kind));

  @override
  Future<void> start() async => started = true;

  @override
  Future<void> stop() async => started = false;

  @override
  Future<SendResult> send(Envelope envelope, PeerRef peer) async {
    sent.add(envelope);
    peers.add(peer);
    return result;
  }

  @override
  Future<void> dispose() async {
    if (!_incoming.isClosed) {
      await _incoming.close();
    }
    if (!_links.isClosed) {
      await _links.close();
    }
  }
}

void main() {
  final IdentityId recipient = const IdentityId('qbl1:peerB');

  test('expone los transportes registrados', () {
    final a = _FakeTransport(id: 'relay', kind: TransportKind.relay);
    final manager = DefaultTransportManager(transports: <Transport>[a]);
    expect(manager.transports, <Transport>[a]);
  });

  test('hasOfflineTransport refleja si hay un camino sin Internet', () {
    final onlyRelay = DefaultTransportManager(
      transports: <Transport>[
        _FakeTransport(
          id: 'relay',
          kind: TransportKind.relay,
          requiresInternet: true,
        ),
      ],
    );
    expect(onlyRelay.hasOfflineTransport, isFalse);

    final withNearby = DefaultTransportManager(
      transports: <Transport>[
        _FakeTransport(
          id: 'relay',
          kind: TransportKind.relay,
          requiresInternet: true,
        ),
        _FakeTransport(id: 'nearby', kind: TransportKind.ble),
      ],
    );
    expect(withNearby.hasOfflineTransport, isTrue);
  });

  test('un transporte sin dirección resuelta no se usa y cae al relay', () async {
    final lan = _FakeTransport(
      id: 'lan',
      kind: TransportKind.localNet,
      addressesByRecipientHint: false,
    );
    final relay = _FakeTransport(
      id: 'relay',
      kind: TransportKind.relay,
      requiresInternet: true,
    );
    final manager = DefaultTransportManager(
      transports: <Transport>[lan, relay],
    );

    final result = await manager.dispatch(_envelope(), recipient: recipient);

    expect(result, equals(const SendAccepted()));
    expect(lan.sent, isEmpty);
    expect(relay.sent, hasLength(1));
  });

  test('con peer descubierto, se usa el transporte Nearby y su dirección', () async {
    final clock = FakeClock(DateTime.utc(2026, 1, 1, 12));
    final directory = PeerDirectory(clock: clock)
      ..observe(
        DiscoveredPeer(
          peer: PeerRef(
            transportAddress: '192.168.0.9:5555',
            identityId: recipient,
            kind: TransportKind.localNet,
          ),
          transport: TransportKind.localNet,
          seenAt: clock.now(),
          expiresAt: clock.now().add(const Duration(seconds: 15)),
        ),
      );
    final lan = _FakeTransport(
      id: 'lan',
      kind: TransportKind.localNet,
      addressesByRecipientHint: false,
    );
    final relay = _FakeTransport(
      id: 'relay',
      kind: TransportKind.relay,
      requiresInternet: true,
    );
    final manager = DefaultTransportManager(
      transports: <Transport>[relay, lan],
      directory: directory,
    );

    final result = await manager.dispatch(_envelope(), recipient: recipient);

    expect(result, equals(const SendAccepted()));
    expect(lan.sent, hasLength(1));
    expect(relay.sent, isEmpty);
    expect(lan.peers.single.transportAddress, '192.168.0.9:5555');
  });

  test('un peer caducado no se usa (cae al relay)', () async {
    final clock = FakeClock(DateTime.utc(2026, 1, 1, 12));
    final directory = PeerDirectory(clock: clock)
      ..observe(
        DiscoveredPeer(
          peer: PeerRef(
            transportAddress: '192.168.0.9:5555',
            identityId: recipient,
            kind: TransportKind.localNet,
          ),
          transport: TransportKind.localNet,
          seenAt: clock.now(),
          expiresAt: clock.now().add(const Duration(seconds: 15)),
        ),
      );
    clock.advance(const Duration(seconds: 30));

    final lan = _FakeTransport(
      id: 'lan',
      kind: TransportKind.localNet,
      addressesByRecipientHint: false,
    );
    final relay = _FakeTransport(
      id: 'relay',
      kind: TransportKind.relay,
      requiresInternet: true,
    );
    final manager = DefaultTransportManager(
      transports: <Transport>[lan, relay],
      directory: directory,
    );

    await manager.dispatch(_envelope(), recipient: recipient);
    expect(lan.sent, isEmpty);
    expect(relay.sent, hasLength(1));
  });

  test('error transitorio del transporte preferido cae al siguiente (C9.21)',
      () async {
    final clock = FakeClock(DateTime.utc(2026, 1, 1, 12));
    final directory = PeerDirectory(clock: clock)
      ..observe(
        DiscoveredPeer(
          peer: PeerRef(
            transportAddress: '192.168.0.9:5555',
            identityId: recipient,
            kind: TransportKind.localNet,
          ),
          transport: TransportKind.localNet,
          seenAt: clock.now(),
          expiresAt: clock.now().add(const Duration(minutes: 1)),
        ),
      );
    final lan = _FakeTransport(
      id: 'lan',
      kind: TransportKind.localNet,
      addressesByRecipientHint: false,
      result: const SendError('conexión interrumpida'),
    );
    final relay = _FakeTransport(
      id: 'relay',
      kind: TransportKind.relay,
      requiresInternet: true,
    );
    final manager = DefaultTransportManager(
      transports: <Transport>[lan, relay],
      directory: directory,
    );

    final result = await manager.dispatch(_envelope(), recipient: recipient);
    expect(result, equals(const SendAccepted()));
    expect(lan.sent, hasLength(1));
    expect(relay.sent, hasLength(1), reason: 'cae al relay ante un fallo transitorio');
  });

  test('un rechazo definitivo NO cae al siguiente transporte (C9.21)', () async {
    final clock = FakeClock(DateTime.utc(2026, 1, 1, 12));
    final directory = PeerDirectory(clock: clock)
      ..observe(
        DiscoveredPeer(
          peer: PeerRef(
            transportAddress: '192.168.0.9:5555',
            identityId: recipient,
            kind: TransportKind.localNet,
          ),
          transport: TransportKind.localNet,
          seenAt: clock.now(),
          expiresAt: clock.now().add(const Duration(minutes: 1)),
        ),
      );
    final lan = _FakeTransport(
      id: 'lan',
      kind: TransportKind.localNet,
      addressesByRecipientHint: false,
      result: const SendRejected('sobre demasiado grande'),
    );
    final relay = _FakeTransport(
      id: 'relay',
      kind: TransportKind.relay,
      requiresInternet: true,
    );
    final manager = DefaultTransportManager(
      transports: <Transport>[lan, relay],
      directory: directory,
    );

    final result = await manager.dispatch(_envelope(), recipient: recipient);
    expect(result, isA<SendRejected>());
    expect(
      relay.sent,
      isEmpty,
      reason: 'un rechazo definitivo no se disfraza de fallo de disponibilidad',
    );
  });

  test('dispatch prioriza el transporte sin Internet (ahorro de datos)', () async {
    final nearby = _FakeTransport(id: 'nearby', kind: TransportKind.ble);
    final relay = _FakeTransport(
      id: 'relay',
      kind: TransportKind.relay,
      requiresInternet: true,
    );
    // El relay se registra primero; aun así debe elegirse `nearby`.
    final manager = DefaultTransportManager(
      transports: <Transport>[relay, nearby],
    );

    final result = await manager.dispatch(
      _envelope(),
      recipient: recipient,
    );

    expect(result, equals(const SendAccepted()));
    expect(nearby.sent, hasLength(1));
    expect(relay.sent, isEmpty);
    expect(nearby.peers.single.identityId, recipient);
    expect(nearby.peers.single.transportAddress, 'B');
  });

  test('dispatch cae al relay cuando el transporte local no alcanza', () async {
    final nearby = _FakeTransport(
      id: 'nearby',
      kind: TransportKind.ble,
      result: const SendUnreachable(),
    );
    final relay = _FakeTransport(
      id: 'relay',
      kind: TransportKind.relay,
      requiresInternet: true,
    );
    final manager = DefaultTransportManager(
      transports: <Transport>[nearby, relay],
    );

    final result = await manager.dispatch(_envelope(), recipient: recipient);

    expect(result, equals(const SendAccepted()));
    expect(nearby.sent, hasLength(1));
    expect(relay.sent, hasLength(1));
  });

  test('dispatch devuelve SendUnreachable si ningún transporte alcanza', () async {
    final a = _FakeTransport(
      id: 'a',
      kind: TransportKind.ble,
      result: const SendUnreachable(),
    );
    final b = _FakeTransport(
      id: 'b',
      kind: TransportKind.relay,
      requiresInternet: true,
      result: const SendUnreachable(),
    );
    final manager = DefaultTransportManager(transports: <Transport>[a, b]);

    expect(
      await manager.dispatch(_envelope(), recipient: recipient),
      equals(const SendUnreachable()),
    );
  });

  test('start/stop arrancan y detienen todos los transportes', () async {
    final a = _FakeTransport(id: 'a', kind: TransportKind.ble);
    final b = _FakeTransport(id: 'b', kind: TransportKind.relay);
    final manager = DefaultTransportManager(transports: <Transport>[a, b]);

    expect(manager.isRunning, isFalse);
    await manager.start();
    expect(manager.isRunning, isTrue);
    expect(a.started && b.started, isTrue);

    await manager.stop();
    expect(manager.isRunning, isFalse);
    expect(a.started || b.started, isFalse);
  });

  test('incoming agrega los entrantes de todos los transportes', () async {
    final a = _FakeTransport(id: 'a', kind: TransportKind.ble);
    final b = _FakeTransport(id: 'b', kind: TransportKind.relay);
    final manager = DefaultTransportManager(transports: <Transport>[a, b]);
    await manager.start();

    final List<ReceivedEnvelope> received = <ReceivedEnvelope>[];
    final subscription = manager.incoming.listen(received.add);

    final fromA = _envelope(id: 'env-a');
    final fromB = _envelope(id: 'env-b');
    a.emit(fromA);
    b.emit(fromB);
    await Future<void>.delayed(Duration.zero);

    expect(
      received.map((ReceivedEnvelope r) => r.envelope).toList(),
      <Envelope>[fromA, fromB],
    );
    expect(
      received.map((ReceivedEnvelope r) => r.origin).toList(),
      <TransportKind>[TransportKind.ble, TransportKind.relay],
    );
    await subscription.cancel();
    await manager.dispose();
  });
}
