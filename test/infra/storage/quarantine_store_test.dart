// P0.2 · Persistencia de la cuarentena (Drift) + migración local v3 → v4.
//
// El payload custodiado es el sobre tal cual (ciphertext E2EE); la BD está
// cifrada con SQLCipher. La migración v4 es **aditiva**.

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/domain/models/conversation.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/quarantined_envelope.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';
import 'package:qbola/infra/repository/drift_repositories.dart';
import 'package:qbola/infra/storage/in_memory_key_store.dart';
import 'package:qbola/infra/storage/local_store.dart';

import '../../support/crypto_test_support.dart';

void main() {
  late LibsodiumCryptoProvider crypto;
  late Directory dir;
  late InMemoryKeyStore keyStore;
  final DateTime base = DateTime.utc(2026, 1, 1, 12);

  SqliteLocalStore newStore() =>
      SqliteLocalStore(directory: dir, keyStore: keyStore, crypto: crypto);

  QuarantinedEnvelope item(String id, {Duration ttl = const Duration(days: 1)}) =>
      QuarantinedEnvelope(
        id: EnvelopeId(id),
        payload: Uint8List.fromList(List<int>.filled(64, 9)),
        reason: 'SignatureInvalid',
        senderHint: 'peer-a',
        envelopeExpiresAt: base.add(const Duration(hours: 1)),
        firstSeenAt: base,
        lastAttemptAt: base,
        attempts: 0,
        appBuild: 7,
        lastRetryBuild: 7,
        identityFingerprint: 'AAAA-BBBB',
        quarantineExpiresAt: base.add(ttl),
      );

  setUpAll(() async {
    final sodium = await loadSodiumSumo(libraryPath: resolveLibsodiumPath());
    crypto = LibsodiumCryptoProvider(sodium);
  });

  setUp(() {
    dir = Directory.systemTemp.createTempSync('qbola_quarantine_test');
    keyStore = InMemoryKeyStore();
  });

  tearDown(() {
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
  });

  test('round-trip de la cuarentena (save/list/delete/deleteExpired/clear)', () async {
    await keyStore.storeMasterKey(crypto.secureRandomBytes(32));
    final store = newStore();
    await store.initialize();
    final repo = DriftQuarantineRepository(store.database);

    await repo.save(item('q1'));
    await repo.save(item('q2', ttl: const Duration(minutes: -1))); // ya expirado

    final List<QuarantinedEnvelope> all = await repo.all();
    expect(all.map((QuarantinedEnvelope e) => e.id.value).toSet(), <String>{
      'q1',
      'q2',
    });
    final QuarantinedEnvelope q1 =
        all.firstWhere((QuarantinedEnvelope e) => e.id.value == 'q1');
    expect(q1.payload.length, 64);
    expect(q1.reason, 'SignatureInvalid');
    expect(q1.senderHint, 'peer-a');
    expect(q1.appBuild, 7);
    expect(q1.quarantineExpiresAt, base.add(const Duration(days: 1)));

    await repo.deleteExpired(base);
    expect((await repo.all()).map((QuarantinedEnvelope e) => e.id.value), <String>['q1']);

    await repo.delete(const EnvelopeId('q1'));
    expect(await repo.all(), isEmpty);

    await repo.save(item('q3'));
    await repo.clear();
    expect(await repo.all(), isEmpty);

    await store.close();
  });

  test('migración v3 → v4: crea la tabla y conserva el historial', () async {
    await keyStore.storeMasterKey(crypto.secureRandomBytes(32));

    // 1) Estado "v4": hay datos previos (una conversación).
    final SqliteLocalStore first = newStore();
    await first.initialize();
    await DriftConversationRepository(
      first.database,
    ).upsert(Conversation(id: const ConversationId('c1'), contactId: const ContactId('contact')));
    // Simula una instalación v3: sin la tabla de cuarentena.
    await first.database.customStatement('DROP TABLE quarantine_envelopes');
    await first.database.customStatement('PRAGMA user_version = 3');
    await first.close();

    // 2) Reabrir: drift detecta v3 < v4 y ejecuta `onUpgrade`.
    final SqliteLocalStore upgraded = newStore();
    await upgraded.initialize();

    // La tabla nueva existe y es usable.
    final repo = DriftQuarantineRepository(upgraded.database);
    await repo.save(item('q1'));
    expect(await repo.all(), hasLength(1));

    // El historial previo sobrevivió.
    final conversation = await DriftConversationRepository(
      upgraded.database,
    ).findById(const ConversationId('c1'));
    expect(conversation, isNotNull);

    await upgraded.close();
  });
}
