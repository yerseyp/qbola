import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/widgets.dart';
import 'package:qbola/app/notifications.dart';

/// Manejador de avisos *data-only* con la app **cerrada o en segundo plano**
/// (C8.3b).
///
/// FCM lo ejecuta en un **isolate propio**, sin estado de la app: aquí solo se
/// arma la notificación de llamada entrante (pantalla completa + Aceptar/
/// Rechazar, con el tono de Qbolá), que es lo que hace que una llamada **suene
/// y se pueda aceptar** sin abrir Qbolá. Debe ser de nivel superior y llevar
/// `@pragma('vm:entry-point')`.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  WidgetsFlutterBinding.ensureInitialized();
  if (message.data['type'] != 'call') {
    return;
  }
  await AppNotifications.showIncomingCall();
}

/// Avisos **push** (Firebase Cloud Messaging) de Qbolá.
///
/// Sirven para que un mensaje se note **con la app cerrada**: sin un proceso
/// vivo no hay nada consultando el buzón, así que el relay avisa y el sistema
/// muestra el aviso. El push es **ciego**: viaja solo un texto genérico, nunca
/// el contenido ni el remitente.
///
/// Todo es *best-effort*: si no está `google-services.json`, si Firebase no
/// arranca o si no hay red, la app funciona igual (los mensajes se reciben al
/// abrirla, como hasta ahora).
final class PushNotifications {
  PushNotifications._();

  static bool _ready = false;

  /// Arranca Firebase y pide permiso de notificaciones.
  ///
  /// Devuelve `false` si el push no está disponible en este build.
  static Future<bool> initialize() async {
    try {
      await Firebase.initializeApp();
      // C8.3b: registra el manejador de segundo plano **antes** de `runApp`,
      // para que una llamada despierte a la app con el teléfono cerrado.
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
      _ready = true;
    } catch (error) {
      // Sin `google-services.json` (o sin plataforma soportada) no hay push.
      debugPrint('Avisos push no disponibles: $error');
      _ready = false;
      return false;
    }
    try {
      // Android 13+ / iOS: permiso explícito para mostrar notificaciones.
      await FirebaseMessaging.instance.requestPermission();
    } catch (_) {
      // Sin permiso no se muestran avisos, pero la app sigue funcionando.
    }
    return true;
  }

  /// Token de registro de este dispositivo, o `null` si no hay push.
  static Future<String?> token() async {
    if (!_ready) {
      return null;
    }
    try {
      return await FirebaseMessaging.instance.getToken();
    } catch (_) {
      return null;
    }
  }

  /// Token renovado por Firebase (hay que volver a registrarlo en el relay).
  static Stream<String> get onTokenRefresh => _ready
      ? FirebaseMessaging.instance.onTokenRefresh
      : const Stream<String>.empty();
}
