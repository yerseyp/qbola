import 'package:drift/drift.dart';
import 'package:qbola/infra/storage/local_wire.dart';

part 'qbola_database.g.dart';

// Esquema local v1 (P2, M3). Se almacenan **solo** las entidades que aún no
// tienen persistencia: conversaciones, mensajes, outbox, recibos, routing y
// eventos de confianza. La identidad y los contactos viven en los vaults
// (P1.4/P1.5a) y **no** se duplican aquí (M4).
//
// Convenciones:
// - Timestamps en milisegundos UTC (INTEGER).
// - Enums por tablas wire con 0 reservado (ver `local_wire.dart`), nunca `.index`.

/// Conversación entre la identidad local y un contacto.
@DataClassName('ConversationRow')
class Conversations extends Table {
  TextColumn get id => text()();
  TextColumn get contactId => text()();
  IntColumn get ephemeralTtlMs => integer().nullable()();
  IntColumn get lastMessageAt => integer().nullable()();
  IntColumn get unreadCount => integer().withDefault(const Constant(0))();

  @override
  Set<Column<Object>> get primaryKey => {id};
}

/// Mensaje como entidad local (payload referenciado, nunca en claro).
@DataClassName('MessageRow')
class Messages extends Table {
  TextColumn get id => text()();
  TextColumn get conversationId => text()();
  TextColumn get senderId => text()();
  TextColumn get recipientId => text()();
  IntColumn get seq => integer()();
  IntColumn get createdAt => integer()();
  IntColumn get expiresAt => integer().nullable()();
  IntColumn get contentType => integer()();

  // BlobRef desnormalizado mientras los blobs no están en alcance.
  TextColumn get payloadRefId => text().nullable()();
  TextColumn get payloadRefType => text().nullable()();
  IntColumn get payloadRefSize => integer().nullable()();

  TextColumn get replyTo => text().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {id};

  @override
  List<Set<Column<Object>>> get uniqueKeys => [
    {conversationId, seq},
  ];
}

/// Entrada de la cola de salida (outbox).
@DataClassName('OutboxRow')
class Outbox extends Table {
  TextColumn get messageId => text()();
  IntColumn get state => integer()();
  IntColumn get attempts => integer().withDefault(const Constant(0))();
  IntColumn get priority => integer().withDefault(const Constant(0))();
  IntColumn get nextAttemptAt => integer().nullable()();
  IntColumn get expiresAt => integer().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {messageId};
}

/// Recibo de entrega.
@DataClassName('DeliveryReceiptRow')
class DeliveryReceipts extends Table {
  TextColumn get receiptId => text()();
  TextColumn get envelopeId => text()();
  IntColumn get at => integer()();
  BlobColumn get signature => blob().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {receiptId};
}

/// Recibo de lectura.
@DataClassName('ReadReceiptRow')
class ReadReceipts extends Table {
  TextColumn get receiptId => text()();
  TextColumn get messageId => text()();
  IntColumn get at => integer()();
  BlobColumn get signature => blob().nullable()();

  @override
  Set<Column<Object>> get primaryKey => {receiptId};
}

/// Caché de routing local (información minimizada y expirable).
@DataClassName('RoutingCacheRow')
class RoutingCache extends Table {
  TextColumn get peerId => text()();
  TextColumn get nextHop => text()();
  IntColumn get transport => integer()();
  IntColumn get lastSeen => integer()();
  IntColumn get ttlMs => integer()();
  RealColumn get pathQuality => real().withDefault(const Constant(0))();
  RealColumn get confidence => real().withDefault(const Constant(0))();

  @override
  Set<Column<Object>> get primaryKey => {peerId};
}

/// Auditoría local de eventos de confianza.
@DataClassName('TrustEventRow')
class TrustEvents extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get contactId => text()();
  IntColumn get type => integer()();
  IntColumn get at => integer()();
  TextColumn get details => text().nullable()();
}

/// Base de datos local (P2). El fichero está cifrado con SQLCipher (M1/M2): la
/// clave se inyecta con `PRAGMA key` al abrir, nunca aquí.
@DriftDatabase(
  tables: [
    Conversations,
    Messages,
    Outbox,
    DeliveryReceipts,
    ReadReceipts,
    RoutingCache,
    TrustEvents,
  ],
)
class QbolaDatabase extends _$QbolaDatabase {
  QbolaDatabase(super.e);

  @override
  int get schemaVersion => kLocalStoreSchemaVersion;

  // M5: migraciones con `PRAGMA user_version` (drift lo gestiona mediante
  // `schemaVersion` + `MigrationStrategy`).
  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (Migrator m) => m.createAll(),
  );
}
