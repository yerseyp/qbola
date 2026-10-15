import 'dart:io';

import 'package:flutter/material.dart';
import 'package:qbola/app/settings_controller.dart';

/// Fondo de la conversación según el ajuste (Ajustes → Personalizar): una imagen
/// integrada o una foto elegida por el usuario.
///
/// Devuelve `null` cuando no hay fondo (se deja el del tema). Lo comparten la
/// conversación y la pantalla de novedades para que el fondo sea continuo.
Decoration? chatBackgroundDecoration(SettingsController settings) {
  final String? asset = settings.chatBackground.asset;
  if (asset != null) {
    return BoxDecoration(
      image: DecorationImage(image: AssetImage(asset), fit: BoxFit.cover),
    );
  }
  if (settings.chatBackground == ChatBackground.custom) {
    final String path = settings.chatBackgroundPath;
    if (path.isNotEmpty && File(path).existsSync()) {
      return BoxDecoration(
        image: DecorationImage(image: FileImage(File(path)), fit: BoxFit.cover),
      );
    }
  }
  return null;
}
