// P2.1 (Local Messaging PMVP): smoke test de dispositivo.
//
// Automatiza el núcleo crítico del smoke test de P2.1 sobre un dispositivo o
// emulador REAL:
//   - enviar mensajes (corto, largo, emojis/acentos, consecutivos → seq);
//   - aislar dos conversaciones (conversationId/seq/blobs no se mezclan);
//   - cerrar y reabrir el almacén → recuperar todo el texto;
//   - manipular un blob → la lectura DEBE fallar (nunca texto corrupto);
//   - comprobar que qbola.db y blobs/ existen y no contienen texto en claro.
//
// Ejecución:
//   flutter test integration_test/local_messaging_pmvp_test.dart -d <device>
//
// No forma parte del runtime de la aplicación.

// ignore_for_file: avoid_print

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/identity.dart';
import 'package:qbola/domain/models/message.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/codec/envelope_service.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';
import 'package:qbola/infra/messaging/local_messaging_service.dart';
import 'package:qbola/infra/repository/drift_repositories.dart';
import 'package:qbola/infra/storage/in_memory_key_store.dart';
import 'package:qbola/infra/storage/local_blob_store.dart';
import 'package:qbola/infra/storage/local_store.dart';

/// Dependencias de una "sesión" (almacén abierto), para reabrir tras cerrar.
final class _Session {
  _Session({
    required this.store,
    required this.blobs,
    required this.messages,
    required this.outbox,
    required this.service,
  });

  final SqliteLocalStore store;
  final LocalBlobStore blobs;
  final DriftMessageRepository messages;
  final DriftOutboxRepository outbox;
  final LocalMessagingService service;
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('P2.1 (PMVP): persistencia local cifrada y blobs', (
    WidgetTester tester,
  ) async {
    final crypto = LibsodiumCryptoProvider(await loadSodiumSumo());
    final clock = SystemClock();
    final dir = await Directory.systemTemp.createTemp('qbola_pmvp_');
    final keyStore = InMemoryKeyStore();
    await keyStore.storeMasterKey(crypto.secureRandomBytes(32));

    final identity = Identity(
      id: const IdentityId('qbl1:pmvp-local'),
      alias: Alias('yo'),
      signingKey: PublicSigningKey(crypto.generateSigningKeyPair().publicKey),
      exchangeKey: PublicExchangeKey(
        crypto.generateExchangeKeyPair().publicKey,
      ),
      createdAt: clock.now(),
      version: IdentityVersion(1),
    );
    Contact newContact(String id, String alias) => Contact(
      id: ContactId(id),
      alias: Alias(alias),
      signingKey: PublicSigningKey(crypto.generateSigningKeyPair().publicKey),
      exchangeKey: PublicExchangeKey(
        crypto.generateExchangeKeyPair().publicKey,
      ),
      fingerprint: Fingerprint('AAAA-BBBB-CCCC-DDDD'),
      status: ContactStatus.accepted,
      source: ContactSource.qr,
      addedAt: clock.now(),
      verifiedAt: clock.now(),
    );
    final mama = newContact('contact-mama', 'mamá');
    final primo = newContact('contact-primo', 'primo');

    EnvelopeService envelopes() =>
        EnvelopeService(crypto: crypto, clock: clock);

    Future<_Session> open() async {
      final store = SqliteLocalStore(
        directory: dir,
        keyStore: keyStore,
        crypto: crypto,
      );
      await store.initialize();
      final blobs = LocalBlobStore(
        directory: dir,
        keyStore: keyStore,
        crypto: crypto,
      );
      final messages = DriftMessageRepository(store.database);
      final outbox = DriftOutboxRepository(store.database);
      final service = LocalMessagingService(
        store: store,
        localIdentity: identity,
        contacts: () => <Contact>[mama, primo],
        conversations: DriftConversationRepository(store.database),
        messages: messages,
        outbox: outbox,
        blobs: blobs,
        envelopes: envelopes(),
        crypto: crypto,
        clock: clock,
      );
      return _Session(
        store: store,
        blobs: blobs,
        messages: messages,
        outbox: outbox,
        service: service,
      );
    }

    // --- Sesión 1: enviar ---
    final first = await open();
    final texts = <String>[
      'Hola',
      'Un mensaje bastante más largo para comprobar que el cuerpo se cifra, '
          'se guarda como blob y se recupera íntegro tras cerrar la app.',
      'Emoji: 👋🏠❤️ — acentos: ñ á é í ó ú ü',
      'Consecutivo 4',
      'Consecutivo 5',
    ];
    final refs = <BlobRef>[];
    final sent = <Message>[];
    ConversationId? mamaConversationId;
    for (final String text in texts) {
      final BlobRef ref = await first.blobs.put(
        Uint8List.fromList(utf8.encode(text)),
        contentType: 'text/plain',
      );
      final Message message = await first.service.createOutgoing(
        recipient: mama.id,
        contentType: MessageContentType.text,
        payloadRef: ref,
      );
      refs.add(ref);
      sent.add(message);
      mamaConversationId ??= message.conversationId;
    }
    print('QBOLA_PMVP mama conversationId=${mamaConversationId!.value}');
    expect(sent.map((Message m) => m.seq), <int>[1, 2, 3, 4, 5]);

    // Otra conversación: no debe mezclar seq ni conversationId.
    final BlobRef primoRef = await first.blobs.put(
      Uint8List.fromList(utf8.encode('primo uno')),
      contentType: 'text/plain',
    );
    final Message primoFirst = await first.service.createOutgoing(
      recipient: primo.id,
      contentType: MessageContentType.text,
      payloadRef: primoRef,
    );
    expect(primoFirst.seq, 1);
    expect(primoFirst.conversationId, isNot(mamaConversationId));
    expect(
      await first.outbox.due(clock.now()),
      hasLength(6),
      reason: 'cada mensaje saliente debe encolarse en outbox',
    );
    await first.store.close();

    // Ficheros en disco: qbola.db + blobs/ existen.
    final dbFile = File(
      '${dir.path}${Platform.pathSeparator}$kLocalStoreFileName',
    );
    final blobsDir = Directory(
      '${dir.path}${Platform.pathSeparator}$kBlobStoreDirectoryName',
    );
    expect(await dbFile.exists(), isTrue);
    expect(await blobsDir.exists(), isTrue);
    final blobFiles = blobsDir
        .listSync()
        .whereType<File>()
        .where((File f) => f.path.endsWith(kBlobStoreFileExtension))
        .toList();
    expect(blobFiles, hasLength(6));
    print('QBOLA_PMVP ficheros blob=${blobFiles.length}');

    // Ni la BD ni los blobs contienen el texto en claro.
    final Uint8List dbBytes = await dbFile.readAsBytes();
    expect(
      _containsAscii(dbBytes, 'Consecutivo 4'),
      isFalse,
      reason: 'la base de datos no debe contener texto en claro',
    );
    final Uint8List oneBlob = await blobFiles.first.readAsBytes();
    expect(
      _containsAscii(oneBlob, 'Consecutivo'),
      isFalse,
      reason: 'el blob no debe contener el texto en claro',
    );

    // --- Sesión 2: reabrir y verificar recuperación ---
    final second = await open();
    final restored = await second.messages.byConversation(
      mamaConversationId,
      limit: 50,
    );
    expect(restored, hasLength(5));
    expect(restored.map((Message m) => m.seq), <int>[1, 2, 3, 4, 5]);
    for (var i = 0; i < restored.length; i++) {
      final BlobRef? ref = restored[i].payloadRef;
      expect(ref, isNotNull);
      final String decoded = utf8.decode(await second.blobs.read(ref!));
      expect(decoded, texts[i], reason: 'el mensaje $i no se recuperó igual');
    }
    print('QBOLA_PMVP recuperados=${restored.length}');

    // Otro chat intacto y aislado.
    final primoRestored = await second.messages.byConversation(
      primoFirst.conversationId,
      limit: 50,
    );
    expect(primoRestored, hasLength(1));
    expect(primoRestored.single.seq, 1);

    // Manipulación de un blob: la lectura debe FALLAR, nunca devolver basura.
    final File target = File(
      '${blobsDir.path}${Platform.pathSeparator}'
      '${refs.first.id}.$kBlobStoreFileExtension',
    );
    final Uint8List tampered = await target.readAsBytes();
    tampered[tampered.length - 1] ^= 0x01;
    await target.writeAsBytes(tampered, flush: true);
    await expectLater(
      second.blobs.read(refs.first),
      throwsA(isA<StorageFailure>()),
    );
    print('QBOLA_PMVP blob manipulado rechazado correctamente');

    await second.store.close();
    await dir.delete(recursive: true);
  });
}

/// `true` si [haystack] contiene el texto ASCII [needle].
bool _containsAscii(Uint8List haystack, String needle) {
  final List<int> pattern = ascii.encode(needle);
  for (var i = 0; i + pattern.length <= haystack.length; i++) {
    var matches = true;
    for (var j = 0; j < pattern.length; j++) {
      if (haystack[i + j] != pattern[j]) {
        matches = false;
        break;
      }
    }
    if (matches) {
      return true;
    }
  }
  return false;
}
