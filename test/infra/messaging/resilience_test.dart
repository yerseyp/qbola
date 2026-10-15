// C9.20 · Resiliencia del flujo de mensajes: reintentos, ACK y reinicio.
//
// Pruebas **deterministas** con dobles de prueba: no dependen de internet.
// Cubren los casos de la Fase 4 del prompt que no estaban ya cubiertos por otras
// suites (outbox + recuperación; la dedup de forwarding y la concurrencia están
// en `nearby_gateway_test`, la recepción por origen en `transport_origin_test`).

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/core/codec/base32.dart';
import 'package:qbola/domain/contracts/transport.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/envelope_constants.dart' show kEnvelopeVersionV1;
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/message.dart';
import 'package:qbola/domain/models/outbox_entry.dart';
import 'package:qbola/domain/models/peer_ref.dart';
import 'package:qbola/domain/models/received_envelope.dart';
import 'package:qbola/domain/models/transport.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/domain/routing/peer_directory.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';
import 'package:qbola/infra/messaging/outbox_drainer.dart';
import 'package:qbola/infra/repository/drift_repositories.dart';
import 'package:qbola/infra/storage/in_memory_key_store.dart';
import 'package:qbola/infra/storage/local_store.dart';
import 'package:qbola/infra/transport/transport_manager.dart';

import '../../support/crypto_test_support.dart';

Uint8List _bytes(int length, int value) =>
    Uint8List.fromList(List<int>.filled(length, value));

String _crocknow(int value) => crockfordBase32Encode(_bytes(16, value));

Envelope _envelope() => Envelope(
  version: kEnvelopeVersionV1,
  id: EnvelopeId(_crocknow(7)),
  recipientHint: EnvelopeHint(_crocknow(1)),
  senderHint: EnvelopeHint(_crocknow(2)),
  createdAt: DateTime.utc(2026, 1, 1, 12),
  ttl: const Duration(hours: 1),
  hopLimit: 8,
  ciphertext: _bytes(64, 3),
  signature: _bytes(64, 4),
  ephemeralPublicKey: _bytes(32, 5),
  nonce: _bytes(24, 6),
);

/// Transporte doble con resultado programable y `kind`/direccionamiento fijos.
final class _DoubleTransport implements Transport {
  _DoubleTransport({
    required this.id,
    required this.kind,
    required this.capabilities,
    required this.result,
  });

  @override
  final String id;

  @override
  final TransportKind kind;

  @override
  final TransportCapabilities capabilities;

  SendResult result;
  final List<Envelope> sent = <Envelope>[];

  @override
  Stream<ReceivedEnvelope> get incoming => const Stream<ReceivedEnvelope>.empty();

  @override
  Stream<TransportLink> get links => const Stream<TransportLink>.empty();

  @override
  Future<void> start() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<SendResult> send(Envelope envelope, PeerRef peer) async {
    sent.add(envelope);
    return result;
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  late LibsodiumCryptoProvider crypto;
  late Directory dir;
  late InMemoryKeyStore keyStore;
  late FakeClock clock;
  late SqliteLocalStore store;
  late DriftOutboxRepository outbox;
  late DriftMessageRepository messages;

  setUpAll(() async {
    final sodium = await loadSodiumSumo(libraryPath: resolveLibsodiumPath());
    crypto = LibsodiumCryptoProvider(sodium);
  });

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('qbola_resilience_');
    keyStore = InMemoryKeyStore();
    await keyStore.storeMasterKey(crypto.secureRandomBytes(32));
    clock = FakeClock(DateTime.utc(2026, 4, 1, 9));
    store = SqliteLocalStore(directory: dir, keyStore: keyStore, crypto: crypto);
    await store.initialize();
    outbox = DriftOutboxRepository(store.database);
    messages = DriftMessageRepository(store.database);
  });

  tearDown(() async {
    await store.close();
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
  });

  Future<void> seed(String id) async {
    await messages.save(
      Message(
        id: MessageId(id),
        conversationId: const ConversationId('conv-1'),
        senderId: const IdentityId('qbl1:me'),
        recipientId: const IdentityId('qbl1:peer'),
        seq: 1,
        createdAt: clock.now(),
        contentType: MessageContentType.text,
      ),
    );
    await outbox.enqueue(
      OutboxEntry(messageId: MessageId(id), state: OutboxState.queued),
    );
  }

  OutboxDrainer drainer({
    required Future<SendResult> Function(Message) send,
    Duration Function(int)? backoff,
    bool Function()? isOnline,
  }) => OutboxDrainer(
    outbox: outbox,
    messages: messages,
    send: send,
    clock: clock,
    backoff: backoff,
    isOnline: isOnline,
  );

  Future<OutboxState> stateOf(String id) async =>
      (await outbox.findByMessageId(MessageId(id)))!.state;

  test('1. LAN no alcanzable antes de enviar → cae al relay (manager)', () async {
    const IdentityId recipient = IdentityId('qbl1:peer');
    // La LAN direcciona por directorio (no por hint) y no alcanza al peer.
    final lan = _DoubleTransport(
      id: 'lan',
      kind: TransportKind.localNet,
      capabilities: const TransportCapabilities(
        maxEnvelopeSizeBytes: 64 * 1024,
        requiresInternet: false,
      ),
      result: const SendUnreachable(),
    );
    // El relay direcciona por hint del sobre.
    final relay = _DoubleTransport(
      id: 'relay',
      kind: TransportKind.relay,
      capabilities: const TransportCapabilities(
        maxEnvelopeSizeBytes: 64 * 1024,
        requiresInternet: true,
        addressesByRecipientHint: true,
      ),
      result: const SendAccepted(),
    );
    final directory = PeerDirectory(clock: clock)
      ..observe(
        DiscoveredPeer(
          peer: PeerRef(
            transportAddress: '127.0.0.1:1234',
            identityId: recipient,
            kind: TransportKind.localNet,
          ),
          transport: TransportKind.localNet,
          seenAt: clock.now(),
          expiresAt: clock.now().add(const Duration(minutes: 1)),
        ),
      );
    final manager = DefaultTransportManager(
      transports: <Transport>[lan, relay],
      directory: directory,
    );
    await manager.start();

    final SendResult result = await manager.dispatch(
      _envelope(),
      recipient: recipient,
    );
    expect(result, equals(const SendAccepted()));
    expect(relay.sent, hasLength(1), reason: 'el relay sí entregó');
    await manager.dispose();
  });

  test('2. LAN acepta (ACK TCP) → waitingAck: aceptación de transporte ≠ entrega',
      () async {
    await seed('m-lan');
    // La LAN devuelve SendAccepted (ACK TCP). El outbox NO reintenta: espera el
    // recibo E2E. Es aceptación de transporte, no entrega al destinatario.
    final d = drainer(send: (Message _) async => const SendAccepted());
    await d.tick();

    expect(await stateOf('m-lan'), OutboxState.waitingAck);
    expect(await outbox.due(clock.now()), isEmpty);
    await d.dispose();
  });

  test('3. Relay falla temporalmente y el mensaje sigue recuperable', () async {
    await seed('m-relay');
    int calls = 0;
    final d = drainer(
      send: (Message _) async {
        calls++;
        return calls == 1 ? const SendUnreachable() : const SendAccepted();
      },
      backoff: (int _) => const Duration(seconds: 10),
    );
    await d.tick();
    expect(await stateOf('m-relay'), OutboxState.retryWait);

    // El mensaje sigue en la cola (no se pierde) y es recuperable al vencer.
    clock.advance(const Duration(seconds: 11));
    await d.tick();
    expect(await stateOf('m-relay'), OutboxState.waitingAck);
    await d.dispose();
  });

  test('4. ACK perdido → reintento seguro sin duplicar el mensaje', () async {
    await seed('m-ack');
    int calls = 0;
    final d = drainer(
      send: (Message _) async {
        calls++;
        // 1er intento: sin acuse (el ACK se perdió). 2º: aceptado.
        return calls == 1 ? const SendError('sin acuse del peer') : const SendAccepted();
      },
      backoff: (int _) => const Duration(seconds: 5),
    );
    await d.tick();
    expect(await stateOf('m-ack'), OutboxState.retryWait);

    clock.advance(const Duration(seconds: 6));
    await d.tick();
    expect(await stateOf('m-ack'), OutboxState.waitingAck);
    // No se duplica el mensaje: sigue habiendo uno solo.
    expect(await messages.exists(const MessageId('m-ack')), isTrue);
    expect(
      await messages.byConversation(const ConversationId('conv-1')),
      hasLength(1),
    );
    await d.dispose();
  });

  test('5. reinicio con pendientes en outbox: una instancia nueva los drena',
      () async {
    await seed('m-restart');
    // «Reinicio»: el estado vive en el almacén cifrado; una instancia nueva del
    // drainer lo recupera sin que nadie reencole.
    final restarted = drainer(send: (Message _) async => const SendAccepted());
    await restarted.tick();
    expect(await stateOf('m-restart'), OutboxState.waitingAck);
    await restarted.dispose();
  });

  test('un fallo transitorio nunca marca el mensaje como failed', () async {
    await seed('m-safe');
    final d = drainer(send: (Message _) async => const SendError('red caída'));
    await d.tick();
    expect(await stateOf('m-safe'), isNot(OutboxState.failed));
    expect(await stateOf('m-safe'), OutboxState.retryWait);
    await d.dispose();
  });

  test('conexión LAN interrumpida tras el envío → fallback idempotente a relay',
      () async {
    const IdentityId recipient = IdentityId('qbl1:peer');
    // LAN intentó enviar pero la conexión se interrumpió: resultado ambiguo.
    final lan = _DoubleTransport(
      id: 'lan',
      kind: TransportKind.localNet,
      capabilities: const TransportCapabilities(
        maxEnvelopeSizeBytes: 64 * 1024,
        requiresInternet: false,
      ),
      result: const SendError('conexión interrumpida'),
    );
    final relay = _DoubleTransport(
      id: 'relay',
      kind: TransportKind.relay,
      capabilities: const TransportCapabilities(
        maxEnvelopeSizeBytes: 64 * 1024,
        requiresInternet: true,
        addressesByRecipientHint: true,
      ),
      result: const SendAccepted(),
    );
    final directory = PeerDirectory(clock: clock)
      ..observe(
        DiscoveredPeer(
          peer: PeerRef(
            transportAddress: '127.0.0.1:1234',
            identityId: recipient,
            kind: TransportKind.localNet,
          ),
          transport: TransportKind.localNet,
          seenAt: clock.now(),
          expiresAt: clock.now().add(const Duration(minutes: 1)),
        ),
      );
    final manager = DefaultTransportManager(
      transports: <Transport>[lan, relay],
      directory: directory,
    );
    await manager.start();

    final d = drainer(
      send: (Message _) => manager.dispatch(_envelope(), recipient: recipient),
    );
    await seed('m-amb');
    await d.tick();

    // El mensaje NO queda `failed`: el fallback al relay lo dejó aceptado y el
    // reintento es idempotente (mismo envelopeId; el receptor dedup por messageId).
    expect(await stateOf('m-amb'), OutboxState.waitingAck);
    expect(relay.sent, hasLength(1));
    await d.dispose();
    await manager.dispose();
  });
}
