// C9.10 · Anti-duplicados del mesh (mismo sobre por varios caminos).

import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/services/mesh_dedup.dart';
import 'package:test/test.dart';

void main() {
  late FakeClock clock;

  setUp(() => clock = FakeClock(DateTime.utc(2026, 1, 1, 12)));

  test('markSeen es true la primera vez y false después', () {
    final d = MeshDedup(clock: clock);
    expect(d.markSeen(const EnvelopeId('env-1')), isTrue);
    expect(d.markSeen(const EnvelopeId('env-1')), isFalse);
    expect(d.hasSeen(const EnvelopeId('env-1')), isTrue);
  });

  test('hasSeen es false para un id nuevo', () {
    final d = MeshDedup(clock: clock);
    expect(d.hasSeen(const EnvelopeId('env-x')), isFalse);
  });

  test('una entrada caduca tras la retención', () {
    final d = MeshDedup(
      clock: clock,
      retention: const Duration(minutes: 10),
    );
    d.markSeen(const EnvelopeId('env-1'));
    clock.advance(const Duration(minutes: 11));
    expect(d.hasSeen(const EnvelopeId('env-1')), isFalse);
    expect(d.length, 0);
  });

  test('acota el número de entradas descartando las más antiguas', () {
    final d = MeshDedup(clock: clock, maxEntries: 2);
    d.markSeen(const EnvelopeId('a'));
    clock.advance(const Duration(seconds: 1));
    d.markSeen(const EnvelopeId('b'));
    clock.advance(const Duration(seconds: 1));
    d.markSeen(const EnvelopeId('c'));

    expect(d.length, 2);
    expect(d.hasSeen(const EnvelopeId('a')), isFalse);
    expect(d.hasSeen(const EnvelopeId('b')), isTrue);
    expect(d.hasSeen(const EnvelopeId('c')), isTrue);
  });

  test('clear vacía el registro', () {
    final d = MeshDedup(clock: clock);
    d.markSeen(const EnvelopeId('a'));
    d.clear();
    expect(d.length, 0);
  });

  test('forget libera una reserva de reenvío (C9.19)', () {
    final d = MeshDedup(clock: clock);
    expect(d.markSeen(const EnvelopeId('env-1')), isTrue);
    d.forget(const EnvelopeId('env-1'));
    expect(d.hasSeen(const EnvelopeId('env-1')), isFalse);
    // Tras liberar, vuelve a poder reservarse (reintento seguro).
    expect(d.markSeen(const EnvelopeId('env-1')), isTrue);
  });
}
