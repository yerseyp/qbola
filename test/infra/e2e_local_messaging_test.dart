import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/core/codec/base32.dart';
import 'package:qbola/domain/identity/identity_factory.dart';
import 'package:qbola/domain/identity/identity_material.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/envelope_constants.dart'
    show kMessageIdBytes;
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/message.dart';
import 'package:qbola/domain/models/message_payload.dart';
import 'package:qbola/domain/models/message_receipt.dart';
import 'package:qbola/domain/models/peer_ref.dart';
import 'package:qbola/domain/models/received_envelope.dart';
import 'package:qbola/domain/models/transport.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/codec/envelope_service.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';
import 'package:qbola/infra/messaging/local_messaging_service.dart';
import 'package:qbola/infra/repository/drift_repositories.dart';
import 'package:qbola/infra/storage/in_memory_key_store.dart';
import 'package:qbola/infra/storage/local_blob_store.dart';
import 'package:qbola/infra/storage/local_store.dart';
import 'package:qbola/infra/transport/in_memory_relay.dart';
import 'package:qbola/infra/transport/relay_transport.dart';

import '../support/crypto_test_support.dart';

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

Contact _contactFrom(IdentityMaterial m, String id, String alias) => Contact(
  id: ContactId(id),
  alias: Alias(alias),
  signingKey: m.identity.signingKey,
  exchangeKey: m.identity.exchangeKey,
  fingerprint: Fingerprint('AAAA-BBBB-CCCC-DDDD'),
  status: ContactStatus.accepted,
  source: ContactSource.qr,
  addedAt: DateTime.utc(2026, 1, 1),
  verifiedAt: DateTime.utc(2026, 1, 1),
);

void main() {
  late LibsodiumCryptoProvider crypto;
  late FakeClock clock;
  late IdentityFactory factory;
  late EnvelopeService envelopes;
  late IdentityMaterial alice;
  late IdentityMaterial bob;
  late Directory dir;
  late InMemoryKeyStore keyStore;
  late SqliteLocalStore store;
  late DriftMessageRepository messages;
  late LocalBlobStore blobs;
  late LocalMessagingService bobService;
  late InMemoryRelay relay;
  late RelayTransport aliceTransport;
  late RelayTransport bobTransport;
  late InMemoryRelayClient bobClient;

  setUpAll(() async {
    final sodium = await loadSodiumSumo(libraryPath: resolveLibsodiumPath());
    crypto = LibsodiumCryptoProvider(sodium);
  });

  setUp(() async {
    clock = FakeClock(DateTime.utc(2026, 1, 1, 12));
    factory = IdentityFactory(crypto: crypto, clock: clock);
    envelopes = EnvelopeService(crypto: crypto, clock: clock);
    alice = factory.fromRootSeed(rootSeed: _seed(1), alias: Alias('alice'));
    bob = factory.fromRootSeed(rootSeed: _seed(100), alias: Alias('bob'));
    final Contact aliceContact = _contactFrom(alice, 'contact-alice', 'alice');

    dir = Directory.systemTemp.createTempSync('qbola_e2e_');
    keyStore = InMemoryKeyStore();
    await keyStore.storeMasterKey(crypto.secureRandomBytes(32));
    store = SqliteLocalStore(directory: dir, keyStore: keyStore, crypto: crypto);
    await store.initialize();
    messages = DriftMessageRepository(store.database);
    blobs = LocalBlobStore(directory: dir, keyStore: keyStore, crypto: crypto);

    // Lado B: receptor.
    bobService = LocalMessagingService(
      store: store,
      localIdentity: bob.identity,
      contacts: () => <Contact>[aliceContact],
      conversations: DriftConversationRepository(store.database),
      messages: messages,
      outbox: DriftOutboxRepository(store.database),
      blobs: blobs,
      envelopes: envelopes,
      crypto: crypto,
      clock: clock,
      exchangeSecretKey: () => bob.exchangeSecretKey,
    );

    relay = InMemoryRelay(clock: clock);
    bobClient = InMemoryRelayClient(
      relay: relay,
      ownHint: envelopes.hintFor(bob.identity.signingKey),
    );
    bobTransport = RelayTransport(client: bobClient, clock: clock);
    aliceTransport = RelayTransport(
      client: InMemoryRelayClient(
        relay: relay,
        ownHint: envelopes.hintFor(alice.identity.signingKey),
      ),
      clock: clock,
    );
    await aliceTransport.start();
    await bobTransport.start();
  });

  tearDown(() async {
    await aliceTransport.dispose();
    await bobTransport.dispose();
    await relay.dispose();
    await store.close();
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
  });

  test('E2E local: sellar → relay → handleIncoming → mensaje visible', () async {
    final MessageId id = _messageId(9);
    final ConversationId conversationId = envelopes.deriveConversationId(
      alice.identity.signingKey,
      bob.identity.signingKey,
    );

    // A sella el sobre (ciphertext opaco para el relay).
    final Envelope envelope = envelopes.seal(
      senderSigningKey: alice.identity.signingKey,
      senderSigningSecretKey: alice.signingSecretKey,
      recipientSigningKey: bob.identity.signingKey,
      recipientExchangeKey: bob.identity.exchangeKey,
      messageId: id,
      conversationId: conversationId,
      contentType: MessageContentType.text,
      body: Uint8List.fromList(utf8.encode('hola, mamá')),
      seq: 1,
      createdAt: clock.now(),
    );

    // B consume el stream del transporte y persiste.
    final Completer<void> persisted = Completer<void>();
    final StreamSubscription<ReceivedEnvelope> sub = bobTransport.incoming.listen(
      (ReceivedEnvelope r) async {
        await bobService.handleIncoming(r.envelope);
        if (!persisted.isCompleted) {
          persisted.complete();
        }
      },
    );

    // A deposita en el relay (transporte ciego).
    expect(
      await aliceTransport.send(
        envelope,
        const PeerRef(transportAddress: 'bob'),
      ),
      equals(const SendAccepted()),
    );

    await persisted.future.timeout(const Duration(seconds: 5));
    await sub.cancel();

    // B: mensaje y texto visibles.
    final Message? stored = await messages.findById(id);
    expect(stored, isNotNull);
    expect(stored!.conversationId, conversationId);
    expect(utf8.decode(await blobs.read(stored.payloadRef!)), 'hola, mamá');

    // El relay solo custodió bytes; tras el ack queda vacío (T7).
    expect(relay.stored.single.ciphertext, equals(envelope.ciphertext));
    await bobClient.ack(envelope.id);
    expect(relay.stored, isEmpty);
  });

  test('E2E local: la cita (replyTo) viaja y se descifra en el receptor', () async {
    final Contact bobContact = _contactFrom(bob, 'contact-bob', 'bob');
    final LocalMessagingService aliceService = LocalMessagingService(
      store: store,
      localIdentity: alice.identity,
      contacts: () => <Contact>[bobContact],
      conversations: DriftConversationRepository(store.database),
      messages: DriftMessageRepository(store.database),
      outbox: DriftOutboxRepository(store.database),
      blobs: blobs,
      envelopes: envelopes,
      crypto: crypto,
      clock: clock,
      signingSecretKey: () => alice.signingSecretKey,
      exchangeSecretKey: () => alice.exchangeSecretKey,
    );

    final MessageId originalId = _messageId(3);
    final BlobRef ref = await blobs.put(
      Uint8List.fromList(utf8.encode('respuesta')),
      contentType: 'text/plain',
    );
    final Message outgoing = await aliceService.createOutgoing(
      recipient: bobContact.id,
      contentType: MessageContentType.text,
      payloadRef: ref,
      replyTo: originalId,
    );
    final Envelope env = await aliceService.sealOutgoing(outgoing);

    final MessagePayload payload = envelopes.open(
      envelope: env,
      ownSigningKey: bob.identity.signingKey,
      ownExchangeSecretKey: bob.exchangeSecretKey,
      resolveSenderSigningKey: (Uint8List _) => alice.identity.signingKey.bytes,
      allowUnknownSender: true,
    );
    expect(payload.replyTo, originalId);
  });

  test('E2E local: el acuse (T8) viaja como contentType receipt', () async {
    final Contact bobContact = _contactFrom(bob, 'contact-bob', 'bob');
    final LocalMessagingService aliceService = LocalMessagingService(
      store: store,
      localIdentity: alice.identity,
      contacts: () => <Contact>[bobContact],
      conversations: DriftConversationRepository(store.database),
      messages: DriftMessageRepository(store.database),
      outbox: DriftOutboxRepository(store.database),
      blobs: blobs,
      envelopes: envelopes,
      crypto: crypto,
      clock: clock,
      signingSecretKey: () => alice.signingSecretKey,
      exchangeSecretKey: () => alice.exchangeSecretKey,
    );

    final MessageId targetId = _messageId(11);
    final MessageReceipt receipt = MessageReceipt(
      kind: ReceiptKind.delivered,
      messageId: targetId,
    );
    final BlobRef ref = await blobs.put(
      receipt.encode(),
      contentType: 'application/json',
    );
    final Message outgoing = await aliceService.createOutgoing(
      recipient: bobContact.id,
      contentType: MessageContentType.receipt,
      payloadRef: ref,
    );
    final Envelope env = await aliceService.sealOutgoing(outgoing);

    final MessagePayload payload = envelopes.open(
      envelope: env,
      ownSigningKey: bob.identity.signingKey,
      ownExchangeSecretKey: bob.exchangeSecretKey,
      resolveSenderSigningKey: (Uint8List _) => alice.identity.signingKey.bytes,
      allowUnknownSender: true,
    );
    expect(payload.contentType, MessageContentType.receipt);
    expect(MessageReceipt.decode(payload.body).messageId, targetId);
  });
}
