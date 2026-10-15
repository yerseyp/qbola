import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qbola/app/app.dart';
import 'package:qbola/app/notifications.dart';
import 'package:qbola/app/push_notifications.dart';
import 'package:qbola/app/settings_controller.dart';
import 'package:qbola/core/logging/startup_trace.dart';
import 'package:qbola/infra/storage/settings_store.dart';

Future<void> main() async {
  StartupTrace.mark('main(): inicio');
  WidgetsFlutterBinding.ensureInitialized();
  // **Secuencial y mínimo**: las llamadas a plataforma se serializan en un solo
  // hilo, así que lanzarlas en paralelo solo añade contención (medido: cada una
  // pasaba de ~10 ms a ~150 ms) sin adelantar el primer frame. Los canales de
  // notificación ya **no** van aquí (ver AppNotifications.warmUpChannels).
  await StartupTrace.measure(
    'AppNotifications.initialize',
    AppNotifications.initialize,
  );
  // Avisos push (con la app cerrada). Best-effort: sin google-services.json
  // Firebase no arranca y todo sigue funcionando igual.
  await StartupTrace.measure(
    'PushNotifications.initialize',
    PushNotifications.initialize,
  );
  final SettingsController settings = await StartupTrace.measure(
    '_loadSettings',
    _loadSettings,
  );
  StartupTrace.mark('runApp');
  runApp(QbolaApp(settings: settings));
  WidgetsBinding.instance.addPostFrameCallback((_) {
    StartupTrace.mark('primer frame (pantalla de carga)');
    // Canales de notificación: ~150 ms en el hilo de plataforma, fuera del
    // arranque (ya con el primer frame pintado).
    AppNotifications.warmUpChannels();
  });
}

/// Crea el controlador de ajustes con persistencia en el directorio de datos
/// (DTO-12). Si el almacenamiento no está disponible, devuelve uno sin
/// persistencia para no bloquear el arranque.
Future<SettingsController> _loadSettings() async {
  try {
    final Directory directory = await getApplicationDocumentsDirectory();
    final SettingsController controller = SettingsController(
      SettingsStore(directory),
    );
    await controller.load();
    return controller;
  } on Object {
    return SettingsController();
  }
}
