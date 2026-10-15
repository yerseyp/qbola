import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

/// Puerto del **servicio en primer plano** de la llamada (Fase C7.3).
///
/// Muestra la notificación persistente del sistema mientras la llamada vive y
/// reenvía las acciones que el usuario pulsa en ella. Es *best-effort*: donde no
/// hay soporte (iOS, escritorio, tests) la implementación es un no-op y la
/// llamada sigue igual.
abstract class CallForeground {
  /// Muestra o **actualiza** la notificación (idempotente: arranca el servicio
  /// la primera vez).
  ///
  /// [state] ya viene como texto listo para mostrar ("Llamando…", el cronómetro,
  /// …), porque el idioma y el formato son cosa de la app.
  Future<void> show({
    required String alias,
    required String state,
    required bool muted,
    required bool held,
  });

  /// Retira la notificación y detiene el servicio (idempotente).
  Future<void> stop();

  /// Acción de notificación de llamada (`accept`/`reject`) que quedó **pendiente**
  /// en el lado nativo cuando el proceso nació en frío desde la notificación.
  ///
  /// Devuelve `null` si no hay ninguna. Se consume una sola vez.
  Future<String?> takePendingAction();

  /// Acciones pulsadas en la notificación: `mute`, `hold`, `end`, `accept` o
  /// `reject`.
  Stream<String> get actions;

  /// Implementación de la plataforma actual: Android real, no-op en el resto.
  static CallForeground forPlatform() => Platform.isAndroid
      ? MethodChannelCallForeground()
      : const NoopCallForeground();

  /// Sin soporte: no hace nada (iOS, escritorio, tests).
  static const CallForeground none = NoopCallForeground();
}

/// [CallForeground] que no hace nada. Se usa fuera de Android.
final class NoopCallForeground implements CallForeground {
  const NoopCallForeground();

  @override
  Stream<String> get actions => const Stream<String>.empty();

  @override
  Future<String?> takePendingAction() async => null;

  @override
  Future<void> show({
    required String alias,
    required String state,
    required bool muted,
    required bool held,
  }) async {}

  @override
  Future<void> stop() async {}
}

/// [CallForeground] sobre el canal `com.qbola/call` (C7.3, solo Android).
final class MethodChannelCallForeground implements CallForeground {
  MethodChannelCallForeground() {
    _channel.setMethodCallHandler(_onNativeCall);
  }

  static const MethodChannel _channel = MethodChannel('com.qbola/call');

  final StreamController<String> _actions =
      StreamController<String>.broadcast();

  @override
  Stream<String> get actions => _actions.stream;

  @override
  Future<void> show({
    required String alias,
    required String state,
    required bool muted,
    required bool held,
  }) async {
    try {
      await _channel.invokeMethod<void>('show', <String, Object?>{
        'alias': alias,
        'state': state,
        'muted': muted,
        'held': held,
      });
    } on PlatformException {
      // El sistema bloqueó el servicio (p. ej. en segundo plano): la llamada
      // continúa, solo falta el aviso.
    } on MissingPluginException {
      // Sin implementación nativa (tests).
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _channel.invokeMethod<void>('stop');
    } on PlatformException {
      // Nada que hacer: no había servicio.
    } on MissingPluginException {
      // Sin implementación nativa (tests).
    }
  }

  @override
  Future<String?> takePendingAction() async {
    try {
      return await _channel.invokeMethod<String>('takePendingAction');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<Object?> _onNativeCall(MethodCall call) async {
    if (call.method == 'onAction' && call.arguments is String) {
      _actions.add(call.arguments as String);
    }
    return null;
  }
}
