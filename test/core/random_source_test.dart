import 'package:qbola/core/random/random_source.dart';
import 'package:test/test.dart';

void main() {
  group('RandomSource', () {
    test('FakeRandomSource es determinista con la misma semilla', () {
      final a = FakeRandomSource(seed: 42).bytes(16);
      final b = FakeRandomSource(seed: 42).bytes(16);
      expect(a, equals(b));
    });

    test('devuelve exactamente la longitud solicitada', () {
      expect(FakeRandomSource().bytes(32).length, 32);
      expect(FakeRandomSource().bytes(0).length, 0);
    });

    test('semillas distintas producen secuencias distintas', () {
      final a = FakeRandomSource(seed: 1).bytes(16);
      final b = FakeRandomSource(seed: 2).bytes(16);
      expect(a, isNot(equals(b)));
    });

    test('es reproducible en llamadas sucesivas', () {
      final first = FakeRandomSource(seed: 7).bytes(8);

      final source = FakeRandomSource(seed: 7);
      expect(source.bytes(8), equals(first));
      expect(source.bytes(8), isNot(equals(first)));
    });
  });
}
