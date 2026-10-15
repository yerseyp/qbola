import 'dart:convert';
import 'dart:io';

/// Persistencia simple de preferencias en un archivo JSON.
///
/// No se cifra: los ajustes (tema, etc.) no son secretos, a diferencia de los
/// vaults de identidad y contactos. Las escrituras se **serializan** para no
/// corromper el archivo con cambios rápidos.
final class SettingsStore {
  SettingsStore(this._directory);

  /// Nombre del archivo de ajustes dentro del directorio de datos (DTO-12).
  static const String fileName = 'settings.json';

  final Directory _directory;

  Future<void> _lastWrite = Future<void>.value();

  File get _file => File('${_directory.path}/$fileName');

  /// Lee el valor de [key], o `null` si no existe o el archivo es ilegible.
  Future<String?> readValue(String key) async {
    final Map<String, Object?> data = await _readAll();
    final Object? value = data[key];
    return value is String ? value : null;
  }

  /// Lee **todas** las claves de una sola pasada (1 lectura + 1 `jsonDecode`).
  ///
  /// PE2: evita N lecturas del mismo archivo al cargar preferencias (antes, el
  /// controlador hacía una lectura completa por cada clave).
  Future<Map<String, Object?>> readAll() => _readAll();

  /// Guarda [value] bajo [key], preservando el resto de claves del archivo.
  Future<void> writeValue(String key, String value) {
    _lastWrite = _lastWrite.then((_) => _write(key, value));
    return _lastWrite;
  }

  Future<void> _write(String key, String value) async {
    final Map<String, Object?> data = await _readAll();
    data[key] = value;
    await _directory.create(recursive: true);
    await _file.writeAsString(jsonEncode(data));
  }

  /// Lee todas las claves; un archivo ausente o corrupto se trata como vacío.
  Future<Map<String, Object?>> _readAll() async {
    final File file = _file;
    if (!await file.exists()) {
      return <String, Object?>{};
    }
    try {
      final Object? decoded = jsonDecode(await file.readAsString());
      if (decoded is Map<String, dynamic>) {
        return Map<String, Object?>.from(decoded);
      }
      return <String, Object?>{};
    } on FormatException {
      return <String, Object?>{};
    } on FileSystemException {
      return <String, Object?>{};
    }
  }
}
