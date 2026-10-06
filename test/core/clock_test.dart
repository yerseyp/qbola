import 'package:qbola/core/clock/clock.dart';
import 'package:test/test.dart';

void main() {
  group('Clock', () {
    test('SystemClock devuelve una hora coherente con el reloj real', () {
      final before = DateTime.now();
      final now = const SystemClock().now();
      final after = DateTime.now();
      expect(now.isBefore(before), isFalse);
      expect(now.isAfter(after), isFalse);
    });

    test('FakeClock es determinista y se controla manualmente', () {
      final clock = FakeClock(DateTime.utc(2026, 1, 1));

      expect(clock.now(), DateTime.utc(2026, 1, 1));

      clock.advance(const Duration(minutes: 5));
      expect(clock.now(), DateTime.utc(2026, 1, 1, 0, 5));

      clock.set(DateTime.utc(2030, 6, 1));
      expect(clock.now(), DateTime.utc(2030, 6, 1));
    });
  });
}
