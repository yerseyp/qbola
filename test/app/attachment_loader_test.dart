import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/app/attachment_loader.dart';
import 'package:qbola/domain/contracts/file_transfer.dart';
import 'package:qbola/domain/models/file_attachment.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';
import 'package:qbola/infra/storage/attachment_cache.dart';
import 'package:qbola/infra/storage/in_memory_key_store.dart';

import '../support/crypto_test_support.dart';

/// [FileTransfer] falso que **cuenta** las descargas: es la forma de medir el
/// "consumo de red" de la prueba.
final class _CountingTransfer implements FileTransfer {
  _CountingTransfer(this.content);

  final Uint8List content;
  int downloads = 0;

  @override
  Future<Uint8List> download(
    FileAttachment attachment, {
    FileDownloadProgress? onProgress,
  }) async {
    downloads++;
    onProgress?.call(0, content.length);
    onProgress?.call(content.length, content.length);
    return content;
  }

  @override
  Future<FileAttachment> upload({
    required Uint8List bytes,
    required String name,
    required String mimeType,
    required Uint8List recipientHint,
    FileUploadProgress? onProgress,
  }) => throw UnsupportedError('no aplica en esta prueba');

  @override
  Future<void> delete(FileAttachment attachment) async {}
}

FileAttachment _attachment(int sizeBytes) => FileAttachment(
  fileKey: Uint8List(32),
  nonce: Uint8List(24),
  objectId: Uint8List(16),
  recipientHint: Uint8List(16),
  sizeBytes: sizeBytes,
  mimeType: 'application/vnd.android.package-archive',
  name: 'qbola-update-arm64.apk',
);

void main() {
  late LibsodiumCryptoProvider crypto;
  late Directory dir;
  late InMemoryKeyStore keyStore;

  setUpAll(() async {
    final sodium = await loadSodiumSumo(libraryPath: resolveLibsodiumPath());
    crypto = LibsodiumCryptoProvider(sodium);
  });

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('qbola_attach_loader');
    keyStore = InMemoryKeyStore();
    await keyStore.storeMasterKey(crypto.secureRandomBytes(32));
  });

  tearDown(() {
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
  });

  test(
    'adjunto ya descargado: al reabrir Qbolá se sirve del disco, 0 MB de red',
    () async {
      // Contenido "grande" (no hace falta que ocupe 49 MB reales para probar la
      // garantía: lo que se mide es si se vuelve a llamar al relay).
      final Uint8List content = Uint8List.fromList(
        utf8.encode('contenido del apk descargado una sola vez'),
      );
      final attachment = _attachment(content.length);
      final transfer = _CountingTransfer(content);

      // 1) Primera vez: no hay copia local → se descarga y se guarda.
      final AttachmentCache firstSession = AttachmentCache(
        directory: dir,
        keyStore: keyStore,
        crypto: crypto,
      );
      await firstSession.initialize();
      final Uint8List downloaded = await AttachmentLoader(
        cache: firstSession,
        files: transfer,
      ).load(attachment, messageId: 'm1');

      expect(downloaded, content);
      expect(transfer.downloads, 1);

      // 2) "Cerrar y volver a abrir Qbolá": instancias nuevas sobre el mismo
      //    directorio (la caché se recarga del índice en disco).
      final AttachmentCache secondSession = AttachmentCache(
        directory: dir,
        keyStore: keyStore,
        crypto: crypto,
      );
      await secondSession.initialize();
      final Uint8List reopened = await AttachmentLoader(
        cache: secondSession,
        files: transfer,
      ).load(attachment, messageId: 'm1');

      expect(reopened, content);
      expect(
        transfer.downloads,
        1,
        reason: 'el adjunto debe salir del disco: cero bytes de red',
      );
    },
  );

  test('si la copia local se corrompe, se vuelve a descargar', () async {
    final Uint8List content = Uint8List.fromList(utf8.encode('version 1'));
    final attachment = _attachment(content.length);
    final transfer = _CountingTransfer(content);

    final AttachmentCache cache = AttachmentCache(
      directory: dir,
      keyStore: keyStore,
      crypto: crypto,
    );
    await cache.initialize();
    final AttachmentLoader loader = AttachmentLoader(
      cache: cache,
      files: transfer,
    );
    await loader.load(attachment, messageId: 'm1');
    expect(transfer.downloads, 1);

    // Se manipula el fichero cacheado (un bit).
    final Directory cacheDir = Directory(
      '${dir.path}${Platform.pathSeparator}$kAttachmentCacheDirectoryName',
    );
    final File stored = cacheDir
        .listSync()
        .whereType<File>()
        .firstWhere((File f) => f.path.endsWith('.$kAttachmentCacheFileExtension'));
    final Uint8List raw = await stored.readAsBytes();
    raw[raw.length - 1] ^= 0x01;
    await stored.writeAsBytes(raw, flush: true);

    final Uint8List again = await loader.load(attachment, messageId: 'm1');
    expect(again, content);
    expect(transfer.downloads, 2, reason: 'se descarta y se vuelve a bajar');
  });
}
