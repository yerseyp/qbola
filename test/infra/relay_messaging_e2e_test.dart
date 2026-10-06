// P2.2 · 3.4.1 — E2E del cableado real: `RelayMessaging` sobre el relay
// store-and-forward, con dos nodos completos (almacén cifrado + blobs).
//
// Cubre el ciclo: sellar (sealOutgoing) → depositar → recibir → abrir +
// persistir → acusar (ack), y el escenario de B offline con backfill.

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/domain/identity/identity_factory.dart';
import 'package:qbola/domain/identity/identity_material.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/message.dart';
import 'package:qbola/domain/models/peer_ref.dart';
import 'package:qbola/domain/models/transport.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/codec/envelope_service.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';
import 'package:qbola/infra/messaging/local_messaging_service.dart';
import 'package:qbola/infra/messaging/relay_messaging.dart';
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

/// Contacto cuyo id **es** el identityId del peer, como en la app real (el
/// `ContactId` se construye desde el `identityId` del QR).
Contact _contactFrom(IdentityMaterial m, String alias) => Contact(
  id: ContactId(m.identity.id.value),
  alias: Alias(alias),
  signingKey: m.identity.signingKey,
  exchangeKey: m.identity.exchangeKey,
  fingerprint: Fingerprint('AAAA-BBBB-CCCC-DDDD'),
  status: ContactStatus.accepted,
  source: ContactSource.qr,
  addedAt: DateTime.utc(2026, 1, 1),
  verifiedAt: DateTime.utc(2026, 1, 1),
);

/// Nodo completo: identidad + almacén cifrado + blobs + cableado de relay.
final class _Node {
  _Node({
    required this.material,
    required this.dir,
    required this.store,
    required this.messages,
    required this.blobs,
    required this.messaging,
    required this.client,
    required this.transport,
    required this.relay,
    required this.contacts,
  });

  final IdentityMaterial material;
  final Directory dir;
  final SqliteLocalStore store;
  final DriftMessageRepository messages;
  final LocalBlobStore blobs;
  final LocalMessagingService messaging;
  final InMemoryRelayClient client;
  final RelayTransport transport;
  final RelayMessaging relay;
  final List<Contact> contacts;

  /// Crea un mensaje saliente con su cuerpo cifrado en el blob store.
  Future<Message> compose(String text, {required Contact to}) async {
    final BlobRef ref = await blobs.put(
      Uint8List.fromList(utf8.encode(text)),
      contentType: 'text/plain',
    );
    return messaging.createOutgoing(
      recipient: to.id,
      contentType: MessageContentType.text,
      payloadRef: ref,
    );
  }

  Future<void> dispose() async {
    await relay.dispose();
    await store.close();
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
  }
}

void main() {
  late LibsodiumCryptoProvider crypto;
  late FakeClock clock;
  late EnvelopeService envelopes;
  late IdentityFactory factory;
  late InMemoryRelay relay;

  setUpAll(() async {
    final sodium = await loadSodiumSumo(libraryPath: resolveLibsodiumPath());
    crypto = LibsodiumCryptoProvider(sodium);
    // Dos nodos = dos bases de datos en el mismo proceso (esperado aquí).
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  setUp(() {
    clock = FakeClock(DateTime.utc(2026, 1, 1, 12));
    factory = IdentityFactory(crypto: crypto, clock: clock);
    envelopes = EnvelopeService(crypto: crypto, clock: clock);
    relay = InMemoryRelay(clock: clock);
  });

  tearDown(() async {
    await relay.dispose();
  });

  Future<_Node> makeNode({
    required IdentityMaterial material,
    required IdentityMaterial peer,
  }) async {
    final Directory dir = Directory.systemTemp.createTempSync('qbola_relay_');
    final InMemoryKeyStore keyStore = InMemoryKeyStore();
    await keyStore.storeMasterKey(crypto.secureRandomBytes(32));
    final SqliteLocalStore store = SqliteLocalStore(
      directory: dir,
      keyStore: keyStore,
      crypto: crypto,
    );
    await store.initialize();
    final LocalBlobStore blobs = LocalBlobStore(
      directory: dir,
      keyStore: keyStore,
      crypto: crypto,
    );
    final List<Contact> contacts = <Contact>[
      _contactFrom(peer, peer.identity.alias.value),
    ];
    final LocalMessagingService messaging = LocalMessagingService(
      store: store,
      localIdentity: material.identity,
      contacts: () => contacts,
      conversations: DriftConversationRepository(store.database),
      messages: DriftMessageRepository(store.database),
      outbox: DriftOutboxRepository(store.database),
      blobs: blobs,
      envelopes: envelopes,
      crypto: crypto,
      clock: clock,
      exchangeSecretKey: () => material.exchangeSecretKey,
      signingSecretKey: () => material.signingSecretKey,
    );
    final InMemoryRelayClient client = InMemoryRelayClient(
      relay: relay,
      ownHint: envelopes.hintFor(material.identity.signingKey),
    );
    final RelayTransport transport = RelayTransport(client: client, clock: clock);
    return _Node(
      material: material,
      dir: dir,
      store: store,
      messages: DriftMessageRepository(store.database),
      blobs: blobs,
      messaging: messaging,
      client: client,
      transport: transport,
      relay: RelayMessaging(
        transport: transport,
        client: client,
        messaging: messaging,
      ),
      contacts: contacts,
    );
  }

  /// A y B con sus contactos cruzados.
  Future<({_Node a, _Node b})> pair() async {
    final IdentityMaterial alice = factory.fromRootSeed(
      rootSeed: _seed(1),
      alias: Alias('alice'),
    );
    final IdentityMaterial bob = factory.fromRootSeed(
      rootSeed: _seed(100),
      alias: Alias('bob'),
    );
    final _Node a = await makeNode(material: alice, peer: bob);
    final _Node b = await makeNode(material: bob, peer: alice);
    return (a: a, b: b);
  }

  test('A → B: sella, deposita, B persiste con ack y el relay queda vacío', () async {
    final nodes = await pair();
    await nodes.a.relay.start();
    await nodes.b.relay.start();

    final Message message = await nodes.a.compose(
      'hola, mamá',
      to: nodes.a.contacts.single,
    );

    final Future<Object?> received = nodes.b.relay.received.first;
    expect(await nodes.a.relay.send(message), equals(const SendAccepted()));
    await received.timeout(const Duration(seconds: 5));

    final Message? stored = await nodes.b.messages.findById(message.id);
    expect(stored, isNotNull);
    expect(stored!.senderId, nodes.a.material.identity.id);
    expect(
      utf8.decode(await nodes.b.blobs.read(stored.payloadRef!)),
      'hola, mamá',
    );

    // T7: tras persistir, B acusa y el relay deja de custodiar el sobre.
    expect(relay.stored, isEmpty);

    await nodes.a.dispose();
    await nodes.b.dispose();
  });

  test('B → A: la respuesta sigue el mismo camino', () async {
    final nodes = await pair();
    await nodes.a.relay.start();
    await nodes.b.relay.start();

    final Message reply = await nodes.b.compose(
      'recibido, hijo',
      to: nodes.b.contacts.single,
    );

    final Future<Object?> received = nodes.a.relay.received.first;
    expect(await nodes.b.relay.send(reply), equals(const SendAccepted()));
    await received.timeout(const Duration(seconds: 5));

    final Message? stored = await nodes.a.messages.findById(reply.id);
    expect(stored, isNotNull);
    expect(
      utf8.decode(await nodes.a.blobs.read(stored!.payloadRef!)),
      'recibido, hijo',
    );

    await nodes.a.dispose();
    await nodes.b.dispose();
  });

  test('B offline: A deposita; al arrancar B, el backfill recupera y acusa', () async {
    final nodes = await pair();
    await nodes.a.relay.start();
    // B todavía no está en línea.

    final Message message = await nodes.a.compose(
      'te escribo mientras duermes',
      to: nodes.a.contacts.single,
    );
    expect(await nodes.a.relay.send(message), equals(const SendAccepted()));
    expect(relay.stored, hasLength(1)); // custodiado, sin entregar

    // B vuelve: al arrancar hace backfill (pull, T6).
    await nodes.b.relay.start();

    final Message? stored = await nodes.b.messages.findById(message.id);
    expect(stored, isNotNull);
    expect(
      utf8.decode(await nodes.b.blobs.read(stored!.payloadRef!)),
      'te escribo mientras duermes',
    );
    expect(relay.stored, isEmpty);

    await nodes.a.dispose();
    await nodes.b.dispose();
  });

  test('sobre manipulado: B no lo persiste ni lo acusa', () async {
    final nodes = await pair();
    await nodes.a.relay.start();
    await nodes.b.relay.start();

    final Message message = await nodes.a.compose(
      'contenido legítimo',
      to: nodes.a.contacts.single,
    );
    // Se deposita un sobre con el ciphertext alterado (integridad rota).
    final Envelope tampered = (await nodes.a.messaging.sealOutgoing(message))
        .copyWith(
          ciphertext: Uint8List.fromList(
            List<int>.filled(message.payloadRef!.sizeBytes + 16, 0x7F),
          ),
        );
    final SendResult result = await nodes.a.relay.transport.send(
      tampered,
      PeerRef(
        transportAddress: tampered.recipientHint.value,
        kind: TransportKind.relay,
      ),
    );
    expect(result, equals(const SendAccepted()));

    await Future<void>.delayed(const Duration(milliseconds: 50));

    // No persistido y **sin acuse**: sigue en el relay (no se descarta en falso).
    expect(await nodes.b.messages.findById(message.id), isNull);
    expect(relay.stored, hasLength(1));

    await nodes.a.dispose();
    await nodes.b.dispose();
  });

  test('el payload que transporta el relay es opaco (nunca plaintext)', () async {
    final nodes = await pair();
    await nodes.a.relay.start();

    final Message message = await nodes.a.compose(
      'secreto-a-preservar',
      to: nodes.a.contacts.single,
    );
    final Envelope envelope = await nodes.a.messaging.sealOutgoing(message);
    await nodes.a.relay.transport.send(
      envelope,
      PeerRef(
        transportAddress: envelope.recipientHint.value,
        kind: TransportKind.relay,
      ),
    );

    final Uint8List ciphertext = relay.stored.single.ciphertext;
    expect(ciphertext, equals(envelope.ciphertext));
    expect(
      utf8.decode(ciphertext, allowMalformed: true),
      isNot(contains('secreto-a-preservar')),
    );

    await nodes.a.dispose();
    await nodes.b.dispose();
  });

  test('dedup: reentregar el mismo sobre no duplica el mensaje', () async {
    final nodes = await pair();
    await nodes.a.relay.start();
    await nodes.b.relay.start();

    final Message message = await nodes.a.compose(
      'una sola vez',
      to: nodes.a.contacts.single,
    );
    final Envelope envelope = await nodes.a.messaging.sealOutgoing(message);

    // B persiste el sobre y luego se reentrega el mismo: no debe duplicar.
    await nodes.b.messaging.handleIncoming(envelope);
    await nodes.b.messaging.handleIncoming(envelope);

    final ConversationId conversationId = envelopes.deriveConversationId(
      nodes.a.material.identity.signingKey,
      nodes.b.material.identity.signingKey,
    );
    final List<Message> rows = await nodes.b.messages.byConversation(
      conversationId,
      limit: 100,
    );
    expect(rows, hasLength(1));

    await nodes.a.dispose();
    await nodes.b.dispose();
  });
}
