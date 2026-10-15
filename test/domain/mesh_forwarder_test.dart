// C9.9 · Multi-hop: conteo de saltos fuera del sobre y decisor de reenvío.

import 'dart:typed_data';

import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/mesh_hop.dart';
import 'package:qbola/domain/models/peer_ref.dart';
import 'package:qbola/domain/models/transport.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/domain/services/mesh_dedup.dart';
import 'package:qbola/domain/services/mesh_forwarder.dart';
import 'package:test/test.dart';

final EnvelopeHint _hintB = EnvelopeHint('B');
final EnvelopeHint _hintZ = EnvelopeHint('Z');

Envelope _envelope({
  String to = 'B',
  DateTime? createdAt,
  Duration ttl = const Duration(hours: 1),
}) => Envelope(
  version: 1,
  id: const EnvelopeId('env-1'),
  recipientHint: EnvelopeHint(to),
  senderHint: EnvelopeHint('A'),
  createdAt: createdAt ?? DateTime.utc(2026, 1, 1, 12),
  ttl: ttl,
  hopLimit: 8,
  ciphertext: Uint8List.fromList(<int>[1, 2, 3]),
);

void main() {
  group('MeshHop', () {
    test('origin arranca sin saltos y puede reenviar', () {
      expect(MeshHop.origin.hopCount, 0);
      expect(MeshHop.origin.canForward, isTrue);
    });

    test('forwarded incrementa el conteo', () {
      expect(MeshHop.origin.forwarded.hopCount, 1);
      expect(MeshHop.origin.forwarded.forwarded.hopCount, 2);
    });

    test('forwarded en el límite lanza', () {
      const MeshHop atLimit = MeshHop(hopCount: 8, maxHops: 8);
      expect(atLimit.canForward, isFalse);
      expect(() => atLimit.forwarded, throwsStateError);
    });
  });

  group('MeshForwarder', () {
    late FakeClock clock;

    setUp(() => clock = FakeClock(DateTime.utc(2026, 1, 1, 12)));

    test('un sobre para mí no se reenvía', () async {
      var forwarded = false;
      final f = MeshForwarder(
        clock: clock,
        ownHint: _hintB,
        resolveNextHop: (_) => const PeerRef(transportAddress: 'x'),
        forward: (_, _, _) async {
          forwarded = true;
          return const SendAccepted();
        },
      );
      final outcome = await f.handle(_envelope(to: 'B'), MeshHop.origin);
      expect(outcome, MeshForwardOutcome.addressedToMe);
      expect(forwarded, isFalse);
    });

    test('un sobre expirado se descarta', () async {
      final f = MeshForwarder(
        clock: clock,
        ownHint: _hintZ,
        resolveNextHop: (_) => const PeerRef(transportAddress: 'x'),
        forward: (_, _, _) async => const SendAccepted(),
      );
      final outcome = await f.handle(
        _envelope(to: 'C', createdAt: DateTime.utc(2026, 1, 1, 10)),
        MeshHop.origin,
      );
      expect(outcome, MeshForwardOutcome.droppedExpired);
    });

    test('al alcanzar el límite de saltos se descarta (anti-bucle)', () async {
      var forwarded = false;
      final f = MeshForwarder(
        clock: clock,
        ownHint: _hintZ,
        resolveNextHop: (_) => const PeerRef(transportAddress: 'x'),
        forward: (_, _, _) async {
          forwarded = true;
          return const SendAccepted();
        },
      );
      final outcome = await f.handle(
        _envelope(to: 'C'),
        const MeshHop(hopCount: 8, maxHops: 8),
      );
      expect(outcome, MeshForwardOutcome.droppedHopLimit);
      expect(forwarded, isFalse);
    });

    test('sin siguiente salto devuelve noRoute', () async {
      final f = MeshForwarder(
        clock: clock,
        ownHint: _hintZ,
        resolveNextHop: (_) => null,
        forward: (_, _, _) async => const SendAccepted(),
      );
      expect(
        await f.handle(_envelope(to: 'C'), MeshHop.origin),
        MeshForwardOutcome.noRoute,
      );
    });

    test('reenvía al siguiente salto con un salto más', () async {
      const PeerRef next = PeerRef(transportAddress: '10.0.0.5:5555');
      MeshHop? usedHop;
      PeerRef? usedPeer;
      final f = MeshForwarder(
        clock: clock,
        ownHint: _hintZ,
        resolveNextHop: (_) => next,
        forward: (_, PeerRef peer, MeshHop hop) async {
          usedPeer = peer;
          usedHop = hop;
          return const SendAccepted();
        },
      );
      final outcome = await f.handle(
        _envelope(to: 'C'),
        const MeshHop(hopCount: 1, maxHops: 8),
      );
      expect(outcome, MeshForwardOutcome.forwarded);
      expect(usedPeer, next);
      expect(usedHop, const MeshHop(hopCount: 2, maxHops: 8));
    });

    test('si el reenvío no alcanza, devuelve noRoute', () async {
      final f = MeshForwarder(
        clock: clock,
        ownHint: _hintZ,
        resolveNextHop: (_) => const PeerRef(transportAddress: 'x'),
        forward: (_, _, _) async => const SendUnreachable(),
      );
      expect(
        await f.handle(_envelope(to: 'C'), MeshHop.origin),
        MeshForwardOutcome.noRoute,
      );
    });

    test('con dedup, un sobre repetido se descarta', () async {
      var forwarded = 0;
      final dedup = MeshDedup(clock: clock);
      final f = MeshForwarder(
        clock: clock,
        ownHint: _hintZ,
        resolveNextHop: (_) => const PeerRef(transportAddress: 'x'),
        forward: (_, _, _) async {
          forwarded++;
          return const SendAccepted();
        },
        dedup: dedup,
      );

      expect(
        await f.handle(_envelope(to: 'C'), MeshHop.origin),
        MeshForwardOutcome.forwarded,
      );
      expect(
        await f.handle(_envelope(to: 'C'), MeshHop.origin),
        MeshForwardOutcome.droppedDuplicate,
      );
      expect(forwarded, 1);
    });
  });
}
