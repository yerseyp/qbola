import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qbola/app/app.dart';
import 'package:qbola/app/notifications.dart';
import 'package:qbola/app/settings_controller.dart';
import 'package:qbola/infra/storage/settings_store.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Avisos del sistema (canal + plugin). Best-effort: si falla, la app arranca.
  await AppNotifications.initialize();
  runApp(QbolaApp(settings: await _loadSettings()));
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
