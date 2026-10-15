import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/domain/contact/contact_request_policy.dart';

void main() {
  final DateTime now = DateTime.utc(2026, 3, 10, 12);

  group('decideContactRequest', () {
    test('sin historial → permitido', () {
      expect(
        decideContactRequest(
          lastRequestToTarget: null,
          recentRequests: const <DateTime>[],
          now: now,
        ),
        ContactRequestDecision.allowed,
      );
    });

    test('dentro del cooldown → bloqueado por cooldown', () {
      expect(
        decideContactRequest(
          lastRequestToTarget: now.subtract(const Duration(hours: 1)),
          recentRequests: const <DateTime>[],
          now: now,
        ),
        ContactRequestDecision.cooldown,
      );
    });

    test('justo pasado el cooldown → permitido', () {
      expect(
        decideContactRequest(
          lastRequestToTarget: now.subtract(kContactRequestCooldown),
          recentRequests: const <DateTime>[],
          now: now,
        ),
        ContactRequestDecision.allowed,
      );
    });

    test('límite por ventana → rateLimited', () {
      final List<DateTime> recent = List<DateTime>.generate(
        kContactRequestMaxPerWindow,
        (int i) => now.subtract(Duration(minutes: i + 1)),
      );

      expect(
        decideContactRequest(
          lastRequestToTarget: null,
          recentRequests: recent,
          now: now,
        ),
        ContactRequestDecision.rateLimited,
      );
    });

    test('las solicitudes fuera de la ventana no cuentan', () {
      final List<DateTime> old = List<DateTime>.generate(
        kContactRequestMaxPerWindow + 5,
        (int i) =>
            now.subtract(kContactRequestWindow + Duration(hours: i + 1)),
      );

      expect(
        decideContactRequest(
          lastRequestToTarget: null,
          recentRequests: old,
          now: now,
        ),
        ContactRequestDecision.allowed,
      );
    });

    test('el cooldown gana al límite por ventana', () {
      final List<DateTime> recent = List<DateTime>.generate(
        kContactRequestMaxPerWindow,
        (int i) => now.subtract(Duration(minutes: i + 1)),
      );

      expect(
        decideContactRequest(
          lastRequestToTarget: now.subtract(const Duration(hours: 2)),
          recentRequests: recent,
          now: now,
        ),
        ContactRequestDecision.cooldown,
      );
    });
  });

  group('contactRequestCooldownRemaining', () {
    test('devuelve lo que falta', () {
      expect(
        contactRequestCooldownRemaining(
          lastRequestToTarget: now.subtract(const Duration(hours: 6)),
          now: now,
        ),
        const Duration(hours: 18),
      );
    });

    test('nunca es negativo', () {
      expect(
        contactRequestCooldownRemaining(
          lastRequestToTarget: now.subtract(const Duration(days: 3)),
          now: now,
        ),
        Duration.zero,
      );
    });
  });
}
