import 'dart:convert';
import 'dart:io';

/// Persistencia local de las **solicitudes de contacto enviadas** (FASE 7).
///
/// Guarda, en `<datos>/contact_requests.json`, un mapa `id de contacto → instante
/// de la última solicitud`. Lo usa la política anti-spam
/// (`lib/domain/contact/contact_request_policy.dart`) para aplicar el cooldown
/// por identidad y el límite por ventana.
///
/// No se cifra: son marcas de tiempo, no contenido. Las escrituras se serializan
/// para no corromper el archivo.
final class ContactRequestStore {
  ContactRequestStore(this._directory);

  /// Nombre del archivo dentro del directorio de datos.
  static const String fileName = 'contact_requests.json';

  final Directory _directory;

  Future<void> _lastWrite = Future<void>.value();

  File get _file => File('${_directory.path}/$fileName');

  /// Todas las solicitudes registradas (`id → último instante`).
  Future<Map<String, DateTime>> readAll() async {
    final File file = _file;
    if (!await file.exists()) {
      return <String, DateTime>{};
    }
    try {
      final Object? decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) {
        return <String, DateTime>{};
      }
      final Map<String, DateTime> result = <String, DateTime>{};
      decoded.forEach((String key, Object? value) {
        if (value is int) {
          // Se guarda en UTC para que el instante no dependa del uso horario.
          result[key] = DateTime.fromMillisecondsSinceEpoch(
            value,
            isUtc: true,
          );
        }
      });
      return result;
    } on FormatException {
      return <String, DateTime>{};
    } on FileSystemException {
      return <String, DateTime>{};
    }
  }

  /// Última solicitud enviada a [contactId], o `null` si no hay registro.
  Future<DateTime?> lastRequestTo(String contactId) async =>
      (await readAll())[contactId];

  /// Registra que se envió una solicitud a [contactId] en [at].
  Future<void> record(String contactId, DateTime at) {
    _lastWrite = _lastWrite.then((_) async {
      final Map<String, DateTime> all = await readAll();
      all[contactId] = at;
      await _directory.create(recursive: true);
      await _file.writeAsString(
        jsonEncode(
          all.map(
            (String key, DateTime value) => MapEntry<String, int>(
              key,
              value.toUtc().millisecondsSinceEpoch,
            ),
          ),
        ),
        flush: true,
      );
    });
    return _lastWrite;
  }

  /// Olvida todas las solicitudes (solo para tests/diagnóstico).
  Future<void> clear() {
    _lastWrite = _lastWrite.then((_) async {
      if (await _file.exists()) {
        await _file.delete();
      }
    });
    return _lastWrite;
  }
}
