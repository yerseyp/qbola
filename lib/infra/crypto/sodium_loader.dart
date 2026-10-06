import 'dart:ffi';
import 'dart:io';

import 'package:sodium/sodium_sumo.dart';

/// Carga la librería nativa libsodium para la plataforma actual.
///
/// - Android/iOS: los binarios se empaquetan mediante el plugin `sodium_libs`,
///   por lo que basta con abrir el nombre de la librería estándar.
/// - iOS: libsodium se enlaza estáticamente; se usa el proceso actual.
/// - Escritorio (tests/PoC): puede indicarse una ruta explícita con
///   [libraryPath] o con la variable de entorno `QBOLA_LIBSODIUM_PATH`.
///
/// No contiene criptografía: solo resuelve cómo cargar la librería nativa.
Future<SodiumSumo> loadSodiumSumo({String? libraryPath}) =>
    SodiumSumoInit.init(() => _openLibsodium(libraryPath));

DynamicLibrary _openLibsodium(String? overridePath) {
  final path = overridePath ?? Platform.environment['QBOLA_LIBSODIUM_PATH'];
  if (path != null && path.isNotEmpty) {
    return DynamicLibrary.open(path);
  }

  if (Platform.isIOS) {
    return DynamicLibrary.process();
  }
  if (Platform.isMacOS) {
    return DynamicLibrary.open('libsodium.dylib');
  }
  if (Platform.isWindows) {
    return DynamicLibrary.open('libsodium.dll');
  }
  if (Platform.isAndroid || Platform.isLinux) {
    return DynamicLibrary.open('libsodium.so');
  }

  throw UnsupportedError(
    'libsodium no está soportado en esta plataforma.',
  );
}
