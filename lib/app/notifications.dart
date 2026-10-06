import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Notificaciones del sistema de Qbolá (aviso tipo *heads-up*).
///
/// Es un servicio de plataforma: se inicializa una vez al arrancar y se usa
/// desde el shell cuando llega un mensaje. El **sonido lo pone la app**
/// (`NotificationSound`, con su propio interruptor en Ajustes), así que el
/// canal va sin sonido para no duplicarlo.
final class AppNotifications {
  AppNotifications._(this._plugin);

  static AppNotifications? _instance;

  /// Instancia lista tras [initialize]; `null` si el arranque falló.
  static AppNotifications? get instance => _instance;

  final FlutterLocalNotificationsPlugin _plugin;

  static const String _channelId = 'qbola_messages';

  static const AndroidNotificationDetails _androidDetails =
      AndroidNotificationDetails(
        _channelId,
        'Mensajes',
        channelDescription: 'Avisos de mensajes nuevos',
        importance: Importance.max,
        priority: Priority.high,
        // El sonido lo reproduce la app (Ajustes → Notificaciones → Sonido).
        playSound: false,
        enableVibration: true,
        category: AndroidNotificationCategory.message,
      );

  static const DarwinNotificationDetails _darwinDetails =
      DarwinNotificationDetails(
        presentAlert: true,
        presentBanner: true,
        presentList: true,
        presentSound: false,
      );

  /// Inicializa el plugin y el canal. Best-effort: si falla, la app sigue
  /// funcionando sin avisos del sistema.
  static Future<AppNotifications?> initialize() async {
    try {
      final FlutterLocalNotificationsPlugin plugin =
          FlutterLocalNotificationsPlugin();
      await plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
          // Los permisos se piden explícitamente en [requestPermission].
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ),
      );
      final AppNotifications notifications = AppNotifications._(plugin);
      _instance = notifications;
      return notifications;
    } catch (_) {
      return null;
    }
  }

  /// Pide permiso para mostrar notificaciones (Android 13+ / iOS).
  ///
  /// En plataformas sin permiso explícito devuelve `true`.
  Future<bool> requestPermission() async {
    try {
      if (defaultTargetPlatform == TargetPlatform.android) {
        final bool? granted = await _plugin
            .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin
            >()
            ?.requestNotificationsPermission();
        return granted ?? true;
      }
      if (defaultTargetPlatform == TargetPlatform.iOS) {
        final bool? granted = await _plugin
            .resolvePlatformSpecificImplementation<
              IOSFlutterLocalNotificationsPlugin
            >()
            ?.requestPermissions(alert: true, badge: true, sound: false);
        return granted ?? true;
      }
    } catch (_) {
      // Sin permiso concedido: no se muestran avisos, pero la app sigue.
    }
    return true;
  }

  /// Muestra el aviso de un mensaje nuevo. [payload] identifica la conversación.
  Future<void> showMessage({
    required String title,
    required String body,
    String? payload,
  }) async {
    try {
      await _plugin.show(
        id: DateTime.now().microsecondsSinceEpoch.remainder(0x7fffffff),
        title: title,
        body: body,
        notificationDetails: const NotificationDetails(
          android: _androidDetails,
          iOS: _darwinDetails,
        ),
        payload: payload,
      );
    } catch (_) {
      // Best-effort: nunca rompe la recepción del mensaje.
    }
  }
}
