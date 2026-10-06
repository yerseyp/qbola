import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/models/conversation.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';
import 'package:qbola/infra/repository/drift_repositories.dart';
import 'package:qbola/infra/storage/in_memory_key_store.dart';
import 'package:qbola/infra/storage/local_store.dart';

import '../../support/crypto_test_support.dart';

Conversation conversation(String id) => Conversation(
  id: ConversationId(id),
  contactId: const ContactId('contact'),
);

void main() {
  late LibsodiumCryptoProvider crypto;
  late Directory dir;
  late InMemoryKeyStore keyStore;

  File dbFile() =>
      File('${dir.path}${Platform.pathSeparator}$kLocalStoreFileName');

  SqliteLocalStore newStore() =>
      SqliteLocalStore(directory: dir, keyStore: keyStore, crypto: crypto);

  setUpAll(() async {
    final sodium = await loadSodiumSumo(libraryPath: resolveLibsodiumPath());
    crypto = LibsodiumCryptoProvider(sodium);
  });

  setUp(() {
    dir = Directory.systemTemp.createTempSync('qbola_local_store_test');
    keyStore = InMemoryKeyStore();
  });

  tearDown(() {
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
  });

  test('sin DMK no se abre la base de datos (StorageFailure)', () async {
    final store = newStore();
    await expectLater(store.initialize(), throwsA(isA<StorageFailure>()));
    expect(store.isOpen, isFalse);
  });

  test('database lanza si no se ha inicializado', () {
    expect(() => newStore().database, throwsA(isA<StorageFailure>()));
  });

  test('la base se crea cifrada y se recupera con la misma DMK', () async {
    await keyStore.storeMasterKey(crypto.secureRandomBytes(32));
    final store = newStore();
    await store.initialize();
    await DriftConversationRepository(store.database).upsert(conversation('c1'));
    await store.close();

    // El fichero NO debe tener la cabecera de SQLite estándar.
    final bytes = await dbFile().readAsBytes();
    expect(
      String.fromCharCodes(bytes.sublist(0, 16)),
      isNot(startsWith('SQLite format 3')),
      reason: 'la base de datos no está cifrada',
    );

    // Reabrir con la misma DMK recupera los datos.
    final reopened = newStore();
    await reopened.initialize();
    final loaded = await DriftConversationRepository(
      reopened.database,
    ).findById(const ConversationId('c1'));
    expect(loaded, isNotNull);
    await reopened.close();
  });

  test('con otra DMK la apertura falla (no hay fallback silencioso)', () async {
    await keyStore.storeMasterKey(crypto.secureRandomBytes(32));
    final store = newStore();
    await store.initialize();
    await DriftConversationRepository(store.database).upsert(conversation('c1'));
    await store.close();

    // Sustituye la DMK por otra distinta.
    await keyStore.deleteMasterKey();
    await keyStore.storeMasterKey(crypto.secureRandomBytes(32));

    final reopened = newStore();
    await expectLater(reopened.initialize(), throwsA(isA<StorageFailure>()));
    expect(reopened.isOpen, isFalse);
  });

  test('runInTransaction confirma y revierte', () async {
    await keyStore.storeMasterKey(crypto.secureRandomBytes(32));
    final store = newStore();
    await store.initialize();
    final repository = DriftConversationRepository(store.database);

    await store.runInTransaction(() async {
      await repository.upsert(conversation('c1'));
      await repository.upsert(conversation('c2'));
    });
    expect(await repository.all(), hasLength(2));

    await expectLater(
      store.runInTransaction(() async {
        await repository.upsert(conversation('c3'));
        throw StateError('fallo simulado');
      }),
      throwsA(isA<StateError>()),
    );
    expect(await repository.findById(const ConversationId('c3')), isNull);

    await store.close();
  });
}
