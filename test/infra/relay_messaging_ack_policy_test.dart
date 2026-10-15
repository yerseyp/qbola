// P0.1 · ACK selectivo por lista blanca en `RelayMessaging._onEnvelope`.
//
// Se ejercita el cableado real (identidad + almacén cifrado + blobs +
// `LocalMessagingService`) con un cliente de relay falso que **registra** los
// acks. Se demuestra que:
//  - un sobre permanente y estructural se acusa (deja de redescargarse);
//  - un sobre en cuarentena o de cripto ambiguo NO se acusa;
//  - un fallo de almacenamiento NO provoca un ack accidental.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/core/codec/base32.dart';
import 'package:qbola/domain/contracts/relay_client.dart';
import 'package:qbola/domain/identity/identity_factory.dart';
import 'package:qbola/domain/identity/identity_material.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/envelope_constants.dart' show kMessageIdBytes;
import 'package:qbola/domain/models/identifiers.dart';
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

/// Cliente de relay que **registra** los acks y sirve una cola configurable.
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

final class _Harness {
  _Harness({
    required this.dir,
    required this.store,
    required this.client,
    required this.relay,
  });

  final Directory dir;
  final SqliteLocalStore store;
  final _RecordingRelay client;
  final RelayMessaging relay;

  Future<void> close() async {
    await client.dispose();
    try {
      await store.close();
    } catch (_) {
      // Puede haberse cerrado ya en el escenario de fallo de almacenamiento.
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
  late IdentityMaterial carol;
  late _Harness harness;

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
    carol = factory.fromRootSeed(rootSeed: _seed(200), alias: Alias('carol'));

    final Directory dir = Directory.systemTemp.createTempSync('qbola_ack_');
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
    final RelayTransport transport = RelayTransport(client: client, clock: clock);
    harness = _Harness(
      dir: dir,
      store: store,
      client: client,
      relay: RelayMessaging(
        transport: transport,
        client: client,
        messaging: messaging,
      ),
    );
  });

  tearDown(() async {
    await harness.close();
  });

  /// Sella un sobre real de [from] a [to] (v2, con clave de intercambio).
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

  /// Sobre sintético (sin cripto real) para forzar fallos tempranos de `open()`.
  Envelope raw({
    required EnvelopeHint to,
    required EnvelopeHint from,
    required DateTime createdAt,
    int version = 1,
    Duration ttl = const Duration(hours: 1),
  }) => Envelope(
    version: version,
    id: EnvelopeId(crockfordBase32Encode(Uint8List(16))),
    recipientHint: to,
    senderHint: from,
    createdAt: createdAt,
    ttl: ttl,
    hopLimit: 8,
    ciphertext: Uint8List.fromList(List<int>.filled(32, 1)),
    signature: Uint8List.fromList(List<int>.filled(64, 2)),
    ephemeralPublicKey: Uint8List.fromList(List<int>.filled(32, 3)),
    nonce: Uint8List.fromList(List<int>.filled(24, 4)),
  );

  Future<void> deliver(Envelope envelope) async {
    harness.client.queue
      ..clear()
      ..add(envelope);
    await harness.relay.backfill();
  }

  EnvelopeHint bobHint() => envelopes.hintFor(bob.identity.signingKey);
  EnvelopeHint aliceHint() => envelopes.hintFor(alice.identity.signingKey);
  EnvelopeHint carolHint() => envelopes.hintFor(carol.identity.signingKey);

  test('sobre válido → se persiste y se acusa', () async {
    final Envelope envelope = seal(from: alice, to: bob);
    await deliver(envelope);
    expect(harness.client.acks, <EnvelopeId>[envelope.id]);
  });

  test('NotAddressedToMe → se acusa (no es para mí)', () async {
    await deliver(
      raw(to: carolHint(), from: aliceHint(), createdAt: clock.now()),
    );
    expect(harness.client.acks, hasLength(1));
  });

  test('EnvelopeExpired → se acusa (ya no es entregable)', () async {
    await deliver(
      raw(
        to: bobHint(),
        from: aliceHint(),
        createdAt: clock.now().subtract(const Duration(days: 2)),
      ),
    );
    expect(harness.client.acks, hasLength(1));
  });

  test('UnsupportedVersion → cuarentena: NO se acusa', () async {
    await deliver(
      raw(
        to: bobHint(),
        from: aliceHint(),
        createdAt: clock.now(),
        version: 2,
      ),
    );
    expect(harness.client.acks, isEmpty);
  });

  test('ClockSkewExceeded → cuarentena: NO se acusa', () async {
    await deliver(
      raw(
        to: bobHint(),
        from: aliceHint(),
        createdAt: clock.now().add(const Duration(days: 1)),
      ),
    );
    expect(harness.client.acks, isEmpty);
  });

  test('SignatureInvalid → cuarentena: NO se acusa (cripto ambiguo)', () async {
    final Envelope sealed = seal(from: alice, to: bob);
    final Uint8List signature = sealed.signature;
    signature[0] = signature[0] ^ 0xFF;
    await deliver(sealed.copyWith(signature: signature));
    expect(harness.client.acks, isEmpty);
  });

  test('DecryptionFailed → cuarentena: NO se acusa (cripto ambiguo)', () async {
    // Remitente desconocido: la firma se verifica DESPUÉS de descifrar, así que
    // un ciphertext alterado produce DecryptionFailed (no SignatureInvalid).
    final Envelope sealed = seal(from: carol, to: bob);
    final Uint8List ciphertext = sealed.ciphertext;
    ciphertext[0] = ciphertext[0] ^ 0xFF;
    await deliver(sealed.copyWith(ciphertext: ciphertext));
    expect(harness.client.acks, isEmpty);
  });

  test('fallo de almacenamiento → NO se acusa (no se pierde el mensaje)', () async {
    final Envelope envelope = seal(from: alice, to: bob);
    await harness.store.close();
    await deliver(envelope);
    expect(harness.client.acks, isEmpty);
  });
}
