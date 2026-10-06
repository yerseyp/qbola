// Verificación de cifrado local en dispositivo (P2, M7).
//
// Objetivo: comprobar en un dispositivo/emulador REAL que el binario nativo
// cargado es SQLCipher y que `qbola.db` se crea **cifrado**: no es legible como
// SQLite estándar, se recupera con la misma DMK y falla con otra.
//
// Ejecución:
//   flutter test integration_test/local_store_cipher_test.dart -d <device>
//
// No forma parte del runtime de la aplicación.

// ignore_for_file: avoid_print

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/models/conversation.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';
import 'package:qbola/infra/repository/drift_repositories.dart';
import 'package:qbola/infra/storage/in_memory_key_store.dart';
import 'package:qbola/infra/storage/local_store.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('P2: la BD local se crea cifrada con SQLCipher', (
    WidgetTester tester,
  ) async {
    final sodium = await loadSodiumSumo();
    final crypto = LibsodiumCryptoProvider(sodium);
    final dir = await Directory.systemTemp.createTemp('qbola_p2_');
    final dbFile = File(
      '${dir.path}${Platform.pathSeparator}$kLocalStoreFileName',
    );

    // 1) El binario del dispositivo expone SQLCipher.
    final probe = sqlite3.openInMemory();
    final cipher =
        probe.select('PRAGMA cipher_version;').first.values.first as String?;
    probe.close();
    expect(cipher, isNotNull, reason: 'el build no incluye SQLCipher');
    print('SQLCipher (dispositivo) ===> $cipher');

    SqliteLocalStore newStore(InMemoryKeyStore keyStore) => SqliteLocalStore(
      directory: dir,
      keyStore: keyStore,
      crypto: crypto,
    );

    final keyStore = InMemoryKeyStore();
    await keyStore.storeMasterKey(crypto.secureRandomBytes(32));

    // 2) Crear la base y escribir datos.
    final store = newStore(keyStore);
    await store.initialize();
    await DriftConversationRepository(store.database).upsert(
      Conversation(
        id: const ConversationId('c1'),
        contactId: const ContactId('ct1'),
      ),
    );
    await store.close();

    // 3) El fichero NO debe ser SQLite en claro.
    final bytes = await dbFile.readAsBytes();
    expect(
      String.fromCharCodes(bytes.sublist(0, 16)),
      isNot(startsWith('SQLite format 3')),
      reason: 'la base de datos no está cifrada',
    );

    // 4) Reabrir con la misma DMK recupera los datos.
    final reopened = newStore(keyStore);
    await reopened.initialize();
    final loaded = await DriftConversationRepository(
      reopened.database,
    ).findById(const ConversationId('c1'));
    expect(loaded, isNotNull);
    await reopened.close();

    // 5) Con otra DMK la apertura falla (sin fallback silencioso).
    await keyStore.deleteMasterKey();
    await keyStore.storeMasterKey(crypto.secureRandomBytes(32));
    await expectLater(
      newStore(keyStore).initialize(),
      throwsA(isA<StorageFailure>()),
    );

    await dir.delete(recursive: true);
  });
}
