import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/domain/call/call_notification_action.dart';

/// Pruebas de la **FASE 2**: la pulsación de Aceptar/Rechazar en la notificación
/// de llamada debe llegar como una acción única al controlador, y una
/// notificación antigua no debe controlar una sesión nueva.
void main() {
  group('callNotificationActionFromId', () {
    test('mapea los identificadores de las acciones de llamada', () {
      expect(
        callNotificationActionFromId(kCallAcceptActionId),
        CallNotificationAction.accept,
      );
      expect(
        callNotificationActionFromId(kCallRejectActionId),
        CallNotificationAction.reject,
      );
    });

    test('descarta cualquier otro id (cuerpo del aviso, otras acciones)', () {
      expect(callNotificationActionFromId(null), isNull);
      expect(callNotificationActionFromId(''), isNull);
      expect(callNotificationActionFromId('qbola_messages'), isNull);
    });
  });

  group('CallActionRouter', () {
    late DateTime now;
    late CallActionRouter router;

    setUp(() {
      now = DateTime.utc(2026, 5, 1, 12);
      router = CallActionRouter(now: () => now);
    });

    test('con manejador, la acción se ejecuta exactamente una vez', () {
      final List<CallNotificationAction> seen = <CallNotificationAction>[];
      router.attachHandler(seen.add);

      router.submit(CallNotificationAction.accept);

      expect(seen, <CallNotificationAction>[CallNotificationAction.accept]);
      expect(router.hasPending, isFalse);
    });

    test('sin manejador queda pendiente y se ejecuta al registrar uno', () {
      router.submit(CallNotificationAction.reject);
      expect(router.hasPending, isTrue);

      final List<CallNotificationAction> seen = <CallNotificationAction>[];
      router.attachHandler(seen.add);

      expect(seen, <CallNotificationAction>[CallNotificationAction.reject]);
      expect(router.hasPending, isFalse);

      // No se repite al volver a registrar el manejador (una sola vez).
      final List<CallNotificationAction> again = <CallNotificationAction>[];
      router.attachHandler(again.add);
      expect(again, isEmpty);
    });

    test('una acción vieja NO se ejecuta (no controla una sesión nueva)', () {
      router.submit(CallNotificationAction.accept);
      now = now.add(kCallActionFreshness + const Duration(seconds: 1));

      final List<CallNotificationAction> seen = <CallNotificationAction>[];
      router.attachHandler(seen.add);

      expect(seen, isEmpty);
      expect(router.hasPending, isFalse);
    });

    test('una acción dentro de la ventana sí se consume', () {
      router.submit(CallNotificationAction.accept);
      now = now.add(kCallActionFreshness - const Duration(seconds: 1));

      expect(router.takePending(), CallNotificationAction.accept);
      expect(router.takePending(), isNull);
    });

    test('una acción vieja se descarta al consumirla', () {
      router.submit(CallNotificationAction.accept);
      now = now.add(kCallActionFreshness + const Duration(seconds: 1));

      expect(router.takePending(), isNull);
    });

    test('varios envíos sin manejador: gana el último', () {
      router.submit(CallNotificationAction.accept);
      router.submit(CallNotificationAction.reject);

      expect(router.takePending(), CallNotificationAction.reject);
    });

    test('sin acción pendiente no hay nada que consumir', () {
      expect(router.takePending(), isNull);
      expect(router.hasPending, isFalse);
    });

    test('el manejador puede retirarse', () {
      final List<CallNotificationAction> seen = <CallNotificationAction>[];
      router.attachHandler(seen.add);
      router.attachHandler(null);

      router.submit(CallNotificationAction.reject);

      expect(seen, isEmpty);
      expect(router.hasPending, isTrue);
    });
  });
}
