import 'dart:ui' show Color;

import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:qbola/core/logging/startup_trace.dart';
import 'package:qbola/domain/call/call_notification_action.dart';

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

  /// Futuro de creación de los **canales** Android (idempotente).
  ///
  /// Crearlos cuesta ~150 ms de trabajo en el hilo de plataforma y **no** hacen
  /// falta para el primer frame, así que [initialize] ya no los espera: se lanzan
  /// con [warmUpChannels] justo después de `runApp` (o en el primer aviso, lo que
  /// ocurra antes). Así no compiten con el resto del arranque.
  static Future<void> _channelsReady = Future<void>.value();
  static bool _channelsStarted = false;

  final FlutterLocalNotificationsPlugin _plugin;

  static const String _channelId = 'qbola_messages';

  /// **Icono pequeño** (small icon) de las notificaciones en Android.
  ///
  /// Debe ser un recurso **drawable monocromo** con fondo transparente: el
  /// plugin lo resuelve con `Resources.getIdentifier(name, "drawable", pkg)`,
  /// por lo que un `mipmap` (y menos aún un icono adaptativo) **no** vale.
  /// Se genera desde el monograma de marca con
  /// `dart run tool/generate_brand_assets.dart`.
  static const String androidNotificationIcon = 'ic_stat_qbola';

  /// Enrutador de las acciones Aceptar/Rechazar de la notificación de llamada.
  ///
  /// El shell registra en él el controlador de llamadas (FASE 2). Vive aquí,
  /// junto a la notificación, para que la acción llegue aunque la pantalla de
  /// llamada no esté montada y aunque el proceso se haya reabierto en frío.
  static final CallActionRouter callActions = CallActionRouter();

  /// Canal Android del aviso **push** (app cerrada). Debe coincidir con el
  /// `channel_id` que envía la Edge Function `relay-push`.
  static const String pushChannelId = 'qbola_push';

  /// Canal Android de **llamada entrante** (C8.3a). Debe coincidir con el
  /// `channel_id` que envía `relay-push` para los avisos `kind='call'`: suena con
  /// el tono propio de Qbolá y vibra.
  static const String incomingCallChannelId = 'qbola_incoming_call';

  /// Tono propio de Qbolá como recurso nativo (`res/raw/qbola_ringtone.mp3`).
  static const String ringtoneRawResource = 'qbola_ringtone';

  /// Id **fijo** de la notificación de llamada entrante (C8.3b): una sola a la
  /// vez; una segunda llamada reemplaza el aviso en lugar de apilar otro.
  static const int incomingCallNotificationId = 4022;

  /// Acciones de la notificación de llamada entrante (C8.3b).
  ///
  /// Los identificadores viven en el dominio ([kCallAcceptActionId] /
  /// [kCallRejectActionId]) para que la traducción acción→efecto tenga una sola
  /// fuente de verdad y sea comprobable sin plataforma.
  static const String incomingCallAcceptAction = kCallAcceptActionId;
  static const String incomingCallRejectAction = kCallRejectActionId;

  /// Detalles Android del aviso, con [count] como número del globo del icono.
  static AndroidNotificationDetails _androidDetails(int count) =>
      AndroidNotificationDetails(
        _channelId,
        'Mensajes',
        channelDescription: 'Avisos de mensajes nuevos',
        // Icono pequeño monocromo (drawable): sin esto Android no pinta el
        // logo (el launcher es un icono adaptativo y no sirve como silueta).
        icon: androidNotificationIcon,
        importance: Importance.max,
        priority: Priority.high,
        // El sonido lo reproduce la app (Ajustes → Notificaciones → Sonido).
        playSound: false,
        enableVibration: true,
        category: AndroidNotificationCategory.message,
        // Número que el lanzador pinta sobre el icono de la app.
        number: count,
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
      await StartupTrace.measure(
        '  notif: plugin.initialize',
        () => plugin.initialize(
          settings: const InitializationSettings(
            // Icono pequeño: `drawable` monocromo (no el launcher adaptativo).
            android: AndroidInitializationSettings(androidNotificationIcon),
            // Los permisos se piden explícitamente en [requestPermission].
            iOS: DarwinInitializationSettings(
              requestAlertPermission: false,
              requestBadgePermission: false,
              requestSoundPermission: false,
            ),
          ),
          // FASE 2: sin este callback, pulsar Aceptar/Rechazar solo abría la app.
          onDidReceiveNotificationResponse: _handleNotificationResponse,
        ),
      );
      final AppNotifications notifications = AppNotifications._(plugin);
      _instance = notifications;
      // Los canales Android (~150 ms de trabajo en el hilo de plataforma) **no**
      // bloquean el primer frame: se lanzan con [warmUpChannels] justo después de
      // `runApp`. El isolate de segundo plano los crea por su cuenta en
      // [showIncomingCall].
      // Arranque en frío desde la notificación: la acción de lanzamiento no pasa
      // por el callback, hay que recuperarla del Intent de la activity. Esto sí
      // se espera: es inmediato y decide si la app arranca aceptando una llamada.
      await StartupTrace.measure(
        '  notif: launch details',
        () => _captureLaunchAction(plugin),
      );
      return notifications;
    } catch (_) {
      return null;
    }
  }

  /// Crea los canales Android en segundo plano (idempotente).
  ///
  /// Se llama justo después de `runApp`: así existen antes del primer aviso o
  /// push (el canal debe estar creado para que el aviso suene con la importancia
  /// y el tono correctos), pero **fuera** del camino crítico del primer frame.
  /// [showMessage] también lo asegura por si el aviso llega antes.
  static void warmUpChannels() {
    if (_channelsStarted) {
      return;
    }
    _channelsStarted = true;
    final AppNotifications? instance = _instance;
    if (instance == null) {
      return;
    }
    _channelsReady = StartupTrace.measure(
      '  notif: canales (2º plano)',
      () => _ensureChannels(instance._plugin),
    ).catchError((Object _) {});
  }

  /// Recupera la acción con la que se lanzó la app (proceso terminado).
  static Future<void> _captureLaunchAction(
    FlutterLocalNotificationsPlugin plugin,
  ) async {
    try {
      final NotificationAppLaunchDetails? details = await plugin
          .getNotificationAppLaunchDetails();
      final NotificationResponse? response = details?.notificationResponse;
      if (details?.didNotificationLaunchApp == true && response != null) {
        _handleNotificationResponse(response);
      }
    } catch (_) {
      // Best-effort: sin detalles, la acción simplemente no se recupera.
    }
  }

  /// Traduce una respuesta de notificación de llamada en una acción del dominio.
  static void _handleNotificationResponse(NotificationResponse response) {
    final CallNotificationAction? action = callNotificationActionFromId(
      response.actionId,
    );
    if (action != null) {
      callActions.submit(action);
    }
  }

  /// Crea los canales Android (idempotente). Se invoca al arrancar la app y
  /// también desde el isolate de segundo plano antes de mostrar la llamada.
  static Future<void> _ensureChannels(
    FlutterLocalNotificationsPlugin plugin,
  ) async {
    final AndroidFlutterLocalNotificationsPlugin? android = plugin
        .resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin
        >();
    if (android == null) {
      return;
    }
    // Canal del aviso **push** (app cerrada). Se crea acá, al arrancar, para
    // que exista antes de que llegue el primer push: con sonido, porque con
    // la app cerrada no hay quien reproduzca el de la app.
    await android.createNotificationChannel(
      const AndroidNotificationChannel(
        pushChannelId,
        'Mensajes (en segundo plano)',
        description: 'Avisos de mensajes con la app cerrada',
        importance: Importance.max,
        playSound: true,
      ),
    );
    // Canal de **llamada entrante** (C8.3a): suena con el **tono propio de
    // Qbolá** y vibra, para que una llamada con la app cerrada se note como
    // llamada y no como un aviso cualquiera. El sonido es un recurso nativo
    // (`res/raw/qbola_ringtone.mp3`), porque el sistema lo reproduce sin la app.
    await android.createNotificationChannel(
      const AndroidNotificationChannel(
        incomingCallChannelId,
        'Llamadas entrantes',
        description: 'Llamada entrante (suena aunque la app esté cerrada)',
        importance: Importance.max,
        playSound: true,
        sound: RawResourceAndroidNotificationSound(ringtoneRawResource),
        enableVibration: true,
      ),
    );
  }

  /// Color de la acción **Aceptar** (verde turquesa) de la notificación.
  static const Color callAcceptColor = Color(0xFF24B8B0);

  /// Color de la acción **Rechazar/Colgar** (rojo coral) de la notificación.
  static const Color callRejectColor = Color(0xFFE66D57);

  /// Muestra la **notificación de llamada entrante** (C8.3b).
  ///
  /// Es la que permite **sonar y aceptar** con la app cerrada: se arma desde el
  /// isolate de segundo plano (cuando llega el aviso *data-only* de una llamada)
  /// y trae la pantalla de llamada al frente con un *full-screen intent*, además
  /// de los botones **Aceptar** (verde) y **Rechazar** (rojo). Usa el tono y la
  /// vibración del canal [incomingCallChannelId].
  ///
  /// El push es **ciego** (no conoce al remitente), así que esta primera versión
  /// es genérica. Cuando el proceso está vivo, el isolate principal llama a
  /// [updateIncomingCall] con el nombre real en cuanto identifica el contacto.
  ///
  /// Es `static` y crea su **propio** plugin para poder invocarse desde el
  /// isolate de segundo plano, donde no existe [instance].
  static Future<void> showIncomingCall() => _showIncomingCall();

  /// **Actualiza** la notificación de llamada entrante con el nombre de quien
  /// llama (y los colores), usando el mismo id: no apila un aviso nuevo ni
  /// vuelve a sonar ([onlyAlertOnce]).
  static Future<void> updateIncomingCall({required String alias}) =>
      _showIncomingCall(alias: alias);

  static Future<void> _showIncomingCall({String? alias}) async {
    try {
      final FlutterLocalNotificationsPlugin plugin =
          FlutterLocalNotificationsPlugin();
      await plugin.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings(androidNotificationIcon),
          iOS: DarwinInitializationSettings(),
        ),
      );
      await _ensureChannels(plugin);
      final String name = alias?.trim() ?? '';
      await plugin.show(
        id: incomingCallNotificationId,
        title: name.isEmpty ? 'Qbolá' : name,
        body: name.isEmpty ? 'Llamada entrante' : 'Llamada de voz entrante',
        notificationDetails: NotificationDetails(
          android: AndroidNotificationDetails(
            incomingCallChannelId,
            'Llamadas entrantes',
            channelDescription: 'Llamada entrante (suena aunque la app esté '
                'cerrada)',
            // Icono pequeño monocromo de Qbolá (drawable del monograma).
            icon: androidNotificationIcon,
            // Acento del aviso (tiñe el icono y el nombre de la app).
            color: callAcceptColor,
            importance: Importance.max,
            priority: Priority.max,
            playSound: true,
            sound: const RawResourceAndroidNotificationSound(
              ringtoneRawResource,
            ),
            enableVibration: true,
            category: AndroidNotificationCategory.call,
            // Suena una sola vez: al actualizar el nombre no vuelve a alertar.
            onlyAlertOnce: true,
            // Persistente mientras suena; el intent de pantalla completa trae
            // la pantalla de llamada al frente (incluso bloqueado) y se cierra
            // sola si nadie contesta.
            ongoing: true,
            autoCancel: false,
            fullScreenIntent: true,
            timeoutAfter: 60000,
            actions: const <AndroidNotificationAction>[
              AndroidNotificationAction(
                incomingCallAcceptAction,
                'Aceptar',
                showsUserInterface: true,
                // Verde (Android 12+ colorea el texto de la acción).
                titleColor: callAcceptColor,
              ),
              AndroidNotificationAction(
                incomingCallRejectAction,
                'Rechazar',
                showsUserInterface: true,
                // Rojo.
                titleColor: callRejectColor,
              ),
            ],
          ),
          iOS: _darwinDetails,
        ),
      );
    } catch (_) {
      // Best-effort: nunca rompe la recepción del aviso.
    }
  }

  /// Retira la notificación de llamada entrante (ya se abrió la pantalla de
  /// llamada, la llamada terminó o se rechazó).
  static Future<void> cancelIncomingCall() async {
    try {
      // Se usa el singleton del plugin (no depende de que [initialize] haya
      // guardado [instance]): la notificación puede haberse creado desde el
      // isolate de segundo plano.
      await FlutterLocalNotificationsPlugin().cancel(
        id: incomingCallNotificationId,
      );
    } catch (_) {
      // Best-effort.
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

  /// Muestra (o **actualiza**) el aviso de la conversación con [contactId].
  ///
  /// Se usa un **id estable por contacto**: los mensajes de un mismo chat
  /// actualizan su aviso en lugar de apilar uno nuevo. Así [count] se refleja en
  /// el globo del icono, y al leer el chat el aviso se puede retirar y el globo
  /// vuelve a cero ([cancelConversation]).
  Future<void> showMessage({
    required String contactId,
    required String title,
    required int count,
  }) async {
    try {
      // Los canales se crean en segundo plano tras el arranque; si el aviso llega
      // antes, se lanzan ahora y se esperan (ver [warmUpChannels]).
      warmUpChannels();
      await _channelsReady;
      await _plugin.show(
        id: _idFor(contactId),
        title: title,
        body: count > 1 ? '$count mensajes nuevos' : 'Nuevo mensaje',
        notificationDetails: NotificationDetails(
          android: _androidDetails(count),
          iOS: _darwinDetails,
        ),
        payload: contactId,
      );
    } catch (_) {
      // Best-effort: nunca rompe la recepción del mensaje.
    }
  }

  /// Retira el aviso de la conversación con [contactId] (se abrió y se leyó).
  Future<void> cancelConversation(String contactId) async {
    try {
      await _plugin.cancel(id: _idFor(contactId));
    } catch (_) {
      // Best-effort: un aviso que no se puede quitar no debe romper nada.
    }
  }

  /// Id de notificación **estable** por conversación.
  static int _idFor(String contactId) => contactId.hashCode & 0x7fffffff;
}
