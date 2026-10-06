// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:qbola/core/codec/base32.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/contracts/blob_store.dart';
import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/contracts/key_store.dart';
import 'package:qbola/domain/models/envelope_constants.dart'
    show kAeadTagBytes, kKdfContextBlob;
import 'package:qbola/domain/models/value_types.dart';

/// `subKeyId` de la clave de blobs dentro del contexto `qbl-blb1`.
const int kBlobStoreKeySubKeyId = 1;

/// Subdirectorio de blobs dentro del directorio de datos.
const String kBlobStoreDirectoryName = 'blobs';

/// Extensión de los ficheros de blob.
const String kBlobStoreFileExtension = 'qbl';

/// Versión del formato de fichero de blob.
const int kBlobFileVersion = 1;

/// Longitud del identificador de blob (16 bytes → Crockford Base32).
const int kBlobIdBytes = 16;

/// [BlobStore] local: cifra cada blob con una subclave derivada de la DMK.
///
/// Formato de fichero: `[version:1][nonce:24][ciphertext+tag]`. El AEAD usa como
/// AAD el identificador del blob, de modo que el contenido queda **atado** a su
/// referencia (no se puede intercambiar entre blobs).
///
/// Es la pieza que faltaba para conservar el contenido de los mensajes: el
/// cuerpo en claro vive aquí y `messages.payloadRef` lo referencia (ver
/// `docs/p2-almacenamiento-local.md` §4). No toca el esquema P2.
final class LocalBlobStore implements BlobStore {
  LocalBlobStore({
    required Directory directory,
    required KeyStore keyStore,
    required CryptoProvider crypto,
  }) : _directory = Directory(
         '${directory.path}${Platform.pathSeparator}$kBlobStoreDirectoryName',
       ),
       _keyStore = keyStore,
       _crypto = crypto;

  final Directory _directory;
  final KeyStore _keyStore;
  final CryptoProvider _crypto;

  Uint8List? _key;

  @override
  Future<BlobRef> put(Uint8List bytes, {required String contentType}) async {
    final Uint8List key = await _deriveKey();
    final String id = crockfordBase32Encode(
      _crypto.secureRandomBytes(kBlobIdBytes),
    );
    final Uint8List nonce = _crypto.secureRandomBytes(_crypto.aeadNonceBytes);
    final Uint8List ciphertext = _crypto.aeadEncrypt(
      plaintext: bytes,
      key: key,
      nonce: nonce,
      aad: _aad(id),
    );

    final Uint8List file = Uint8List(1 + nonce.length + ciphertext.length);
    file[0] = kBlobFileVersion;
    file.setRange(1, 1 + nonce.length, nonce);
    file.setRange(1 + nonce.length, file.length, ciphertext);

    await _directory.create(recursive: true);
    await _fileFor(id).writeAsBytes(file, flush: true);
    return BlobRef(id: id, contentType: contentType, sizeBytes: bytes.length);
  }

  @override
  Future<Uint8List> read(BlobRef ref) async {
    final File file = _fileFor(ref.id);
    if (!await file.exists()) {
      throw StorageFailure('el blob ${ref.id} no existe');
    }
    final Uint8List raw = await file.readAsBytes();
    if (raw.length < 1 + _crypto.aeadNonceBytes + kAeadTagBytes) {
      throw StorageFailure('el blob ${ref.id} está truncado');
    }
    if (raw[0] != kBlobFileVersion) {
      throw StorageFailure('versión de blob no soportada: ${raw[0]}');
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
    try {
      return _crypto.aeadDecrypt(
        ciphertext: ciphertext,
        key: key,
        nonce: nonce,
        aad: _aad(ref.id),
      );
    } catch (_) {
      throw StorageFailure('no se pudo descifrar el blob ${ref.id}');
    }
  }

  @override
  Future<void> delete(BlobRef ref) async {
    final File file = _fileFor(ref.id);
    if (await file.exists()) {
      await file.delete();
    }
  }

  File _fileFor(String id) => File(
    '${_directory.path}${Platform.pathSeparator}$id.$kBlobStoreFileExtension',
  );

  /// AAD del blob: ata el ciphertext a su referencia.
  Uint8List _aad(String id) => Uint8List.fromList(utf8.encode('qbl-blb1:$id'));

  /// Subclave de cifrado de blobs, derivada de la DMK y cacheada por sesión.
  Future<Uint8List> _deriveKey() async {
    final Uint8List? cached = _key;
    if (cached != null) {
      return cached;
    }
    final Uint8List? dmk = await _keyStore.loadMasterKey();
    if (dmk == null) {
      throw const StorageFailure(
        'no hay DMK: no se pueden cifrar los blobs locales',
      );
    }
    final Uint8List key = _crypto.deriveSubKey(
      masterKey: dmk,
      context: kKdfContextBlob,
      subKeyId: kBlobStoreKeySubKeyId,
      length: _crypto.aeadKeyBytes,
    );
    _key = key;
    return key;
  }
}
