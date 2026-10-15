import 'dart:async';
import 'dart:typed_data';

import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/peer_ref.dart';
import 'package:qbola/domain/models/received_envelope.dart';
import 'package:qbola/domain/models/transport.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/transport/loopback_transport.dart';
import 'package:test/test.dart';

Envelope _envelope({
  required String to,
  String payload = 'payload',
}) => Envelope(
  version: 1,
  id: EnvelopeId('env-$to'),
  recipientHint: EnvelopeHint(to),
  senderHint: EnvelopeHint('sender-$to'),
  createdAt: DateTime.utc(2026, 1, 1),
  ttl: const Duration(hours: 1),
  hopLimit: 8,
  ciphertext: Uint8List.fromList(payload.codeUnits),
);

void main() {
  group('LoopbackTransport', () {
    test('start registra el nodo y stop lo desregistra', () async {
      final network = LoopbackNetwork();
      final transport = LoopbackTransport(
        address: const IdentityId('A'),
        network: network,
      );

      expect(transport.isRunning, isFalse);
      await transport.start();
      expect(transport.isRunning, isTrue);
      await transport.stop();
      expect(transport.isRunning, isFalse);

      await transport.dispose();
    });

    test('A entrega a B a través de la red loopback', () async {
      final network = LoopbackNetwork();
      final a = LoopbackTransport(address: const IdentityId('A'), network: network);
      final b = LoopbackTransport(address: const IdentityId('B'), network: network);

      await a.start();
      await b.start();

      final received = Completer<Envelope>();
      final subscription = b.incoming.listen(
        (ReceivedEnvelope r) => received.complete(r.envelope),
      );

      final envelope = _envelope(to: 'B');
      final result = await a.send(
        envelope,
        const PeerRef(transportAddress: 'B'),
      );

      expect(result, equals(const SendAccepted()));
      expect(await received.future, equals(envelope));

      await subscription.cancel();
      await a.dispose();
      await b.dispose();
    });

    test('enviar a un peer inexistente devuelve SendUnreachable', () async {
      final network = LoopbackNetwork();
      final a = LoopbackTransport(address: const IdentityId('A'), network: network);
      await a.start();

      final result = await a.send(
        _envelope(to: 'nadie'),
        const PeerRef(transportAddress: 'nadie'),
      );

      expect(result, equals(const SendUnreachable()));
      await a.dispose();
    });

    test('enviar antes de start devuelve SendUnreachable', () async {
      final transport = LoopbackTransport(
        address: const IdentityId('A'),
        network: LoopbackNetwork(),
      );

      final result = await transport.send(
        _envelope(to: 'A'),
        const PeerRef(transportAddress: 'A'),
      );

      expect(result, equals(const SendUnreachable()));
      await transport.dispose();
    });

    test('rechaza envelopes que exceden el tamaño máximo', () async {
      final network = LoopbackNetwork();
      final transport = LoopbackTransport(
        address: const IdentityId('A'),
        network: network,
        maxEnvelopeSizeBytes: 2,
      );
      await transport.start();

      final result = await transport.send(
        _envelope(to: 'A', payload: 'demasiado grande'),
        const PeerRef(transportAddress: 'A'),
      );

      expect(result, isA<SendRejected>());
      await transport.dispose();
    });

    test('una dirección duplicada no puede registrarse dos veces', () async {
      final network = LoopbackNetwork();
      final first = LoopbackTransport(
        address: const IdentityId('A'),
        network: network,
      );
      final second = LoopbackTransport(
        address: const IdentityId('A'),
        network: network,
      );

      await first.start();
      await expectLater(second.start(), throwsStateError);

      await first.dispose();
    });

    test('tras stop el nodo deja de ser alcanzable', () async {
      final network = LoopbackNetwork();
      final a = LoopbackTransport(address: const IdentityId('A'), network: network);
      final b = LoopbackTransport(address: const IdentityId('B'), network: network);

      await a.start();
      await b.start();
      await b.stop();

      final result = await a.send(
        _envelope(to: 'B'),
        const PeerRef(transportAddress: 'B'),
      );

      expect(result, equals(const SendUnreachable()));

      await a.dispose();
      await b.dispose();
    });
  });
}
