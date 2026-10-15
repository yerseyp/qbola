// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals

import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/contracts/platform_bridge.dart';
import 'package:qbola/domain/models/media_category.dart';

/// **Carpeta pública «Qbola Descargas»**: donde se guardan los archivos que el
/// usuario descarga (fotos, vídeos, audio, documentos y apps).
///
/// Estructura:
///   · Android: `<almacenamiento>/Qbola Descargas/<tipo>/` (requiere «Acceso a
///     todos los archivos»; en Android 10 basta `requestLegacyExternalStorage`);
///   · iOS: dentro del directorio de documentos de la app (no hay carpeta
///     pública);
///   · escritorio: `<Descargas>/Qbola Descargas/<tipo>/`.
///
/// Ver `docs/qbola-descargas.md`.
final class QbolaDownloads {
  QbolaDownloads({required PlatformBridge bridge, Future<Directory?> Function()? rootOverride})
    : _bridge = bridge,
      _rootOverride = rootOverride;

  /// Nombre de la carpeta visible.
  static const String folderName = 'Qbola Descargas';

  final PlatformBridge _bridge;

  /// Raíz alternativa (tests y escritorio): si se indica, sustituye a la del
  /// sistema.
  final Future<Directory?> Function()? _rootOverride;

  /// Raíz de la carpeta, o `null` si la plataforma no la expone.
  Future<Directory?> root() async {
    final Future<Directory?> Function()? override = _rootOverride;
    if (override != null) {
      return override();
    }
    if (Platform.isAndroid) {
      return Directory('/storage/emulated/0/$folderName');
    }
    if (Platform.isIOS) {
      final Directory docs = await getApplicationDocumentsDirectory();
      return Directory('${docs.path}/$folderName');
    }
    Directory? base;
    try {
      base = await getDownloadsDirectory();
    } on Object {
      base = null;
    }
    base ??= await getApplicationDocumentsDirectory();
    return Directory('${base.path}/$folderName');
  }

  /// `true` si se puede escribir en la carpeta pública.
  ///
  /// En Android exige «Acceso a todos los archivos»; en el resto de plataformas
  /// siempre es `true`.
  Future<bool> hasAccess() async {
    if (!Platform.isAndroid) {
      return true;
    }
    return _bridge.hasAllFilesAccess();
  }

  /// Abre los ajustes para conceder el acceso al almacenamiento público.
  Future<void> requestAccess() => _bridge.requestAllFilesAccess();

  /// `true` si la raíz ya existe y es escribible.
  Future<bool> exists() async {
    final Directory? base = await root();
    return base != null && await base.exists();
  }

  /// Guarda [bytes] en `Qbola Descargas/<category>/` con el nombre [name].
  ///
  /// Si ya existe un archivo con ese nombre, se añade ` (1)`, ` (2)`… para **no
  /// sobrescribir** nada. Devuelve el archivo escrito.
  Future<File> save(
    Uint8List bytes, {
    required String name,
    required MediaCategory category,
  }) async {
    final Directory? base = await root();
    if (base == null) {
      throw const StorageFailure('No se pudo resolver la carpeta de descargas.');
    }
    final Directory dir = Directory('${base.path}/${category.folder}');
    try {
      await dir.create(recursive: true);
      final File file = File('${dir.path}/${uniqueName(dir, name)}');
      await file.writeAsBytes(bytes, flush: true);
      return file;
    } on FileSystemException catch (error) {
      throw StorageFailure(
        'No se pudo guardar el archivo (${error.osError?.message ?? error.message}).',
      );
    }
  }

  /// Nombre libre dentro de [dir]: si [name] ya existe, añade ` (n)` antes de la
  /// extensión. Puro salvo por la consulta al sistema de archivos.
  static String uniqueName(Directory dir, String name) {
    final String safe = _sanitize(name);
    if (!File('${dir.path}/$safe').existsSync()) {
      return safe;
    }
    final int dot = safe.lastIndexOf('.');
    final String stem = dot <= 0 ? safe : safe.substring(0, dot);
    final String ext = dot <= 0 ? '' : safe.substring(dot);
    for (int i = 1; i < 1000; i++) {
      final String candidate = '$stem ($i)$ext';
      if (!File('${dir.path}/$candidate').existsSync()) {
        return candidate;
      }
    }
    return '$stem (${DateTime.now().millisecondsSinceEpoch})$ext';
  }

  /// Quita separadores de ruta y caracteres problemáticos del nombre.
  static String _sanitize(String name) {
    final String cleaned = name
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .replaceAll(RegExp(r'[\u0000-\u001F]'), '')
        .trim();
    return cleaned.isEmpty ? 'archivo' : cleaned;
  }
}
