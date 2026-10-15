import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/message.dart';
import 'package:qbola/domain/models/outbox_entry.dart';
import 'package:qbola/domain/models/transport.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';
import 'package:qbola/infra/messaging/outbox_drainer.dart';
import 'package:qbola/infra/repository/drift_repositories.dart';
import 'package:qbola/infra/storage/in_memory_key_store.dart';
import 'package:qbola/infra/storage/local_store.dart';

import '../../support/crypto_test_support.dart';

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
    dir = Directory.systemTemp.createTempSync('qbola_outbox_test');
    keyStore = InMemoryKeyStore();
    await keyStore.storeMasterKey(crypto.secureRandomBytes(32));
    clock = FakeClock(DateTime.utc(2026, 4, 1, 9));
    store = SqliteLocalStore(
      directory: dir,
      keyStore: keyStore,
      crypto: crypto,
    );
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

  /// Persiste un mensaje saliente y su entrada de outbox `queued`.
  Future<void> seed(String id) async {
    await messages.save(
      Message(
        id: MessageId(id),
        conversationId: const ConversationId('conv-1'),
        senderId: const IdentityId('qbl1:test-local'),
        recipientId: const IdentityId('contact-mama'),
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
    bool Function()? isOnline,
    Duration Function(int)? backoff,
  }) => OutboxDrainer(
    outbox: outbox,
    messages: messages,
    send: send,
    clock: clock,
    isOnline: isOnline,
    backoff: backoff,
  );

  test('éxito: pasa a waitingAck y deja de ser elegible', () async {
    await seed('m-ok');
    final d = drainer(send: (Message _) async => const SendAccepted());
    await d.tick();

    final OutboxEntry? entry = await outbox.findByMessageId(
      const MessageId('m-ok'),
    );
    expect(entry!.state, OutboxState.waitingAck);
    expect(await outbox.due(clock.now()), isEmpty);
    await d.dispose();
  });

  test('error transitorio: retryWait con backoff y attempts', () async {
    await seed('m-retry');
    final d = drainer(
      send: (Message _) async => const SendError('sin red'),
      backoff: (int _) => const Duration(seconds: 30),
    );
    await d.tick();

    final OutboxEntry? entry = await outbox.findByMessageId(
      const MessageId('m-retry'),
    );
    expect(entry!.state, OutboxState.retryWait);
    expect(entry.attempts, 1);
    expect(entry.nextAttemptAt, clock.now().add(const Duration(seconds: 30)));
    // No elegible hasta que venza el backoff.
    expect(await outbox.due(clock.now()), isEmpty);

    clock.advance(const Duration(seconds: 31));
    final List<OutboxEntry> due = await outbox.due(clock.now());
    expect(due.single.messageId.value, 'm-retry');
    await d.dispose();
  });

  test('rechazo permanente: failed (no reintenta)', () async {
    await seed('m-bad');
    final d = drainer(
      send: (Message _) async => const SendRejected('demasiado grande'),
    );
    await d.tick();

    final OutboxEntry? entry = await outbox.findByMessageId(
      const MessageId('m-bad'),
    );
    expect(entry!.state, OutboxState.failed);
    expect(await outbox.due(clock.now()), isEmpty);
    await d.dispose();
  });

  test('offline: no toca la cola', () async {
    await seed('m-off');
    bool called = false;
    final d = drainer(
      send: (Message _) async {
        called = true;
        return const SendAccepted();
      },
      isOnline: () => false,
    );
    await d.tick();

    expect(called, isFalse);
    final OutboxEntry? entry = await outbox.findByMessageId(
      const MessageId('m-off'),
    );
    expect(entry!.state, OutboxState.queued);
    await d.dispose();
  });

  test('resumeNow adelanta los reintentos en espera (vuelve la red)',
      () async {
    await seed('m-resume');
    int calls = 0;
    final d = drainer(
      send: (Message _) async {
        calls++;
        return calls == 1 ? const SendError('sin red') : const SendAccepted();
      },
      backoff: (int _) => const Duration(minutes: 5),
    );
    await d.tick();
    // Tras fallar, espera 5 min: no elegible todavía.
    expect(await outbox.due(clock.now()), isEmpty);

    // Vuelve la red: se limpia la espera y se reintenta de inmediato.
    await d.resumeNow();
    final OutboxEntry? entry = await outbox.findByMessageId(
      const MessageId('m-resume'),
    );
    expect(entry!.state, OutboxState.waitingAck);
    await d.dispose();
  });

  test('expira tras el TTL (24 h) sin enviar', () async {
    await seed('m-exp');
    final d = drainer(
      send: (Message _) async => const SendError('sin red'),
      backoff: (int _) => const Duration(minutes: 1),
    );
    // Primer intento: fija expiresAt = now + TTL y programa reintento.
    await d.tick();
    clock.advance(const Duration(hours: 25));
    // Segundo intento: la barrida marca la entrada como expirada.
    await d.tick();

    final OutboxEntry? entry = await outbox.findByMessageId(
      const MessageId('m-exp'),
    );
    expect(entry!.state, OutboxState.expired);
    await d.dispose();
  });
}
