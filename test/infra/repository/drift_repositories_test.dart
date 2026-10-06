import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/domain/models/conversation.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/message.dart';
import 'package:qbola/domain/models/outbox_entry.dart';
import 'package:qbola/domain/models/peer_ref.dart';
import 'package:qbola/domain/models/receipts.dart';
import 'package:qbola/domain/models/routing.dart';
import 'package:qbola/domain/models/trust_event.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/repository/drift_repositories.dart';
import 'package:qbola/infra/storage/qbola_database.dart';

/// Conversación de ejemplo.
Conversation conversation(String id, {int unread = 0}) => Conversation(
  id: ConversationId(id),
  contactId: ContactId('contact-$id'),
  ephemeralTtl: const Duration(seconds: 30),
  lastMessageAt: DateTime.utc(2026, 1, 2),
  unreadCount: unread,
);

/// Mensaje de ejemplo con `seq` explícito.
Message message(
  String id, {
  String conversationId = 'c1',
  int seq = 1,
  DateTime? createdAt,
  MessageContentType type = MessageContentType.text,
  BlobRef? payloadRef,
  MessageId? replyTo,
}) => Message(
  id: MessageId(id),
  conversationId: ConversationId(conversationId),
  senderId: const IdentityId('sender'),
  recipientId: const IdentityId('recipient'),
  seq: seq,
  createdAt: createdAt ?? DateTime.utc(2026, 1, 1),
  expiresAt: DateTime.utc(2026, 2, 1),
  contentType: type,
  payloadRef: payloadRef,
  replyTo: replyTo,
);

void main() {
  late QbolaDatabase db;

  setUp(() {
    db = QbolaDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  group('DriftConversationRepository', () {
    test('round-trip, listado y borrado', () async {
      final repository = DriftConversationRepository(db);
      final value = conversation('c1', unread: 3);

      await repository.upsert(value);

      expect(await repository.findById(ConversationId('c1')), value);
      expect(await repository.all(), [value]);

      await repository.delete(ConversationId('c1'));
      expect(await repository.findById(ConversationId('c1')), isNull);
      expect(await repository.all(), isEmpty);
    });

    test('upsert reemplaza la conversación existente', () async {
      final repository = DriftConversationRepository(db);
      await repository.upsert(conversation('c1'));
      await repository.upsert(conversation('c1', unread: 9));

      final loaded = await repository.findById(ConversationId('c1'));
      expect(loaded!.unreadCount, 9);
      expect(await repository.all(), hasLength(1));
    });
  });

  group('DriftMessageRepository', () {
    test('round-trip preserva todos los campos', () async {
      final repository = DriftMessageRepository(db);
      final value = message(
        'm1',
        type: MessageContentType.audio,
        payloadRef: BlobRef(
          id: 'blob1',
          contentType: 'audio/ogg',
          sizeBytes: 1234,
        ),
        replyTo: const MessageId('m0'),
      );

      await repository.save(value);

      expect(await repository.findById(MessageId('m1')), value);
      expect(await repository.exists(MessageId('m1')), isTrue);
      expect(await repository.exists(MessageId('nope')), isFalse);
    });

    test('deduplica por clave primaria al guardar dos veces', () async {
      final repository = DriftMessageRepository(db);
      final value = message('m1');
      await repository.save(value);
      await repository.save(value);

      final rows = await db.select(db.messages).get();
      expect(rows, hasLength(1));
    });

    test('byConversation ordena por seq ascendente', () async {
      final repository = DriftMessageRepository(db);
      await repository.save(
        message('m2', seq: 2, createdAt: DateTime.utc(2026, 1, 2)),
      );
      await repository.save(
        message('m1', seq: 1, createdAt: DateTime.utc(2026, 1, 1)),
      );
      await repository.save(
        message('m3', seq: 3, createdAt: DateTime.utc(2026, 1, 3)),
      );
      await repository.save(message('other', conversationId: 'c2', seq: 1));

      final loaded = await repository.byConversation(ConversationId('c1'));
      expect(loaded.map((m) => m.id.value), ['m1', 'm2', 'm3']);
    });

    test('byConversation respeta limit tomando los más nuevos', () async {
      final repository = DriftMessageRepository(db);
      for (var i = 1; i <= 4; i++) {
        await repository.save(
          message('m$i', seq: i, createdAt: DateTime.utc(2026, 1, i)),
        );
      }

      final loaded = await repository.byConversation(
        ConversationId('c1'),
        limit: 2,
      );
      expect(loaded.map((m) => m.id.value), ['m3', 'm4']);
    });

    test('byConversation filtra por before (exclusivo)', () async {
      final repository = DriftMessageRepository(db);
      await repository.save(
        message('m1', seq: 1, createdAt: DateTime.utc(2026, 1, 1)),
      );
      await repository.save(
        message('m2', seq: 2, createdAt: DateTime.utc(2026, 1, 2)),
      );
      await repository.save(
        message('m3', seq: 3, createdAt: DateTime.utc(2026, 1, 3)),
      );

      final loaded = await repository.byConversation(
        ConversationId('c1'),
        before: DateTime.utc(2026, 1, 3),
      );
      expect(loaded.map((m) => m.id.value), ['m1', 'm2']);
    });

    test(
      'deleteByConversation borra solo los mensajes de esa conversación',
      () async {
        final repository = DriftMessageRepository(db);
        await repository.save(message('m1'));
        await repository.save(message('m2', seq: 2));
        await repository.save(message('other', conversationId: 'c2'));

        await repository.deleteByConversation(ConversationId('c1'));

        expect(await repository.byConversation(ConversationId('c1')), isEmpty);
        expect(
          (await repository.byConversation(
            ConversationId('c2'),
          )).map((m) => m.id.value),
          ['other'],
        );
      },
    );
  });

  group('DriftOutboxRepository', () {
    OutboxEntry entry(
      String id, {
      OutboxState state = OutboxState.pending,
      int priority = 0,
      DateTime? nextAttemptAt,
      DateTime? expiresAt,
    }) => OutboxEntry(
      messageId: MessageId(id),
      state: state,
      priority: priority,
      nextAttemptAt: nextAttemptAt,
      expiresAt: expiresAt,
    );

    test('due devuelve elegibles ordenadas por prioridad', () async {
      final repository = DriftOutboxRepository(db);
      final now = DateTime.utc(2026, 1, 10);
      await repository.enqueue(
        entry(
          'low',
          priority: 1,
          nextAttemptAt: now.subtract(const Duration(minutes: 1)),
        ),
      );
      await repository.enqueue(
        entry(
          'high',
          priority: 5,
          nextAttemptAt: now.subtract(const Duration(minutes: 1)),
        ),
      );
      await repository.enqueue(entry('immediate', priority: 5));

      final due = await repository.due(now);
      // Misma prioridad (5): el elegible inmediato (nextAttemptAt NULL) va
      // primero, luego los que ya vencieron; después, la prioridad menor.
      expect(due.map((e) => e.messageId.value), ['immediate', 'high', 'low']);
    });

    test('due excluye futuras y expiradas', () async {
      final repository = DriftOutboxRepository(db);
      final now = DateTime.utc(2026, 1, 10);
      await repository.enqueue(
        entry('future', nextAttemptAt: now.add(const Duration(minutes: 5))),
      );
      await repository.enqueue(
        entry('expired', expiresAt: now.subtract(const Duration(minutes: 1))),
      );
      await repository.enqueue(
        entry('ok', nextAttemptAt: now.subtract(const Duration(minutes: 1))),
      );

      final due = await repository.due(now);
      expect(due.map((e) => e.messageId.value), ['ok']);
    });

    test('update cambia estado y remove elimina', () async {
      final repository = DriftOutboxRepository(db);
      await repository.enqueue(entry('m1'));
      await repository.update(
        OutboxEntry(
          messageId: const MessageId('m1'),
          state: OutboxState.delivered,
          attempts: 3,
        ),
      );

      final loaded = await repository.findByMessageId(const MessageId('m1'));
      expect(loaded!.state, OutboxState.delivered);
      expect(loaded.attempts, 3);

      await repository.remove(const MessageId('m1'));
      expect(await repository.findByMessageId(const MessageId('m1')), isNull);
    });

    test('due excluye estados terminales (estado del mensaje)', () async {
      final repository = DriftOutboxRepository(db);
      final now = DateTime.utc(2026, 1, 10);
      await repository.enqueue(entry('queued', state: OutboxState.queued));
      await repository.enqueue(entry('sending', state: OutboxState.sending));
      await repository.enqueue(
        entry('retry', state: OutboxState.retryWait),
      );
      await repository.enqueue(
        entry('sent', state: OutboxState.waitingAck),
      );
      await repository.enqueue(entry('gone', state: OutboxState.failed));
      await repository.enqueue(entry('old', state: OutboxState.expired));

      final due = await repository.due(now);
      expect(due.map((e) => e.messageId.value).toSet(), {
        'queued',
        'sending',
        'retry',
      });
    });

    test('expired devuelve las caducadas accionables', () async {
      final repository = DriftOutboxRepository(db);
      final now = DateTime.utc(2026, 1, 10);
      await repository.enqueue(
        entry('past', expiresAt: now.subtract(const Duration(minutes: 1))),
      );
      await repository.enqueue(
        entry(
          'sent_past',
          state: OutboxState.waitingAck,
          expiresAt: now.subtract(const Duration(minutes: 1)),
        ),
      );
      await repository.enqueue(
        entry('future', expiresAt: now.add(const Duration(hours: 1))),
      );

      final expired = await repository.expired(now);
      expect(expired.map((e) => e.messageId.value), ['past']);
    });
  });

  group('DriftRoutingRepository', () {
    RoutingEntry route(
      String peer, {
      required DateTime lastSeen,
      Duration ttl = const Duration(minutes: 5),
    }) => RoutingEntry(
      peerId: IdentityId(peer),
      nextHop: const PeerRef(transportAddress: '10.0.0.7:4040'),
      transport: TransportKind.localNet,
      lastSeen: lastSeen,
      ttl: ttl,
      pathQuality: 0.5,
      confidence: 0.75,
    );

    test('round-trip y upsert por peer', () async {
      final repository = DriftRoutingRepository(db);
      final value = route('peer1', lastSeen: DateTime.utc(2026, 1, 1));

      await repository.upsert(value);
      expect(await repository.all(), [value]);

      await repository.upsert(
        route('peer1', lastSeen: DateTime.utc(2026, 1, 2)),
      );
      expect(await repository.all(), hasLength(1));
    });

    test('prune elimina solo las entradas expiradas', () async {
      final repository = DriftRoutingRepository(db);
      final now = DateTime.utc(2026, 1, 10);
      await repository.upsert(
        route('fresh', lastSeen: now.subtract(const Duration(minutes: 1))),
      );
      await repository.upsert(
        route('stale', lastSeen: now.subtract(const Duration(minutes: 10))),
      );

      await repository.prune(now);

      final remaining = await repository.all();
      expect(remaining.map((e) => e.peerId.value), ['fresh']);
    });
  });

  group('DriftReceiptRepository', () {
    test('recibo de entrega round-trip', () async {
      final repository = DriftReceiptRepository(db);
      final value = DeliveryReceipt(
        receiptId: const ReceiptId('r1'),
        envelopeId: const EnvelopeId('e1'),
        at: DateTime.utc(2026, 1, 1),
      );

      await repository.saveDeliveryReceipt(value);

      final loaded = await repository.findDeliveryReceipt(
        const EnvelopeId('e1'),
      );
      expect(loaded, value);
      expect(
        await repository.findDeliveryReceipt(const EnvelopeId('nope')),
        isNull,
      );
    });

    test('recibo de lectura se persiste', () async {
      final repository = DriftReceiptRepository(db);
      final value = ReadReceipt(
        receiptId: const ReceiptId('r2'),
        messageId: const MessageId('m1'),
        at: DateTime.utc(2026, 1, 1),
        signature: Uint8List.fromList(<int>[1, 2, 3]),
      );

      await repository.saveReadReceipt(value);

      final rows = await db.select(db.readReceipts).get();
      expect(rows, hasLength(1));
      expect(rows.single.receiptId, 'r2');
      expect(rows.single.signature, orderedEquals(<int>[1, 2, 3]));
    });
  });

  group('DriftTrustEventRepository', () {
    test('append y byContact en orden cronológico', () async {
      final repository = DriftTrustEventRepository(db);
      await repository.append(
        TrustEvent(
          contactId: const ContactId('ct1'),
          type: TrustEventType.identityChange,
          at: DateTime.utc(2026, 1, 1),
          details: 'cambio de clave',
        ),
      );
      await repository.append(
        TrustEvent(
          contactId: const ContactId('ct1'),
          type: TrustEventType.verified,
          at: DateTime.utc(2026, 1, 2),
        ),
      );
      await repository.append(
        TrustEvent(
          contactId: const ContactId('ct2'),
          type: TrustEventType.blocked,
          at: DateTime.utc(2026, 1, 3),
        ),
      );

      final events = await repository.byContact(const ContactId('ct1'));
      expect(events.map((e) => e.type), [
        TrustEventType.identityChange,
        TrustEventType.verified,
      ]);
      expect(events.first.details, 'cambio de clave');
      expect(events.last.details, isNull);
    });
  });
}
