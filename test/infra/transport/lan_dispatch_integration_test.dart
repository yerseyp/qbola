// C9.15-C · Integración del envío: el `TransportManager` usa el transporte LAN
// real cuando conoce la dirección del peer, y cae al relay cuando no.

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/core/codec/base32.dart';
import 'package:qbola/domain/contracts/transport.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/envelope_constants.dart' show kEnvelopeVersionV1;
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/peer_ref.dart';
import 'package:qbola/domain/models/received_envelope.dart';
import 'package:qbola/domain/models/transport.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/domain/routing/peer_directory.dart';
import 'package:qbola/infra/codec/envelope_codec_v1.dart';
import 'package:qbola/infra/transport/lan_transport.dart';
import 'package:qbola/infra/transport/transport_manager.dart';
import 'package:test/test.dart';

Uint8List _bytes(int length, int value) =>
    Uint8List.fromList(List<int>.filled(length, value));

String _crocknow(int value) => crockfordBase32Encode(_bytes(16, value));

Envelope _envelope({int cipherLen = 64}) => Envelope(
  version: kEnvelopeVersionV1,
  id: EnvelopeId(_crocknow(7)),
  recipientHint: EnvelopeHint(_crocknow(1)),
  senderHint: EnvelopeHint(_crocknow(2)),
  createdAt: DateTime.utc(2026, 1, 1, 12),
  ttl: const Duration(hours: 1),
  hopLimit: 8,
  ciphertext: _bytes(cipherLen, 3),
  signature: _bytes(64, 4),
  ephemeralPublicKey: _bytes(32, 5),
  nonce: _bytes(24, 6),
);

/// Relay mínimo: registra lo enviado y siempre acepta (no usa la red).
final class _FakeRelay implements Transport {
  final List<Envelope> sent = <Envelope>[];

  @override
  String get id => 'relay';

  @override
  TransportKind get kind => TransportKind.relay;

  @override
  TransportCapabilities get capabilities => TransportCapabilities(
    maxEnvelopeSizeBytes: 64 * 1024,
    requiresInternet: true,
    addressesByRecipientHint: true,
  );

  @override
  Stream<ReceivedEnvelope> get incoming => const Stream<ReceivedEnvelope>.empty();

  @override
  Stream<TransportLink> get links => const Stream<TransportLink>.empty();

  @override
  Future<void> start() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<SendResult> send(Envelope envelope, PeerRef peer) async {
    sent.add(envelope);
    return const SendAccepted();
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  final EnvelopeCodecV1 codec = EnvelopeCodecV1();
  final FakeClock clock = FakeClock(DateTime.utc(2026, 1, 1, 12));
  const IdentityId recipient = IdentityId('qbl1:peer-b');

  late List<LanTransport> lanTransports;

  setUp(() => lanTransports = <LanTransport>[]);

  tearDown(() async {
    for (final LanTransport t in lanTransports) {
      await t.dispose();
    }
  });

  LanTransport makeLan() {
    final t = LanTransport(
      codec: codec,
      clock: clock,
      bindAddress: InternetAddress.loopbackIPv4,
      listenPort: 0,
      connectTimeout: const Duration(seconds: 2),
      readTimeout: const Duration(seconds: 2),
    );
    lanTransports.add(t);
    return t;
  }

  test('con dirección conocida, el manager entrega por LAN', () async {
    final lanA = makeLan();
    final lanB = makeLan();
    await lanA.start();
    await lanB.start();

    final directory = PeerDirectory(clock: clock)
      ..observe(
        DiscoveredPeer(
          peer: PeerRef(
            transportAddress: '127.0.0.1:${lanB.boundPort}',
            identityId: recipient,
            kind: TransportKind.localNet,
          ),
          transport: TransportKind.localNet,
          seenAt: clock.now(),
          expiresAt: clock.now().add(const Duration(minutes: 1)),
        ),
      );
    final relay = _FakeRelay();
    final manager = DefaultTransportManager(
      transports: <Transport>[relay, lanA],
      directory: directory,
    );
    await manager.start();

    final Completer<Envelope> received = Completer<Envelope>();
    final sub = lanB.incoming.listen(
      (ReceivedEnvelope r) => received.complete(r.envelope),
    );

    final envelope = _envelope();
    final result = await manager.dispatch(envelope, recipient: recipient);

    expect(result, equals(const SendAccepted()));
    expect(await received.future, equals(envelope));
    expect(relay.sent, isEmpty);

    await sub.cancel();
    await manager.dispose();
  });

  test('sin dirección del peer, el manager cae al relay', () async {
    final lanA = makeLan();
    await lanA.start();

    final relay = _FakeRelay();
    final manager = DefaultTransportManager(
      transports: <Transport>[lanA, relay],
      directory: PeerDirectory(clock: clock),
    );
    await manager.start();

    final envelope = _envelope();
    final result = await manager.dispatch(envelope, recipient: recipient);

    expect(result, equals(const SendAccepted()));
    expect(relay.sent, hasLength(1));
    expect(relay.sent.single, same(envelope));

    await manager.dispose();
  });
}
