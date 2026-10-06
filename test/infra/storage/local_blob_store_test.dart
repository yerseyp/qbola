import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';
import 'package:qbola/infra/storage/in_memory_key_store.dart';
import 'package:qbola/infra/storage/local_blob_store.dart';

import '../../support/crypto_test_support.dart';

void main() {
  late LibsodiumCryptoProvider crypto;
  late Directory dir;
  late InMemoryKeyStore keyStore;

  LocalBlobStore newStore() =>
      LocalBlobStore(directory: dir, keyStore: keyStore, crypto: crypto);

  setUpAll(() async {
    final sodium = await loadSodiumSumo(libraryPath: resolveLibsodiumPath());
    crypto = LibsodiumCryptoProvider(sodium);
  });

  setUp(() {
    dir = Directory.systemTemp.createTempSync('qbola_blob_test');
    keyStore = InMemoryKeyStore();
  });

  tearDown(() {
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
  });

  test('put/read round-trip y delete elimina el blob', () async {
    await keyStore.storeMasterKey(crypto.secureRandomBytes(32));
    final store = newStore();
    final Uint8List bytes = Uint8List.fromList(utf8.encode('hola, mamá'));
    final ref = await store.put(bytes, contentType: 'text/plain');

    expect(ref.contentType, 'text/plain');
    expect(ref.sizeBytes, bytes.length);
    expect(await store.read(ref), bytes);

    await store.delete(ref);
    await expectLater(store.read(ref), throwsA(isA<StorageFailure>()));
  });

  test('el fichero del blob está cifrado (no expone el contenido)', () async {
    await keyStore.storeMasterKey(crypto.secureRandomBytes(32));
    final store = newStore();
    const String secret = 'contenido confidencial de la familia';
    final ref = await store.put(
      Uint8List.fromList(utf8.encode(secret)),
      contentType: 'text/plain',
    );

    final File file = File(
      '${dir.path}${Platform.pathSeparator}$kBlobStoreDirectoryName'
      '${Platform.pathSeparator}${ref.id}.$kBlobStoreFileExtension',
    );
    final Uint8List raw = await file.readAsBytes();

    expect(
      String.fromCharCodes(raw).contains(secret),
      isFalse,
      reason: 'el texto en claro no debe aparecer en el fichero cifrado',
    );
  });

  test('sin DMK no se puede cifrar un blob', () async {
    final store = newStore();
    await expectLater(
      store.put(Uint8List.fromList(<int>[1, 2, 3]), contentType: 'text/plain'),
      throwsA(isA<StorageFailure>()),
    );
  });

  test('con otra DMK el descifrado falla (sin fallback silencioso)', () async {
    await keyStore.storeMasterKey(crypto.secureRandomBytes(32));
    final store = newStore();
    final ref = await store.put(
      Uint8List.fromList(utf8.encode('secreto')),
      contentType: 'text/plain',
    );
    expect(await store.read(ref), isNotNull);

    // Otra sesión/dispositivo: DMK distinta y una instancia nueva (la subclave
    // se cachea por instancia, como hace `AppServices.openChat`).
    await keyStore.deleteMasterKey();
    await keyStore.storeMasterKey(crypto.secureRandomBytes(32));

    await expectLater(newStore().read(ref), throwsA(isA<StorageFailure>()));
  });

  test('un blob manipulado es rechazado por el AEAD', () async {
    await keyStore.storeMasterKey(crypto.secureRandomBytes(32));
    final store = newStore();
    final ref = await store.put(
      Uint8List.fromList(utf8.encode('mensaje original')),
      contentType: 'text/plain',
    );

    final File file = File(
      '${dir.path}${Platform.pathSeparator}$kBlobStoreDirectoryName'
      '${Platform.pathSeparator}${ref.id}.$kBlobStoreFileExtension',
    );
    final Uint8List raw = await file.readAsBytes();
    raw[raw.length - 1] ^= 0x01;
    await file.writeAsBytes(raw, flush: true);

    await expectLater(store.read(ref), throwsA(isA<StorageFailure>()));
  });
}
