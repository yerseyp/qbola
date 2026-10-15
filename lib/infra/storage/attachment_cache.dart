// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/contracts/key_store.dart';
import 'package:qbola/domain/models/envelope_constants.dart'
    show kAeadTagBytes, kKdfContextBlob;
import 'package:qbola/infra/crypto/crypto_worker.dart';

/// `subKeyId` de la caché de adjuntos dentro de `qbl-blb1` (1 = blobs de mensaje).
const int kAttachmentCacheKeySubKeyId = 2;

/// Subdirectorio de la caché dentro del directorio de datos de la app.
const String kAttachmentCacheDirectoryName = 'attachments';

/// Extensión de los ficheros de la caché.
const String kAttachmentCacheFileExtension = 'qbl';

/// Versión del formato de fichero: `[version:1][nonce:24][ciphertext+tag]`.
const int kAttachmentCacheFileVersion = 1;

/// Versión del índice.
const int kAttachmentCacheIndexVersion = 1;

/// Límite por defecto de la caché: 256 MiB.
const int kDefaultAttachmentCacheBytes = 256 * 1024 * 1024;

/// Longitud del digest de integridad (BLAKE2b-256).
const int kAttachmentDigestBytes = 32;

/// Entrada del índice: qué hay cacheado, de qué tamaño y desde cuándo.
final class CachedAttachment {
  const CachedAttachment({
    required this.objectPath,
    required this.fileName,
    required this.messageId,
    required this.sizeBytes,
    required this.digestHex,
    required this.downloadedAtMs,
    required this.lastAccessedAtMs,
  });

  /// Ruta del objeto en el bucket (`<hint>/<objeto>`): identidad del contenido.
  final String objectPath;

  /// Fichero (relativo al directorio de la caché) que guarda el contenido.
  final String fileName;

  /// Último mensaje que trajo este objeto (informativo).
  final String messageId;

  /// Tamaño en claro (bytes).
  final int sizeBytes;

  /// BLAKE2b-256 del contenido en claro, para detectar corrupción.
  final String digestHex;

  final int downloadedAtMs;
  final int lastAccessedAtMs;

  /// Copia con la marca de último acceso actualizada (LRU).
  CachedAttachment touched(int atMs) => CachedAttachment(
    objectPath: objectPath,
    fileName: fileName,
    messageId: messageId,
    sizeBytes: sizeBytes,
    digestHex: digestHex,
    downloadedAtMs: downloadedAtMs,
    lastAccessedAtMs: atMs,
  );

  Map<String, Object?> toJson() => <String, Object?>{
    'object_path': objectPath,
    'file': fileName,
    'message_id': messageId,
    'size_bytes': sizeBytes,
    'digest': digestHex,
    'downloaded_at': downloadedAtMs,
    'last_accessed_at': lastAccessedAtMs,
  };

  static CachedAttachment? fromJson(Object? raw) {
    if (raw is! Map<String, Object?>) {
      return null;
    }
    final Object? path = raw['object_path'];
    final Object? file = raw['file'];
    final Object? size = raw['size_bytes'];
    if (path is! String || file is! String || size is! int) {
      return null;
    }
    return CachedAttachment(
      objectPath: path,
      fileName: file,
      messageId: raw['message_id'] is String ? raw['message_id']! as String : '',
      sizeBytes: size,
      digestHex: raw['digest'] is String ? raw['digest']! as String : '',
      downloadedAtMs: raw['downloaded_at'] is int
          ? raw['downloaded_at']! as int
          : 0,
      lastAccessedAtMs: raw['last_accessed_at'] is int
          ? raw['last_accessed_at']! as int
          : 0,
    );
  }
}

/// **Caché persistente de adjuntos descargados**, pensada para ahorrar datos.
///
/// Un archivo descargado una vez se guarda aquí y **nunca** se vuelve a bajar:
/// al reabrir el chat (o reiniciar Qbolá) se lee del disco. El contenido se
/// guarda **cifrado en reposo** con una subclave derivada de la DMK (mismo
/// patrón que `LocalBlobStore`): sigue siendo una copia local utilizable, pero
/// no queda en claro en el almacenamiento del dispositivo.
///
/// El índice (JSON) registra `object_path`, tamaño, digest de integridad
/// (BLAKE2b-256, la primitiva de hash del proyecto) y las marcas de
/// descarga/último acceso, con las que se aplica desalojo **LRU** al superar el
/// límite configurado.
final class AttachmentCache {
  AttachmentCache({
    required Directory directory,
    required KeyStore keyStore,
    required CryptoProvider crypto,
    int maxBytes = kDefaultAttachmentCacheBytes,
    CryptoWorker? worker,
  }) : _directory = Directory(
         '${directory.path}${Platform.pathSeparator}'
         '$kAttachmentCacheDirectoryName',
       ),
       _keyStore = keyStore,
       _crypto = crypto,
       _maxBytes = maxBytes,
       _worker = worker;

  final Directory _directory;
  final KeyStore _keyStore;
  final CryptoProvider _crypto;

  /// Worker opcional (PE3): si está presente, el AEAD y el hash de los adjuntos
  /// se ejecutan fuera del hilo de UI. Si es `null`, se usa [_crypto] en línea.
  final CryptoWorker? _worker;

  int _maxBytes;
  Uint8List? _key;

  /// Índice en memoria, por `objectPath`.
  final Map<String, CachedAttachment> _entries = <String, CachedAttachment>{};

  /// Serializa escrituras para no corromper el índice.
  Future<void> _writes = Future<void>.value();

  bool _ready = false;

  /// Tamaño máximo configurado (bytes).
  int get maxBytes => _maxBytes;

  /// Bytes ocupados por el contenido cacheado.
  int get usedBytes =>
      _entries.values.fold(0, (int sum, CachedAttachment e) => sum + e.sizeBytes);

  /// Número de adjuntos cacheados.
  int get length => _entries.length;

  /// `true` si hay una copia local del objeto [objectPath].
  bool contains(String objectPath) => _entries.containsKey(objectPath);

  /// Carga el índice del disco (idempotente).
  Future<void> initialize() async {
    if (_ready) {
      return;
    }
    _ready = true;
    await _loadIndex();
  }

  /// Devuelve el contenido **descifrado** de [objectPath], o `null` si no hay
  /// copia local utilizable.
  ///
  /// Verifica tamaño y digest: si no cuadran, descarta la entrada (mejor volver
  /// a descargar que servir un archivo corrupto).
  Future<Uint8List?> read(String objectPath) async {
    final CachedAttachment? entry = _entries[objectPath];
    if (entry == null) {
      return null;
    }
    final File file = _fileFor(entry.fileName);
    if (!await file.exists()) {
      await _forget(objectPath);
      return null;
    }
    Uint8List bytes;
    try {
      bytes = await _decrypt(await file.readAsBytes(), entry.fileName);
    } catch (_) {
      await _forget(objectPath);
      return null;
    }
    if (bytes.length != entry.sizeBytes ||
        await _digestHex(bytes) != entry.digestHex) {
      await _forget(objectPath);
      return null;
    }
    await _touch(objectPath);
    return bytes;
  }

  /// Guarda [bytes] cifrados y actualiza el índice. Aplica el límite (LRU).
  ///
  /// Es *best-effort*: si falla, el archivo sigue disponible en memoria para el
  /// usuario y simplemente no queda cacheado.
  Future<void> put({
    required String objectPath,
    required String messageId,
    required Uint8List bytes,
  }) async {
    try {
      final String fileName = _fileNameFor(objectPath);
      final Uint8List blob = await _encrypt(bytes, fileName);
      await _directory.create(recursive: true);
      final File target = _fileFor(fileName);
      final File temp = File('${target.path}.tmp');
      await temp.writeAsBytes(blob, flush: true);
      if (await target.exists()) {
        await target.delete();
      }
      await temp.rename(target.path);

      final int now = DateTime.now().millisecondsSinceEpoch;
      _entries[objectPath] = CachedAttachment(
        objectPath: objectPath,
        fileName: fileName,
        messageId: messageId,
        sizeBytes: bytes.length,
        digestHex: await _digestHex(bytes),
        downloadedAtMs: now,
        lastAccessedAtMs: now,
      );
      await _prune();
      await _saveIndex();
    } catch (_) {
      // Sin caché: se sigue pudiendo usar el archivo ya descargado.
    }
  }

  /// Elimina una entrada concreta.
  Future<void> remove(String objectPath) => _forget(objectPath);

  /// Vacía la caché por completo.
  Future<void> clear() async {
    final List<CachedAttachment> entries = _entries.values.toList();
    _entries.clear();
    for (final CachedAttachment entry in entries) {
      await _deleteQuietly(_fileFor(entry.fileName));
    }
    await _saveIndex();
  }

  /// Cambia el límite y desaloja lo que sobre (LRU).
  Future<void> setMaxBytes(int value) async {
    _maxBytes = value < 0 ? 0 : value;
    await _prune();
    await _saveIndex();
  }

  // --- Internos -------------------------------------------------------------

  Future<void> _loadIndex() async {
    final File index = _indexFile();
    if (!await index.exists()) {
      return;
    }
    try {
      final Object? decoded = jsonDecode(await index.readAsString());
      if (decoded is! Map<String, Object?> ||
          decoded['version'] != kAttachmentCacheIndexVersion) {
        throw const FormatException('índice de caché no reconocido');
      }
      final Object? entries = decoded['entries'];
      if (entries is! List) {
        throw const FormatException('índice de caché sin entradas');
      }
      for (final Object? raw in entries) {
        final CachedAttachment? entry = CachedAttachment.fromJson(raw);
        if (entry != null) {
          _entries[entry.objectPath] = entry;
        }
      }
    } catch (_) {
      // Índice ilegible: se empieza de cero y se limpian los restos.
      _entries.clear();
      await _deleteQuietly(index);
      await _cleanupFiles();
    }
  }

  Future<void> _saveIndex() => _serialize(() async {
    await _directory.create(recursive: true);
    final File index = _indexFile();
    final File temp = File('${index.path}.tmp');
    final String body = jsonEncode(<String, Object?>{
      'version': kAttachmentCacheIndexVersion,
      'entries': _entries.values
          .map((CachedAttachment e) => e.toJson())
          .toList(),
    });
    await temp.writeAsString(body, flush: true);
    if (await index.exists()) {
      await index.delete();
    }
    await temp.rename(index.path);
  });

  Future<void> _touch(String objectPath) async {
    final CachedAttachment? entry = _entries[objectPath];
    if (entry == null) {
      return;
    }
    _entries[objectPath] = entry.touched(
      DateTime.now().millisecondsSinceEpoch,
    );
    await _saveIndex();
  }

  Future<void> _forget(String objectPath) async {
    final CachedAttachment? entry = _entries.remove(objectPath);
    if (entry != null) {
      await _deleteQuietly(_fileFor(entry.fileName));
    }
    await _saveIndex();
  }

  /// Desaloja las entradas menos usadas hasta respetar [maxBytes].
  Future<void> _prune() async {
    if (usedBytes <= _maxBytes) {
      return;
    }
    final List<CachedAttachment> ordered = _entries.values.toList()
      ..sort(
        (CachedAttachment a, CachedAttachment b) =>
            a.lastAccessedAtMs.compareTo(b.lastAccessedAtMs),
      );
    for (final CachedAttachment entry in ordered) {
      if (usedBytes <= _maxBytes) {
        break;
      }
      _entries.remove(entry.objectPath);
      await _deleteQuietly(_fileFor(entry.fileName));
    }
  }

  Future<void> _cleanupFiles() async {
    if (!await _directory.exists()) {
      return;
    }
    await for (final FileSystemEntity entity in _directory.list()) {
      if (entity is File) {
        await _deleteQuietly(entity);
      }
    }
  }

  Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // Limpieza best-effort.
    }
  }

  /// Encadena [action] tras las escrituras en curso.
  Future<void> _serialize(Future<void> Function() action) {
    final Future<void> next = _writes.then((_) => action());
    _writes = next.catchError((Object _) {});
    return next;
  }

  File _indexFile() =>
      File('${_directory.path}${Platform.pathSeparator}index.json');

  File _fileFor(String fileName) =>
      File('${_directory.path}${Platform.pathSeparator}$fileName');

  /// Nombre de fichero derivado de la ruta del objeto (solo `[0-9a-f/]`).
  String _fileNameFor(String objectPath) =>
      '${objectPath.replaceAll(RegExp(r'[^0-9a-zA-Z]'), '_')}'
      '.$kAttachmentCacheFileExtension';

  /// BLAKE2b-256 en hexadecimal del contenido en claro.
  ///
  /// PE3: si hay worker, el hash (caro en adjuntos grandes) se calcula fuera del
  /// hilo de UI.
  Future<String> _digestHex(Uint8List bytes) async {
    final CryptoWorker? worker = _worker;
    final Uint8List digest = worker == null
        ? _crypto.genericHash(
            message: bytes,
            outputLength: kAttachmentDigestBytes,
          )
        : await worker.genericHash(
            message: bytes,
            outputLength: kAttachmentDigestBytes,
          );
    return digest.map((int b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  Future<Uint8List> _encrypt(Uint8List bytes, String fileName) async {
    final Uint8List key = await _deriveKey();
    final Uint8List nonce = _crypto.secureRandomBytes(_crypto.aeadNonceBytes);
    final Uint8List ciphertext = await _aeadEncrypt(
      plaintext: bytes,
      key: key,
      nonce: nonce,
      aad: _aad(fileName),
    );
    final Uint8List out = Uint8List(1 + nonce.length + ciphertext.length);
    out[0] = kAttachmentCacheFileVersion;
    out.setRange(1, 1 + nonce.length, nonce);
    out.setRange(1 + nonce.length, out.length, ciphertext);
    return out;
  }

  Future<Uint8List> _decrypt(Uint8List raw, String fileName) async {
    if (raw.length < 1 + _crypto.aeadNonceBytes + kAeadTagBytes) {
      throw const FormatException('adjunto cacheado truncado');
    }
    if (raw[0] != kAttachmentCacheFileVersion) {
      throw FormatException('versión de caché no soportada: ${raw[0]}');
    }
    final Uint8List key = await _deriveKey();
    final Uint8List nonce = Uint8List.sublistView(
      raw,
      1,
      1 + _crypto.aeadNonceBytes,
    );
    final Uint8List ciphertext = Uint8List.sublistView(
      raw,
      1 + _crypto.aeadNonceBytes,
    );
    return _aeadDecrypt(
      ciphertext: ciphertext,
      key: key,
      nonce: nonce,
      aad: _aad(fileName),
    );
  }

  /// AEAD fuera del hilo de UI si hay worker (PE3); si no, en línea.
  Future<Uint8List> _aeadEncrypt({
    required Uint8List plaintext,
    required Uint8List key,
    required Uint8List nonce,
    required Uint8List aad,
  }) {
    final CryptoWorker? worker = _worker;
    if (worker == null) {
      return Future<Uint8List>.value(
        _crypto.aeadEncrypt(
          plaintext: plaintext,
          key: key,
          nonce: nonce,
          aad: aad,
        ),
      );
    }
    return worker.aeadEncrypt(
      plaintext: plaintext,
      key: key,
      nonce: nonce,
      aad: aad,
    );
  }

  Future<Uint8List> _aeadDecrypt({
    required Uint8List ciphertext,
    required Uint8List key,
    required Uint8List nonce,
    required Uint8List aad,
  }) {
    final CryptoWorker? worker = _worker;
    if (worker == null) {
      return Future<Uint8List>.value(
        _crypto.aeadDecrypt(
          ciphertext: ciphertext,
          key: key,
          nonce: nonce,
          aad: aad,
        ),
      );
    }
    return worker.aeadDecrypt(
      ciphertext: ciphertext,
      key: key,
      nonce: nonce,
      aad: aad,
    );
  }

  Uint8List _aad(String fileName) =>
      Uint8List.fromList(utf8.encode('qbl-atc1:$fileName'));

  /// Subclave de la caché, derivada de la DMK y cacheada por sesión.
  Future<Uint8List> _deriveKey() async {
    final Uint8List? cached = _key;
    if (cached != null) {
      return cached;
    }
    final Uint8List? dmk = await _keyStore.loadMasterKey();
    if (dmk == null) {
      throw StateError('no hay DMK: no se puede cifrar la caché de adjuntos');
    }
    final Uint8List key = _crypto.deriveSubKey(
      masterKey: dmk,
      context: kKdfContextBlob,
      subKeyId: kAttachmentCacheKeySubKeyId,
      length: _crypto.aeadKeyBytes,
    );
    _key = key;
    return key;
  }
}
