// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'qbola_database.dart';

// ignore_for_file: type=lint
class $ConversationsTable extends Conversations
    with TableInfo<$ConversationsTable, ConversationRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ConversationsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _contactIdMeta = const VerificationMeta(
    'contactId',
  );
  @override
  late final GeneratedColumn<String> contactId = GeneratedColumn<String>(
    'contact_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _ephemeralTtlMsMeta = const VerificationMeta(
    'ephemeralTtlMs',
  );
  @override
  late final GeneratedColumn<int> ephemeralTtlMs = GeneratedColumn<int>(
    'ephemeral_ttl_ms',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastMessageAtMeta = const VerificationMeta(
    'lastMessageAt',
  );
  @override
  late final GeneratedColumn<int> lastMessageAt = GeneratedColumn<int>(
    'last_message_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _unreadCountMeta = const VerificationMeta(
    'unreadCount',
  );
  @override
  late final GeneratedColumn<int> unreadCount = GeneratedColumn<int>(
    'unread_count',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    contactId,
    ephemeralTtlMs,
    lastMessageAt,
    unreadCount,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'conversations';
  @override
  VerificationContext validateIntegrity(
    Insertable<ConversationRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('contact_id')) {
      context.handle(
        _contactIdMeta,
        contactId.isAcceptableOrUnknown(data['contact_id']!, _contactIdMeta),
      );
    } else if (isInserting) {
      context.missing(_contactIdMeta);
    }
    if (data.containsKey('ephemeral_ttl_ms')) {
      context.handle(
        _ephemeralTtlMsMeta,
        ephemeralTtlMs.isAcceptableOrUnknown(
          data['ephemeral_ttl_ms']!,
          _ephemeralTtlMsMeta,
        ),
      );
    }
    if (data.containsKey('last_message_at')) {
      context.handle(
        _lastMessageAtMeta,
        lastMessageAt.isAcceptableOrUnknown(
          data['last_message_at']!,
          _lastMessageAtMeta,
        ),
      );
    }
    if (data.containsKey('unread_count')) {
      context.handle(
        _unreadCountMeta,
        unreadCount.isAcceptableOrUnknown(
          data['unread_count']!,
          _unreadCountMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  ConversationRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ConversationRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      contactId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}contact_id'],
      )!,
      ephemeralTtlMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}ephemeral_ttl_ms'],
      ),
      lastMessageAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_message_at'],
      ),
      unreadCount: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}unread_count'],
      )!,
    );
  }

  @override
  $ConversationsTable createAlias(String alias) {
    return $ConversationsTable(attachedDatabase, alias);
  }
}

class ConversationRow extends DataClass implements Insertable<ConversationRow> {
  final String id;
  final String contactId;
  final int? ephemeralTtlMs;
  final int? lastMessageAt;
  final int unreadCount;
  const ConversationRow({
    required this.id,
    required this.contactId,
    this.ephemeralTtlMs,
    this.lastMessageAt,
    required this.unreadCount,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['contact_id'] = Variable<String>(contactId);
    if (!nullToAbsent || ephemeralTtlMs != null) {
      map['ephemeral_ttl_ms'] = Variable<int>(ephemeralTtlMs);
    }
    if (!nullToAbsent || lastMessageAt != null) {
      map['last_message_at'] = Variable<int>(lastMessageAt);
    }
    map['unread_count'] = Variable<int>(unreadCount);
    return map;
  }

  ConversationsCompanion toCompanion(bool nullToAbsent) {
    return ConversationsCompanion(
      id: Value(id),
      contactId: Value(contactId),
      ephemeralTtlMs: ephemeralTtlMs == null && nullToAbsent
          ? const Value.absent()
          : Value(ephemeralTtlMs),
      lastMessageAt: lastMessageAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastMessageAt),
      unreadCount: Value(unreadCount),
    );
  }

  factory ConversationRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ConversationRow(
      id: serializer.fromJson<String>(json['id']),
      contactId: serializer.fromJson<String>(json['contactId']),
      ephemeralTtlMs: serializer.fromJson<int?>(json['ephemeralTtlMs']),
      lastMessageAt: serializer.fromJson<int?>(json['lastMessageAt']),
      unreadCount: serializer.fromJson<int>(json['unreadCount']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'contactId': serializer.toJson<String>(contactId),
      'ephemeralTtlMs': serializer.toJson<int?>(ephemeralTtlMs),
      'lastMessageAt': serializer.toJson<int?>(lastMessageAt),
      'unreadCount': serializer.toJson<int>(unreadCount),
    };
  }

  ConversationRow copyWith({
    String? id,
    String? contactId,
    Value<int?> ephemeralTtlMs = const Value.absent(),
    Value<int?> lastMessageAt = const Value.absent(),
    int? unreadCount,
  }) => ConversationRow(
    id: id ?? this.id,
    contactId: contactId ?? this.contactId,
    ephemeralTtlMs: ephemeralTtlMs.present
        ? ephemeralTtlMs.value
        : this.ephemeralTtlMs,
    lastMessageAt: lastMessageAt.present
        ? lastMessageAt.value
        : this.lastMessageAt,
    unreadCount: unreadCount ?? this.unreadCount,
  );
  ConversationRow copyWithCompanion(ConversationsCompanion data) {
    return ConversationRow(
      id: data.id.present ? data.id.value : this.id,
      contactId: data.contactId.present ? data.contactId.value : this.contactId,
      ephemeralTtlMs: data.ephemeralTtlMs.present
          ? data.ephemeralTtlMs.value
          : this.ephemeralTtlMs,
      lastMessageAt: data.lastMessageAt.present
          ? data.lastMessageAt.value
          : this.lastMessageAt,
      unreadCount: data.unreadCount.present
          ? data.unreadCount.value
          : this.unreadCount,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ConversationRow(')
          ..write('id: $id, ')
          ..write('contactId: $contactId, ')
          ..write('ephemeralTtlMs: $ephemeralTtlMs, ')
          ..write('lastMessageAt: $lastMessageAt, ')
          ..write('unreadCount: $unreadCount')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, contactId, ephemeralTtlMs, lastMessageAt, unreadCount);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ConversationRow &&
          other.id == this.id &&
          other.contactId == this.contactId &&
          other.ephemeralTtlMs == this.ephemeralTtlMs &&
          other.lastMessageAt == this.lastMessageAt &&
          other.unreadCount == this.unreadCount);
}

class ConversationsCompanion extends UpdateCompanion<ConversationRow> {
  final Value<String> id;
  final Value<String> contactId;
  final Value<int?> ephemeralTtlMs;
  final Value<int?> lastMessageAt;
  final Value<int> unreadCount;
  final Value<int> rowid;
  const ConversationsCompanion({
    this.id = const Value.absent(),
    this.contactId = const Value.absent(),
    this.ephemeralTtlMs = const Value.absent(),
    this.lastMessageAt = const Value.absent(),
    this.unreadCount = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ConversationsCompanion.insert({
    required String id,
    required String contactId,
    this.ephemeralTtlMs = const Value.absent(),
    this.lastMessageAt = const Value.absent(),
    this.unreadCount = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       contactId = Value(contactId);
  static Insertable<ConversationRow> custom({
    Expression<String>? id,
    Expression<String>? contactId,
    Expression<int>? ephemeralTtlMs,
    Expression<int>? lastMessageAt,
    Expression<int>? unreadCount,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (contactId != null) 'contact_id': contactId,
      if (ephemeralTtlMs != null) 'ephemeral_ttl_ms': ephemeralTtlMs,
      if (lastMessageAt != null) 'last_message_at': lastMessageAt,
      if (unreadCount != null) 'unread_count': unreadCount,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ConversationsCompanion copyWith({
    Value<String>? id,
    Value<String>? contactId,
    Value<int?>? ephemeralTtlMs,
    Value<int?>? lastMessageAt,
    Value<int>? unreadCount,
    Value<int>? rowid,
  }) {
    return ConversationsCompanion(
      id: id ?? this.id,
      contactId: contactId ?? this.contactId,
      ephemeralTtlMs: ephemeralTtlMs ?? this.ephemeralTtlMs,
      lastMessageAt: lastMessageAt ?? this.lastMessageAt,
      unreadCount: unreadCount ?? this.unreadCount,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (contactId.present) {
      map['contact_id'] = Variable<String>(contactId.value);
    }
    if (ephemeralTtlMs.present) {
      map['ephemeral_ttl_ms'] = Variable<int>(ephemeralTtlMs.value);
    }
    if (lastMessageAt.present) {
      map['last_message_at'] = Variable<int>(lastMessageAt.value);
    }
    if (unreadCount.present) {
      map['unread_count'] = Variable<int>(unreadCount.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ConversationsCompanion(')
          ..write('id: $id, ')
          ..write('contactId: $contactId, ')
          ..write('ephemeralTtlMs: $ephemeralTtlMs, ')
          ..write('lastMessageAt: $lastMessageAt, ')
          ..write('unreadCount: $unreadCount, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $MessagesTable extends Messages
    with TableInfo<$MessagesTable, MessageRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $MessagesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _conversationIdMeta = const VerificationMeta(
    'conversationId',
  );
  @override
  late final GeneratedColumn<String> conversationId = GeneratedColumn<String>(
    'conversation_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _senderIdMeta = const VerificationMeta(
    'senderId',
  );
  @override
  late final GeneratedColumn<String> senderId = GeneratedColumn<String>(
    'sender_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _recipientIdMeta = const VerificationMeta(
    'recipientId',
  );
  @override
  late final GeneratedColumn<String> recipientId = GeneratedColumn<String>(
    'recipient_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _seqMeta = const VerificationMeta('seq');
  @override
  late final GeneratedColumn<int> seq = GeneratedColumn<int>(
    'seq',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<int> createdAt = GeneratedColumn<int>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _expiresAtMeta = const VerificationMeta(
    'expiresAt',
  );
  @override
  late final GeneratedColumn<int> expiresAt = GeneratedColumn<int>(
    'expires_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _contentTypeMeta = const VerificationMeta(
    'contentType',
  );
  @override
  late final GeneratedColumn<int> contentType = GeneratedColumn<int>(
    'content_type',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadRefIdMeta = const VerificationMeta(
    'payloadRefId',
  );
  @override
  late final GeneratedColumn<String> payloadRefId = GeneratedColumn<String>(
    'payload_ref_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _payloadRefTypeMeta = const VerificationMeta(
    'payloadRefType',
  );
  @override
  late final GeneratedColumn<String> payloadRefType = GeneratedColumn<String>(
    'payload_ref_type',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _payloadRefSizeMeta = const VerificationMeta(
    'payloadRefSize',
  );
  @override
  late final GeneratedColumn<int> payloadRefSize = GeneratedColumn<int>(
    'payload_ref_size',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _replyToMeta = const VerificationMeta(
    'replyTo',
  );
  @override
  late final GeneratedColumn<String> replyTo = GeneratedColumn<String>(
    'reply_to',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    conversationId,
    senderId,
    recipientId,
    seq,
    createdAt,
    expiresAt,
    contentType,
    payloadRefId,
    payloadRefType,
    payloadRefSize,
    replyTo,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'messages';
  @override
  VerificationContext validateIntegrity(
    Insertable<MessageRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('conversation_id')) {
      context.handle(
        _conversationIdMeta,
        conversationId.isAcceptableOrUnknown(
          data['conversation_id']!,
          _conversationIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_conversationIdMeta);
    }
    if (data.containsKey('sender_id')) {
      context.handle(
        _senderIdMeta,
        senderId.isAcceptableOrUnknown(data['sender_id']!, _senderIdMeta),
      );
    } else if (isInserting) {
      context.missing(_senderIdMeta);
    }
    if (data.containsKey('recipient_id')) {
      context.handle(
        _recipientIdMeta,
        recipientId.isAcceptableOrUnknown(
          data['recipient_id']!,
          _recipientIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_recipientIdMeta);
    }
    if (data.containsKey('seq')) {
      context.handle(
        _seqMeta,
        seq.isAcceptableOrUnknown(data['seq']!, _seqMeta),
      );
    } else if (isInserting) {
      context.missing(_seqMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    if (data.containsKey('expires_at')) {
      context.handle(
        _expiresAtMeta,
        expiresAt.isAcceptableOrUnknown(data['expires_at']!, _expiresAtMeta),
      );
    }
    if (data.containsKey('content_type')) {
      context.handle(
        _contentTypeMeta,
        contentType.isAcceptableOrUnknown(
          data['content_type']!,
          _contentTypeMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_contentTypeMeta);
    }
    if (data.containsKey('payload_ref_id')) {
      context.handle(
        _payloadRefIdMeta,
        payloadRefId.isAcceptableOrUnknown(
          data['payload_ref_id']!,
          _payloadRefIdMeta,
        ),
      );
    }
    if (data.containsKey('payload_ref_type')) {
      context.handle(
        _payloadRefTypeMeta,
        payloadRefType.isAcceptableOrUnknown(
          data['payload_ref_type']!,
          _payloadRefTypeMeta,
        ),
      );
    }
    if (data.containsKey('payload_ref_size')) {
      context.handle(
        _payloadRefSizeMeta,
        payloadRefSize.isAcceptableOrUnknown(
          data['payload_ref_size']!,
          _payloadRefSizeMeta,
        ),
      );
    }
    if (data.containsKey('reply_to')) {
      context.handle(
        _replyToMeta,
        replyTo.isAcceptableOrUnknown(data['reply_to']!, _replyToMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  MessageRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return MessageRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      conversationId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}conversation_id'],
      )!,
      senderId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sender_id'],
      )!,
      recipientId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}recipient_id'],
      )!,
      seq: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}seq'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}created_at'],
      )!,
      expiresAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}expires_at'],
      ),
      contentType: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}content_type'],
      )!,
      payloadRefId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload_ref_id'],
      ),
      payloadRefType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}payload_ref_type'],
      ),
      payloadRefSize: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}payload_ref_size'],
      ),
      replyTo: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}reply_to'],
      ),
    );
  }

  @override
  $MessagesTable createAlias(String alias) {
    return $MessagesTable(attachedDatabase, alias);
  }
}

class MessageRow extends DataClass implements Insertable<MessageRow> {
  final String id;
  final String conversationId;
  final String senderId;
  final String recipientId;
  final int seq;
  final int createdAt;
  final int? expiresAt;
  final int contentType;
  final String? payloadRefId;
  final String? payloadRefType;
  final int? payloadRefSize;
  final String? replyTo;
  const MessageRow({
    required this.id,
    required this.conversationId,
    required this.senderId,
    required this.recipientId,
    required this.seq,
    required this.createdAt,
    this.expiresAt,
    required this.contentType,
    this.payloadRefId,
    this.payloadRefType,
    this.payloadRefSize,
    this.replyTo,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['conversation_id'] = Variable<String>(conversationId);
    map['sender_id'] = Variable<String>(senderId);
    map['recipient_id'] = Variable<String>(recipientId);
    map['seq'] = Variable<int>(seq);
    map['created_at'] = Variable<int>(createdAt);
    if (!nullToAbsent || expiresAt != null) {
      map['expires_at'] = Variable<int>(expiresAt);
    }
    map['content_type'] = Variable<int>(contentType);
    if (!nullToAbsent || payloadRefId != null) {
      map['payload_ref_id'] = Variable<String>(payloadRefId);
    }
    if (!nullToAbsent || payloadRefType != null) {
      map['payload_ref_type'] = Variable<String>(payloadRefType);
    }
    if (!nullToAbsent || payloadRefSize != null) {
      map['payload_ref_size'] = Variable<int>(payloadRefSize);
    }
    if (!nullToAbsent || replyTo != null) {
      map['reply_to'] = Variable<String>(replyTo);
    }
    return map;
  }

  MessagesCompanion toCompanion(bool nullToAbsent) {
    return MessagesCompanion(
      id: Value(id),
      conversationId: Value(conversationId),
      senderId: Value(senderId),
      recipientId: Value(recipientId),
      seq: Value(seq),
      createdAt: Value(createdAt),
      expiresAt: expiresAt == null && nullToAbsent
          ? const Value.absent()
          : Value(expiresAt),
      contentType: Value(contentType),
      payloadRefId: payloadRefId == null && nullToAbsent
          ? const Value.absent()
          : Value(payloadRefId),
      payloadRefType: payloadRefType == null && nullToAbsent
          ? const Value.absent()
          : Value(payloadRefType),
      payloadRefSize: payloadRefSize == null && nullToAbsent
          ? const Value.absent()
          : Value(payloadRefSize),
      replyTo: replyTo == null && nullToAbsent
          ? const Value.absent()
          : Value(replyTo),
    );
  }

  factory MessageRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return MessageRow(
      id: serializer.fromJson<String>(json['id']),
      conversationId: serializer.fromJson<String>(json['conversationId']),
      senderId: serializer.fromJson<String>(json['senderId']),
      recipientId: serializer.fromJson<String>(json['recipientId']),
      seq: serializer.fromJson<int>(json['seq']),
      createdAt: serializer.fromJson<int>(json['createdAt']),
      expiresAt: serializer.fromJson<int?>(json['expiresAt']),
      contentType: serializer.fromJson<int>(json['contentType']),
      payloadRefId: serializer.fromJson<String?>(json['payloadRefId']),
      payloadRefType: serializer.fromJson<String?>(json['payloadRefType']),
      payloadRefSize: serializer.fromJson<int?>(json['payloadRefSize']),
      replyTo: serializer.fromJson<String?>(json['replyTo']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'conversationId': serializer.toJson<String>(conversationId),
      'senderId': serializer.toJson<String>(senderId),
      'recipientId': serializer.toJson<String>(recipientId),
      'seq': serializer.toJson<int>(seq),
      'createdAt': serializer.toJson<int>(createdAt),
      'expiresAt': serializer.toJson<int?>(expiresAt),
      'contentType': serializer.toJson<int>(contentType),
      'payloadRefId': serializer.toJson<String?>(payloadRefId),
      'payloadRefType': serializer.toJson<String?>(payloadRefType),
      'payloadRefSize': serializer.toJson<int?>(payloadRefSize),
      'replyTo': serializer.toJson<String?>(replyTo),
    };
  }

  MessageRow copyWith({
    String? id,
    String? conversationId,
    String? senderId,
    String? recipientId,
    int? seq,
    int? createdAt,
    Value<int?> expiresAt = const Value.absent(),
    int? contentType,
    Value<String?> payloadRefId = const Value.absent(),
    Value<String?> payloadRefType = const Value.absent(),
    Value<int?> payloadRefSize = const Value.absent(),
    Value<String?> replyTo = const Value.absent(),
  }) => MessageRow(
    id: id ?? this.id,
    conversationId: conversationId ?? this.conversationId,
    senderId: senderId ?? this.senderId,
    recipientId: recipientId ?? this.recipientId,
    seq: seq ?? this.seq,
    createdAt: createdAt ?? this.createdAt,
    expiresAt: expiresAt.present ? expiresAt.value : this.expiresAt,
    contentType: contentType ?? this.contentType,
    payloadRefId: payloadRefId.present ? payloadRefId.value : this.payloadRefId,
    payloadRefType: payloadRefType.present
        ? payloadRefType.value
        : this.payloadRefType,
    payloadRefSize: payloadRefSize.present
        ? payloadRefSize.value
        : this.payloadRefSize,
    replyTo: replyTo.present ? replyTo.value : this.replyTo,
  );
  MessageRow copyWithCompanion(MessagesCompanion data) {
    return MessageRow(
      id: data.id.present ? data.id.value : this.id,
      conversationId: data.conversationId.present
          ? data.conversationId.value
          : this.conversationId,
      senderId: data.senderId.present ? data.senderId.value : this.senderId,
      recipientId: data.recipientId.present
          ? data.recipientId.value
          : this.recipientId,
      seq: data.seq.present ? data.seq.value : this.seq,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
      expiresAt: data.expiresAt.present ? data.expiresAt.value : this.expiresAt,
      contentType: data.contentType.present
          ? data.contentType.value
          : this.contentType,
      payloadRefId: data.payloadRefId.present
          ? data.payloadRefId.value
          : this.payloadRefId,
      payloadRefType: data.payloadRefType.present
          ? data.payloadRefType.value
          : this.payloadRefType,
      payloadRefSize: data.payloadRefSize.present
          ? data.payloadRefSize.value
          : this.payloadRefSize,
      replyTo: data.replyTo.present ? data.replyTo.value : this.replyTo,
    );
  }

  @override
  String toString() {
    return (StringBuffer('MessageRow(')
          ..write('id: $id, ')
          ..write('conversationId: $conversationId, ')
          ..write('senderId: $senderId, ')
          ..write('recipientId: $recipientId, ')
          ..write('seq: $seq, ')
          ..write('createdAt: $createdAt, ')
          ..write('expiresAt: $expiresAt, ')
          ..write('contentType: $contentType, ')
          ..write('payloadRefId: $payloadRefId, ')
          ..write('payloadRefType: $payloadRefType, ')
          ..write('payloadRefSize: $payloadRefSize, ')
          ..write('replyTo: $replyTo')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    conversationId,
    senderId,
    recipientId,
    seq,
    createdAt,
    expiresAt,
    contentType,
    payloadRefId,
    payloadRefType,
    payloadRefSize,
    replyTo,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is MessageRow &&
          other.id == this.id &&
          other.conversationId == this.conversationId &&
          other.senderId == this.senderId &&
          other.recipientId == this.recipientId &&
          other.seq == this.seq &&
          other.createdAt == this.createdAt &&
          other.expiresAt == this.expiresAt &&
          other.contentType == this.contentType &&
          other.payloadRefId == this.payloadRefId &&
          other.payloadRefType == this.payloadRefType &&
          other.payloadRefSize == this.payloadRefSize &&
          other.replyTo == this.replyTo);
}

class MessagesCompanion extends UpdateCompanion<MessageRow> {
  final Value<String> id;
  final Value<String> conversationId;
  final Value<String> senderId;
  final Value<String> recipientId;
  final Value<int> seq;
  final Value<int> createdAt;
  final Value<int?> expiresAt;
  final Value<int> contentType;
  final Value<String?> payloadRefId;
  final Value<String?> payloadRefType;
  final Value<int?> payloadRefSize;
  final Value<String?> replyTo;
  final Value<int> rowid;
  const MessagesCompanion({
    this.id = const Value.absent(),
    this.conversationId = const Value.absent(),
    this.senderId = const Value.absent(),
    this.recipientId = const Value.absent(),
    this.seq = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.expiresAt = const Value.absent(),
    this.contentType = const Value.absent(),
    this.payloadRefId = const Value.absent(),
    this.payloadRefType = const Value.absent(),
    this.payloadRefSize = const Value.absent(),
    this.replyTo = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  MessagesCompanion.insert({
    required String id,
    required String conversationId,
    required String senderId,
    required String recipientId,
    required int seq,
    required int createdAt,
    this.expiresAt = const Value.absent(),
    required int contentType,
    this.payloadRefId = const Value.absent(),
    this.payloadRefType = const Value.absent(),
    this.payloadRefSize = const Value.absent(),
    this.replyTo = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       conversationId = Value(conversationId),
       senderId = Value(senderId),
       recipientId = Value(recipientId),
       seq = Value(seq),
       createdAt = Value(createdAt),
       contentType = Value(contentType);
  static Insertable<MessageRow> custom({
    Expression<String>? id,
    Expression<String>? conversationId,
    Expression<String>? senderId,
    Expression<String>? recipientId,
    Expression<int>? seq,
    Expression<int>? createdAt,
    Expression<int>? expiresAt,
    Expression<int>? contentType,
    Expression<String>? payloadRefId,
    Expression<String>? payloadRefType,
    Expression<int>? payloadRefSize,
    Expression<String>? replyTo,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (conversationId != null) 'conversation_id': conversationId,
      if (senderId != null) 'sender_id': senderId,
      if (recipientId != null) 'recipient_id': recipientId,
      if (seq != null) 'seq': seq,
      if (createdAt != null) 'created_at': createdAt,
      if (expiresAt != null) 'expires_at': expiresAt,
      if (contentType != null) 'content_type': contentType,
      if (payloadRefId != null) 'payload_ref_id': payloadRefId,
      if (payloadRefType != null) 'payload_ref_type': payloadRefType,
      if (payloadRefSize != null) 'payload_ref_size': payloadRefSize,
      if (replyTo != null) 'reply_to': replyTo,
      if (rowid != null) 'rowid': rowid,
    });
  }

  MessagesCompanion copyWith({
    Value<String>? id,
    Value<String>? conversationId,
    Value<String>? senderId,
    Value<String>? recipientId,
    Value<int>? seq,
    Value<int>? createdAt,
    Value<int?>? expiresAt,
    Value<int>? contentType,
    Value<String?>? payloadRefId,
    Value<String?>? payloadRefType,
    Value<int?>? payloadRefSize,
    Value<String?>? replyTo,
    Value<int>? rowid,
  }) {
    return MessagesCompanion(
      id: id ?? this.id,
      conversationId: conversationId ?? this.conversationId,
      senderId: senderId ?? this.senderId,
      recipientId: recipientId ?? this.recipientId,
      seq: seq ?? this.seq,
      createdAt: createdAt ?? this.createdAt,
      expiresAt: expiresAt ?? this.expiresAt,
      contentType: contentType ?? this.contentType,
      payloadRefId: payloadRefId ?? this.payloadRefId,
      payloadRefType: payloadRefType ?? this.payloadRefType,
      payloadRefSize: payloadRefSize ?? this.payloadRefSize,
      replyTo: replyTo ?? this.replyTo,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (conversationId.present) {
      map['conversation_id'] = Variable<String>(conversationId.value);
    }
    if (senderId.present) {
      map['sender_id'] = Variable<String>(senderId.value);
    }
    if (recipientId.present) {
      map['recipient_id'] = Variable<String>(recipientId.value);
    }
    if (seq.present) {
      map['seq'] = Variable<int>(seq.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<int>(createdAt.value);
    }
    if (expiresAt.present) {
      map['expires_at'] = Variable<int>(expiresAt.value);
    }
    if (contentType.present) {
      map['content_type'] = Variable<int>(contentType.value);
    }
    if (payloadRefId.present) {
      map['payload_ref_id'] = Variable<String>(payloadRefId.value);
    }
    if (payloadRefType.present) {
      map['payload_ref_type'] = Variable<String>(payloadRefType.value);
    }
    if (payloadRefSize.present) {
      map['payload_ref_size'] = Variable<int>(payloadRefSize.value);
    }
    if (replyTo.present) {
      map['reply_to'] = Variable<String>(replyTo.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('MessagesCompanion(')
          ..write('id: $id, ')
          ..write('conversationId: $conversationId, ')
          ..write('senderId: $senderId, ')
          ..write('recipientId: $recipientId, ')
          ..write('seq: $seq, ')
          ..write('createdAt: $createdAt, ')
          ..write('expiresAt: $expiresAt, ')
          ..write('contentType: $contentType, ')
          ..write('payloadRefId: $payloadRefId, ')
          ..write('payloadRefType: $payloadRefType, ')
          ..write('payloadRefSize: $payloadRefSize, ')
          ..write('replyTo: $replyTo, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $OutboxTable extends Outbox with TableInfo<$OutboxTable, OutboxRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $OutboxTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _messageIdMeta = const VerificationMeta(
    'messageId',
  );
  @override
  late final GeneratedColumn<String> messageId = GeneratedColumn<String>(
    'message_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _stateMeta = const VerificationMeta('state');
  @override
  late final GeneratedColumn<int> state = GeneratedColumn<int>(
    'state',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _attemptsMeta = const VerificationMeta(
    'attempts',
  );
  @override
  late final GeneratedColumn<int> attempts = GeneratedColumn<int>(
    'attempts',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _priorityMeta = const VerificationMeta(
    'priority',
  );
  @override
  late final GeneratedColumn<int> priority = GeneratedColumn<int>(
    'priority',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _nextAttemptAtMeta = const VerificationMeta(
    'nextAttemptAt',
  );
  @override
  late final GeneratedColumn<int> nextAttemptAt = GeneratedColumn<int>(
    'next_attempt_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _expiresAtMeta = const VerificationMeta(
    'expiresAt',
  );
  @override
  late final GeneratedColumn<int> expiresAt = GeneratedColumn<int>(
    'expires_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    messageId,
    state,
    attempts,
    priority,
    nextAttemptAt,
    expiresAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'outbox';
  @override
  VerificationContext validateIntegrity(
    Insertable<OutboxRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('message_id')) {
      context.handle(
        _messageIdMeta,
        messageId.isAcceptableOrUnknown(data['message_id']!, _messageIdMeta),
      );
    } else if (isInserting) {
      context.missing(_messageIdMeta);
    }
    if (data.containsKey('state')) {
      context.handle(
        _stateMeta,
        state.isAcceptableOrUnknown(data['state']!, _stateMeta),
      );
    } else if (isInserting) {
      context.missing(_stateMeta);
    }
    if (data.containsKey('attempts')) {
      context.handle(
        _attemptsMeta,
        attempts.isAcceptableOrUnknown(data['attempts']!, _attemptsMeta),
      );
    }
    if (data.containsKey('priority')) {
      context.handle(
        _priorityMeta,
        priority.isAcceptableOrUnknown(data['priority']!, _priorityMeta),
      );
    }
    if (data.containsKey('next_attempt_at')) {
      context.handle(
        _nextAttemptAtMeta,
        nextAttemptAt.isAcceptableOrUnknown(
          data['next_attempt_at']!,
          _nextAttemptAtMeta,
        ),
      );
    }
    if (data.containsKey('expires_at')) {
      context.handle(
        _expiresAtMeta,
        expiresAt.isAcceptableOrUnknown(data['expires_at']!, _expiresAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {messageId};
  @override
  OutboxRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return OutboxRow(
      messageId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}message_id'],
      )!,
      state: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}state'],
      )!,
      attempts: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}attempts'],
      )!,
      priority: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}priority'],
      )!,
      nextAttemptAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}next_attempt_at'],
      ),
      expiresAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}expires_at'],
      ),
    );
  }

  @override
  $OutboxTable createAlias(String alias) {
    return $OutboxTable(attachedDatabase, alias);
  }
}

class OutboxRow extends DataClass implements Insertable<OutboxRow> {
  final String messageId;
  final int state;
  final int attempts;
  final int priority;
  final int? nextAttemptAt;
  final int? expiresAt;
  const OutboxRow({
    required this.messageId,
    required this.state,
    required this.attempts,
    required this.priority,
    this.nextAttemptAt,
    this.expiresAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['message_id'] = Variable<String>(messageId);
    map['state'] = Variable<int>(state);
    map['attempts'] = Variable<int>(attempts);
    map['priority'] = Variable<int>(priority);
    if (!nullToAbsent || nextAttemptAt != null) {
      map['next_attempt_at'] = Variable<int>(nextAttemptAt);
    }
    if (!nullToAbsent || expiresAt != null) {
      map['expires_at'] = Variable<int>(expiresAt);
    }
    return map;
  }

  OutboxCompanion toCompanion(bool nullToAbsent) {
    return OutboxCompanion(
      messageId: Value(messageId),
      state: Value(state),
      attempts: Value(attempts),
      priority: Value(priority),
      nextAttemptAt: nextAttemptAt == null && nullToAbsent
          ? const Value.absent()
          : Value(nextAttemptAt),
      expiresAt: expiresAt == null && nullToAbsent
          ? const Value.absent()
          : Value(expiresAt),
    );
  }

  factory OutboxRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return OutboxRow(
      messageId: serializer.fromJson<String>(json['messageId']),
      state: serializer.fromJson<int>(json['state']),
      attempts: serializer.fromJson<int>(json['attempts']),
      priority: serializer.fromJson<int>(json['priority']),
      nextAttemptAt: serializer.fromJson<int?>(json['nextAttemptAt']),
      expiresAt: serializer.fromJson<int?>(json['expiresAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'messageId': serializer.toJson<String>(messageId),
      'state': serializer.toJson<int>(state),
      'attempts': serializer.toJson<int>(attempts),
      'priority': serializer.toJson<int>(priority),
      'nextAttemptAt': serializer.toJson<int?>(nextAttemptAt),
      'expiresAt': serializer.toJson<int?>(expiresAt),
    };
  }

  OutboxRow copyWith({
    String? messageId,
    int? state,
    int? attempts,
    int? priority,
    Value<int?> nextAttemptAt = const Value.absent(),
    Value<int?> expiresAt = const Value.absent(),
  }) => OutboxRow(
    messageId: messageId ?? this.messageId,
    state: state ?? this.state,
    attempts: attempts ?? this.attempts,
    priority: priority ?? this.priority,
    nextAttemptAt: nextAttemptAt.present
        ? nextAttemptAt.value
        : this.nextAttemptAt,
    expiresAt: expiresAt.present ? expiresAt.value : this.expiresAt,
  );
  OutboxRow copyWithCompanion(OutboxCompanion data) {
    return OutboxRow(
      messageId: data.messageId.present ? data.messageId.value : this.messageId,
      state: data.state.present ? data.state.value : this.state,
      attempts: data.attempts.present ? data.attempts.value : this.attempts,
      priority: data.priority.present ? data.priority.value : this.priority,
      nextAttemptAt: data.nextAttemptAt.present
          ? data.nextAttemptAt.value
          : this.nextAttemptAt,
      expiresAt: data.expiresAt.present ? data.expiresAt.value : this.expiresAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('OutboxRow(')
          ..write('messageId: $messageId, ')
          ..write('state: $state, ')
          ..write('attempts: $attempts, ')
          ..write('priority: $priority, ')
          ..write('nextAttemptAt: $nextAttemptAt, ')
          ..write('expiresAt: $expiresAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    messageId,
    state,
    attempts,
    priority,
    nextAttemptAt,
    expiresAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is OutboxRow &&
          other.messageId == this.messageId &&
          other.state == this.state &&
          other.attempts == this.attempts &&
          other.priority == this.priority &&
          other.nextAttemptAt == this.nextAttemptAt &&
          other.expiresAt == this.expiresAt);
}

class OutboxCompanion extends UpdateCompanion<OutboxRow> {
  final Value<String> messageId;
  final Value<int> state;
  final Value<int> attempts;
  final Value<int> priority;
  final Value<int?> nextAttemptAt;
  final Value<int?> expiresAt;
  final Value<int> rowid;
  const OutboxCompanion({
    this.messageId = const Value.absent(),
    this.state = const Value.absent(),
    this.attempts = const Value.absent(),
    this.priority = const Value.absent(),
    this.nextAttemptAt = const Value.absent(),
    this.expiresAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  OutboxCompanion.insert({
    required String messageId,
    required int state,
    this.attempts = const Value.absent(),
    this.priority = const Value.absent(),
    this.nextAttemptAt = const Value.absent(),
    this.expiresAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : messageId = Value(messageId),
       state = Value(state);
  static Insertable<OutboxRow> custom({
    Expression<String>? messageId,
    Expression<int>? state,
    Expression<int>? attempts,
    Expression<int>? priority,
    Expression<int>? nextAttemptAt,
    Expression<int>? expiresAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (messageId != null) 'message_id': messageId,
      if (state != null) 'state': state,
      if (attempts != null) 'attempts': attempts,
      if (priority != null) 'priority': priority,
      if (nextAttemptAt != null) 'next_attempt_at': nextAttemptAt,
      if (expiresAt != null) 'expires_at': expiresAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  OutboxCompanion copyWith({
    Value<String>? messageId,
    Value<int>? state,
    Value<int>? attempts,
    Value<int>? priority,
    Value<int?>? nextAttemptAt,
    Value<int?>? expiresAt,
    Value<int>? rowid,
  }) {
    return OutboxCompanion(
      messageId: messageId ?? this.messageId,
      state: state ?? this.state,
      attempts: attempts ?? this.attempts,
      priority: priority ?? this.priority,
      nextAttemptAt: nextAttemptAt ?? this.nextAttemptAt,
      expiresAt: expiresAt ?? this.expiresAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (messageId.present) {
      map['message_id'] = Variable<String>(messageId.value);
    }
    if (state.present) {
      map['state'] = Variable<int>(state.value);
    }
    if (attempts.present) {
      map['attempts'] = Variable<int>(attempts.value);
    }
    if (priority.present) {
      map['priority'] = Variable<int>(priority.value);
    }
    if (nextAttemptAt.present) {
      map['next_attempt_at'] = Variable<int>(nextAttemptAt.value);
    }
    if (expiresAt.present) {
      map['expires_at'] = Variable<int>(expiresAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('OutboxCompanion(')
          ..write('messageId: $messageId, ')
          ..write('state: $state, ')
          ..write('attempts: $attempts, ')
          ..write('priority: $priority, ')
          ..write('nextAttemptAt: $nextAttemptAt, ')
          ..write('expiresAt: $expiresAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $DeliveryReceiptsTable extends DeliveryReceipts
    with TableInfo<$DeliveryReceiptsTable, DeliveryReceiptRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DeliveryReceiptsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _receiptIdMeta = const VerificationMeta(
    'receiptId',
  );
  @override
  late final GeneratedColumn<String> receiptId = GeneratedColumn<String>(
    'receipt_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _envelopeIdMeta = const VerificationMeta(
    'envelopeId',
  );
  @override
  late final GeneratedColumn<String> envelopeId = GeneratedColumn<String>(
    'envelope_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _atMeta = const VerificationMeta('at');
  @override
  late final GeneratedColumn<int> at = GeneratedColumn<int>(
    'at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _signatureMeta = const VerificationMeta(
    'signature',
  );
  @override
  late final GeneratedColumn<Uint8List> signature = GeneratedColumn<Uint8List>(
    'signature',
    aliasedName,
    true,
    type: DriftSqlType.blob,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [receiptId, envelopeId, at, signature];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'delivery_receipts';
  @override
  VerificationContext validateIntegrity(
    Insertable<DeliveryReceiptRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('receipt_id')) {
      context.handle(
        _receiptIdMeta,
        receiptId.isAcceptableOrUnknown(data['receipt_id']!, _receiptIdMeta),
      );
    } else if (isInserting) {
      context.missing(_receiptIdMeta);
    }
    if (data.containsKey('envelope_id')) {
      context.handle(
        _envelopeIdMeta,
        envelopeId.isAcceptableOrUnknown(data['envelope_id']!, _envelopeIdMeta),
      );
    } else if (isInserting) {
      context.missing(_envelopeIdMeta);
    }
    if (data.containsKey('at')) {
      context.handle(_atMeta, at.isAcceptableOrUnknown(data['at']!, _atMeta));
    } else if (isInserting) {
      context.missing(_atMeta);
    }
    if (data.containsKey('signature')) {
      context.handle(
        _signatureMeta,
        signature.isAcceptableOrUnknown(data['signature']!, _signatureMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {receiptId};
  @override
  DeliveryReceiptRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DeliveryReceiptRow(
      receiptId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}receipt_id'],
      )!,
      envelopeId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}envelope_id'],
      )!,
      at: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}at'],
      )!,
      signature: attachedDatabase.typeMapping.read(
        DriftSqlType.blob,
        data['${effectivePrefix}signature'],
      ),
    );
  }

  @override
  $DeliveryReceiptsTable createAlias(String alias) {
    return $DeliveryReceiptsTable(attachedDatabase, alias);
  }
}

class DeliveryReceiptRow extends DataClass
    implements Insertable<DeliveryReceiptRow> {
  final String receiptId;
  final String envelopeId;
  final int at;
  final Uint8List? signature;
  const DeliveryReceiptRow({
    required this.receiptId,
    required this.envelopeId,
    required this.at,
    this.signature,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['receipt_id'] = Variable<String>(receiptId);
    map['envelope_id'] = Variable<String>(envelopeId);
    map['at'] = Variable<int>(at);
    if (!nullToAbsent || signature != null) {
      map['signature'] = Variable<Uint8List>(signature);
    }
    return map;
  }

  DeliveryReceiptsCompanion toCompanion(bool nullToAbsent) {
    return DeliveryReceiptsCompanion(
      receiptId: Value(receiptId),
      envelopeId: Value(envelopeId),
      at: Value(at),
      signature: signature == null && nullToAbsent
          ? const Value.absent()
          : Value(signature),
    );
  }

  factory DeliveryReceiptRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DeliveryReceiptRow(
      receiptId: serializer.fromJson<String>(json['receiptId']),
      envelopeId: serializer.fromJson<String>(json['envelopeId']),
      at: serializer.fromJson<int>(json['at']),
      signature: serializer.fromJson<Uint8List?>(json['signature']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'receiptId': serializer.toJson<String>(receiptId),
      'envelopeId': serializer.toJson<String>(envelopeId),
      'at': serializer.toJson<int>(at),
      'signature': serializer.toJson<Uint8List?>(signature),
    };
  }

  DeliveryReceiptRow copyWith({
    String? receiptId,
    String? envelopeId,
    int? at,
    Value<Uint8List?> signature = const Value.absent(),
  }) => DeliveryReceiptRow(
    receiptId: receiptId ?? this.receiptId,
    envelopeId: envelopeId ?? this.envelopeId,
    at: at ?? this.at,
    signature: signature.present ? signature.value : this.signature,
  );
  DeliveryReceiptRow copyWithCompanion(DeliveryReceiptsCompanion data) {
    return DeliveryReceiptRow(
      receiptId: data.receiptId.present ? data.receiptId.value : this.receiptId,
      envelopeId: data.envelopeId.present
          ? data.envelopeId.value
          : this.envelopeId,
      at: data.at.present ? data.at.value : this.at,
      signature: data.signature.present ? data.signature.value : this.signature,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DeliveryReceiptRow(')
          ..write('receiptId: $receiptId, ')
          ..write('envelopeId: $envelopeId, ')
          ..write('at: $at, ')
          ..write('signature: $signature')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    receiptId,
    envelopeId,
    at,
    $driftBlobEquality.hash(signature),
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DeliveryReceiptRow &&
          other.receiptId == this.receiptId &&
          other.envelopeId == this.envelopeId &&
          other.at == this.at &&
          $driftBlobEquality.equals(other.signature, this.signature));
}

class DeliveryReceiptsCompanion extends UpdateCompanion<DeliveryReceiptRow> {
  final Value<String> receiptId;
  final Value<String> envelopeId;
  final Value<int> at;
  final Value<Uint8List?> signature;
  final Value<int> rowid;
  const DeliveryReceiptsCompanion({
    this.receiptId = const Value.absent(),
    this.envelopeId = const Value.absent(),
    this.at = const Value.absent(),
    this.signature = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DeliveryReceiptsCompanion.insert({
    required String receiptId,
    required String envelopeId,
    required int at,
    this.signature = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : receiptId = Value(receiptId),
       envelopeId = Value(envelopeId),
       at = Value(at);
  static Insertable<DeliveryReceiptRow> custom({
    Expression<String>? receiptId,
    Expression<String>? envelopeId,
    Expression<int>? at,
    Expression<Uint8List>? signature,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (receiptId != null) 'receipt_id': receiptId,
      if (envelopeId != null) 'envelope_id': envelopeId,
      if (at != null) 'at': at,
      if (signature != null) 'signature': signature,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DeliveryReceiptsCompanion copyWith({
    Value<String>? receiptId,
    Value<String>? envelopeId,
    Value<int>? at,
    Value<Uint8List?>? signature,
    Value<int>? rowid,
  }) {
    return DeliveryReceiptsCompanion(
      receiptId: receiptId ?? this.receiptId,
      envelopeId: envelopeId ?? this.envelopeId,
      at: at ?? this.at,
      signature: signature ?? this.signature,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (receiptId.present) {
      map['receipt_id'] = Variable<String>(receiptId.value);
    }
    if (envelopeId.present) {
      map['envelope_id'] = Variable<String>(envelopeId.value);
    }
    if (at.present) {
      map['at'] = Variable<int>(at.value);
    }
    if (signature.present) {
      map['signature'] = Variable<Uint8List>(signature.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DeliveryReceiptsCompanion(')
          ..write('receiptId: $receiptId, ')
          ..write('envelopeId: $envelopeId, ')
          ..write('at: $at, ')
          ..write('signature: $signature, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ReadReceiptsTable extends ReadReceipts
    with TableInfo<$ReadReceiptsTable, ReadReceiptRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ReadReceiptsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _receiptIdMeta = const VerificationMeta(
    'receiptId',
  );
  @override
  late final GeneratedColumn<String> receiptId = GeneratedColumn<String>(
    'receipt_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _messageIdMeta = const VerificationMeta(
    'messageId',
  );
  @override
  late final GeneratedColumn<String> messageId = GeneratedColumn<String>(
    'message_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _atMeta = const VerificationMeta('at');
  @override
  late final GeneratedColumn<int> at = GeneratedColumn<int>(
    'at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _signatureMeta = const VerificationMeta(
    'signature',
  );
  @override
  late final GeneratedColumn<Uint8List> signature = GeneratedColumn<Uint8List>(
    'signature',
    aliasedName,
    true,
    type: DriftSqlType.blob,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [receiptId, messageId, at, signature];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'read_receipts';
  @override
  VerificationContext validateIntegrity(
    Insertable<ReadReceiptRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('receipt_id')) {
      context.handle(
        _receiptIdMeta,
        receiptId.isAcceptableOrUnknown(data['receipt_id']!, _receiptIdMeta),
      );
    } else if (isInserting) {
      context.missing(_receiptIdMeta);
    }
    if (data.containsKey('message_id')) {
      context.handle(
        _messageIdMeta,
        messageId.isAcceptableOrUnknown(data['message_id']!, _messageIdMeta),
      );
    } else if (isInserting) {
      context.missing(_messageIdMeta);
    }
    if (data.containsKey('at')) {
      context.handle(_atMeta, at.isAcceptableOrUnknown(data['at']!, _atMeta));
    } else if (isInserting) {
      context.missing(_atMeta);
    }
    if (data.containsKey('signature')) {
      context.handle(
        _signatureMeta,
        signature.isAcceptableOrUnknown(data['signature']!, _signatureMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {receiptId};
  @override
  ReadReceiptRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ReadReceiptRow(
      receiptId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}receipt_id'],
      )!,
      messageId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}message_id'],
      )!,
      at: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}at'],
      )!,
      signature: attachedDatabase.typeMapping.read(
        DriftSqlType.blob,
        data['${effectivePrefix}signature'],
      ),
    );
  }

  @override
  $ReadReceiptsTable createAlias(String alias) {
    return $ReadReceiptsTable(attachedDatabase, alias);
  }
}

class ReadReceiptRow extends DataClass implements Insertable<ReadReceiptRow> {
  final String receiptId;
  final String messageId;
  final int at;
  final Uint8List? signature;
  const ReadReceiptRow({
    required this.receiptId,
    required this.messageId,
    required this.at,
    this.signature,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['receipt_id'] = Variable<String>(receiptId);
    map['message_id'] = Variable<String>(messageId);
    map['at'] = Variable<int>(at);
    if (!nullToAbsent || signature != null) {
      map['signature'] = Variable<Uint8List>(signature);
    }
    return map;
  }

  ReadReceiptsCompanion toCompanion(bool nullToAbsent) {
    return ReadReceiptsCompanion(
      receiptId: Value(receiptId),
      messageId: Value(messageId),
      at: Value(at),
      signature: signature == null && nullToAbsent
          ? const Value.absent()
          : Value(signature),
    );
  }

  factory ReadReceiptRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ReadReceiptRow(
      receiptId: serializer.fromJson<String>(json['receiptId']),
      messageId: serializer.fromJson<String>(json['messageId']),
      at: serializer.fromJson<int>(json['at']),
      signature: serializer.fromJson<Uint8List?>(json['signature']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'receiptId': serializer.toJson<String>(receiptId),
      'messageId': serializer.toJson<String>(messageId),
      'at': serializer.toJson<int>(at),
      'signature': serializer.toJson<Uint8List?>(signature),
    };
  }

  ReadReceiptRow copyWith({
    String? receiptId,
    String? messageId,
    int? at,
    Value<Uint8List?> signature = const Value.absent(),
  }) => ReadReceiptRow(
    receiptId: receiptId ?? this.receiptId,
    messageId: messageId ?? this.messageId,
    at: at ?? this.at,
    signature: signature.present ? signature.value : this.signature,
  );
  ReadReceiptRow copyWithCompanion(ReadReceiptsCompanion data) {
    return ReadReceiptRow(
      receiptId: data.receiptId.present ? data.receiptId.value : this.receiptId,
      messageId: data.messageId.present ? data.messageId.value : this.messageId,
      at: data.at.present ? data.at.value : this.at,
      signature: data.signature.present ? data.signature.value : this.signature,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ReadReceiptRow(')
          ..write('receiptId: $receiptId, ')
          ..write('messageId: $messageId, ')
          ..write('at: $at, ')
          ..write('signature: $signature')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(receiptId, messageId, at, $driftBlobEquality.hash(signature));
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ReadReceiptRow &&
          other.receiptId == this.receiptId &&
          other.messageId == this.messageId &&
          other.at == this.at &&
          $driftBlobEquality.equals(other.signature, this.signature));
}

class ReadReceiptsCompanion extends UpdateCompanion<ReadReceiptRow> {
  final Value<String> receiptId;
  final Value<String> messageId;
  final Value<int> at;
  final Value<Uint8List?> signature;
  final Value<int> rowid;
  const ReadReceiptsCompanion({
    this.receiptId = const Value.absent(),
    this.messageId = const Value.absent(),
    this.at = const Value.absent(),
    this.signature = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ReadReceiptsCompanion.insert({
    required String receiptId,
    required String messageId,
    required int at,
    this.signature = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : receiptId = Value(receiptId),
       messageId = Value(messageId),
       at = Value(at);
  static Insertable<ReadReceiptRow> custom({
    Expression<String>? receiptId,
    Expression<String>? messageId,
    Expression<int>? at,
    Expression<Uint8List>? signature,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (receiptId != null) 'receipt_id': receiptId,
      if (messageId != null) 'message_id': messageId,
      if (at != null) 'at': at,
      if (signature != null) 'signature': signature,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ReadReceiptsCompanion copyWith({
    Value<String>? receiptId,
    Value<String>? messageId,
    Value<int>? at,
    Value<Uint8List?>? signature,
    Value<int>? rowid,
  }) {
    return ReadReceiptsCompanion(
      receiptId: receiptId ?? this.receiptId,
      messageId: messageId ?? this.messageId,
      at: at ?? this.at,
      signature: signature ?? this.signature,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (receiptId.present) {
      map['receipt_id'] = Variable<String>(receiptId.value);
    }
    if (messageId.present) {
      map['message_id'] = Variable<String>(messageId.value);
    }
    if (at.present) {
      map['at'] = Variable<int>(at.value);
    }
    if (signature.present) {
      map['signature'] = Variable<Uint8List>(signature.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ReadReceiptsCompanion(')
          ..write('receiptId: $receiptId, ')
          ..write('messageId: $messageId, ')
          ..write('at: $at, ')
          ..write('signature: $signature, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $RoutingCacheTable extends RoutingCache
    with TableInfo<$RoutingCacheTable, RoutingCacheRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $RoutingCacheTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _peerIdMeta = const VerificationMeta('peerId');
  @override
  late final GeneratedColumn<String> peerId = GeneratedColumn<String>(
    'peer_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nextHopMeta = const VerificationMeta(
    'nextHop',
  );
  @override
  late final GeneratedColumn<String> nextHop = GeneratedColumn<String>(
    'next_hop',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _transportMeta = const VerificationMeta(
    'transport',
  );
  @override
  late final GeneratedColumn<int> transport = GeneratedColumn<int>(
    'transport',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lastSeenMeta = const VerificationMeta(
    'lastSeen',
  );
  @override
  late final GeneratedColumn<int> lastSeen = GeneratedColumn<int>(
    'last_seen',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _ttlMsMeta = const VerificationMeta('ttlMs');
  @override
  late final GeneratedColumn<int> ttlMs = GeneratedColumn<int>(
    'ttl_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pathQualityMeta = const VerificationMeta(
    'pathQuality',
  );
  @override
  late final GeneratedColumn<double> pathQuality = GeneratedColumn<double>(
    'path_quality',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _confidenceMeta = const VerificationMeta(
    'confidence',
  );
  @override
  late final GeneratedColumn<double> confidence = GeneratedColumn<double>(
    'confidence',
    aliasedName,
    false,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  @override
  List<GeneratedColumn> get $columns => [
    peerId,
    nextHop,
    transport,
    lastSeen,
    ttlMs,
    pathQuality,
    confidence,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'routing_cache';
  @override
  VerificationContext validateIntegrity(
    Insertable<RoutingCacheRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('peer_id')) {
      context.handle(
        _peerIdMeta,
        peerId.isAcceptableOrUnknown(data['peer_id']!, _peerIdMeta),
      );
    } else if (isInserting) {
      context.missing(_peerIdMeta);
    }
    if (data.containsKey('next_hop')) {
      context.handle(
        _nextHopMeta,
        nextHop.isAcceptableOrUnknown(data['next_hop']!, _nextHopMeta),
      );
    } else if (isInserting) {
      context.missing(_nextHopMeta);
    }
    if (data.containsKey('transport')) {
      context.handle(
        _transportMeta,
        transport.isAcceptableOrUnknown(data['transport']!, _transportMeta),
      );
    } else if (isInserting) {
      context.missing(_transportMeta);
    }
    if (data.containsKey('last_seen')) {
      context.handle(
        _lastSeenMeta,
        lastSeen.isAcceptableOrUnknown(data['last_seen']!, _lastSeenMeta),
      );
    } else if (isInserting) {
      context.missing(_lastSeenMeta);
    }
    if (data.containsKey('ttl_ms')) {
      context.handle(
        _ttlMsMeta,
        ttlMs.isAcceptableOrUnknown(data['ttl_ms']!, _ttlMsMeta),
      );
    } else if (isInserting) {
      context.missing(_ttlMsMeta);
    }
    if (data.containsKey('path_quality')) {
      context.handle(
        _pathQualityMeta,
        pathQuality.isAcceptableOrUnknown(
          data['path_quality']!,
          _pathQualityMeta,
        ),
      );
    }
    if (data.containsKey('confidence')) {
      context.handle(
        _confidenceMeta,
        confidence.isAcceptableOrUnknown(data['confidence']!, _confidenceMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {peerId};
  @override
  RoutingCacheRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return RoutingCacheRow(
      peerId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}peer_id'],
      )!,
      nextHop: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}next_hop'],
      )!,
      transport: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}transport'],
      )!,
      lastSeen: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_seen'],
      )!,
      ttlMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}ttl_ms'],
      )!,
      pathQuality: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}path_quality'],
      )!,
      confidence: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}confidence'],
      )!,
    );
  }

  @override
  $RoutingCacheTable createAlias(String alias) {
    return $RoutingCacheTable(attachedDatabase, alias);
  }
}

class RoutingCacheRow extends DataClass implements Insertable<RoutingCacheRow> {
  final String peerId;
  final String nextHop;
  final int transport;
  final int lastSeen;
  final int ttlMs;
  final double pathQuality;
  final double confidence;
  const RoutingCacheRow({
    required this.peerId,
    required this.nextHop,
    required this.transport,
    required this.lastSeen,
    required this.ttlMs,
    required this.pathQuality,
    required this.confidence,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['peer_id'] = Variable<String>(peerId);
    map['next_hop'] = Variable<String>(nextHop);
    map['transport'] = Variable<int>(transport);
    map['last_seen'] = Variable<int>(lastSeen);
    map['ttl_ms'] = Variable<int>(ttlMs);
    map['path_quality'] = Variable<double>(pathQuality);
    map['confidence'] = Variable<double>(confidence);
    return map;
  }

  RoutingCacheCompanion toCompanion(bool nullToAbsent) {
    return RoutingCacheCompanion(
      peerId: Value(peerId),
      nextHop: Value(nextHop),
      transport: Value(transport),
      lastSeen: Value(lastSeen),
      ttlMs: Value(ttlMs),
      pathQuality: Value(pathQuality),
      confidence: Value(confidence),
    );
  }

  factory RoutingCacheRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return RoutingCacheRow(
      peerId: serializer.fromJson<String>(json['peerId']),
      nextHop: serializer.fromJson<String>(json['nextHop']),
      transport: serializer.fromJson<int>(json['transport']),
      lastSeen: serializer.fromJson<int>(json['lastSeen']),
      ttlMs: serializer.fromJson<int>(json['ttlMs']),
      pathQuality: serializer.fromJson<double>(json['pathQuality']),
      confidence: serializer.fromJson<double>(json['confidence']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'peerId': serializer.toJson<String>(peerId),
      'nextHop': serializer.toJson<String>(nextHop),
      'transport': serializer.toJson<int>(transport),
      'lastSeen': serializer.toJson<int>(lastSeen),
      'ttlMs': serializer.toJson<int>(ttlMs),
      'pathQuality': serializer.toJson<double>(pathQuality),
      'confidence': serializer.toJson<double>(confidence),
    };
  }

  RoutingCacheRow copyWith({
    String? peerId,
    String? nextHop,
    int? transport,
    int? lastSeen,
    int? ttlMs,
    double? pathQuality,
    double? confidence,
  }) => RoutingCacheRow(
    peerId: peerId ?? this.peerId,
    nextHop: nextHop ?? this.nextHop,
    transport: transport ?? this.transport,
    lastSeen: lastSeen ?? this.lastSeen,
    ttlMs: ttlMs ?? this.ttlMs,
    pathQuality: pathQuality ?? this.pathQuality,
    confidence: confidence ?? this.confidence,
  );
  RoutingCacheRow copyWithCompanion(RoutingCacheCompanion data) {
    return RoutingCacheRow(
      peerId: data.peerId.present ? data.peerId.value : this.peerId,
      nextHop: data.nextHop.present ? data.nextHop.value : this.nextHop,
      transport: data.transport.present ? data.transport.value : this.transport,
      lastSeen: data.lastSeen.present ? data.lastSeen.value : this.lastSeen,
      ttlMs: data.ttlMs.present ? data.ttlMs.value : this.ttlMs,
      pathQuality: data.pathQuality.present
          ? data.pathQuality.value
          : this.pathQuality,
      confidence: data.confidence.present
          ? data.confidence.value
          : this.confidence,
    );
  }

  @override
  String toString() {
    return (StringBuffer('RoutingCacheRow(')
          ..write('peerId: $peerId, ')
          ..write('nextHop: $nextHop, ')
          ..write('transport: $transport, ')
          ..write('lastSeen: $lastSeen, ')
          ..write('ttlMs: $ttlMs, ')
          ..write('pathQuality: $pathQuality, ')
          ..write('confidence: $confidence')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    peerId,
    nextHop,
    transport,
    lastSeen,
    ttlMs,
    pathQuality,
    confidence,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is RoutingCacheRow &&
          other.peerId == this.peerId &&
          other.nextHop == this.nextHop &&
          other.transport == this.transport &&
          other.lastSeen == this.lastSeen &&
          other.ttlMs == this.ttlMs &&
          other.pathQuality == this.pathQuality &&
          other.confidence == this.confidence);
}

class RoutingCacheCompanion extends UpdateCompanion<RoutingCacheRow> {
  final Value<String> peerId;
  final Value<String> nextHop;
  final Value<int> transport;
  final Value<int> lastSeen;
  final Value<int> ttlMs;
  final Value<double> pathQuality;
  final Value<double> confidence;
  final Value<int> rowid;
  const RoutingCacheCompanion({
    this.peerId = const Value.absent(),
    this.nextHop = const Value.absent(),
    this.transport = const Value.absent(),
    this.lastSeen = const Value.absent(),
    this.ttlMs = const Value.absent(),
    this.pathQuality = const Value.absent(),
    this.confidence = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  RoutingCacheCompanion.insert({
    required String peerId,
    required String nextHop,
    required int transport,
    required int lastSeen,
    required int ttlMs,
    this.pathQuality = const Value.absent(),
    this.confidence = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : peerId = Value(peerId),
       nextHop = Value(nextHop),
       transport = Value(transport),
       lastSeen = Value(lastSeen),
       ttlMs = Value(ttlMs);
  static Insertable<RoutingCacheRow> custom({
    Expression<String>? peerId,
    Expression<String>? nextHop,
    Expression<int>? transport,
    Expression<int>? lastSeen,
    Expression<int>? ttlMs,
    Expression<double>? pathQuality,
    Expression<double>? confidence,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (peerId != null) 'peer_id': peerId,
      if (nextHop != null) 'next_hop': nextHop,
      if (transport != null) 'transport': transport,
      if (lastSeen != null) 'last_seen': lastSeen,
      if (ttlMs != null) 'ttl_ms': ttlMs,
      if (pathQuality != null) 'path_quality': pathQuality,
      if (confidence != null) 'confidence': confidence,
      if (rowid != null) 'rowid': rowid,
    });
  }

  RoutingCacheCompanion copyWith({
    Value<String>? peerId,
    Value<String>? nextHop,
    Value<int>? transport,
    Value<int>? lastSeen,
    Value<int>? ttlMs,
    Value<double>? pathQuality,
    Value<double>? confidence,
    Value<int>? rowid,
  }) {
    return RoutingCacheCompanion(
      peerId: peerId ?? this.peerId,
      nextHop: nextHop ?? this.nextHop,
      transport: transport ?? this.transport,
      lastSeen: lastSeen ?? this.lastSeen,
      ttlMs: ttlMs ?? this.ttlMs,
      pathQuality: pathQuality ?? this.pathQuality,
      confidence: confidence ?? this.confidence,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (peerId.present) {
      map['peer_id'] = Variable<String>(peerId.value);
    }
    if (nextHop.present) {
      map['next_hop'] = Variable<String>(nextHop.value);
    }
    if (transport.present) {
      map['transport'] = Variable<int>(transport.value);
    }
    if (lastSeen.present) {
      map['last_seen'] = Variable<int>(lastSeen.value);
    }
    if (ttlMs.present) {
      map['ttl_ms'] = Variable<int>(ttlMs.value);
    }
    if (pathQuality.present) {
      map['path_quality'] = Variable<double>(pathQuality.value);
    }
    if (confidence.present) {
      map['confidence'] = Variable<double>(confidence.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('RoutingCacheCompanion(')
          ..write('peerId: $peerId, ')
          ..write('nextHop: $nextHop, ')
          ..write('transport: $transport, ')
          ..write('lastSeen: $lastSeen, ')
          ..write('ttlMs: $ttlMs, ')
          ..write('pathQuality: $pathQuality, ')
          ..write('confidence: $confidence, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $TrustEventsTable extends TrustEvents
    with TableInfo<$TrustEventsTable, TrustEventRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $TrustEventsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<int> id = GeneratedColumn<int>(
    'id',
    aliasedName,
    false,
    hasAutoIncrement: true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'PRIMARY KEY AUTOINCREMENT',
    ),
  );
  static const VerificationMeta _contactIdMeta = const VerificationMeta(
    'contactId',
  );
  @override
  late final GeneratedColumn<String> contactId = GeneratedColumn<String>(
    'contact_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _typeMeta = const VerificationMeta('type');
  @override
  late final GeneratedColumn<int> type = GeneratedColumn<int>(
    'type',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _atMeta = const VerificationMeta('at');
  @override
  late final GeneratedColumn<int> at = GeneratedColumn<int>(
    'at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _detailsMeta = const VerificationMeta(
    'details',
  );
  @override
  late final GeneratedColumn<String> details = GeneratedColumn<String>(
    'details',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [id, contactId, type, at, details];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'trust_events';
  @override
  VerificationContext validateIntegrity(
    Insertable<TrustEventRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    }
    if (data.containsKey('contact_id')) {
      context.handle(
        _contactIdMeta,
        contactId.isAcceptableOrUnknown(data['contact_id']!, _contactIdMeta),
      );
    } else if (isInserting) {
      context.missing(_contactIdMeta);
    }
    if (data.containsKey('type')) {
      context.handle(
        _typeMeta,
        type.isAcceptableOrUnknown(data['type']!, _typeMeta),
      );
    } else if (isInserting) {
      context.missing(_typeMeta);
    }
    if (data.containsKey('at')) {
      context.handle(_atMeta, at.isAcceptableOrUnknown(data['at']!, _atMeta));
    } else if (isInserting) {
      context.missing(_atMeta);
    }
    if (data.containsKey('details')) {
      context.handle(
        _detailsMeta,
        details.isAcceptableOrUnknown(data['details']!, _detailsMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  TrustEventRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return TrustEventRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}id'],
      )!,
      contactId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}contact_id'],
      )!,
      type: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}type'],
      )!,
      at: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}at'],
      )!,
      details: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}details'],
      ),
    );
  }

  @override
  $TrustEventsTable createAlias(String alias) {
    return $TrustEventsTable(attachedDatabase, alias);
  }
}

class TrustEventRow extends DataClass implements Insertable<TrustEventRow> {
  final int id;
  final String contactId;
  final int type;
  final int at;
  final String? details;
  const TrustEventRow({
    required this.id,
    required this.contactId,
    required this.type,
    required this.at,
    this.details,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<int>(id);
    map['contact_id'] = Variable<String>(contactId);
    map['type'] = Variable<int>(type);
    map['at'] = Variable<int>(at);
    if (!nullToAbsent || details != null) {
      map['details'] = Variable<String>(details);
    }
    return map;
  }

  TrustEventsCompanion toCompanion(bool nullToAbsent) {
    return TrustEventsCompanion(
      id: Value(id),
      contactId: Value(contactId),
      type: Value(type),
      at: Value(at),
      details: details == null && nullToAbsent
          ? const Value.absent()
          : Value(details),
    );
  }

  factory TrustEventRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return TrustEventRow(
      id: serializer.fromJson<int>(json['id']),
      contactId: serializer.fromJson<String>(json['contactId']),
      type: serializer.fromJson<int>(json['type']),
      at: serializer.fromJson<int>(json['at']),
      details: serializer.fromJson<String?>(json['details']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<int>(id),
      'contactId': serializer.toJson<String>(contactId),
      'type': serializer.toJson<int>(type),
      'at': serializer.toJson<int>(at),
      'details': serializer.toJson<String?>(details),
    };
  }

  TrustEventRow copyWith({
    int? id,
    String? contactId,
    int? type,
    int? at,
    Value<String?> details = const Value.absent(),
  }) => TrustEventRow(
    id: id ?? this.id,
    contactId: contactId ?? this.contactId,
    type: type ?? this.type,
    at: at ?? this.at,
    details: details.present ? details.value : this.details,
  );
  TrustEventRow copyWithCompanion(TrustEventsCompanion data) {
    return TrustEventRow(
      id: data.id.present ? data.id.value : this.id,
      contactId: data.contactId.present ? data.contactId.value : this.contactId,
      type: data.type.present ? data.type.value : this.type,
      at: data.at.present ? data.at.value : this.at,
      details: data.details.present ? data.details.value : this.details,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TrustEventRow(')
          ..write('id: $id, ')
          ..write('contactId: $contactId, ')
          ..write('type: $type, ')
          ..write('at: $at, ')
          ..write('details: $details')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(id, contactId, type, at, details);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TrustEventRow &&
          other.id == this.id &&
          other.contactId == this.contactId &&
          other.type == this.type &&
          other.at == this.at &&
          other.details == this.details);
}

class TrustEventsCompanion extends UpdateCompanion<TrustEventRow> {
  final Value<int> id;
  final Value<String> contactId;
  final Value<int> type;
  final Value<int> at;
  final Value<String?> details;
  const TrustEventsCompanion({
    this.id = const Value.absent(),
    this.contactId = const Value.absent(),
    this.type = const Value.absent(),
    this.at = const Value.absent(),
    this.details = const Value.absent(),
  });
  TrustEventsCompanion.insert({
    this.id = const Value.absent(),
    required String contactId,
    required int type,
    required int at,
    this.details = const Value.absent(),
  }) : contactId = Value(contactId),
       type = Value(type),
       at = Value(at);
  static Insertable<TrustEventRow> custom({
    Expression<int>? id,
    Expression<String>? contactId,
    Expression<int>? type,
    Expression<int>? at,
    Expression<String>? details,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (contactId != null) 'contact_id': contactId,
      if (type != null) 'type': type,
      if (at != null) 'at': at,
      if (details != null) 'details': details,
    });
  }

  TrustEventsCompanion copyWith({
    Value<int>? id,
    Value<String>? contactId,
    Value<int>? type,
    Value<int>? at,
    Value<String?>? details,
  }) {
    return TrustEventsCompanion(
      id: id ?? this.id,
      contactId: contactId ?? this.contactId,
      type: type ?? this.type,
      at: at ?? this.at,
      details: details ?? this.details,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<int>(id.value);
    }
    if (contactId.present) {
      map['contact_id'] = Variable<String>(contactId.value);
    }
    if (type.present) {
      map['type'] = Variable<int>(type.value);
    }
    if (at.present) {
      map['at'] = Variable<int>(at.value);
    }
    if (details.present) {
      map['details'] = Variable<String>(details.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TrustEventsCompanion(')
          ..write('id: $id, ')
          ..write('contactId: $contactId, ')
          ..write('type: $type, ')
          ..write('at: $at, ')
          ..write('details: $details')
          ..write(')'))
        .toString();
  }
}

class $QuarantineEnvelopesTable extends QuarantineEnvelopes
    with TableInfo<$QuarantineEnvelopesTable, QuarantineEnvelopeRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $QuarantineEnvelopesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _envelopeIdMeta = const VerificationMeta(
    'envelopeId',
  );
  @override
  late final GeneratedColumn<String> envelopeId = GeneratedColumn<String>(
    'envelope_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _payloadMeta = const VerificationMeta(
    'payload',
  );
  @override
  late final GeneratedColumn<Uint8List> payload = GeneratedColumn<Uint8List>(
    'payload',
    aliasedName,
    false,
    type: DriftSqlType.blob,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sizeBytesMeta = const VerificationMeta(
    'sizeBytes',
  );
  @override
  late final GeneratedColumn<int> sizeBytes = GeneratedColumn<int>(
    'size_bytes',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _senderHintMeta = const VerificationMeta(
    'senderHint',
  );
  @override
  late final GeneratedColumn<String> senderHint = GeneratedColumn<String>(
    'sender_hint',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _reasonMeta = const VerificationMeta('reason');
  @override
  late final GeneratedColumn<String> reason = GeneratedColumn<String>(
    'reason',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _envelopeExpiresAtMeta = const VerificationMeta(
    'envelopeExpiresAt',
  );
  @override
  late final GeneratedColumn<int> envelopeExpiresAt = GeneratedColumn<int>(
    'envelope_expires_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _firstSeenAtMeta = const VerificationMeta(
    'firstSeenAt',
  );
  @override
  late final GeneratedColumn<int> firstSeenAt = GeneratedColumn<int>(
    'first_seen_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lastAttemptAtMeta = const VerificationMeta(
    'lastAttemptAt',
  );
  @override
  late final GeneratedColumn<int> lastAttemptAt = GeneratedColumn<int>(
    'last_attempt_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _attemptsMeta = const VerificationMeta(
    'attempts',
  );
  @override
  late final GeneratedColumn<int> attempts = GeneratedColumn<int>(
    'attempts',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _appBuildMeta = const VerificationMeta(
    'appBuild',
  );
  @override
  late final GeneratedColumn<int> appBuild = GeneratedColumn<int>(
    'app_build',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lastRetryBuildMeta = const VerificationMeta(
    'lastRetryBuild',
  );
  @override
  late final GeneratedColumn<int> lastRetryBuild = GeneratedColumn<int>(
    'last_retry_build',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _identityFingerprintMeta =
      const VerificationMeta('identityFingerprint');
  @override
  late final GeneratedColumn<String> identityFingerprint =
      GeneratedColumn<String>(
        'identity_fingerprint',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      );
  static const VerificationMeta _quarantineExpiresAtMeta =
      const VerificationMeta('quarantineExpiresAt');
  @override
  late final GeneratedColumn<int> quarantineExpiresAt = GeneratedColumn<int>(
    'quarantine_expires_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    envelopeId,
    payload,
    sizeBytes,
    senderHint,
    reason,
    envelopeExpiresAt,
    firstSeenAt,
    lastAttemptAt,
    attempts,
    appBuild,
    lastRetryBuild,
    identityFingerprint,
    quarantineExpiresAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'quarantine_envelopes';
  @override
  VerificationContext validateIntegrity(
    Insertable<QuarantineEnvelopeRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('envelope_id')) {
      context.handle(
        _envelopeIdMeta,
        envelopeId.isAcceptableOrUnknown(data['envelope_id']!, _envelopeIdMeta),
      );
    } else if (isInserting) {
      context.missing(_envelopeIdMeta);
    }
    if (data.containsKey('payload')) {
      context.handle(
        _payloadMeta,
        payload.isAcceptableOrUnknown(data['payload']!, _payloadMeta),
      );
    } else if (isInserting) {
      context.missing(_payloadMeta);
    }
    if (data.containsKey('size_bytes')) {
      context.handle(
        _sizeBytesMeta,
        sizeBytes.isAcceptableOrUnknown(data['size_bytes']!, _sizeBytesMeta),
      );
    } else if (isInserting) {
      context.missing(_sizeBytesMeta);
    }
    if (data.containsKey('sender_hint')) {
      context.handle(
        _senderHintMeta,
        senderHint.isAcceptableOrUnknown(data['sender_hint']!, _senderHintMeta),
      );
    }
    if (data.containsKey('reason')) {
      context.handle(
        _reasonMeta,
        reason.isAcceptableOrUnknown(data['reason']!, _reasonMeta),
      );
    } else if (isInserting) {
      context.missing(_reasonMeta);
    }
    if (data.containsKey('envelope_expires_at')) {
      context.handle(
        _envelopeExpiresAtMeta,
        envelopeExpiresAt.isAcceptableOrUnknown(
          data['envelope_expires_at']!,
          _envelopeExpiresAtMeta,
        ),
      );
    }
    if (data.containsKey('first_seen_at')) {
      context.handle(
        _firstSeenAtMeta,
        firstSeenAt.isAcceptableOrUnknown(
          data['first_seen_at']!,
          _firstSeenAtMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_firstSeenAtMeta);
    }
    if (data.containsKey('last_attempt_at')) {
      context.handle(
        _lastAttemptAtMeta,
        lastAttemptAt.isAcceptableOrUnknown(
          data['last_attempt_at']!,
          _lastAttemptAtMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_lastAttemptAtMeta);
    }
    if (data.containsKey('attempts')) {
      context.handle(
        _attemptsMeta,
        attempts.isAcceptableOrUnknown(data['attempts']!, _attemptsMeta),
      );
    }
    if (data.containsKey('app_build')) {
      context.handle(
        _appBuildMeta,
        appBuild.isAcceptableOrUnknown(data['app_build']!, _appBuildMeta),
      );
    } else if (isInserting) {
      context.missing(_appBuildMeta);
    }
    if (data.containsKey('last_retry_build')) {
      context.handle(
        _lastRetryBuildMeta,
        lastRetryBuild.isAcceptableOrUnknown(
          data['last_retry_build']!,
          _lastRetryBuildMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_lastRetryBuildMeta);
    }
    if (data.containsKey('identity_fingerprint')) {
      context.handle(
        _identityFingerprintMeta,
        identityFingerprint.isAcceptableOrUnknown(
          data['identity_fingerprint']!,
          _identityFingerprintMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_identityFingerprintMeta);
    }
    if (data.containsKey('quarantine_expires_at')) {
      context.handle(
        _quarantineExpiresAtMeta,
        quarantineExpiresAt.isAcceptableOrUnknown(
          data['quarantine_expires_at']!,
          _quarantineExpiresAtMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_quarantineExpiresAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {envelopeId};
  @override
  QuarantineEnvelopeRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return QuarantineEnvelopeRow(
      envelopeId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}envelope_id'],
      )!,
      payload: attachedDatabase.typeMapping.read(
        DriftSqlType.blob,
        data['${effectivePrefix}payload'],
      )!,
      sizeBytes: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}size_bytes'],
      )!,
      senderHint: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sender_hint'],
      ),
      reason: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}reason'],
      )!,
      envelopeExpiresAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}envelope_expires_at'],
      ),
      firstSeenAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}first_seen_at'],
      )!,
      lastAttemptAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_attempt_at'],
      )!,
      attempts: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}attempts'],
      )!,
      appBuild: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}app_build'],
      )!,
      lastRetryBuild: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_retry_build'],
      )!,
      identityFingerprint: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}identity_fingerprint'],
      )!,
      quarantineExpiresAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}quarantine_expires_at'],
      )!,
    );
  }

  @override
  $QuarantineEnvelopesTable createAlias(String alias) {
    return $QuarantineEnvelopesTable(attachedDatabase, alias);
  }
}

class QuarantineEnvelopeRow extends DataClass
    implements Insertable<QuarantineEnvelopeRow> {
  /// `envelopeId` (mismo identificador que usa el ACK del relay).
  final String envelopeId;

  /// Bytes crudos del sobre = ciphertext E2EE. Nunca plaintext.
  final Uint8List payload;
  final int sizeBytes;
  final String? senderHint;

  /// Clase de error que la cuarentenó (p. ej. `SignatureInvalid`).
  final String reason;

  /// `createdAt + ttl` del sobre si es parseable (base del TTL de retención).
  final int? envelopeExpiresAt;
  final int firstSeenAt;
  final int lastAttemptAt;
  final int attempts;

  /// Build de QBolá al cuarentenar (dispara el reintento tras actualización).
  final int appBuild;

  /// Build del último intento de revalidación (una vez por actualización).
  final int lastRetryBuild;

  /// Identidad activa al cuarentenar: aísla la cuarentena por identidad.
  final String identityFingerprint;

  /// Momento en que el elemento deja de custodiarse (purga automática).
  final int quarantineExpiresAt;
  const QuarantineEnvelopeRow({
    required this.envelopeId,
    required this.payload,
    required this.sizeBytes,
    this.senderHint,
    required this.reason,
    this.envelopeExpiresAt,
    required this.firstSeenAt,
    required this.lastAttemptAt,
    required this.attempts,
    required this.appBuild,
    required this.lastRetryBuild,
    required this.identityFingerprint,
    required this.quarantineExpiresAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['envelope_id'] = Variable<String>(envelopeId);
    map['payload'] = Variable<Uint8List>(payload);
    map['size_bytes'] = Variable<int>(sizeBytes);
    if (!nullToAbsent || senderHint != null) {
      map['sender_hint'] = Variable<String>(senderHint);
    }
    map['reason'] = Variable<String>(reason);
    if (!nullToAbsent || envelopeExpiresAt != null) {
      map['envelope_expires_at'] = Variable<int>(envelopeExpiresAt);
    }
    map['first_seen_at'] = Variable<int>(firstSeenAt);
    map['last_attempt_at'] = Variable<int>(lastAttemptAt);
    map['attempts'] = Variable<int>(attempts);
    map['app_build'] = Variable<int>(appBuild);
    map['last_retry_build'] = Variable<int>(lastRetryBuild);
    map['identity_fingerprint'] = Variable<String>(identityFingerprint);
    map['quarantine_expires_at'] = Variable<int>(quarantineExpiresAt);
    return map;
  }

  QuarantineEnvelopesCompanion toCompanion(bool nullToAbsent) {
    return QuarantineEnvelopesCompanion(
      envelopeId: Value(envelopeId),
      payload: Value(payload),
      sizeBytes: Value(sizeBytes),
      senderHint: senderHint == null && nullToAbsent
          ? const Value.absent()
          : Value(senderHint),
      reason: Value(reason),
      envelopeExpiresAt: envelopeExpiresAt == null && nullToAbsent
          ? const Value.absent()
          : Value(envelopeExpiresAt),
      firstSeenAt: Value(firstSeenAt),
      lastAttemptAt: Value(lastAttemptAt),
      attempts: Value(attempts),
      appBuild: Value(appBuild),
      lastRetryBuild: Value(lastRetryBuild),
      identityFingerprint: Value(identityFingerprint),
      quarantineExpiresAt: Value(quarantineExpiresAt),
    );
  }

  factory QuarantineEnvelopeRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return QuarantineEnvelopeRow(
      envelopeId: serializer.fromJson<String>(json['envelopeId']),
      payload: serializer.fromJson<Uint8List>(json['payload']),
      sizeBytes: serializer.fromJson<int>(json['sizeBytes']),
      senderHint: serializer.fromJson<String?>(json['senderHint']),
      reason: serializer.fromJson<String>(json['reason']),
      envelopeExpiresAt: serializer.fromJson<int?>(json['envelopeExpiresAt']),
      firstSeenAt: serializer.fromJson<int>(json['firstSeenAt']),
      lastAttemptAt: serializer.fromJson<int>(json['lastAttemptAt']),
      attempts: serializer.fromJson<int>(json['attempts']),
      appBuild: serializer.fromJson<int>(json['appBuild']),
      lastRetryBuild: serializer.fromJson<int>(json['lastRetryBuild']),
      identityFingerprint: serializer.fromJson<String>(
        json['identityFingerprint'],
      ),
      quarantineExpiresAt: serializer.fromJson<int>(
        json['quarantineExpiresAt'],
      ),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'envelopeId': serializer.toJson<String>(envelopeId),
      'payload': serializer.toJson<Uint8List>(payload),
      'sizeBytes': serializer.toJson<int>(sizeBytes),
      'senderHint': serializer.toJson<String?>(senderHint),
      'reason': serializer.toJson<String>(reason),
      'envelopeExpiresAt': serializer.toJson<int?>(envelopeExpiresAt),
      'firstSeenAt': serializer.toJson<int>(firstSeenAt),
      'lastAttemptAt': serializer.toJson<int>(lastAttemptAt),
      'attempts': serializer.toJson<int>(attempts),
      'appBuild': serializer.toJson<int>(appBuild),
      'lastRetryBuild': serializer.toJson<int>(lastRetryBuild),
      'identityFingerprint': serializer.toJson<String>(identityFingerprint),
      'quarantineExpiresAt': serializer.toJson<int>(quarantineExpiresAt),
    };
  }

  QuarantineEnvelopeRow copyWith({
    String? envelopeId,
    Uint8List? payload,
    int? sizeBytes,
    Value<String?> senderHint = const Value.absent(),
    String? reason,
    Value<int?> envelopeExpiresAt = const Value.absent(),
    int? firstSeenAt,
    int? lastAttemptAt,
    int? attempts,
    int? appBuild,
    int? lastRetryBuild,
    String? identityFingerprint,
    int? quarantineExpiresAt,
  }) => QuarantineEnvelopeRow(
    envelopeId: envelopeId ?? this.envelopeId,
    payload: payload ?? this.payload,
    sizeBytes: sizeBytes ?? this.sizeBytes,
    senderHint: senderHint.present ? senderHint.value : this.senderHint,
    reason: reason ?? this.reason,
    envelopeExpiresAt: envelopeExpiresAt.present
        ? envelopeExpiresAt.value
        : this.envelopeExpiresAt,
    firstSeenAt: firstSeenAt ?? this.firstSeenAt,
    lastAttemptAt: lastAttemptAt ?? this.lastAttemptAt,
    attempts: attempts ?? this.attempts,
    appBuild: appBuild ?? this.appBuild,
    lastRetryBuild: lastRetryBuild ?? this.lastRetryBuild,
    identityFingerprint: identityFingerprint ?? this.identityFingerprint,
    quarantineExpiresAt: quarantineExpiresAt ?? this.quarantineExpiresAt,
  );
  QuarantineEnvelopeRow copyWithCompanion(QuarantineEnvelopesCompanion data) {
    return QuarantineEnvelopeRow(
      envelopeId: data.envelopeId.present
          ? data.envelopeId.value
          : this.envelopeId,
      payload: data.payload.present ? data.payload.value : this.payload,
      sizeBytes: data.sizeBytes.present ? data.sizeBytes.value : this.sizeBytes,
      senderHint: data.senderHint.present
          ? data.senderHint.value
          : this.senderHint,
      reason: data.reason.present ? data.reason.value : this.reason,
      envelopeExpiresAt: data.envelopeExpiresAt.present
          ? data.envelopeExpiresAt.value
          : this.envelopeExpiresAt,
      firstSeenAt: data.firstSeenAt.present
          ? data.firstSeenAt.value
          : this.firstSeenAt,
      lastAttemptAt: data.lastAttemptAt.present
          ? data.lastAttemptAt.value
          : this.lastAttemptAt,
      attempts: data.attempts.present ? data.attempts.value : this.attempts,
      appBuild: data.appBuild.present ? data.appBuild.value : this.appBuild,
      lastRetryBuild: data.lastRetryBuild.present
          ? data.lastRetryBuild.value
          : this.lastRetryBuild,
      identityFingerprint: data.identityFingerprint.present
          ? data.identityFingerprint.value
          : this.identityFingerprint,
      quarantineExpiresAt: data.quarantineExpiresAt.present
          ? data.quarantineExpiresAt.value
          : this.quarantineExpiresAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('QuarantineEnvelopeRow(')
          ..write('envelopeId: $envelopeId, ')
          ..write('payload: $payload, ')
          ..write('sizeBytes: $sizeBytes, ')
          ..write('senderHint: $senderHint, ')
          ..write('reason: $reason, ')
          ..write('envelopeExpiresAt: $envelopeExpiresAt, ')
          ..write('firstSeenAt: $firstSeenAt, ')
          ..write('lastAttemptAt: $lastAttemptAt, ')
          ..write('attempts: $attempts, ')
          ..write('appBuild: $appBuild, ')
          ..write('lastRetryBuild: $lastRetryBuild, ')
          ..write('identityFingerprint: $identityFingerprint, ')
          ..write('quarantineExpiresAt: $quarantineExpiresAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    envelopeId,
    $driftBlobEquality.hash(payload),
    sizeBytes,
    senderHint,
    reason,
    envelopeExpiresAt,
    firstSeenAt,
    lastAttemptAt,
    attempts,
    appBuild,
    lastRetryBuild,
    identityFingerprint,
    quarantineExpiresAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is QuarantineEnvelopeRow &&
          other.envelopeId == this.envelopeId &&
          $driftBlobEquality.equals(other.payload, this.payload) &&
          other.sizeBytes == this.sizeBytes &&
          other.senderHint == this.senderHint &&
          other.reason == this.reason &&
          other.envelopeExpiresAt == this.envelopeExpiresAt &&
          other.firstSeenAt == this.firstSeenAt &&
          other.lastAttemptAt == this.lastAttemptAt &&
          other.attempts == this.attempts &&
          other.appBuild == this.appBuild &&
          other.lastRetryBuild == this.lastRetryBuild &&
          other.identityFingerprint == this.identityFingerprint &&
          other.quarantineExpiresAt == this.quarantineExpiresAt);
}

class QuarantineEnvelopesCompanion
    extends UpdateCompanion<QuarantineEnvelopeRow> {
  final Value<String> envelopeId;
  final Value<Uint8List> payload;
  final Value<int> sizeBytes;
  final Value<String?> senderHint;
  final Value<String> reason;
  final Value<int?> envelopeExpiresAt;
  final Value<int> firstSeenAt;
  final Value<int> lastAttemptAt;
  final Value<int> attempts;
  final Value<int> appBuild;
  final Value<int> lastRetryBuild;
  final Value<String> identityFingerprint;
  final Value<int> quarantineExpiresAt;
  final Value<int> rowid;
  const QuarantineEnvelopesCompanion({
    this.envelopeId = const Value.absent(),
    this.payload = const Value.absent(),
    this.sizeBytes = const Value.absent(),
    this.senderHint = const Value.absent(),
    this.reason = const Value.absent(),
    this.envelopeExpiresAt = const Value.absent(),
    this.firstSeenAt = const Value.absent(),
    this.lastAttemptAt = const Value.absent(),
    this.attempts = const Value.absent(),
    this.appBuild = const Value.absent(),
    this.lastRetryBuild = const Value.absent(),
    this.identityFingerprint = const Value.absent(),
    this.quarantineExpiresAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  QuarantineEnvelopesCompanion.insert({
    required String envelopeId,
    required Uint8List payload,
    required int sizeBytes,
    this.senderHint = const Value.absent(),
    required String reason,
    this.envelopeExpiresAt = const Value.absent(),
    required int firstSeenAt,
    required int lastAttemptAt,
    this.attempts = const Value.absent(),
    required int appBuild,
    required int lastRetryBuild,
    required String identityFingerprint,
    required int quarantineExpiresAt,
    this.rowid = const Value.absent(),
  }) : envelopeId = Value(envelopeId),
       payload = Value(payload),
       sizeBytes = Value(sizeBytes),
       reason = Value(reason),
       firstSeenAt = Value(firstSeenAt),
       lastAttemptAt = Value(lastAttemptAt),
       appBuild = Value(appBuild),
       lastRetryBuild = Value(lastRetryBuild),
       identityFingerprint = Value(identityFingerprint),
       quarantineExpiresAt = Value(quarantineExpiresAt);
  static Insertable<QuarantineEnvelopeRow> custom({
    Expression<String>? envelopeId,
    Expression<Uint8List>? payload,
    Expression<int>? sizeBytes,
    Expression<String>? senderHint,
    Expression<String>? reason,
    Expression<int>? envelopeExpiresAt,
    Expression<int>? firstSeenAt,
    Expression<int>? lastAttemptAt,
    Expression<int>? attempts,
    Expression<int>? appBuild,
    Expression<int>? lastRetryBuild,
    Expression<String>? identityFingerprint,
    Expression<int>? quarantineExpiresAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (envelopeId != null) 'envelope_id': envelopeId,
      if (payload != null) 'payload': payload,
      if (sizeBytes != null) 'size_bytes': sizeBytes,
      if (senderHint != null) 'sender_hint': senderHint,
      if (reason != null) 'reason': reason,
      if (envelopeExpiresAt != null) 'envelope_expires_at': envelopeExpiresAt,
      if (firstSeenAt != null) 'first_seen_at': firstSeenAt,
      if (lastAttemptAt != null) 'last_attempt_at': lastAttemptAt,
      if (attempts != null) 'attempts': attempts,
      if (appBuild != null) 'app_build': appBuild,
      if (lastRetryBuild != null) 'last_retry_build': lastRetryBuild,
      if (identityFingerprint != null)
        'identity_fingerprint': identityFingerprint,
      if (quarantineExpiresAt != null)
        'quarantine_expires_at': quarantineExpiresAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  QuarantineEnvelopesCompanion copyWith({
    Value<String>? envelopeId,
    Value<Uint8List>? payload,
    Value<int>? sizeBytes,
    Value<String?>? senderHint,
    Value<String>? reason,
    Value<int?>? envelopeExpiresAt,
    Value<int>? firstSeenAt,
    Value<int>? lastAttemptAt,
    Value<int>? attempts,
    Value<int>? appBuild,
    Value<int>? lastRetryBuild,
    Value<String>? identityFingerprint,
    Value<int>? quarantineExpiresAt,
    Value<int>? rowid,
  }) {
    return QuarantineEnvelopesCompanion(
      envelopeId: envelopeId ?? this.envelopeId,
      payload: payload ?? this.payload,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      senderHint: senderHint ?? this.senderHint,
      reason: reason ?? this.reason,
      envelopeExpiresAt: envelopeExpiresAt ?? this.envelopeExpiresAt,
      firstSeenAt: firstSeenAt ?? this.firstSeenAt,
      lastAttemptAt: lastAttemptAt ?? this.lastAttemptAt,
      attempts: attempts ?? this.attempts,
      appBuild: appBuild ?? this.appBuild,
      lastRetryBuild: lastRetryBuild ?? this.lastRetryBuild,
      identityFingerprint: identityFingerprint ?? this.identityFingerprint,
      quarantineExpiresAt: quarantineExpiresAt ?? this.quarantineExpiresAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (envelopeId.present) {
      map['envelope_id'] = Variable<String>(envelopeId.value);
    }
    if (payload.present) {
      map['payload'] = Variable<Uint8List>(payload.value);
    }
    if (sizeBytes.present) {
      map['size_bytes'] = Variable<int>(sizeBytes.value);
    }
    if (senderHint.present) {
      map['sender_hint'] = Variable<String>(senderHint.value);
    }
    if (reason.present) {
      map['reason'] = Variable<String>(reason.value);
    }
    if (envelopeExpiresAt.present) {
      map['envelope_expires_at'] = Variable<int>(envelopeExpiresAt.value);
    }
    if (firstSeenAt.present) {
      map['first_seen_at'] = Variable<int>(firstSeenAt.value);
    }
    if (lastAttemptAt.present) {
      map['last_attempt_at'] = Variable<int>(lastAttemptAt.value);
    }
    if (attempts.present) {
      map['attempts'] = Variable<int>(attempts.value);
    }
    if (appBuild.present) {
      map['app_build'] = Variable<int>(appBuild.value);
    }
    if (lastRetryBuild.present) {
      map['last_retry_build'] = Variable<int>(lastRetryBuild.value);
    }
    if (identityFingerprint.present) {
      map['identity_fingerprint'] = Variable<String>(identityFingerprint.value);
    }
    if (quarantineExpiresAt.present) {
      map['quarantine_expires_at'] = Variable<int>(quarantineExpiresAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('QuarantineEnvelopesCompanion(')
          ..write('envelopeId: $envelopeId, ')
          ..write('payload: $payload, ')
          ..write('sizeBytes: $sizeBytes, ')
          ..write('senderHint: $senderHint, ')
          ..write('reason: $reason, ')
          ..write('envelopeExpiresAt: $envelopeExpiresAt, ')
          ..write('firstSeenAt: $firstSeenAt, ')
          ..write('lastAttemptAt: $lastAttemptAt, ')
          ..write('attempts: $attempts, ')
          ..write('appBuild: $appBuild, ')
          ..write('lastRetryBuild: $lastRetryBuild, ')
          ..write('identityFingerprint: $identityFingerprint, ')
          ..write('quarantineExpiresAt: $quarantineExpiresAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$QbolaDatabase extends GeneratedDatabase {
  _$QbolaDatabase(QueryExecutor e) : super(e);
  $QbolaDatabaseManager get managers => $QbolaDatabaseManager(this);
  late final $ConversationsTable conversations = $ConversationsTable(this);
  late final $MessagesTable messages = $MessagesTable(this);
  late final $OutboxTable outbox = $OutboxTable(this);
  late final $DeliveryReceiptsTable deliveryReceipts = $DeliveryReceiptsTable(
    this,
  );
  late final $ReadReceiptsTable readReceipts = $ReadReceiptsTable(this);
  late final $RoutingCacheTable routingCache = $RoutingCacheTable(this);
  late final $TrustEventsTable trustEvents = $TrustEventsTable(this);
  late final $QuarantineEnvelopesTable quarantineEnvelopes =
      $QuarantineEnvelopesTable(this);
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    conversations,
    messages,
    outbox,
    deliveryReceipts,
    readReceipts,
    routingCache,
    trustEvents,
    quarantineEnvelopes,
  ];
}

typedef $$ConversationsTableCreateCompanionBuilder =
    ConversationsCompanion Function({
      required String id,
      required String contactId,
      Value<int?> ephemeralTtlMs,
      Value<int?> lastMessageAt,
      Value<int> unreadCount,
      Value<int> rowid,
    });
typedef $$ConversationsTableUpdateCompanionBuilder =
    ConversationsCompanion Function({
      Value<String> id,
      Value<String> contactId,
      Value<int?> ephemeralTtlMs,
      Value<int?> lastMessageAt,
      Value<int> unreadCount,
      Value<int> rowid,
    });

class $$ConversationsTableFilterComposer
    extends Composer<_$QbolaDatabase, $ConversationsTable> {
  $$ConversationsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get contactId => $composableBuilder(
    column: $table.contactId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get ephemeralTtlMs => $composableBuilder(
    column: $table.ephemeralTtlMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastMessageAt => $composableBuilder(
    column: $table.lastMessageAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get unreadCount => $composableBuilder(
    column: $table.unreadCount,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ConversationsTableOrderingComposer
    extends Composer<_$QbolaDatabase, $ConversationsTable> {
  $$ConversationsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get contactId => $composableBuilder(
    column: $table.contactId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get ephemeralTtlMs => $composableBuilder(
    column: $table.ephemeralTtlMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastMessageAt => $composableBuilder(
    column: $table.lastMessageAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get unreadCount => $composableBuilder(
    column: $table.unreadCount,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ConversationsTableAnnotationComposer
    extends Composer<_$QbolaDatabase, $ConversationsTable> {
  $$ConversationsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get contactId =>
      $composableBuilder(column: $table.contactId, builder: (column) => column);

  GeneratedColumn<int> get ephemeralTtlMs => $composableBuilder(
    column: $table.ephemeralTtlMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get lastMessageAt => $composableBuilder(
    column: $table.lastMessageAt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get unreadCount => $composableBuilder(
    column: $table.unreadCount,
    builder: (column) => column,
  );
}

class $$ConversationsTableTableManager
    extends
        RootTableManager<
          _$QbolaDatabase,
          $ConversationsTable,
          ConversationRow,
          $$ConversationsTableFilterComposer,
          $$ConversationsTableOrderingComposer,
          $$ConversationsTableAnnotationComposer,
          $$ConversationsTableCreateCompanionBuilder,
          $$ConversationsTableUpdateCompanionBuilder,
          (
            ConversationRow,
            BaseReferences<
              _$QbolaDatabase,
              $ConversationsTable,
              ConversationRow
            >,
          ),
          ConversationRow,
          PrefetchHooks Function()
        > {
  $$ConversationsTableTableManager(
    _$QbolaDatabase db,
    $ConversationsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ConversationsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ConversationsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ConversationsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> contactId = const Value.absent(),
                Value<int?> ephemeralTtlMs = const Value.absent(),
                Value<int?> lastMessageAt = const Value.absent(),
                Value<int> unreadCount = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ConversationsCompanion(
                id: id,
                contactId: contactId,
                ephemeralTtlMs: ephemeralTtlMs,
                lastMessageAt: lastMessageAt,
                unreadCount: unreadCount,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String contactId,
                Value<int?> ephemeralTtlMs = const Value.absent(),
                Value<int?> lastMessageAt = const Value.absent(),
                Value<int> unreadCount = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ConversationsCompanion.insert(
                id: id,
                contactId: contactId,
                ephemeralTtlMs: ephemeralTtlMs,
                lastMessageAt: lastMessageAt,
                unreadCount: unreadCount,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ConversationsTableProcessedTableManager =
    ProcessedTableManager<
      _$QbolaDatabase,
      $ConversationsTable,
      ConversationRow,
      $$ConversationsTableFilterComposer,
      $$ConversationsTableOrderingComposer,
      $$ConversationsTableAnnotationComposer,
      $$ConversationsTableCreateCompanionBuilder,
      $$ConversationsTableUpdateCompanionBuilder,
      (
        ConversationRow,
        BaseReferences<_$QbolaDatabase, $ConversationsTable, ConversationRow>,
      ),
      ConversationRow,
      PrefetchHooks Function()
    >;
typedef $$MessagesTableCreateCompanionBuilder =
    MessagesCompanion Function({
      required String id,
      required String conversationId,
      required String senderId,
      required String recipientId,
      required int seq,
      required int createdAt,
      Value<int?> expiresAt,
      required int contentType,
      Value<String?> payloadRefId,
      Value<String?> payloadRefType,
      Value<int?> payloadRefSize,
      Value<String?> replyTo,
      Value<int> rowid,
    });
typedef $$MessagesTableUpdateCompanionBuilder =
    MessagesCompanion Function({
      Value<String> id,
      Value<String> conversationId,
      Value<String> senderId,
      Value<String> recipientId,
      Value<int> seq,
      Value<int> createdAt,
      Value<int?> expiresAt,
      Value<int> contentType,
      Value<String?> payloadRefId,
      Value<String?> payloadRefType,
      Value<int?> payloadRefSize,
      Value<String?> replyTo,
      Value<int> rowid,
    });

class $$MessagesTableFilterComposer
    extends Composer<_$QbolaDatabase, $MessagesTable> {
  $$MessagesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get conversationId => $composableBuilder(
    column: $table.conversationId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get senderId => $composableBuilder(
    column: $table.senderId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get recipientId => $composableBuilder(
    column: $table.recipientId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get seq => $composableBuilder(
    column: $table.seq,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get expiresAt => $composableBuilder(
    column: $table.expiresAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get contentType => $composableBuilder(
    column: $table.contentType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payloadRefId => $composableBuilder(
    column: $table.payloadRefId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get payloadRefType => $composableBuilder(
    column: $table.payloadRefType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get payloadRefSize => $composableBuilder(
    column: $table.payloadRefSize,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get replyTo => $composableBuilder(
    column: $table.replyTo,
    builder: (column) => ColumnFilters(column),
  );
}

class $$MessagesTableOrderingComposer
    extends Composer<_$QbolaDatabase, $MessagesTable> {
  $$MessagesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get conversationId => $composableBuilder(
    column: $table.conversationId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get senderId => $composableBuilder(
    column: $table.senderId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get recipientId => $composableBuilder(
    column: $table.recipientId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get seq => $composableBuilder(
    column: $table.seq,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get expiresAt => $composableBuilder(
    column: $table.expiresAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get contentType => $composableBuilder(
    column: $table.contentType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payloadRefId => $composableBuilder(
    column: $table.payloadRefId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get payloadRefType => $composableBuilder(
    column: $table.payloadRefType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get payloadRefSize => $composableBuilder(
    column: $table.payloadRefSize,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get replyTo => $composableBuilder(
    column: $table.replyTo,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$MessagesTableAnnotationComposer
    extends Composer<_$QbolaDatabase, $MessagesTable> {
  $$MessagesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get conversationId => $composableBuilder(
    column: $table.conversationId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get senderId =>
      $composableBuilder(column: $table.senderId, builder: (column) => column);

  GeneratedColumn<String> get recipientId => $composableBuilder(
    column: $table.recipientId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get seq =>
      $composableBuilder(column: $table.seq, builder: (column) => column);

  GeneratedColumn<int> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  GeneratedColumn<int> get expiresAt =>
      $composableBuilder(column: $table.expiresAt, builder: (column) => column);

  GeneratedColumn<int> get contentType => $composableBuilder(
    column: $table.contentType,
    builder: (column) => column,
  );

  GeneratedColumn<String> get payloadRefId => $composableBuilder(
    column: $table.payloadRefId,
    builder: (column) => column,
  );

  GeneratedColumn<String> get payloadRefType => $composableBuilder(
    column: $table.payloadRefType,
    builder: (column) => column,
  );

  GeneratedColumn<int> get payloadRefSize => $composableBuilder(
    column: $table.payloadRefSize,
    builder: (column) => column,
  );

  GeneratedColumn<String> get replyTo =>
      $composableBuilder(column: $table.replyTo, builder: (column) => column);
}

class $$MessagesTableTableManager
    extends
        RootTableManager<
          _$QbolaDatabase,
          $MessagesTable,
          MessageRow,
          $$MessagesTableFilterComposer,
          $$MessagesTableOrderingComposer,
          $$MessagesTableAnnotationComposer,
          $$MessagesTableCreateCompanionBuilder,
          $$MessagesTableUpdateCompanionBuilder,
          (
            MessageRow,
            BaseReferences<_$QbolaDatabase, $MessagesTable, MessageRow>,
          ),
          MessageRow,
          PrefetchHooks Function()
        > {
  $$MessagesTableTableManager(_$QbolaDatabase db, $MessagesTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$MessagesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$MessagesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$MessagesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> conversationId = const Value.absent(),
                Value<String> senderId = const Value.absent(),
                Value<String> recipientId = const Value.absent(),
                Value<int> seq = const Value.absent(),
                Value<int> createdAt = const Value.absent(),
                Value<int?> expiresAt = const Value.absent(),
                Value<int> contentType = const Value.absent(),
                Value<String?> payloadRefId = const Value.absent(),
                Value<String?> payloadRefType = const Value.absent(),
                Value<int?> payloadRefSize = const Value.absent(),
                Value<String?> replyTo = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => MessagesCompanion(
                id: id,
                conversationId: conversationId,
                senderId: senderId,
                recipientId: recipientId,
                seq: seq,
                createdAt: createdAt,
                expiresAt: expiresAt,
                contentType: contentType,
                payloadRefId: payloadRefId,
                payloadRefType: payloadRefType,
                payloadRefSize: payloadRefSize,
                replyTo: replyTo,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String conversationId,
                required String senderId,
                required String recipientId,
                required int seq,
                required int createdAt,
                Value<int?> expiresAt = const Value.absent(),
                required int contentType,
                Value<String?> payloadRefId = const Value.absent(),
                Value<String?> payloadRefType = const Value.absent(),
                Value<int?> payloadRefSize = const Value.absent(),
                Value<String?> replyTo = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => MessagesCompanion.insert(
                id: id,
                conversationId: conversationId,
                senderId: senderId,
                recipientId: recipientId,
                seq: seq,
                createdAt: createdAt,
                expiresAt: expiresAt,
                contentType: contentType,
                payloadRefId: payloadRefId,
                payloadRefType: payloadRefType,
                payloadRefSize: payloadRefSize,
                replyTo: replyTo,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$MessagesTableProcessedTableManager =
    ProcessedTableManager<
      _$QbolaDatabase,
      $MessagesTable,
      MessageRow,
      $$MessagesTableFilterComposer,
      $$MessagesTableOrderingComposer,
      $$MessagesTableAnnotationComposer,
      $$MessagesTableCreateCompanionBuilder,
      $$MessagesTableUpdateCompanionBuilder,
      (MessageRow, BaseReferences<_$QbolaDatabase, $MessagesTable, MessageRow>),
      MessageRow,
      PrefetchHooks Function()
    >;
typedef $$OutboxTableCreateCompanionBuilder =
    OutboxCompanion Function({
      required String messageId,
      required int state,
      Value<int> attempts,
      Value<int> priority,
      Value<int?> nextAttemptAt,
      Value<int?> expiresAt,
      Value<int> rowid,
    });
typedef $$OutboxTableUpdateCompanionBuilder =
    OutboxCompanion Function({
      Value<String> messageId,
      Value<int> state,
      Value<int> attempts,
      Value<int> priority,
      Value<int?> nextAttemptAt,
      Value<int?> expiresAt,
      Value<int> rowid,
    });

class $$OutboxTableFilterComposer
    extends Composer<_$QbolaDatabase, $OutboxTable> {
  $$OutboxTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get messageId => $composableBuilder(
    column: $table.messageId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get state => $composableBuilder(
    column: $table.state,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get attempts => $composableBuilder(
    column: $table.attempts,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get priority => $composableBuilder(
    column: $table.priority,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get nextAttemptAt => $composableBuilder(
    column: $table.nextAttemptAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get expiresAt => $composableBuilder(
    column: $table.expiresAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$OutboxTableOrderingComposer
    extends Composer<_$QbolaDatabase, $OutboxTable> {
  $$OutboxTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get messageId => $composableBuilder(
    column: $table.messageId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get state => $composableBuilder(
    column: $table.state,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get attempts => $composableBuilder(
    column: $table.attempts,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get priority => $composableBuilder(
    column: $table.priority,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get nextAttemptAt => $composableBuilder(
    column: $table.nextAttemptAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get expiresAt => $composableBuilder(
    column: $table.expiresAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$OutboxTableAnnotationComposer
    extends Composer<_$QbolaDatabase, $OutboxTable> {
  $$OutboxTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get messageId =>
      $composableBuilder(column: $table.messageId, builder: (column) => column);

  GeneratedColumn<int> get state =>
      $composableBuilder(column: $table.state, builder: (column) => column);

  GeneratedColumn<int> get attempts =>
      $composableBuilder(column: $table.attempts, builder: (column) => column);

  GeneratedColumn<int> get priority =>
      $composableBuilder(column: $table.priority, builder: (column) => column);

  GeneratedColumn<int> get nextAttemptAt => $composableBuilder(
    column: $table.nextAttemptAt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get expiresAt =>
      $composableBuilder(column: $table.expiresAt, builder: (column) => column);
}

class $$OutboxTableTableManager
    extends
        RootTableManager<
          _$QbolaDatabase,
          $OutboxTable,
          OutboxRow,
          $$OutboxTableFilterComposer,
          $$OutboxTableOrderingComposer,
          $$OutboxTableAnnotationComposer,
          $$OutboxTableCreateCompanionBuilder,
          $$OutboxTableUpdateCompanionBuilder,
          (OutboxRow, BaseReferences<_$QbolaDatabase, $OutboxTable, OutboxRow>),
          OutboxRow,
          PrefetchHooks Function()
        > {
  $$OutboxTableTableManager(_$QbolaDatabase db, $OutboxTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$OutboxTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$OutboxTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$OutboxTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> messageId = const Value.absent(),
                Value<int> state = const Value.absent(),
                Value<int> attempts = const Value.absent(),
                Value<int> priority = const Value.absent(),
                Value<int?> nextAttemptAt = const Value.absent(),
                Value<int?> expiresAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => OutboxCompanion(
                messageId: messageId,
                state: state,
                attempts: attempts,
                priority: priority,
                nextAttemptAt: nextAttemptAt,
                expiresAt: expiresAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String messageId,
                required int state,
                Value<int> attempts = const Value.absent(),
                Value<int> priority = const Value.absent(),
                Value<int?> nextAttemptAt = const Value.absent(),
                Value<int?> expiresAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => OutboxCompanion.insert(
                messageId: messageId,
                state: state,
                attempts: attempts,
                priority: priority,
                nextAttemptAt: nextAttemptAt,
                expiresAt: expiresAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$OutboxTableProcessedTableManager =
    ProcessedTableManager<
      _$QbolaDatabase,
      $OutboxTable,
      OutboxRow,
      $$OutboxTableFilterComposer,
      $$OutboxTableOrderingComposer,
      $$OutboxTableAnnotationComposer,
      $$OutboxTableCreateCompanionBuilder,
      $$OutboxTableUpdateCompanionBuilder,
      (OutboxRow, BaseReferences<_$QbolaDatabase, $OutboxTable, OutboxRow>),
      OutboxRow,
      PrefetchHooks Function()
    >;
typedef $$DeliveryReceiptsTableCreateCompanionBuilder =
    DeliveryReceiptsCompanion Function({
      required String receiptId,
      required String envelopeId,
      required int at,
      Value<Uint8List?> signature,
      Value<int> rowid,
    });
typedef $$DeliveryReceiptsTableUpdateCompanionBuilder =
    DeliveryReceiptsCompanion Function({
      Value<String> receiptId,
      Value<String> envelopeId,
      Value<int> at,
      Value<Uint8List?> signature,
      Value<int> rowid,
    });

class $$DeliveryReceiptsTableFilterComposer
    extends Composer<_$QbolaDatabase, $DeliveryReceiptsTable> {
  $$DeliveryReceiptsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get receiptId => $composableBuilder(
    column: $table.receiptId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get envelopeId => $composableBuilder(
    column: $table.envelopeId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get at => $composableBuilder(
    column: $table.at,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<Uint8List> get signature => $composableBuilder(
    column: $table.signature,
    builder: (column) => ColumnFilters(column),
  );
}

class $$DeliveryReceiptsTableOrderingComposer
    extends Composer<_$QbolaDatabase, $DeliveryReceiptsTable> {
  $$DeliveryReceiptsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get receiptId => $composableBuilder(
    column: $table.receiptId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get envelopeId => $composableBuilder(
    column: $table.envelopeId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get at => $composableBuilder(
    column: $table.at,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<Uint8List> get signature => $composableBuilder(
    column: $table.signature,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$DeliveryReceiptsTableAnnotationComposer
    extends Composer<_$QbolaDatabase, $DeliveryReceiptsTable> {
  $$DeliveryReceiptsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get receiptId =>
      $composableBuilder(column: $table.receiptId, builder: (column) => column);

  GeneratedColumn<String> get envelopeId => $composableBuilder(
    column: $table.envelopeId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get at =>
      $composableBuilder(column: $table.at, builder: (column) => column);

  GeneratedColumn<Uint8List> get signature =>
      $composableBuilder(column: $table.signature, builder: (column) => column);
}

class $$DeliveryReceiptsTableTableManager
    extends
        RootTableManager<
          _$QbolaDatabase,
          $DeliveryReceiptsTable,
          DeliveryReceiptRow,
          $$DeliveryReceiptsTableFilterComposer,
          $$DeliveryReceiptsTableOrderingComposer,
          $$DeliveryReceiptsTableAnnotationComposer,
          $$DeliveryReceiptsTableCreateCompanionBuilder,
          $$DeliveryReceiptsTableUpdateCompanionBuilder,
          (
            DeliveryReceiptRow,
            BaseReferences<
              _$QbolaDatabase,
              $DeliveryReceiptsTable,
              DeliveryReceiptRow
            >,
          ),
          DeliveryReceiptRow,
          PrefetchHooks Function()
        > {
  $$DeliveryReceiptsTableTableManager(
    _$QbolaDatabase db,
    $DeliveryReceiptsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DeliveryReceiptsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DeliveryReceiptsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$DeliveryReceiptsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> receiptId = const Value.absent(),
                Value<String> envelopeId = const Value.absent(),
                Value<int> at = const Value.absent(),
                Value<Uint8List?> signature = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DeliveryReceiptsCompanion(
                receiptId: receiptId,
                envelopeId: envelopeId,
                at: at,
                signature: signature,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String receiptId,
                required String envelopeId,
                required int at,
                Value<Uint8List?> signature = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DeliveryReceiptsCompanion.insert(
                receiptId: receiptId,
                envelopeId: envelopeId,
                at: at,
                signature: signature,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$DeliveryReceiptsTableProcessedTableManager =
    ProcessedTableManager<
      _$QbolaDatabase,
      $DeliveryReceiptsTable,
      DeliveryReceiptRow,
      $$DeliveryReceiptsTableFilterComposer,
      $$DeliveryReceiptsTableOrderingComposer,
      $$DeliveryReceiptsTableAnnotationComposer,
      $$DeliveryReceiptsTableCreateCompanionBuilder,
      $$DeliveryReceiptsTableUpdateCompanionBuilder,
      (
        DeliveryReceiptRow,
        BaseReferences<
          _$QbolaDatabase,
          $DeliveryReceiptsTable,
          DeliveryReceiptRow
        >,
      ),
      DeliveryReceiptRow,
      PrefetchHooks Function()
    >;
typedef $$ReadReceiptsTableCreateCompanionBuilder =
    ReadReceiptsCompanion Function({
      required String receiptId,
      required String messageId,
      required int at,
      Value<Uint8List?> signature,
      Value<int> rowid,
    });
typedef $$ReadReceiptsTableUpdateCompanionBuilder =
    ReadReceiptsCompanion Function({
      Value<String> receiptId,
      Value<String> messageId,
      Value<int> at,
      Value<Uint8List?> signature,
      Value<int> rowid,
    });

class $$ReadReceiptsTableFilterComposer
    extends Composer<_$QbolaDatabase, $ReadReceiptsTable> {
  $$ReadReceiptsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get receiptId => $composableBuilder(
    column: $table.receiptId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get messageId => $composableBuilder(
    column: $table.messageId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get at => $composableBuilder(
    column: $table.at,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<Uint8List> get signature => $composableBuilder(
    column: $table.signature,
    builder: (column) => ColumnFilters(column),
  );
}

class $$ReadReceiptsTableOrderingComposer
    extends Composer<_$QbolaDatabase, $ReadReceiptsTable> {
  $$ReadReceiptsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get receiptId => $composableBuilder(
    column: $table.receiptId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get messageId => $composableBuilder(
    column: $table.messageId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get at => $composableBuilder(
    column: $table.at,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<Uint8List> get signature => $composableBuilder(
    column: $table.signature,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$ReadReceiptsTableAnnotationComposer
    extends Composer<_$QbolaDatabase, $ReadReceiptsTable> {
  $$ReadReceiptsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get receiptId =>
      $composableBuilder(column: $table.receiptId, builder: (column) => column);

  GeneratedColumn<String> get messageId =>
      $composableBuilder(column: $table.messageId, builder: (column) => column);

  GeneratedColumn<int> get at =>
      $composableBuilder(column: $table.at, builder: (column) => column);

  GeneratedColumn<Uint8List> get signature =>
      $composableBuilder(column: $table.signature, builder: (column) => column);
}

class $$ReadReceiptsTableTableManager
    extends
        RootTableManager<
          _$QbolaDatabase,
          $ReadReceiptsTable,
          ReadReceiptRow,
          $$ReadReceiptsTableFilterComposer,
          $$ReadReceiptsTableOrderingComposer,
          $$ReadReceiptsTableAnnotationComposer,
          $$ReadReceiptsTableCreateCompanionBuilder,
          $$ReadReceiptsTableUpdateCompanionBuilder,
          (
            ReadReceiptRow,
            BaseReferences<_$QbolaDatabase, $ReadReceiptsTable, ReadReceiptRow>,
          ),
          ReadReceiptRow,
          PrefetchHooks Function()
        > {
  $$ReadReceiptsTableTableManager(_$QbolaDatabase db, $ReadReceiptsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ReadReceiptsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ReadReceiptsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ReadReceiptsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> receiptId = const Value.absent(),
                Value<String> messageId = const Value.absent(),
                Value<int> at = const Value.absent(),
                Value<Uint8List?> signature = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ReadReceiptsCompanion(
                receiptId: receiptId,
                messageId: messageId,
                at: at,
                signature: signature,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String receiptId,
                required String messageId,
                required int at,
                Value<Uint8List?> signature = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ReadReceiptsCompanion.insert(
                receiptId: receiptId,
                messageId: messageId,
                at: at,
                signature: signature,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$ReadReceiptsTableProcessedTableManager =
    ProcessedTableManager<
      _$QbolaDatabase,
      $ReadReceiptsTable,
      ReadReceiptRow,
      $$ReadReceiptsTableFilterComposer,
      $$ReadReceiptsTableOrderingComposer,
      $$ReadReceiptsTableAnnotationComposer,
      $$ReadReceiptsTableCreateCompanionBuilder,
      $$ReadReceiptsTableUpdateCompanionBuilder,
      (
        ReadReceiptRow,
        BaseReferences<_$QbolaDatabase, $ReadReceiptsTable, ReadReceiptRow>,
      ),
      ReadReceiptRow,
      PrefetchHooks Function()
    >;
typedef $$RoutingCacheTableCreateCompanionBuilder =
    RoutingCacheCompanion Function({
      required String peerId,
      required String nextHop,
      required int transport,
      required int lastSeen,
      required int ttlMs,
      Value<double> pathQuality,
      Value<double> confidence,
      Value<int> rowid,
    });
typedef $$RoutingCacheTableUpdateCompanionBuilder =
    RoutingCacheCompanion Function({
      Value<String> peerId,
      Value<String> nextHop,
      Value<int> transport,
      Value<int> lastSeen,
      Value<int> ttlMs,
      Value<double> pathQuality,
      Value<double> confidence,
      Value<int> rowid,
    });

class $$RoutingCacheTableFilterComposer
    extends Composer<_$QbolaDatabase, $RoutingCacheTable> {
  $$RoutingCacheTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get peerId => $composableBuilder(
    column: $table.peerId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get nextHop => $composableBuilder(
    column: $table.nextHop,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get transport => $composableBuilder(
    column: $table.transport,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastSeen => $composableBuilder(
    column: $table.lastSeen,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get ttlMs => $composableBuilder(
    column: $table.ttlMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get pathQuality => $composableBuilder(
    column: $table.pathQuality,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get confidence => $composableBuilder(
    column: $table.confidence,
    builder: (column) => ColumnFilters(column),
  );
}

class $$RoutingCacheTableOrderingComposer
    extends Composer<_$QbolaDatabase, $RoutingCacheTable> {
  $$RoutingCacheTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get peerId => $composableBuilder(
    column: $table.peerId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get nextHop => $composableBuilder(
    column: $table.nextHop,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get transport => $composableBuilder(
    column: $table.transport,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastSeen => $composableBuilder(
    column: $table.lastSeen,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get ttlMs => $composableBuilder(
    column: $table.ttlMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get pathQuality => $composableBuilder(
    column: $table.pathQuality,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get confidence => $composableBuilder(
    column: $table.confidence,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$RoutingCacheTableAnnotationComposer
    extends Composer<_$QbolaDatabase, $RoutingCacheTable> {
  $$RoutingCacheTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get peerId =>
      $composableBuilder(column: $table.peerId, builder: (column) => column);

  GeneratedColumn<String> get nextHop =>
      $composableBuilder(column: $table.nextHop, builder: (column) => column);

  GeneratedColumn<int> get transport =>
      $composableBuilder(column: $table.transport, builder: (column) => column);

  GeneratedColumn<int> get lastSeen =>
      $composableBuilder(column: $table.lastSeen, builder: (column) => column);

  GeneratedColumn<int> get ttlMs =>
      $composableBuilder(column: $table.ttlMs, builder: (column) => column);

  GeneratedColumn<double> get pathQuality => $composableBuilder(
    column: $table.pathQuality,
    builder: (column) => column,
  );

  GeneratedColumn<double> get confidence => $composableBuilder(
    column: $table.confidence,
    builder: (column) => column,
  );
}

class $$RoutingCacheTableTableManager
    extends
        RootTableManager<
          _$QbolaDatabase,
          $RoutingCacheTable,
          RoutingCacheRow,
          $$RoutingCacheTableFilterComposer,
          $$RoutingCacheTableOrderingComposer,
          $$RoutingCacheTableAnnotationComposer,
          $$RoutingCacheTableCreateCompanionBuilder,
          $$RoutingCacheTableUpdateCompanionBuilder,
          (
            RoutingCacheRow,
            BaseReferences<
              _$QbolaDatabase,
              $RoutingCacheTable,
              RoutingCacheRow
            >,
          ),
          RoutingCacheRow,
          PrefetchHooks Function()
        > {
  $$RoutingCacheTableTableManager(_$QbolaDatabase db, $RoutingCacheTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$RoutingCacheTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$RoutingCacheTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$RoutingCacheTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> peerId = const Value.absent(),
                Value<String> nextHop = const Value.absent(),
                Value<int> transport = const Value.absent(),
                Value<int> lastSeen = const Value.absent(),
                Value<int> ttlMs = const Value.absent(),
                Value<double> pathQuality = const Value.absent(),
                Value<double> confidence = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => RoutingCacheCompanion(
                peerId: peerId,
                nextHop: nextHop,
                transport: transport,
                lastSeen: lastSeen,
                ttlMs: ttlMs,
                pathQuality: pathQuality,
                confidence: confidence,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String peerId,
                required String nextHop,
                required int transport,
                required int lastSeen,
                required int ttlMs,
                Value<double> pathQuality = const Value.absent(),
                Value<double> confidence = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => RoutingCacheCompanion.insert(
                peerId: peerId,
                nextHop: nextHop,
                transport: transport,
                lastSeen: lastSeen,
                ttlMs: ttlMs,
                pathQuality: pathQuality,
                confidence: confidence,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$RoutingCacheTableProcessedTableManager =
    ProcessedTableManager<
      _$QbolaDatabase,
      $RoutingCacheTable,
      RoutingCacheRow,
      $$RoutingCacheTableFilterComposer,
      $$RoutingCacheTableOrderingComposer,
      $$RoutingCacheTableAnnotationComposer,
      $$RoutingCacheTableCreateCompanionBuilder,
      $$RoutingCacheTableUpdateCompanionBuilder,
      (
        RoutingCacheRow,
        BaseReferences<_$QbolaDatabase, $RoutingCacheTable, RoutingCacheRow>,
      ),
      RoutingCacheRow,
      PrefetchHooks Function()
    >;
typedef $$TrustEventsTableCreateCompanionBuilder =
    TrustEventsCompanion Function({
      Value<int> id,
      required String contactId,
      required int type,
      required int at,
      Value<String?> details,
    });
typedef $$TrustEventsTableUpdateCompanionBuilder =
    TrustEventsCompanion Function({
      Value<int> id,
      Value<String> contactId,
      Value<int> type,
      Value<int> at,
      Value<String?> details,
    });

class $$TrustEventsTableFilterComposer
    extends Composer<_$QbolaDatabase, $TrustEventsTable> {
  $$TrustEventsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get contactId => $composableBuilder(
    column: $table.contactId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get at => $composableBuilder(
    column: $table.at,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get details => $composableBuilder(
    column: $table.details,
    builder: (column) => ColumnFilters(column),
  );
}

class $$TrustEventsTableOrderingComposer
    extends Composer<_$QbolaDatabase, $TrustEventsTable> {
  $$TrustEventsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get contactId => $composableBuilder(
    column: $table.contactId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get type => $composableBuilder(
    column: $table.type,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get at => $composableBuilder(
    column: $table.at,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get details => $composableBuilder(
    column: $table.details,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$TrustEventsTableAnnotationComposer
    extends Composer<_$QbolaDatabase, $TrustEventsTable> {
  $$TrustEventsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get contactId =>
      $composableBuilder(column: $table.contactId, builder: (column) => column);

  GeneratedColumn<int> get type =>
      $composableBuilder(column: $table.type, builder: (column) => column);

  GeneratedColumn<int> get at =>
      $composableBuilder(column: $table.at, builder: (column) => column);

  GeneratedColumn<String> get details =>
      $composableBuilder(column: $table.details, builder: (column) => column);
}

class $$TrustEventsTableTableManager
    extends
        RootTableManager<
          _$QbolaDatabase,
          $TrustEventsTable,
          TrustEventRow,
          $$TrustEventsTableFilterComposer,
          $$TrustEventsTableOrderingComposer,
          $$TrustEventsTableAnnotationComposer,
          $$TrustEventsTableCreateCompanionBuilder,
          $$TrustEventsTableUpdateCompanionBuilder,
          (
            TrustEventRow,
            BaseReferences<_$QbolaDatabase, $TrustEventsTable, TrustEventRow>,
          ),
          TrustEventRow,
          PrefetchHooks Function()
        > {
  $$TrustEventsTableTableManager(_$QbolaDatabase db, $TrustEventsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$TrustEventsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$TrustEventsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$TrustEventsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                Value<String> contactId = const Value.absent(),
                Value<int> type = const Value.absent(),
                Value<int> at = const Value.absent(),
                Value<String?> details = const Value.absent(),
              }) => TrustEventsCompanion(
                id: id,
                contactId: contactId,
                type: type,
                at: at,
                details: details,
              ),
          createCompanionCallback:
              ({
                Value<int> id = const Value.absent(),
                required String contactId,
                required int type,
                required int at,
                Value<String?> details = const Value.absent(),
              }) => TrustEventsCompanion.insert(
                id: id,
                contactId: contactId,
                type: type,
                at: at,
                details: details,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$TrustEventsTableProcessedTableManager =
    ProcessedTableManager<
      _$QbolaDatabase,
      $TrustEventsTable,
      TrustEventRow,
      $$TrustEventsTableFilterComposer,
      $$TrustEventsTableOrderingComposer,
      $$TrustEventsTableAnnotationComposer,
      $$TrustEventsTableCreateCompanionBuilder,
      $$TrustEventsTableUpdateCompanionBuilder,
      (
        TrustEventRow,
        BaseReferences<_$QbolaDatabase, $TrustEventsTable, TrustEventRow>,
      ),
      TrustEventRow,
      PrefetchHooks Function()
    >;
typedef $$QuarantineEnvelopesTableCreateCompanionBuilder =
    QuarantineEnvelopesCompanion Function({
      required String envelopeId,
      required Uint8List payload,
      required int sizeBytes,
      Value<String?> senderHint,
      required String reason,
      Value<int?> envelopeExpiresAt,
      required int firstSeenAt,
      required int lastAttemptAt,
      Value<int> attempts,
      required int appBuild,
      required int lastRetryBuild,
      required String identityFingerprint,
      required int quarantineExpiresAt,
      Value<int> rowid,
    });
typedef $$QuarantineEnvelopesTableUpdateCompanionBuilder =
    QuarantineEnvelopesCompanion Function({
      Value<String> envelopeId,
      Value<Uint8List> payload,
      Value<int> sizeBytes,
      Value<String?> senderHint,
      Value<String> reason,
      Value<int?> envelopeExpiresAt,
      Value<int> firstSeenAt,
      Value<int> lastAttemptAt,
      Value<int> attempts,
      Value<int> appBuild,
      Value<int> lastRetryBuild,
      Value<String> identityFingerprint,
      Value<int> quarantineExpiresAt,
      Value<int> rowid,
    });

class $$QuarantineEnvelopesTableFilterComposer
    extends Composer<_$QbolaDatabase, $QuarantineEnvelopesTable> {
  $$QuarantineEnvelopesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get envelopeId => $composableBuilder(
    column: $table.envelopeId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<Uint8List> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sizeBytes => $composableBuilder(
    column: $table.sizeBytes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get senderHint => $composableBuilder(
    column: $table.senderHint,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get reason => $composableBuilder(
    column: $table.reason,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get envelopeExpiresAt => $composableBuilder(
    column: $table.envelopeExpiresAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get firstSeenAt => $composableBuilder(
    column: $table.firstSeenAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastAttemptAt => $composableBuilder(
    column: $table.lastAttemptAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get attempts => $composableBuilder(
    column: $table.attempts,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get appBuild => $composableBuilder(
    column: $table.appBuild,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastRetryBuild => $composableBuilder(
    column: $table.lastRetryBuild,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get identityFingerprint => $composableBuilder(
    column: $table.identityFingerprint,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get quarantineExpiresAt => $composableBuilder(
    column: $table.quarantineExpiresAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$QuarantineEnvelopesTableOrderingComposer
    extends Composer<_$QbolaDatabase, $QuarantineEnvelopesTable> {
  $$QuarantineEnvelopesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get envelopeId => $composableBuilder(
    column: $table.envelopeId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<Uint8List> get payload => $composableBuilder(
    column: $table.payload,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sizeBytes => $composableBuilder(
    column: $table.sizeBytes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get senderHint => $composableBuilder(
    column: $table.senderHint,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get reason => $composableBuilder(
    column: $table.reason,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get envelopeExpiresAt => $composableBuilder(
    column: $table.envelopeExpiresAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get firstSeenAt => $composableBuilder(
    column: $table.firstSeenAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastAttemptAt => $composableBuilder(
    column: $table.lastAttemptAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get attempts => $composableBuilder(
    column: $table.attempts,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get appBuild => $composableBuilder(
    column: $table.appBuild,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastRetryBuild => $composableBuilder(
    column: $table.lastRetryBuild,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get identityFingerprint => $composableBuilder(
    column: $table.identityFingerprint,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get quarantineExpiresAt => $composableBuilder(
    column: $table.quarantineExpiresAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$QuarantineEnvelopesTableAnnotationComposer
    extends Composer<_$QbolaDatabase, $QuarantineEnvelopesTable> {
  $$QuarantineEnvelopesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get envelopeId => $composableBuilder(
    column: $table.envelopeId,
    builder: (column) => column,
  );

  GeneratedColumn<Uint8List> get payload =>
      $composableBuilder(column: $table.payload, builder: (column) => column);

  GeneratedColumn<int> get sizeBytes =>
      $composableBuilder(column: $table.sizeBytes, builder: (column) => column);

  GeneratedColumn<String> get senderHint => $composableBuilder(
    column: $table.senderHint,
    builder: (column) => column,
  );

  GeneratedColumn<String> get reason =>
      $composableBuilder(column: $table.reason, builder: (column) => column);

  GeneratedColumn<int> get envelopeExpiresAt => $composableBuilder(
    column: $table.envelopeExpiresAt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get firstSeenAt => $composableBuilder(
    column: $table.firstSeenAt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get lastAttemptAt => $composableBuilder(
    column: $table.lastAttemptAt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get attempts =>
      $composableBuilder(column: $table.attempts, builder: (column) => column);

  GeneratedColumn<int> get appBuild =>
      $composableBuilder(column: $table.appBuild, builder: (column) => column);

  GeneratedColumn<int> get lastRetryBuild => $composableBuilder(
    column: $table.lastRetryBuild,
    builder: (column) => column,
  );

  GeneratedColumn<String> get identityFingerprint => $composableBuilder(
    column: $table.identityFingerprint,
    builder: (column) => column,
  );

  GeneratedColumn<int> get quarantineExpiresAt => $composableBuilder(
    column: $table.quarantineExpiresAt,
    builder: (column) => column,
  );
}

class $$QuarantineEnvelopesTableTableManager
    extends
        RootTableManager<
          _$QbolaDatabase,
          $QuarantineEnvelopesTable,
          QuarantineEnvelopeRow,
          $$QuarantineEnvelopesTableFilterComposer,
          $$QuarantineEnvelopesTableOrderingComposer,
          $$QuarantineEnvelopesTableAnnotationComposer,
          $$QuarantineEnvelopesTableCreateCompanionBuilder,
          $$QuarantineEnvelopesTableUpdateCompanionBuilder,
          (
            QuarantineEnvelopeRow,
            BaseReferences<
              _$QbolaDatabase,
              $QuarantineEnvelopesTable,
              QuarantineEnvelopeRow
            >,
          ),
          QuarantineEnvelopeRow,
          PrefetchHooks Function()
        > {
  $$QuarantineEnvelopesTableTableManager(
    _$QbolaDatabase db,
    $QuarantineEnvelopesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$QuarantineEnvelopesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$QuarantineEnvelopesTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$QuarantineEnvelopesTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> envelopeId = const Value.absent(),
                Value<Uint8List> payload = const Value.absent(),
                Value<int> sizeBytes = const Value.absent(),
                Value<String?> senderHint = const Value.absent(),
                Value<String> reason = const Value.absent(),
                Value<int?> envelopeExpiresAt = const Value.absent(),
                Value<int> firstSeenAt = const Value.absent(),
                Value<int> lastAttemptAt = const Value.absent(),
                Value<int> attempts = const Value.absent(),
                Value<int> appBuild = const Value.absent(),
                Value<int> lastRetryBuild = const Value.absent(),
                Value<String> identityFingerprint = const Value.absent(),
                Value<int> quarantineExpiresAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => QuarantineEnvelopesCompanion(
                envelopeId: envelopeId,
                payload: payload,
                sizeBytes: sizeBytes,
                senderHint: senderHint,
                reason: reason,
                envelopeExpiresAt: envelopeExpiresAt,
                firstSeenAt: firstSeenAt,
                lastAttemptAt: lastAttemptAt,
                attempts: attempts,
                appBuild: appBuild,
                lastRetryBuild: lastRetryBuild,
                identityFingerprint: identityFingerprint,
                quarantineExpiresAt: quarantineExpiresAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String envelopeId,
                required Uint8List payload,
                required int sizeBytes,
                Value<String?> senderHint = const Value.absent(),
                required String reason,
                Value<int?> envelopeExpiresAt = const Value.absent(),
                required int firstSeenAt,
                required int lastAttemptAt,
                Value<int> attempts = const Value.absent(),
                required int appBuild,
                required int lastRetryBuild,
                required String identityFingerprint,
                required int quarantineExpiresAt,
                Value<int> rowid = const Value.absent(),
              }) => QuarantineEnvelopesCompanion.insert(
                envelopeId: envelopeId,
                payload: payload,
                sizeBytes: sizeBytes,
                senderHint: senderHint,
                reason: reason,
                envelopeExpiresAt: envelopeExpiresAt,
                firstSeenAt: firstSeenAt,
                lastAttemptAt: lastAttemptAt,
                attempts: attempts,
                appBuild: appBuild,
                lastRetryBuild: lastRetryBuild,
                identityFingerprint: identityFingerprint,
                quarantineExpiresAt: quarantineExpiresAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map((e) => (e.readTable(table), BaseReferences(db, table, e)))
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$QuarantineEnvelopesTableProcessedTableManager =
    ProcessedTableManager<
      _$QbolaDatabase,
      $QuarantineEnvelopesTable,
      QuarantineEnvelopeRow,
      $$QuarantineEnvelopesTableFilterComposer,
      $$QuarantineEnvelopesTableOrderingComposer,
      $$QuarantineEnvelopesTableAnnotationComposer,
      $$QuarantineEnvelopesTableCreateCompanionBuilder,
      $$QuarantineEnvelopesTableUpdateCompanionBuilder,
      (
        QuarantineEnvelopeRow,
        BaseReferences<
          _$QbolaDatabase,
          $QuarantineEnvelopesTable,
          QuarantineEnvelopeRow
        >,
      ),
      QuarantineEnvelopeRow,
      PrefetchHooks Function()
    >;

class $QbolaDatabaseManager {
  final _$QbolaDatabase _db;
  $QbolaDatabaseManager(this._db);
  $$ConversationsTableTableManager get conversations =>
      $$ConversationsTableTableManager(_db, _db.conversations);
  $$MessagesTableTableManager get messages =>
      $$MessagesTableTableManager(_db, _db.messages);
  $$OutboxTableTableManager get outbox =>
      $$OutboxTableTableManager(_db, _db.outbox);
  $$DeliveryReceiptsTableTableManager get deliveryReceipts =>
      $$DeliveryReceiptsTableTableManager(_db, _db.deliveryReceipts);
  $$ReadReceiptsTableTableManager get readReceipts =>
      $$ReadReceiptsTableTableManager(_db, _db.readReceipts);
  $$RoutingCacheTableTableManager get routingCache =>
      $$RoutingCacheTableTableManager(_db, _db.routingCache);
  $$TrustEventsTableTableManager get trustEvents =>
      $$TrustEventsTableTableManager(_db, _db.trustEvents);
  $$QuarantineEnvelopesTableTableManager get quarantineEnvelopes =>
      $$QuarantineEnvelopesTableTableManager(_db, _db.quarantineEnvelopes);
}
