// P0.2 · Wiring de la cuarentena en el camino de recepción (`RelayMessaging`).
//
// Verifica el traslado de custodia y, sobre todo, la garantía crítica:
// **si `put()` falla por cualquier motivo, NO se acusa** el sobre (permanece en
// el relay) — nunca "guardar falló → ACK → mensaje perdido".

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/core/codec/base32.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/contracts/quarantine_repository.dart';
import 'package:qbola/domain/contracts/relay_client.dart';
import 'package:qbola/domain/identity/identity_factory.dart';
import 'package:qbola/domain/identity/identity_material.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/envelope_constants.dart' show kMessageIdBytes;
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/message.dart';
import 'package:qbola/domain/models/quarantined_envelope.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/domain/services/envelope_quarantine.dart';
import 'package:qbola/infra/codec/envelope_codec_v1.dart';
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

import '../support/crypto_test_support.dart';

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

/// Repositorio de cuarentena en memoria, con fallo inyectable.
final class _FakeQuarantineRepo implements QuarantineRepository {
  final Map<String, QuarantinedEnvelope> items = <String, QuarantinedEnvelope>{};
  bool failAll = false;

  void _guard() {
    if (failAll) {
      throw const StorageFailure('cuarentena no disponible');
    }
  }

  @override
  Future<void> save(QuarantinedEnvelope item) async {
    _guard();
    items[item.id.value] = item;
  }

  @override
  Future<void> update(QuarantinedEnvelope item) async {
    _guard();
    items[item.id.value] = item;
  }

  @override
  Future<List<QuarantinedEnvelope>> all() async {
    _guard();
    return items.values.toList(growable: false);
  }

  @override
  Future<void> delete(EnvelopeId id) async => items.remove(id.value);

  @override
  Future<void> deleteExpired(DateTime now) async {
    items.removeWhere(
      (_, QuarantinedEnvelope i) => !i.quarantineExpiresAt.isAfter(now),
    );
  }

  @override
  Future<void> clear() async => items.clear();
}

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

void main() {
  late LibsodiumCryptoProvider crypto;
  late FakeClock clock;
  late EnvelopeService envelopes;
  late IdentityFactory factory;
  late IdentityMaterial bob;
  late IdentityMaterial alice;
  late Directory dir;
  late SqliteLocalStore store;
  late DriftMessageRepository messages;
  late LocalMessagingService messaging;
  late _RecordingRelay client;
  late _FakeQuarantineRepo quarantineRepo;

  setUpAll(() async {
    final sodium = await loadSodiumSumo(libraryPath: resolveLibsodiumPath());
    crypto = LibsodiumCryptoProvider(sodium);
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  });

  setUp(() async {
    clock = FakeClock(DateTime.utc(2026, 1, 1, 12));
    factory = IdentityFactory(crypto: crypto, clock: clock);
    envelopes = EnvelopeService(crypto: crypto, clock: clock);
    bob = factory.fromRootSeed(rootSeed: _seed(100), alias: Alias('bob'));
    alice = factory.fromRootSeed(rootSeed: _seed(1), alias: Alias('alice'));

    dir = Directory.systemTemp.createTempSync('qbola_quarantine_wire_');
    final InMemoryKeyStore keyStore = InMemoryKeyStore();
    await keyStore.storeMasterKey(crypto.secureRandomBytes(32));
    store = SqliteLocalStore(directory: dir, keyStore: keyStore, crypto: crypto);
    await store.initialize();
    final LocalBlobStore blobs = LocalBlobStore(
      directory: dir,
      keyStore: keyStore,
      crypto: crypto,
    );
    messages = DriftMessageRepository(store.database);
    messaging = LocalMessagingService(
      store: store,
      localIdentity: bob.identity,
      contacts: () => <Contact>[_contactFrom(alice, 'alice')],
      conversations: DriftConversationRepository(store.database),
      messages: messages,
      outbox: DriftOutboxRepository(store.database),
      blobs: blobs,
      envelopes: envelopes,
      crypto: crypto,
      clock: clock,
      exchangeSecretKey: () => bob.exchangeSecretKey,
      signingSecretKey: () => bob.signingSecretKey,
    );
    client = _RecordingRelay();
    quarantineRepo = _FakeQuarantineRepo();
  });

  tearDown(() async {
    await client.dispose();
    try {
      await store.close();
    } catch (_) {
      // Puede estar ya cerrada.
    }
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
  });

  EnvelopeQuarantine engine({int appBuild = 0}) => EnvelopeQuarantine(
    repository: quarantineRepo,
    clock: clock,
    appBuild: appBuild,
    identityFingerprint: 'me',
  );

  RelayMessaging buildRelay(EnvelopeQuarantine quarantine) => RelayMessaging(
    transport: RelayTransport(client: client, clock: clock),
    client: client,
    messaging: messaging,
    codec: EnvelopeCodecV1(),
    quarantine: quarantine,
  );

  Envelope sealedAliceToBob() {
    final MessageId messageId = MessageId(
      crockfordBase32Encode(crypto.secureRandomBytes(kMessageIdBytes)),
    );
    return envelopes.seal(
      senderSigningKey: alice.identity.signingKey,
      senderSigningSecretKey: alice.signingSecretKey,
      recipientSigningKey: bob.identity.signingKey,
      recipientExchangeKey: bob.identity.exchangeKey,
      senderExchangeKey: alice.identity.exchangeKey,
      senderAlias: alice.identity.alias.value,
      messageId: messageId,
      conversationId: envelopes.deriveConversationId(
        alice.identity.signingKey,
        bob.identity.signingKey,
      ),
      contentType: MessageContentType.text,
      body: Uint8List.fromList(utf8.encode('hola')),
      seq: 1,
      createdAt: clock.now(),
    );
  }

  /// Sobre A→B con la firma alterada → `SignatureInvalid` (clase cuarentena).
  Envelope tamperedSignature() {
    final Envelope sealed = sealedAliceToBob();
    final Uint8List signature = sealed.signature;
    signature[0] = signature[0] ^ 0xFF;
    return sealed.copyWith(signature: signature);
  }

  Future<void> deliver(RelayMessaging relay, Envelope envelope) async {
    client.queue
      ..clear()
      ..add(envelope);
    await relay.backfill();
  }

  test('SignatureInvalid + custodia durable → se acusa y se custodia', () async {
    final RelayMessaging relay = buildRelay(engine());
    final Envelope envelope = tamperedSignature();

    await deliver(relay, envelope);

    expect(client.acks, <EnvelopeId>[envelope.id]); // traslado: sí acusa
    expect(quarantineRepo.items, hasLength(1));
    expect(quarantineRepo.items[envelope.id.value]!.reason, 'SignatureInvalid');
    expect(quarantineRepo.items[envelope.id.value]!.payload, isNotEmpty);
  });

  test('si put() falla → NO se acusa (el sobre queda en el relay)', () async {
    quarantineRepo.failAll = true;
    final RelayMessaging relay = buildRelay(engine());

    await deliver(relay, tamperedSignature());

    // Garantía crítica: nunca "guardar falló → ACK → mensaje perdido".
    expect(client.acks, isEmpty);
    expect(quarantineRepo.items, isEmpty);
  });

  test('revalidate: un sobre recuperable se persiste y sale de cuarentena',
      () async {
    // Se siembra la cuarentena con un sobre VÁLIDO (como si antes fallara) y una
    // marca de build anterior, para que sea elegible.
    final Envelope valid = sealedAliceToBob();
    final Uint8List bytes = EnvelopeCodecV1().encode(valid);
    quarantineRepo.items[valid.id.value] = QuarantinedEnvelope(
      id: valid.id,
      payload: bytes,
      reason: 'SignatureInvalid',
      firstSeenAt: clock.now(),
      lastAttemptAt: clock.now(),
      attempts: 0,
      appBuild: 0,
      lastRetryBuild: 0,
      identityFingerprint: 'me',
      quarantineExpiresAt: clock.now().add(const Duration(days: 1)),
    );

    final RelayMessaging relay = buildRelay(engine(appBuild: 1));
    final QuarantineRevalidationReport? report = await relay
        .revalidateQuarantine();

    expect(report, isNotNull);
    expect(report!.recovered, 1);
    expect(quarantineRepo.items, isEmpty);
    final ConversationId conversationId = envelopes.deriveConversationId(
      alice.identity.signingKey,
      bob.identity.signingKey,
    );
    final List<Message> stored = await messages.byConversation(
      conversationId,
      limit: 10,
    );
    expect(stored, hasLength(1)); // el mensaje se persistió al recuperarse
    expect(client.acks, isEmpty); // ya se acusó al custodiar; aquí no hay relay
  });
}
