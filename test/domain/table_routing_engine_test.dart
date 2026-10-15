// C9.10 · Selección de ruta por tabla (hint → nextHop) con expiración.

import 'dart:typed_data';

import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/peer_ref.dart';
import 'package:qbola/domain/models/routing.dart';
import 'package:qbola/domain/models/transport.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/domain/routing/table_routing_engine.dart';
import 'package:test/test.dart';

const PeerRef _next = PeerRef(transportAddress: '10.0.0.5:5555');

Envelope _env(String to) => Envelope(
  version: 1,
  id: const EnvelopeId('e'),
  recipientHint: EnvelopeHint(to),
  senderHint: EnvelopeHint('A'),
  createdAt: DateTime.utc(2026, 1, 1, 12),
  ttl: const Duration(hours: 1),
  hopLimit: 8,
  ciphertext: Uint8List.fromList(<int>[1, 2, 3]),
);

void main() {
  late FakeClock clock;

  setUp(() => clock = FakeClock(DateTime.utc(2026, 1, 1, 12)));

  test('sin ruta → RouteUnreachable', () async {
    final r = TableRoutingEngine(clock: clock);
    expect(await r.route(_env('hintB')), isA<RouteUnreachable>());
  });

  test('tras learn, route devuelve RouteDirect con el nextHop', () async {
    final r = TableRoutingEngine(clock: clock);
    r.learn(
      recipientHint: EnvelopeHint('hintB'),
      peerId: const IdentityId('qbl1:b'),
      nextHop: _next,
      transport: TransportKind.localNet,
    );

    final RouteDecision decision = await r.route(_env('hintB'));
    expect(decision, isA<RouteDirect>());
    expect((decision as RouteDirect).peer, _next);
  });

  test('una ruta caducada → RouteUnreachable y se poda', () async {
    final r = TableRoutingEngine(
      clock: clock,
      defaultTtl: const Duration(minutes: 5),
    );
    r.learn(
      recipientHint: EnvelopeHint('hintB'),
      peerId: const IdentityId('qbl1:b'),
      nextHop: _next,
      transport: TransportKind.localNet,
    );

    clock.advance(const Duration(minutes: 6));
    expect(await r.route(_env('hintB')), isA<RouteUnreachable>());
    expect(r.length, 0);
  });

  test('observeLink refresca la ruta viva', () async {
    final r = TableRoutingEngine(
      clock: clock,
      defaultTtl: const Duration(minutes: 5),
    );
    r.learn(
      recipientHint: EnvelopeHint('hintB'),
      peerId: const IdentityId('qbl1:b'),
      nextHop: _next,
      transport: TransportKind.localNet,
    );

    clock.advance(const Duration(minutes: 4));
    await r.observeLink(
      TransportLink(
        peer: _next,
        transport: TransportKind.localNet,
        lastSeen: clock.now(),
      ),
    );
    // 8 min desde el learn, pero solo 4 desde el refresco: sigue viva.
    clock.advance(const Duration(minutes: 4));
    expect(await r.route(_env('hintB')), isA<RouteDirect>());
  });

  test('observeLink de un peer sin ruta no crea entradas', () async {
    final r = TableRoutingEngine(clock: clock);
    await r.observeLink(
      TransportLink(
        peer: _next,
        transport: TransportKind.localNet,
        lastSeen: clock.now(),
      ),
    );
    expect(r.length, 0);
  });
}
