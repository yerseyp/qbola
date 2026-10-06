import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/core/codec/base32.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/identity/identity_factory.dart';
import 'package:qbola/domain/identity/identity_material.dart';
import 'package:qbola/domain/identity/public_identity_id.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/envelope_constants.dart'
    show kEnvelopeHeaderBytesV1, kMessageIdBytes;
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/message.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/codec/envelope_codec_v1.dart';
import 'package:qbola/infra/codec/envelope_service.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';
import 'package:qbola/infra/messaging/local_messaging_service.dart';
import 'package:qbola/infra/repository/drift_repositories.dart';
import 'package:qbola/infra/storage/in_memory_key_store.dart';
import 'package:qbola/infra/storage/local_blob_store.dart';
import 'package:qbola/infra/storage/local_store.dart';

import '../../support/crypto_test_support.dart';

Uint8List _seed(int base) => Uint8List.fromList(
  List<int>.generate(kIdentityRootSeedBytes, (int i) => (base + i) & 0xFF),
);

MessageId _messageId(int seed) => MessageId(
  crockfordBase32Encode(
    Uint8List.fromList(
      List<int>.generate(kMessageIdBytes, (int i) => (seed + i) & 0xFF),
    ),
  ),
);

Uint8List _concat(List<List<int>> parts) {
  final Uint8List out = Uint8List(
    parts.fold<int>(0, (int sum, List<int> p) => sum + p.length),
  );
  var offset = 0;
  for (final List<int> part in parts) {
    out.setRange(offset, offset + part.length, part);
    offset += part.length;
  }
  return out;
}

void main() {
  late LibsodiumCryptoProvider crypto;
  late Directory dir;
  late InMemoryKeyStore keyStore;
  late FakeClock clock;
  late IdentityFactory factory;
  late EnvelopeService envelopes;
  late IdentityMaterial own;
  late IdentityMaterial peer;
  late IdentityMaterial third;
  late Contact peerContact;
  late SqliteLocalStore store;
  late DriftMessageRepository messages;
  late DriftConversationRepository conversations;
  late LocalBlobStore blobs;
  late LocalMessagingService service;
  late List<Contact> pendingContacts;

  setUpAll(() async {
    final sodium = await loadSodiumSumo(libraryPath: resolveLibsodiumPath());
    crypto = LibsodiumCryptoProvider(sodium);
  });

  setUp(() async {
    clock = FakeClock(DateTime.utc(2026, 1, 1, 12));
    factory = IdentityFactory(crypto: crypto, clock: clock);
    envelopes = EnvelopeService(crypto: crypto, clock: clock);
    own = factory.fromRootSeed(rootSeed: _seed(1), alias: Alias('yo'));
    peer = factory.fromRootSeed(rootSeed: _seed(100), alias: Alias('mamá'));
    third = factory.fromRootSeed(rootSeed: _seed(200), alias: Alias('otro'));
    peerContact = Contact(
      id: const ContactId('contact-mama'),
      alias: peer.identity.alias,
      signingKey: peer.identity.signingKey,
      exchangeKey: peer.identity.exchangeKey,
      fingerprint: Fingerprint('AAAA-BBBB-CCCC-DDDD'),
      status: ContactStatus.accepted,
      source: ContactSource.qr,
      addedAt: clock.now(),
      verifiedAt: clock.now(),
    );

    dir = Directory.systemTemp.createTempSync('qbola_incoming_test');
    keyStore = InMemoryKeyStore();
    await keyStore.storeMasterKey(crypto.secureRandomBytes(32));
    store = SqliteLocalStore(directory: dir, keyStore: keyStore, crypto: crypto);
    await store.initialize();
    messages = DriftMessageRepository(store.database);
    conversations = DriftConversationRepository(store.database);
    blobs = LocalBlobStore(directory: dir, keyStore: keyStore, crypto: crypto);
    pendingContacts = <Contact>[];
    service = LocalMessagingService(
      store: store,
      localIdentity: own.identity,
      contacts: () => <Contact>[peerContact],
      conversations: conversations,
      messages: messages,
      outbox: DriftOutboxRepository(store.database),
      blobs: blobs,
      envelopes: envelopes,
      crypto: crypto,
      clock: clock,
      exchangeSecretKey: () => own.exchangeSecretKey,
      onPendingContact: (Contact contact) async => pendingContacts.add(contact),
    );
  });

  tearDown(() async {
    await store.close();
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
  });

  ConversationId localConversation() => envelopes.deriveConversationId(
    own.identity.signingKey,
    peer.identity.signingKey,
  );

  /// Sella un envelope de [sender] hacia [recipient].
  Envelope seal({
    required IdentityMaterial sender,
    required IdentityMaterial recipient,
    required MessageId messageId,
    required ConversationId conversationId,
    required String body,
    required int seq,
    MessageContentType contentType = MessageContentType.text,
  }) => envelopes.seal(
    senderSigningKey: sender.identity.signingKey,
    senderSigningSecretKey: sender.signingSecretKey,
    senderExchangeKey: sender.identity.exchangeKey,
    senderAlias: sender.identity.alias.value,
    recipientSigningKey: recipient.identity.signingKey,
    recipientExchangeKey: recipient.identity.exchangeKey,
    messageId: messageId,
    conversationId: conversationId,
    contentType: contentType,
    body: Uint8List.fromList(utf8.encode(body)),
    seq: seq,
    createdAt: clock.now(),
  );

  int blobFileCount() {
    final Directory d = Directory(
      '${dir.path}${Platform.pathSeparator}$kBlobStoreDirectoryName',
    );
    if (!d.existsSync()) {
      return 0;
    }
    return d
        .listSync()
        .whereType<File>()
        .where((File f) => f.path.endsWith('.$kBlobStoreFileExtension'))
        .length;
  }

  test('sobre válido → mensaje, conversación y blob correctos', () async {
    final MessageId id = _messageId(1);
    final ConversationId convId = localConversation();
    final envelope = seal(
      sender: peer,
      recipient: own,
      messageId: id,
      conversationId: convId,
      body: 'hola desde mamá 👋',
      seq: 7,
    );

    await service.handleIncoming(envelope);

    final Message? stored = await messages.findById(id);
    expect(stored, isNotNull);
    expect(stored!.conversationId, convId);
    expect(stored.senderId, IdentityId(peerContact.id.value));
    expect(stored.recipientId, own.identity.id);
    expect(stored.seq, 7);
    expect(stored.contentType, MessageContentType.text);
    expect(
      utf8.decode(await blobs.read(stored.payloadRef!)),
      'hola desde mamá 👋',
    );

    final conv = await conversations.findById(convId);
    expect(conv, isNotNull);
    expect(conv!.contactId, peerContact.id);
    expect(conv.lastMessageAt, envelope.createdAt);
  });

  test('ciphertext manipulado → DecryptionFailed, sin persistir', () async {
    final MessageId id = _messageId(2);
    final envelope = seal(
      sender: peer,
      recipient: own,
      messageId: id,
      conversationId: localConversation(),
      body: 'secreto',
      seq: 1,
    );
    // Firma válida sobre un ciphertext alterado → falla el AEAD (no la firma).
    final Uint8List header = Uint8List.sublistView(
      EnvelopeCodecV1().encode(envelope),
      0,
      kEnvelopeHeaderBytesV1,
    );
    final Uint8List badCiphertext = Uint8List.fromList(envelope.ciphertext);
    badCiphertext[5] ^= 0xFF;
    final Envelope forged = envelope.copyWith(
      ciphertext: badCiphertext,
      signature: crypto.sign(
        message: _concat(<List<int>>[header, badCiphertext]),
        secretKey: peer.signingSecretKey,
      ),
    );

    await expectLater(
      service.handleIncoming(forged),
      throwsA(isA<DecryptionFailed>()),
    );
    expect(await messages.exists(id), isFalse);
    expect(blobFileCount(), 0);
  });

  test('firma inválida → SignatureInvalid, sin persistir', () async {
    final MessageId id = _messageId(3);
    final envelope = seal(
      sender: peer,
      recipient: own,
      messageId: id,
      conversationId: localConversation(),
      body: 'x',
      seq: 1,
    );
    final Envelope forged = envelope.copyWith(signature: Uint8List(64));

    await expectLater(
      service.handleIncoming(forged),
      throwsA(isA<SignatureInvalid>()),
    );
    expect(await messages.exists(id), isFalse);
    expect(blobFileCount(), 0);
  });

  test('envelope/messageId duplicado → no duplica (idempotente)', () async {
    final ConversationId convId = localConversation();
    final envelope = seal(
      sender: peer,
      recipient: own,
      messageId: _messageId(4),
      conversationId: convId,
      body: 'una sola vez',
      seq: 1,
    );

    await service.handleIncoming(envelope);
    await service.handleIncoming(envelope); // reenvío del mismo sobre

    expect(await messages.byConversation(convId), hasLength(1));
    expect(blobFileCount(), 1);
  });

  test('sobre para otro destinatario → NotAddressedToMe', () async {
    final envelope = seal(
      sender: peer,
      recipient: third, // sellado para otra identidad
      messageId: _messageId(5),
      conversationId: envelopes.deriveConversationId(
        peer.identity.signingKey,
        third.identity.signingKey,
      ),
      body: 'no es para mí',
      seq: 1,
    );

    await expectLater(
      service.handleIncoming(envelope),
      throwsA(isA<NotAddressedToMe>()),
    );
    expect(blobFileCount(), 0);
  });

  test('remitente desconocido → solicitud de mensaje (contacto pendiente)', () async {
    final IdentityMaterial stranger = factory.fromRootSeed(
      rootSeed: _seed(300),
      alias: Alias('desconocido'),
    );
    final ConversationId conversationId = envelopes.deriveConversationId(
      own.identity.signingKey,
      stranger.identity.signingKey,
    );
    final MessageId messageId = _messageId(6);
    final envelope = seal(
      sender: stranger,
      recipient: own,
      messageId: messageId,
      conversationId: conversationId,
      body: 'hola',
      seq: 1,
    );

    // Se acepta como **solicitud de mensaje**: se persiste y se avisa del
    // contacto pendiente (TOFU), en vez de rechazarlo.
    await service.handleIncoming(envelope);

    final Message? stored = await messages.findById(messageId);
    expect(stored, isNotNull);
    expect(stored!.conversationId, conversationId);
    expect(blobFileCount(), 1);

    expect(pendingContacts, hasLength(1));
    final Contact pending = pendingContacts.single;
    expect(pending.status, ContactStatus.pending);
    expect(pending.source, ContactSource.direct);
    expect(pending.signingKey, stranger.identity.signingKey);
    expect(pending.exchangeKey, stranger.identity.exchangeKey);
    expect(pending.alias.value, 'desconocido');
    expect(
      pending.id.value,
      buildPublicIdentityId(
        signingKey: stranger.identity.signingKey,
        crypto: crypto,
      ).value,
    );
  });

  test('remitente bloqueado → se descarta sin persistir', () async {
    final IdentityMaterial blocked = factory.fromRootSeed(
      rootSeed: _seed(400),
      alias: Alias('bloqueado'),
    );
    final Contact blockedContact = Contact(
      id: ContactId(
        buildPublicIdentityId(
          signingKey: blocked.identity.signingKey,
          crypto: crypto,
        ).value,
      ),
      alias: blocked.identity.alias,
      signingKey: blocked.identity.signingKey,
      exchangeKey: blocked.identity.exchangeKey,
      fingerprint: Fingerprint('EEEE-FFFF-GGGG-HHHH'),
      status: ContactStatus.blocked,
      source: ContactSource.direct,
      addedAt: clock.now(),
    );
    final LocalMessagingService withBlocked = LocalMessagingService(
      store: store,
      localIdentity: own.identity,
      contacts: () => <Contact>[peerContact, blockedContact],
      conversations: conversations,
      messages: messages,
      outbox: DriftOutboxRepository(store.database),
      blobs: blobs,
      envelopes: envelopes,
      crypto: crypto,
      clock: clock,
      exchangeSecretKey: () => own.exchangeSecretKey,
    );

    final MessageId messageId = _messageId(9);
    final envelope = seal(
      sender: blocked,
      recipient: own,
      messageId: messageId,
      conversationId: envelopes.deriveConversationId(
        own.identity.signingKey,
        blocked.identity.signingKey,
      ),
      body: 'no deberías ver esto',
      seq: 1,
    );

    await withBlocked.handleIncoming(envelope);

    expect(await messages.findById(messageId), isNull);
    expect(blobFileCount(), 0);
  });

  test('versión de envelope no soportada → rechazado limpiamente', () async {
    final MessageId id = _messageId(7);
    final envelope = seal(
      sender: peer,
      recipient: own,
      messageId: id,
      conversationId: localConversation(),
      body: 'x',
      seq: 1,
    );
    final Envelope v2 = Envelope(
      version: 2,
      id: envelope.id,
      recipientHint: envelope.recipientHint,
      senderHint: envelope.senderHint,
      createdAt: envelope.createdAt,
      ttl: envelope.ttl,
      hopLimit: envelope.hopLimit,
      ciphertext: envelope.ciphertext,
      signature: envelope.signature,
      ephemeralPublicKey: envelope.ephemeralPublicKey,
      nonce: envelope.nonce,
    );

    await expectLater(
      service.handleIncoming(v2),
      throwsA(isA<UnsupportedVersion>()),
    );
    expect(await messages.exists(id), isFalse);
    expect(blobFileCount(), 0);
  });

  test('conversationId ajeno → InvalidPayload', () async {
    final wrongConversation = envelopes.deriveConversationId(
      peer.identity.signingKey,
      third.identity.signingKey,
    );
    final envelope = seal(
      sender: peer,
      recipient: own,
      messageId: _messageId(8),
      conversationId: wrongConversation,
      body: 'x',
      seq: 1,
    );

    await expectLater(
      service.handleIncoming(envelope),
      throwsA(isA<InvalidPayload>()),
    );
    expect(blobFileCount(), 0);
  });

  test('el blob se recupera tras cerrar y reabrir el almacén', () async {
    final MessageId id = _messageId(9);
    final envelope = seal(
      sender: peer,
      recipient: own,
      messageId: id,
      conversationId: localConversation(),
      body: 'persistente tras reinicio',
      seq: 1,
    );
    await service.handleIncoming(envelope);
    await store.close();

    final SqliteLocalStore reopened = SqliteLocalStore(
      directory: dir,
      keyStore: keyStore,
      crypto: crypto,
    );
    await reopened.initialize();
    final Message? restored = await DriftMessageRepository(
      reopened.database,
    ).findById(id);
    expect(restored, isNotNull);
    expect(
      utf8.decode(await blobs.read(restored!.payloadRef!)),
      'persistente tras reinicio',
    );
    await reopened.close();
  });

  test('fallo de persistencia → rollback y blob compensado', () async {
    final ConversationId convId = localConversation();
    // Primero un mensaje con seq 5.
    await service.handleIncoming(
      seal(
        sender: peer,
        recipient: own,
        messageId: _messageId(10),
        conversationId: convId,
        body: 'primero',
        seq: 5,
      ),
    );
    final int blobsAfterFirst = blobFileCount();
    expect(blobsAfterFirst, 1);

    // Segundo mensaje, distinto id, mismo (conversationId, seq) → viola la
    // restricción UNIQUE(conversationId, seq) → la transacción falla.
    final MessageId collidingId = _messageId(50);
    await expectLater(
      service.handleIncoming(
        seal(
          sender: peer,
          recipient: own,
          messageId: collidingId,
          conversationId: convId,
          body: 'colisión',
          seq: 5,
        ),
      ),
      throwsA(anything),
    );

    // Sin estado parcial: ni el mensaje ni su blob sobreviven.
    expect(await messages.findById(collidingId), isNull);
    expect(await messages.byConversation(convId), hasLength(1));
    expect(blobFileCount(), blobsAfterFirst);
  });
}
