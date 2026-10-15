import 'dart:async';
import 'dart:typed_data';

import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/peer_ref.dart';
import 'package:qbola/domain/models/received_envelope.dart';
import 'package:qbola/domain/models/transport.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/transport/in_memory_relay.dart';
import 'package:qbola/infra/transport/relay_transport.dart';
import 'package:test/test.dart';

Envelope _envelope({
  required String to,
  String from = 'A',
  String id = 'env-1',
  String payload = 'payload',
  Duration ttl = const Duration(hours: 1),
  DateTime? createdAt,
}) => Envelope(
  version: 1,
  id: EnvelopeId(id),
  recipientHint: EnvelopeHint(to),
  senderHint: EnvelopeHint(from),
  createdAt: createdAt ?? DateTime.utc(2026, 1, 1, 11, 30),
  ttl: ttl,
  hopLimit: 8,
  ciphertext: Uint8List.fromList(payload.codeUnits),
);

void main() {
  late FakeClock clock;
  late InMemoryRelay relay;

  setUp(() {
    clock = FakeClock(DateTime.utc(2026, 1, 1, 12));
    relay = InMemoryRelay(clock: clock);
  });

  tearDown(() async {
    await relay.dispose();
  });

  /// Nodo completo: cliente + transporte para un hint dado.
  ({RelayTransport transport, InMemoryRelayClient client}) node(String hint) {
    final client = InMemoryRelayClient(
      relay: relay,
      ownHint: EnvelopeHint(hint),
    );
    return (transport: RelayTransport(client: client, clock: clock), client: client);
  }

  group('RelayTransport — contrato', () {
    test('declara el tipo relay e Internet como requisito', () {
      final a = node('A').transport;
      expect(a.id, 'relay');
      expect(a.kind, TransportKind.relay);
      expect(a.capabilities.requiresInternet, isTrue);
      expect(a.capabilities.isReliable, isTrue);
    });

    test('start y stop conmutan isRunning', () async {
      final a = node('A').transport;
      expect(a.isRunning, isFalse);
      await a.start();
      expect(a.isRunning, isTrue);
      await a.stop();
      expect(a.isRunning, isFalse);
      await a.dispose();
    });

    test('enviar antes de start devuelve SendUnreachable', () async {
      final a = node('A').transport;
      final result = await a.send(
        _envelope(to: 'B'),
        const PeerRef(transportAddress: 'B'),
      );
      expect(result, equals(const SendUnreachable()));
      await a.dispose();
    });

    test('tras stop deja de ser alcanzable', () async {
      final a = node('A');
      await a.transport.start();
      await a.transport.stop();
      final result = await a.transport.send(
        _envelope(to: 'B'),
        const PeerRef(transportAddress: 'B'),
      );
      expect(result, equals(const SendUnreachable()));
      await a.transport.dispose();
    });

    test('rechaza sobres que exceden el tamaño máximo', () async {
      final client = InMemoryRelayClient(
        relay: relay,
        ownHint: EnvelopeHint('A'),
      );
      final transport = RelayTransport(
        client: client,
        clock: clock,
        maxEnvelopeSizeBytes: 2,
      );
      await transport.start();
      final result = await transport.send(
        _envelope(to: 'B', payload: 'demasiado grande'),
        const PeerRef(transportAddress: 'B'),
      );
      expect(result, isA<SendRejected>());
      await transport.dispose();
    });
  });

  group('RelayTransport — entrega store-and-forward', () {
    test('A entrega a B (B conectado, push)', () async {
      final a = node('A');
      final b = node('B');
      await a.transport.start();
      await b.transport.start();

      final received = Completer<Envelope>();
      final subscription = b.transport.incoming.listen(
        (ReceivedEnvelope r) => received.complete(r.envelope),
      );

      final envelope = _envelope(to: 'B');
      final result = await a.transport.send(
        envelope,
        const PeerRef(transportAddress: 'B'),
      );
      expect(result, equals(const SendAccepted()));
      expect(await received.future, equals(envelope));

      await subscription.cancel();
      await a.transport.dispose();
      await b.transport.dispose();
    });

    test('B offline: A deposita y B recupera al reconectar (pull)', () async {
      final a = node('A');
      final b = node('B');
      await a.transport.start();
      // B todavía no arrancó.
      final envelope = _envelope(to: 'B');
      expect(
        await a.transport.send(envelope, const PeerRef(transportAddress: 'B')),
        equals(const SendAccepted()),
      );

      await b.transport.start();
      final pending = await b.client.fetch();
      expect(pending, equals(<Envelope>[envelope]));

      await a.transport.dispose();
      await b.transport.dispose();
    });

    test('el relay es ciego: custodia el sobre sin transformarlo', () async {
      final a = node('A');
      await a.transport.start();
      final envelope = _envelope(to: 'B', payload: 'ciphertext-opaco');
      await a.transport.send(envelope, const PeerRef(transportAddress: 'B'));

      expect(relay.stored, hasLength(1));
      expect(relay.stored.single, equals(envelope));
      expect(relay.stored.single.ciphertext, equals(envelope.ciphertext));

      await a.transport.dispose();
    });

    test('expone el hint del remitente como TransportLink', () async {
      final a = node('A');
      final b = node('B');
      await a.transport.start();
      await b.transport.start();

      final link = Completer<TransportLink>();
      final subscription = a.transport.links.listen(link.complete);

      await b.transport.send(
        _envelope(to: 'A', from: 'B', id: 'env-b'),
        const PeerRef(transportAddress: 'A'),
      );
      expect((await link.future).peer.transportAddress, 'B');

      await subscription.cancel();
      await a.transport.dispose();
      await b.transport.dispose();
    });
  });

  group('Relay — dedup, TTL y ack (T9/T10/T7)', () {
    test('depositar dos veces el mismo envelopeId no duplica (T9)', () async {
      final a = node('A');
      await a.transport.start();
      final envelope = _envelope(to: 'B', id: 'env-dup');
      await a.transport.send(envelope, const PeerRef(transportAddress: 'B'));
      await a.transport.send(envelope, const PeerRef(transportAddress: 'B'));

      expect(relay.stored, hasLength(1));
      await a.transport.dispose();
    });

    test('un sobre expirado se rechaza y no se custodia (T10)', () async {
      final a = node('A');
      await a.transport.start();
      final expired = _envelope(
        to: 'B',
        createdAt: clock.now().subtract(const Duration(hours: 2)),
      );
      final result = await a.transport.send(
        expired,
        const PeerRef(transportAddress: 'B'),
      );
      expect(result, isA<SendRejected>());
      expect(relay.stored, isEmpty);
      await a.transport.dispose();
    });

    test('ack borra el sobre del buzón (T7)', () async {
      final a = node('A');
      final b = node('B');
      await a.transport.start();
      await b.transport.start();
      final envelope = _envelope(to: 'B', id: 'env-ack');
      await a.transport.send(envelope, const PeerRef(transportAddress: 'B'));

      expect(await b.client.fetch(), hasLength(1));
      await b.client.ack(const EnvelopeId('env-ack'));
      expect(await b.client.fetch(), isEmpty);
      expect(relay.stored, isEmpty);

      await a.transport.dispose();
      await b.transport.dispose();
    });

    test('prune elimina sobres caducados', () async {
      final a = node('A');
      await a.transport.start();
      await a.transport.send(
        _envelope(to: 'B', id: 'env-1'),
        const PeerRef(transportAddress: 'B'),
      );
      expect(relay.stored, hasLength(1));

      clock.advance(const Duration(hours: 2));
      relay.prune();
      expect(relay.stored, isEmpty);

      await a.transport.dispose();
    });
  });
}
