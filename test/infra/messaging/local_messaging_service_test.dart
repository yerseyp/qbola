import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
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

import '../../support/crypto_test_support.dart';

Identity _identity(LibsodiumCryptoProvider crypto, DateTime now) => Identity(
  id: const IdentityId('qbl1:test-local'),
  alias: Alias('yo'),
  signingKey: PublicSigningKey(crypto.generateSigningKeyPair().publicKey),
  exchangeKey: PublicExchangeKey(crypto.generateExchangeKeyPair().publicKey),
  createdAt: now,
  version: IdentityVersion(1),
);

Contact _contact(LibsodiumCryptoProvider crypto, DateTime now) => Contact(
  id: const ContactId('contact-mama'),
  alias: Alias('mamá'),
  signingKey: PublicSigningKey(crypto.generateSigningKeyPair().publicKey),
  exchangeKey: PublicExchangeKey(crypto.generateExchangeKeyPair().publicKey),
  fingerprint: Fingerprint('ABCD-EFGH-JKMN-PQRS'),
  status: ContactStatus.accepted,
  source: ContactSource.qr,
  addedAt: now,
  verifiedAt: now,
);

void main() {
  late LibsodiumCryptoProvider crypto;
  late Directory dir;
  late InMemoryKeyStore keyStore;
  late FakeClock clock;
  late Identity identity;
  late Contact contact;

  setUpAll(() async {
    final sodium = await loadSodiumSumo(libraryPath: resolveLibsodiumPath());
    crypto = LibsodiumCryptoProvider(sodium);
  });

  setUp(() {
    dir = Directory.systemTemp.createTempSync('qbola_messaging_test');
    keyStore = InMemoryKeyStore();
    clock = FakeClock(DateTime.utc(2026, 3, 1, 10));
    identity = _identity(crypto, clock.now());
    contact = _contact(crypto, clock.now());
  });

  tearDown(() {
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
  });

  test('createOutgoing persiste mensaje, conversación y outbox', () async {
    await keyStore.storeMasterKey(crypto.secureRandomBytes(32));
    final store = SqliteLocalStore(
      directory: dir,
      keyStore: keyStore,
      crypto: crypto,
    );
    await store.initialize();
    final messages = DriftMessageRepository(store.database);
    final conversations = DriftConversationRepository(store.database);
    final outbox = DriftOutboxRepository(store.database);
    final blobs = LocalBlobStore(
      directory: dir,
      keyStore: keyStore,
      crypto: crypto,
    );
    final envelopes = EnvelopeService(crypto: crypto, clock: clock);
    final service = LocalMessagingService(
      store: store,
      localIdentity: identity,
      contacts: () => <Contact>[contact],
      conversations: conversations,
      messages: messages,
      outbox: outbox,
      blobs: blobs,
      envelopes: envelopes,
      crypto: crypto,
      clock: clock,
    );

    final Uint8List body = Uint8List.fromList(utf8.encode('hola, mamá'));
    final BlobRef ref = await blobs.put(body, contentType: 'text/plain');
    final Message message = await service.createOutgoing(
      recipient: contact.id,
      contentType: MessageContentType.text,
      payloadRef: ref,
    );

    expect(message.seq, 1);
    expect(message.senderId, identity.id);
    expect(message.recipientId, IdentityId(contact.id.value));
    expect(
      message.conversationId,
      envelopes.deriveConversationId(identity.signingKey, contact.signingKey),
    );

    final Message? stored = await messages.findById(message.id);
    expect(stored, isNotNull);
    expect(stored!.payloadRef, ref);

    final conv = await conversations.findById(message.conversationId);
    expect(conv, isNotNull);
    expect(conv!.contactId, contact.id);
    expect(conv.lastMessageAt, clock.now());

    final due = await outbox.due(clock.now());
    expect(due.map((e) => e.messageId.value), <String>[message.id.value]);
    expect(due.single.state, OutboxState.queued);

    await store.close();
  });

  test('seq incrementa por conversación y el contacto desconocido falla', () async {
    await keyStore.storeMasterKey(crypto.secureRandomBytes(32));
    final store = SqliteLocalStore(
      directory: dir,
      keyStore: keyStore,
      crypto: crypto,
    );
    await store.initialize();
    final service = LocalMessagingService(
      store: store,
      localIdentity: identity,
      contacts: () => <Contact>[contact],
      conversations: DriftConversationRepository(store.database),
      messages: DriftMessageRepository(store.database),
      outbox: DriftOutboxRepository(store.database),
      blobs: LocalBlobStore(directory: dir, keyStore: keyStore, crypto: crypto),
      envelopes: EnvelopeService(crypto: crypto, clock: clock),
      crypto: crypto,
      clock: clock,
    );

    final Message first = await service.createOutgoing(
      recipient: contact.id,
      contentType: MessageContentType.text,
    );
    final Message second = await service.createOutgoing(
      recipient: contact.id,
      contentType: MessageContentType.text,
    );
    expect(first.seq, 1);
    expect(second.seq, 2);

    await expectLater(
      service.createOutgoing(
        recipient: const ContactId('desconocido'),
        contentType: MessageContentType.text,
      ),
      throwsA(isA<InvalidContact>()),
    );

    await store.close();
  });

  test('el texto persiste: tras reabrir, el blob recupera el contenido', () async {
    await keyStore.storeMasterKey(crypto.secureRandomBytes(32));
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
    final service = LocalMessagingService(
      store: store,
      localIdentity: identity,
      contacts: () => <Contact>[contact],
      conversations: DriftConversationRepository(store.database),
      messages: DriftMessageRepository(store.database),
      outbox: DriftOutboxRepository(store.database),
      blobs: blobs,
      envelopes: EnvelopeService(crypto: crypto, clock: clock),
      crypto: crypto,
      clock: clock,
    );

    const String text = 'nos vemos el domingo';
    final BlobRef ref = await blobs.put(
      Uint8List.fromList(utf8.encode(text)),
      contentType: 'text/plain',
    );
    final Message message = await service.createOutgoing(
      recipient: contact.id,
      contentType: MessageContentType.text,
      payloadRef: ref,
    );
    await store.close();

    // Reabre con la misma DMK.
    final reopened = SqliteLocalStore(
      directory: dir,
      keyStore: keyStore,
      crypto: crypto,
    );
    await reopened.initialize();
    final restored = await DriftMessageRepository(
      reopened.database,
    ).findById(message.id);
    expect(restored, isNotNull);

    final decoded = utf8.decode(await blobs.read(restored!.payloadRef!));
    expect(decoded, text);

    await reopened.close();
  });
}
