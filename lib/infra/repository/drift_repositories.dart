import 'package:drift/drift.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/contracts/quarantine_repository.dart';
import 'package:qbola/domain/contracts/receipt_repository.dart';
import 'package:qbola/domain/contracts/repositories.dart';
import 'package:qbola/domain/models/conversation.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/message.dart';
import 'package:qbola/domain/models/outbox_entry.dart';
import 'package:qbola/domain/models/peer_ref.dart';
import 'package:qbola/domain/models/quarantined_envelope.dart';
import 'package:qbola/domain/models/receipts.dart';
import 'package:qbola/domain/models/routing.dart';
import 'package:qbola/domain/models/trust_event.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/storage/local_wire.dart';
import 'package:qbola/infra/storage/qbola_database.dart';

/// Traduce operaciones de fecha a milisegundos UTC (convención del esquema).
int _ms(DateTime value) => value.toUtc().millisecondsSinceEpoch;

DateTime _date(int millis) =>
    DateTime.fromMillisecondsSinceEpoch(millis, isUtc: true);

/// Milisegundos UTC de [value], o `null` si [value] es `null`.
int? _msOrNull(DateTime? value) => value == null ? null : _ms(value);

/// Implementación de [ConversationRepository] sobre la base de datos local.
final class DriftConversationRepository implements ConversationRepository {
  DriftConversationRepository(this._db);

  final QbolaDatabase _db;

  @override
  Future<Conversation?> findById(ConversationId id) async {
    final ConversationRow? row = await (_db.select(
      _db.conversations,
    )..where((Conversations t) => t.id.equals(id.value))).getSingleOrNull();
    return row == null ? null : _toDomain(row);
  }

  @override
  Future<List<Conversation>> all() async {
    final List<ConversationRow> rows = await _db
        .select(_db.conversations)
        .get();
    return rows.map(_toDomain).toList(growable: false);
  }

  @override
  Future<void> upsert(Conversation conversation) async {
    await _db
        .into(_db.conversations)
        .insertOnConflictUpdate(_toRow(conversation));
  }

  @override
  Future<void> delete(ConversationId id) async {
    await (_db.delete(
      _db.conversations,
    )..where((Conversations t) => t.id.equals(id.value))).go();
  }

  ConversationRow _toRow(Conversation c) => ConversationRow(
    id: c.id.value,
    contactId: c.contactId.value,
    ephemeralTtlMs: c.ephemeralTtl?.inMilliseconds,
    lastMessageAt: c.lastMessageAt == null ? null : _ms(c.lastMessageAt!),
    unreadCount: c.unreadCount,
  );

  Conversation _toDomain(ConversationRow r) => Conversation(
    id: ConversationId(r.id),
    contactId: ContactId(r.contactId),
    ephemeralTtl: r.ephemeralTtlMs == null
        ? null
        : Duration(milliseconds: r.ephemeralTtlMs!),
    lastMessageAt: r.lastMessageAt == null ? null : _date(r.lastMessageAt!),
    unreadCount: r.unreadCount,
  );
}

/// Implementación de [MessageRepository] sobre la base de datos local.
///
/// La deduplicación se apoya en la clave primaria (`id`): volver a guardar el
/// mismo mensaje no crea una fila nueva (M8).
final class DriftMessageRepository implements MessageRepository {
  DriftMessageRepository(this._db);

  final QbolaDatabase _db;

  @override
  Future<void> save(Message message) async {
    await _db.into(_db.messages).insertOnConflictUpdate(_toRow(message));
  }

  @override
  Future<Message?> findById(MessageId id) async {
    final MessageRow? row = await (_db.select(
      _db.messages,
    )..where((Messages t) => t.id.equals(id.value))).getSingleOrNull();
    return row == null ? null : _toDomain(row);
  }

  @override
  Future<bool> exists(MessageId id) async {
    final List<MessageRow> rows =
        await (_db.select(_db.messages)
              ..where((Messages t) => t.id.equals(id.value))
              ..limit(1))
            .get();
    return rows.isNotEmpty;
  }

  @override
  Future<List<Message>> byConversation(
    ConversationId conversationId, {
    int limit = 50,
    DateTime? before,
  }) async {
    final SimpleSelectStatement<Messages, MessageRow> query = _db.select(
      _db.messages,
    )..where((Messages t) => t.conversationId.equals(conversationId.value));
    if (before != null) {
      query.where((Messages t) => t.createdAt.isSmallerThanValue(_ms(before)));
    }
    query
      ..orderBy([
        (Messages t) =>
            OrderingTerm(expression: t.seq, mode: OrderingMode.desc),
      ])
      ..limit(limit);
    final List<MessageRow> rows = await query.get();
    // De los más nuevos a los más antiguos al consultar; se devuelven en orden
    // ascendente por `seq`.
    return rows.reversed.map(_toDomain).toList(growable: false);
  }

  @override
  Future<void> deleteByConversation(ConversationId conversationId) async {
    await (_db.delete(
          _db.messages,
        )..where((Messages t) => t.conversationId.equals(conversationId.value)))
        .go();
  }

  @override
  Future<void> deleteById(MessageId id) async {
    await (_db.delete(
      _db.messages,
    )..where((Messages t) => t.id.equals(id.value))).go();
  }

  MessageRow _toRow(Message m) => MessageRow(
    id: m.id.value,
    conversationId: m.conversationId.value,
    senderId: m.senderId.value,
    recipientId: m.recipientId.value,
    seq: m.seq,
    createdAt: _ms(m.createdAt),
    expiresAt: m.expiresAt == null ? null : _ms(m.expiresAt!),
    contentType: messageContentTypeToLocal(m.contentType),
    payloadRefId: m.payloadRef?.id,
    payloadRefType: m.payloadRef?.contentType,
    payloadRefSize: m.payloadRef?.sizeBytes,
    replyTo: m.replyTo?.value,
  );

  Message _toDomain(MessageRow r) => Message(
    id: MessageId(r.id),
    conversationId: ConversationId(r.conversationId),
    senderId: IdentityId(r.senderId),
    recipientId: IdentityId(r.recipientId),
    seq: r.seq,
    createdAt: _date(r.createdAt),
    expiresAt: r.expiresAt == null ? null : _date(r.expiresAt!),
    contentType: messageContentTypeFromLocal(r.contentType),
    payloadRef: _payloadRef(r),
    replyTo: r.replyTo == null ? null : MessageId(r.replyTo!),
  );

  BlobRef? _payloadRef(MessageRow r) {
    final String? id = r.payloadRefId;
    if (id == null) {
      return null;
    }
    final String? type = r.payloadRefType;
    final int? size = r.payloadRefSize;
    if (type == null || size == null) {
      throw const StorageFailure('fila de mensaje con payloadRef incompleto');
    }
    return BlobRef(id: id, contentType: type, sizeBytes: size);
  }
}

/// Implementación de [OutboxRepository] sobre la base de datos local.
final class DriftOutboxRepository implements OutboxRepository {
  DriftOutboxRepository(this._db);

  final QbolaDatabase _db;

  /// Estados **accionables**: los únicos que el drainer puede intentar. Los
  /// estados terminales se conservan en la tabla como estado del mensaje y no
  /// vuelven a intentarse.
  static final List<int> _actionableStates = <int>[
    outboxStateToWire(OutboxState.pending),
    outboxStateToWire(OutboxState.queued),
    outboxStateToWire(OutboxState.sending),
    outboxStateToWire(OutboxState.retryWait),
  ];

  @override
  Future<void> enqueue(OutboxEntry entry) async {
    await _db.into(_db.outbox).insertOnConflictUpdate(_toRow(entry));
  }

  @override
  Future<List<OutboxEntry>> due(DateTime now, {int limit = 50}) async {
    final int nowMs = _ms(now);
    final List<OutboxRow> rows =
        await (_db.select(_db.outbox)
              ..where((Outbox t) => t.state.isIn(_actionableStates))
              ..where(
                (Outbox t) =>
                    t.nextAttemptAt.isNull() |
                    t.nextAttemptAt.isSmallerOrEqualValue(nowMs),
              )
              ..where(
                (Outbox t) =>
                    t.expiresAt.isNull() | t.expiresAt.isBiggerThanValue(nowMs),
              )
              ..orderBy([
                (Outbox t) => OrderingTerm(
                  expression: t.priority,
                  mode: OrderingMode.desc,
                ),
                (Outbox t) => OrderingTerm(
                  expression: t.nextAttemptAt,
                  mode: OrderingMode.asc,
                ),
              ])
              ..limit(limit))
            .get();
    return rows.map(_toDomain).toList(growable: false);
  }

  @override
  Future<List<OutboxEntry>> expired(DateTime now, {int limit = 50}) async {
    final int nowMs = _ms(now);
    final List<OutboxRow> rows =
        await (_db.select(_db.outbox)
              ..where(
                (Outbox t) =>
                    t.expiresAt.isNotNull() &
                    t.expiresAt.isSmallerOrEqualValue(nowMs),
              )
              ..where((Outbox t) => t.state.isIn(_actionableStates))
              ..limit(limit))
            .get();
    return rows.map(_toDomain).toList(growable: false);
  }

  @override
  Future<List<OutboxEntry>> retries({int limit = 50}) async {
    final List<OutboxRow> rows =
        await (_db.select(_db.outbox)
              ..where(
                (Outbox t) =>
                    t.state.equals(outboxStateToWire(OutboxState.retryWait)),
              )
              ..limit(limit))
            .get();
    return rows.map(_toDomain).toList(growable: false);
  }

  @override
  Future<OutboxEntry?> findByMessageId(MessageId messageId) async {
    final OutboxRow? row =
        await (_db.select(_db.outbox)
              ..where((Outbox t) => t.messageId.equals(messageId.value))
              ..limit(1))
            .getSingleOrNull();
    return row == null ? null : _toDomain(row);
  }

  @override
  Future<List<OutboxEntry>> all() async {
    final List<OutboxRow> rows = await _db.select(_db.outbox).get();
    return rows.map(_toDomain).toList(growable: false);
  }

  @override
  Future<void> update(OutboxEntry entry) async {
    // `insertOnConflictUpdate` con una data class trata los `null` como
    // "absent" y **no** limpia columnas nulables (p. ej. `nextAttemptAt` al
    // reanudar reintentos). Un companion explícito con `Value(null)` sí las
    // escribe como NULL.
    await (_db.update(
      _db.outbox,
    )..where((Outbox t) => t.messageId.equals(entry.messageId.value))).write(
      OutboxCompanion(
        state: Value(outboxStateToWire(entry.state)),
        attempts: Value(entry.attempts),
        priority: Value(entry.priority),
        nextAttemptAt: Value(_msOrNull(entry.nextAttemptAt)),
        expiresAt: Value(_msOrNull(entry.expiresAt)),
      ),
    );
  }

  @override
  Future<void> remove(MessageId messageId) async {
    await (_db.delete(
      _db.outbox,
    )..where((Outbox t) => t.messageId.equals(messageId.value))).go();
  }

  OutboxRow _toRow(OutboxEntry e) => OutboxRow(
    messageId: e.messageId.value,
    state: outboxStateToWire(e.state),
    attempts: e.attempts,
    priority: e.priority,
    nextAttemptAt: e.nextAttemptAt == null ? null : _ms(e.nextAttemptAt!),
    expiresAt: e.expiresAt == null ? null : _ms(e.expiresAt!),
  );

  OutboxEntry _toDomain(OutboxRow r) => OutboxEntry(
    messageId: MessageId(r.messageId),
    state: outboxStateFromWire(r.state),
    attempts: r.attempts,
    priority: r.priority,
    nextAttemptAt: r.nextAttemptAt == null ? null : _date(r.nextAttemptAt!),
    expiresAt: r.expiresAt == null ? null : _date(r.expiresAt!),
  );
}

/// Implementación de [RoutingRepository] sobre la base de datos local.
final class DriftRoutingRepository implements RoutingRepository {
  DriftRoutingRepository(this._db);

  final QbolaDatabase _db;

  @override
  Future<void> upsert(RoutingEntry entry) async {
    await _db.into(_db.routingCache).insertOnConflictUpdate(_toRow(entry));
  }

  @override
  Future<List<RoutingEntry>> all() async {
    final List<RoutingCacheRow> rows = await _db.select(_db.routingCache).get();
    return rows.map(_toDomain).toList(growable: false);
  }

  @override
  Future<void> prune(DateTime now) async {
    final int nowMs = _ms(now);
    // last_seen + ttl_ms <= now
    await _db.customStatement(
      'DELETE FROM routing_cache WHERE last_seen + ttl_ms <= ?',
      <Object?>[nowMs],
    );
  }

  RoutingCacheRow _toRow(RoutingEntry e) => RoutingCacheRow(
    peerId: e.peerId.value,
    nextHop: e.nextHop.transportAddress,
    transport: transportKindToWire(e.transport),
    lastSeen: _ms(e.lastSeen),
    ttlMs: e.ttl.inMilliseconds,
    pathQuality: e.pathQuality,
    confidence: e.confidence,
  );

  RoutingEntry _toDomain(RoutingCacheRow r) => RoutingEntry(
    peerId: IdentityId(r.peerId),
    // La tabla v1 solo persiste la dirección del next hop (ver docs/p2 §4).
    nextHop: PeerRef(transportAddress: r.nextHop),
    transport: transportKindFromWire(r.transport),
    lastSeen: _date(r.lastSeen),
    ttl: Duration(milliseconds: r.ttlMs),
    pathQuality: r.pathQuality,
    confidence: r.confidence,
  );
}

/// Implementación de [ReceiptRepository] sobre la base de datos local.
final class DriftReceiptRepository implements ReceiptRepository {
  DriftReceiptRepository(this._db);

  final QbolaDatabase _db;

  @override
  Future<void> saveDeliveryReceipt(DeliveryReceipt receipt) async {
    await _db
        .into(_db.deliveryReceipts)
        .insertOnConflictUpdate(_deliveryToRow(receipt));
  }

  @override
  Future<void> saveReadReceipt(ReadReceipt receipt) async {
    await _db
        .into(_db.readReceipts)
        .insertOnConflictUpdate(_readToRow(receipt));
  }

  @override
  Future<DeliveryReceipt?> findDeliveryReceipt(EnvelopeId envelopeId) async {
    final DeliveryReceiptRow? row =
        await (_db.select(_db.deliveryReceipts)
              ..where(
                (DeliveryReceipts t) => t.envelopeId.equals(envelopeId.value),
              )
              ..limit(1))
            .getSingleOrNull();
    return row == null ? null : _deliveryToDomain(row);
  }

  DeliveryReceiptRow _deliveryToRow(DeliveryReceipt r) => DeliveryReceiptRow(
    receiptId: r.receiptId.value,
    envelopeId: r.envelopeId.value,
    at: _ms(r.at),
    signature: _signatureOrNull(r.signature),
  );

  DeliveryReceipt _deliveryToDomain(DeliveryReceiptRow r) => DeliveryReceipt(
    receiptId: ReceiptId(r.receiptId),
    envelopeId: EnvelopeId(r.envelopeId),
    at: _date(r.at),
    signature: r.signature,
  );

  ReadReceiptRow _readToRow(ReadReceipt r) => ReadReceiptRow(
    receiptId: r.receiptId.value,
    messageId: r.messageId.value,
    at: _ms(r.at),
    signature: _signatureOrNull(r.signature),
  );

  /// Una firma vacía se guarda como `NULL`; al leer, `NULL` equivale a vacía,
  /// por lo que el round-trip es estable.
  Uint8List? _signatureOrNull(Uint8List signature) =>
      signature.isEmpty ? null : signature;
}

/// Implementación de [TrustEventRepository] sobre la base de datos local.
final class DriftTrustEventRepository implements TrustEventRepository {
  DriftTrustEventRepository(this._db);

  final QbolaDatabase _db;

  @override
  Future<void> append(TrustEvent event) async {
    await _db
        .into(_db.trustEvents)
        .insert(
          TrustEventsCompanion.insert(
            contactId: event.contactId.value,
            type: trustEventTypeToWire(event.type),
            at: _ms(event.at),
            details: Value<String?>(event.details),
          ),
        );
  }

  @override
  Future<List<TrustEvent>> byContact(ContactId contactId) async {
    final List<TrustEventRow> rows =
        await (_db.select(_db.trustEvents)
              ..where((TrustEvents t) => t.contactId.equals(contactId.value))
              ..orderBy([
                (TrustEvents t) => OrderingTerm(expression: t.at),
                (TrustEvents t) => OrderingTerm(expression: t.id),
              ]))
            .get();
    return rows.map(_toDomain).toList(growable: false);
  }

  TrustEvent _toDomain(TrustEventRow r) => TrustEvent(
    contactId: ContactId(r.contactId),
    type: trustEventTypeFromWire(r.type),
    at: _date(r.at),
    details: r.details,
  );
}

/// Implementación de [QuarantineRepository] sobre la base de datos local (P0.2).
///
/// Los bytes guardados son el sobre tal cual (ciphertext E2EE); la BD está
/// cifrada con SQLCipher, así que también quedan cifrados en reposo.
final class DriftQuarantineRepository implements QuarantineRepository {
  DriftQuarantineRepository(this._db);

  final QbolaDatabase _db;

  @override
  Future<void> save(QuarantinedEnvelope item) async {
    await _db
        .into(_db.quarantineEnvelopes)
        .insertOnConflictUpdate(_toRow(item));
  }

  @override
  Future<void> update(QuarantinedEnvelope item) async {
    await _db
        .into(_db.quarantineEnvelopes)
        .insertOnConflictUpdate(_toRow(item));
  }

  @override
  Future<List<QuarantinedEnvelope>> all() async {
    final List<QuarantineEnvelopeRow> rows =
        await _db.select(_db.quarantineEnvelopes).get();
    return rows.map(_toDomain).toList(growable: false);
  }

  @override
  Future<void> delete(EnvelopeId id) async {
    await (_db.delete(
      _db.quarantineEnvelopes,
    )..where((QuarantineEnvelopes t) => t.envelopeId.equals(id.value))).go();
  }

  @override
  Future<void> deleteExpired(DateTime now) async {
    final int nowMs = _ms(now);
    await (_db.delete(
      _db.quarantineEnvelopes,
    )..where((QuarantineEnvelopes t) => t.quarantineExpiresAt.isSmallerOrEqualValue(nowMs))).go();
  }

  @override
  Future<void> clear() async {
    await _db.delete(_db.quarantineEnvelopes).go();
  }

  QuarantineEnvelopeRow _toRow(QuarantinedEnvelope q) => QuarantineEnvelopeRow(
    envelopeId: q.id.value,
    payload: q.payload,
    sizeBytes: q.sizeBytes,
    senderHint: q.senderHint,
    reason: q.reason,
    envelopeExpiresAt: _msOrNull(q.envelopeExpiresAt),
    firstSeenAt: _ms(q.firstSeenAt),
    lastAttemptAt: _ms(q.lastAttemptAt),
    attempts: q.attempts,
    appBuild: q.appBuild,
    lastRetryBuild: q.lastRetryBuild,
    identityFingerprint: q.identityFingerprint,
    quarantineExpiresAt: _ms(q.quarantineExpiresAt),
  );

  QuarantinedEnvelope _toDomain(QuarantineEnvelopeRow r) => QuarantinedEnvelope(
    id: EnvelopeId(r.envelopeId),
    payload: r.payload,
    reason: r.reason,
    senderHint: r.senderHint,
    envelopeExpiresAt: r.envelopeExpiresAt == null
        ? null
        : _date(r.envelopeExpiresAt!),
    firstSeenAt: _date(r.firstSeenAt),
    lastAttemptAt: _date(r.lastAttemptAt),
    attempts: r.attempts,
    appBuild: r.appBuild,
    lastRetryBuild: r.lastRetryBuild,
    identityFingerprint: r.identityFingerprint,
    quarantineExpiresAt: _date(r.quarantineExpiresAt),
  );
}
