// C9.18 · Recepción consciente del origen del transporte.
//
// Integra el cableado real (`DefaultTransportManager` + `RelayMessaging` +
// `LocalMessagingService` + almacén cifrado) con dos transportes: un LAN falso
// (que emite `ReceivedEnvelope` con origen `localNet` e identidad autenticada) y
// el relay real sobre un cliente falso. Verifica:
//  - el origen decide el acuse (LAN no acusa al relay; el relay sí);
//  - la deduplicación protege la persistencia aunque el mismo sobre llegue por
//    los dos caminos;
//  - un error/cierre de un transporte no interrumpe el otro;
//  - sin LAN, el comportamiento del relay no cambia.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/core/codec/base32.dart';
import 'package:qbola/domain/contracts/relay_client.dart';
import 'package:qbola/domain/contracts/transport.dart';
import 'package:qbola/domain/identity/identity_factory.dart';
import 'package:qbola/domain/identity/identity_material.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/envelope_constants.dart' show kMessageIdBytes;
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/peer_ref.dart';
import 'package:qbola/domain/models/received_envelope.dart';
import 'package:qbola/domain/models/transport.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/domain/services/mesh_dedup.dart';
import 'package:qbola/infra/codec/envelope_service.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';
import 'package:qbola/infra/messaging/local_messaging_service.dart';
import 'package:qbola/infra/messaging/relay_messaging.dart';
import 'package:qbola/infra/repository/drift_repositories.dart';
import 'package:qbola/infra/storage/in_memory_key_store.dart';
import 'package:qbola/infra/storage/local_blob_store.dart';
import 'package:qbola/infra/storage/local_store.dart';
import 'package:qbola/infra/transport/relay_transport.dart';
import 'package:qbola/infra/transport/transport_manager.dart';

import '../../support/crypto_test_support.dart';

Uint8List _seed(int base) => Uint8List.fromList(
  List<int>.generate(kIdentityRootSeedBytes, (int i) => (base + i) & 0xFF),
);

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

/// Cliente de relay que registra los acks y permite inyectar sobres y errores.
final class _RecordingRelay implements RelayClient {
  @override
  Future<void> prepareSession() async {}
  final List<Envelope> queue = <Envelope>[];
  final List<EnvelopeId> acks = <EnvelopeId>[];

  final StreamController<Envelope> _incoming =
      StreamController<Envelope>.broadcast();
  final StreamController<EnvelopeHint> _peers =
      StreamController<EnvelopeHint>.broadcast();

  @override
  Stream<Envelope> get incoming => _incoming.stream;

  @override
  Stream<EnvelopeHint> get peers => _peers.stream;

  void push(Envelope envelope) => _incoming.add(envelope);
  void pushError(Object error) => _incoming.addError(error);

  @override
  Future<void> start() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<void> dispose() async {
    if (!_incoming.isClosed) {
      await _incoming.close();
    }
    if (!_peers.isClosed) {
      await _peers.close();
    }
  }

  @override
  Future<RelayDepositOutcome> deposit(Envelope envelope) async =>
      RelayDepositOutcome.accepted;

  @override
  Future<List<Envelope>> fetch() async => List<Envelope>.of(queue);

  @override
  Future<void> ack(EnvelopeId envelopeId) async => acks.add(envelopeId);

  @override
  Future<void> registerPushToken(String? token) async {}
}

/// Transporte LAN falso: emite recepciones con origen y peer autenticado.
final class _FakeLanTransport implements Transport {
  final StreamController<ReceivedEnvelope> _incoming =
      StreamController<ReceivedEnvelope>.broadcast();
  final StreamController<TransportLink> _links =
      StreamController<TransportLink>.broadcast();
  bool _running = false;

  @override
  String get id => 'lan-fake';

  @override
  TransportKind get kind => TransportKind.localNet;

  @override
  TransportCapabilities get capabilities => TransportCapabilities(
    maxEnvelopeSizeBytes: 64 * 1024,
    requiresInternet: false,
  );

  @override
  Stream<ReceivedEnvelope> get incoming => _incoming.stream;

  @override
  Stream<TransportLink> get links => _links.stream;

  @override
  Future<void> start() async => _running = true;

  @override
  Future<void> stop() async => _running = false;

  @override
  Future<SendResult> send(Envelope envelope, PeerRef peer) async =>
      const SendUnreachable();

  @override
  Future<void> dispose() async {
    if (!_incoming.isClosed) {
      await _incoming.close();
    }
    if (!_links.isClosed) {
      await _links.close();
    }
  }

  void emit(Envelope envelope, {required IdentityId peer}) {
    if (_running) {
      _incoming.add(
        ReceivedEnvelope(
          envelope: envelope,
          origin: TransportKind.localNet,
          authenticatedPeerId: peer,
        ),
      );
    }
  }

  void pushError(Object error) => _incoming.addError(error);
}

final class _Harness {
  _Harness({
    required this.dir,
    required this.store,
    required this.client,
    required this.lan,
    required this.manager,
    required this.relay,
    required this.messages,
    required this.conversations,
  });

  final Directory dir;
  final SqliteLocalStore store;
  final _RecordingRelay client;
  final _FakeLanTransport? lan;
  final DefaultTransportManager manager;
  final RelayMessaging relay;
  final DriftMessageRepository messages;
  final DriftConversationRepository conversations;

  Future<void> close() async {
    await relay.dispose();
    await manager.dispose();
    await lan?.dispose();
    await client.dispose();
    try {
      await store.close();
    } catch (_) {
      // Puede haberse cerrado ya en algún escenario.
    }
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
  late IdentityMaterial bob;
  late IdentityMaterial alice;
  late _Harness harness;

  setUpAll(() async {
    final sodium = await loadSodiumSumo(libraryPath: resolveLibsodiumPath());
    crypto = LibsodiumCryptoProvider(sodium);
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  Future<_Harness> build({bool withLan = true}) async {
    clock = FakeClock(DateTime.utc(2026, 1, 1, 12));
    factory = IdentityFactory(crypto: crypto, clock: clock);
    envelopes = EnvelopeService(crypto: crypto, clock: clock);
    bob = factory.fromRootSeed(rootSeed: _seed(100), alias: Alias('bob'));
    alice = factory.fromRootSeed(rootSeed: _seed(1), alias: Alias('alice'));

    final Directory dir = Directory.systemTemp.createTempSync('qbola_origin_');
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
    final List<Contact> contacts = <Contact>[_contactFrom(alice, 'alice')];
    final LocalMessagingService messaging = LocalMessagingService(
      store: store,
      localIdentity: bob.identity,
      contacts: () => contacts,
      conversations: DriftConversationRepository(store.database),
      messages: DriftMessageRepository(store.database),
      outbox: DriftOutboxRepository(store.database),
      blobs: blobs,
      envelopes: envelopes,
      crypto: crypto,
      clock: clock,
      exchangeSecretKey: () => bob.exchangeSecretKey,
      signingSecretKey: () => bob.signingSecretKey,
    );
    final _RecordingRelay client = _RecordingRelay();
    final RelayTransport relayTransport = RelayTransport(
      client: client,
      clock: clock,
    );
    final _FakeLanTransport? lan = withLan ? _FakeLanTransport() : null;
    final DefaultTransportManager manager = DefaultTransportManager(
      transports: <Transport>[?lan, relayTransport],
    );
    final _Harness built = _Harness(
      dir: dir,
      store: store,
      client: client,
      lan: lan,
      manager: manager,
      relay: RelayMessaging(
        transport: relayTransport,
        client: client,
        messaging: messaging,
        manager: manager,
      ),
      messages: DriftMessageRepository(store.database),
      conversations: DriftConversationRepository(store.database),
    );
    await built.relay.start();
    return built;
  }

  setUp(() async {
    harness = await build();
  });

  tearDown(() async {
    await harness.close();
  });

  /// Sella un sobre real de [from] a [to].
  Envelope seal({required IdentityMaterial from, required IdentityMaterial to}) {
    final MessageId messageId = MessageId(
      crockfordBase32Encode(crypto.secureRandomBytes(kMessageIdBytes)),
    );
    return envelopes.seal(
      senderSigningKey: from.identity.signingKey,
      senderSigningSecretKey: from.signingSecretKey,
      recipientSigningKey: to.identity.signingKey,
      recipientExchangeKey: to.identity.exchangeKey,
      senderExchangeKey: from.identity.exchangeKey,
      senderAlias: from.identity.alias.value,
      messageId: messageId,
      conversationId: envelopes.deriveConversationId(
        from.identity.signingKey,
        to.identity.signingKey,
      ),
      contentType: MessageContentType.text,
      body: Uint8List.fromList(utf8.encode('hola')),
      seq: 1,
      createdAt: clock.now(),
    );
  }

  ConversationId conversation() => envelopes.deriveConversationId(
    alice.identity.signingKey,
    bob.identity.signingKey,
  );

  Future<Envelope> nextReceived() =>
      harness.relay.received.first.timeout(const Duration(seconds: 5));

  test('sobre por LAN: origen localNet, persiste y NO acusa al relay', () async {
    final Envelope envelope = seal(from: alice, to: bob);
    final Future<Envelope> got = nextReceived();
    harness.lan!.emit(envelope, peer: alice.identity.id);

    expect(await got, equals(envelope));
    expect(harness.client.acks, isEmpty, reason: 'la LAN ya acusó en el TCP');
    expect(
      await harness.messages.byConversation(conversation()),
      hasLength(1),
    );
  });

  test('sobre por relay: origen relay, persiste y acusa', () async {
    final Envelope envelope = seal(from: alice, to: bob);
    harness.client.queue
      ..clear()
      ..add(envelope);
    final Future<Envelope> got = nextReceived();
    await harness.relay.backfill();

    expect(await got, equals(envelope));
    expect(harness.client.acks, <EnvelopeId>[envelope.id]);
  });

  test('duplicado por LAN y relay: un solo mensaje persistido', () async {
    final Envelope envelope = seal(from: alice, to: bob);

    // Primero por LAN.
    final Future<Envelope> first = nextReceived();
    harness.lan!.emit(envelope, peer: alice.identity.id);
    await first;

    // Luego el mismo sobre por el relay (recién llegado al buzón).
    harness.client.queue
      ..clear()
      ..add(envelope);
    final Future<Envelope> second = nextReceived();
    await harness.relay.backfill();
    await second;

    expect(
      await harness.messages.byConversation(conversation()),
      hasLength(1),
      reason: 'el dedup por messageId evita la duplicación',
    );
    // El relay sí borra del buzón (el sobre estaba ahí); la LAN no interviene.
    expect(harness.client.acks, <EnvelopeId>[envelope.id]);
  });

  test('error del flujo LAN no interrumpe la recepción por relay', () async {
    harness.lan!.pushError(StateError('LAN caída'));
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final Envelope envelope = seal(from: alice, to: bob);
    harness.client.queue
      ..clear()
      ..add(envelope);
    final Future<Envelope> got = nextReceived();
    await harness.relay.backfill();

    expect(await got, equals(envelope));
    expect(harness.client.acks, <EnvelopeId>[envelope.id]);
  });

  test('cierre del relay no interrumpe la recepción por LAN', () async {
    await harness.client.dispose(); // cierra la entrada del relay
    await Future<void>.delayed(const Duration(milliseconds: 20));

    final Envelope envelope = seal(from: alice, to: bob);
    final Future<Envelope> got = nextReceived();
    harness.lan!.emit(envelope, peer: alice.identity.id);

    expect(await got, equals(envelope));
    expect(
      await harness.messages.byConversation(conversation()),
      hasLength(1),
    );
  });

  test('dispose cancela suscripciones y no relanza al recibir', () async {
    await harness.relay.dispose();
    expect(harness.relay.isRunning, isFalse);
    // Emitir tras el cierre no debe lanzar.
    harness.lan!.emit(seal(from: alice, to: bob), peer: alice.identity.id);
    await Future<void>.delayed(const Duration(milliseconds: 20));
  });

  test('sin LAN (Nearby desactivado): el relay persiste y acusa igual', () async {
    await harness.close();
    harness = await build(withLan: false);
    expect(harness.lan, isNull);

    final Envelope envelope = seal(from: alice, to: bob);
    harness.client.queue
      ..clear()
      ..add(envelope);
    final Future<Envelope> got = nextReceived();
    await harness.relay.backfill();

    expect(await got, equals(envelope));
    expect(harness.client.acks, <EnvelopeId>[envelope.id]);
  });

  test('5. forwarding ya procesado NO impide la entrega local', () async {
    final Envelope envelope = seal(from: alice, to: bob);
    // Simula que el dedup **de forwarding** ya marcó este sobre: es un mecanismo
    // distinto de la dedup transaccional por messageId que protege la persistencia.
    MeshDedup(clock: clock).markSeen(envelope.id);

    harness.client.queue
      ..clear()
      ..add(envelope);
    final Future<Envelope> got = nextReceived();
    await harness.relay.backfill();

    expect(await got, equals(envelope));
    expect(
      await harness.messages.byConversation(conversation()),
      hasLength(1),
    );
  });

  test('6. duplicado por relay y luego LAN: un solo mensaje persistido', () async {
    final Envelope envelope = seal(from: alice, to: bob);

    harness.client.queue
      ..clear()
      ..add(envelope);
    final Future<Envelope> first = nextReceived();
    await harness.relay.backfill();
    await first;

    final Future<Envelope> second = nextReceived();
    harness.lan!.emit(envelope, peer: alice.identity.id);
    await second;

    expect(
      await harness.messages.byConversation(conversation()),
      hasLength(1),
      reason: 'el orden LAN/relay no altera la deduplicación',
    );
    expect(harness.client.acks, <EnvelopeId>[envelope.id]);
  });

  test('11. sobre dirigido a mí se entrega local aunque no sea reenviable',
      () async {
    // `to: bob` (local): el sobre es para este nodo, no para reenviar.
    final Envelope envelope = seal(from: alice, to: bob);
    final Future<Envelope> got = nextReceived();
    harness.lan!.emit(envelope, peer: alice.identity.id);

    expect(await got, equals(envelope));
    expect(
      await harness.messages.byConversation(conversation()),
      hasLength(1),
    );
  });
}
