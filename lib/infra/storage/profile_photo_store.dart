import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// Almacén local de **fotos de perfil** (FASE B).
///
/// Guarda, en el directorio de datos de la app:
///   · `profile/me.jpg` — mi foto de perfil;
///   · `profile/contacts/<id>.jpg` — la foto que me envió cada contacto;
///   · `profile/state.json` — política de visibilidad, contactos elegidos y a
///     quién se envió la foto actual.
///
/// No se cifra: la foto es, por definición, algo que el usuario decide
/// compartir; los vaults (identidad y contactos) sí van cifrados. Las escrituras
/// se serializan para no corromper los archivos con cambios rápidos.
final class ProfilePhotoStore {
  ProfilePhotoStore(this._directory);

  final Directory _directory;

  Future<void> _lastWrite = Future<void>.value();

  Directory get _root => Directory('${_directory.path}/profile');

  File get _mine => File('${_root.path}/me.jpg');

  File get _state => File('${_root.path}/state.json');

  File _contactFile(String contactId) =>
      File('${_root.path}/contacts/$contactId.jpg');

  // --- Mi foto --------------------------------------------------------------

  /// Mi foto de perfil, o `null` si todavía no elegí una.
  Future<Uint8List?> readMine() => _readFile(_mine);

  /// Guarda mi foto de perfil.
  Future<void> writeMine(Uint8List bytes) {
    return _enqueue(() async {
      await _root.create(recursive: true);
      await _mine.writeAsBytes(bytes, flush: true);
    });
  }

  /// Borra mi foto de perfil.
  Future<void> removeMine() {
    return _enqueue(() async {
      if (await _mine.exists()) {
        await _mine.delete();
      }
    });
  }

  // --- Fotos de contactos ---------------------------------------------------

  /// Foto de perfil recibida de [contactId], o `null` si no hay.
  Future<Uint8List?> readContact(String contactId) =>
      _readFile(_contactFile(contactId));

  /// Guarda la foto recibida de [contactId].
  Future<void> writeContact(String contactId, Uint8List bytes) {
    return _enqueue(() async {
      await Directory('${_root.path}/contacts').create(recursive: true);
      await _contactFile(contactId).writeAsBytes(bytes, flush: true);
    });
  }

  // --- Estado (política + envíos) ------------------------------------------

  /// Lee el estado persistido; un archivo ausente o corrupto se trata como vacío.
  Future<Map<String, Object?>> readState() async {
    final File file = _state;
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

  /// Guarda el estado (política, elegidos y envíos).
  Future<void> writeState(Map<String, Object?> state) {
    return _enqueue(() async {
      await _root.create(recursive: true);
      await _state.writeAsString(jsonEncode(state), flush: true);
    });
  }

  // --- Interno --------------------------------------------------------------

  Future<Uint8List?> _readFile(File file) async {
    try {
      if (!await file.exists()) {
        return null;
      }
      return await file.readAsBytes();
    } on FileSystemException {
      return null;
    }
  }

  Future<void> _enqueue(Future<void> Function() action) {
    _lastWrite = _lastWrite.then((_) => action());
    return _lastWrite;
  }
}
