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

  // `seq` **no es clave de unicidad**: es un contador Lamport por
  // (emisor, conversación) para *orden lógico y UX*, y el contrato lo declara
  // explícitamente como «NO frontera de seguridad» (docs/p1-1-envelope-v1.md
  // §2.4). El dedup real es por `id` (el `messageId`, T9).
  //
  // Historial: v1 declaraba `UNIQUE(conversation_id, seq)` y v2
  // `UNIQUE(conversation_id, sender_id, seq)`. Ambas rompían la recepción: el
  // otro participante lleva **su propio** contador (puede repetir `seq`) y un
  // contador reiniciado (reinstalación/restauración) también repite valores.
  // Resultado: `SqliteException(2067)` → el sobre no se persistía ni se
  // acusaba → el relay lo reentregaba en bucle y el mensaje nunca aparecía.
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

/// Cuarentena local de sobres entrantes (P0.2).
///
/// Custodia **cifrada** (la BD entera es SQLCipher) de sobres que el relay ya no
/// debe reentregar pero que podrían volverse entregables (firma/descifrado/
/// versión/skew). El `payload` es **ciphertext E2EE**: nunca hay plaintext ni
/// claves. Acotada por cantidad/bytes (global y por emisor) y por TTL; sin
/// evicción destructiva (si no hay cupo, no se guarda y el sobre se queda en el
/// relay). Ver el motor en `lib/domain/services/envelope_quarantine.dart`.
@DataClassName('QuarantineEnvelopeRow')
class QuarantineEnvelopes extends Table {
  /// `envelopeId` (mismo identificador que usa el ACK del relay).
  TextColumn get envelopeId => text()();

  /// Bytes crudos del sobre = ciphertext E2EE. Nunca plaintext.
  BlobColumn get payload => blob()();

  IntColumn get sizeBytes => integer()();
  TextColumn get senderHint => text().nullable()();

  /// Clase de error que la cuarentenó (p. ej. `SignatureInvalid`).
  TextColumn get reason => text()();

  /// `createdAt + ttl` del sobre si es parseable (base del TTL de retención).
  IntColumn get envelopeExpiresAt => integer().nullable()();

  IntColumn get firstSeenAt => integer()();
  IntColumn get lastAttemptAt => integer()();
  IntColumn get attempts => integer().withDefault(const Constant(0))();

  /// Build de QBolá al cuarentenar (dispara el reintento tras actualización).
  IntColumn get appBuild => integer()();

  /// Build del último intento de revalidación (una vez por actualización).
  IntColumn get lastRetryBuild => integer()();

  /// Identidad activa al cuarentenar: aísla la cuarentena por identidad.
  TextColumn get identityFingerprint => text()();

  /// Momento en que el elemento deja de custodiarse (purga automática).
  IntColumn get quarantineExpiresAt => integer()();

  @override
  Set<Column<Object>> get primaryKey => {envelopeId};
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
    QuarantineEnvelopes,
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
    onCreate: (Migrator m) async {
      await m.createAll();
      await _createIndexes();
    },
    onUpgrade: (Migrator m, int from, int to) async {
      if (from < 3) {
        // v3 (P0): `messages` pierde las claves únicas basadas en `seq`
        // (v1: `(conversation_id, seq)`; v2: `+ sender_id`). `seq` es solo
        // orden lógico por emisor y el dedup es por `messageId`: cualquier
        // restricción sobre él solo podía romper la recepción.
        //
        // SQLite no permite alterar constraints: se recrea la tabla y se copian
        // las filas. Todo lo guardado sigue siendo válido (solo se relajan
        // restricciones).
        await m.alterTable(TableMigration(messages));
      }
      if (from < 4) {
        // v4 (P0.2): cuarentena local de sobres. Migración **aditiva**: se crea
        // la tabla nueva; `messages`/`conversations`/`outbox` no se tocan y el
        // historial se conserva intacto.
        await m.createTable(quarantineEnvelopes);
      }
      if (from < 5) {
        // v5 (PE4): índices secundarios. Aditivo e idempotente; no toca datos.
        await _createIndexes();
      }
    },
  );

  /// PE4: índices secundarios para las consultas por columna.
  ///
  /// Idempotente (`IF NOT EXISTS`) y aditivo: puede ejecutarse en `onCreate` y
  /// en la migración v5 sin efectos secundarios. Acelera los filtros/orden por
  /// conversación, estado de outbox, TTLs y contacto (antes: escaneo completo).
  Future<void> _createIndexes() async {
    const List<String> statements = <String>[
      'CREATE INDEX IF NOT EXISTS idx_messages_conversation '
          'ON messages (conversation_id, seq)',
      'CREATE INDEX IF NOT EXISTS idx_conversations_last_message '
          'ON conversations (last_message_at)',
      'CREATE INDEX IF NOT EXISTS idx_outbox_state_next '
          'ON outbox (state, next_attempt_at)',
      'CREATE INDEX IF NOT EXISTS idx_outbox_expires ON outbox (expires_at)',
      'CREATE INDEX IF NOT EXISTS idx_delivery_receipts_envelope '
          'ON delivery_receipts (envelope_id)',
      'CREATE INDEX IF NOT EXISTS idx_trust_events_contact '
          'ON trust_events (contact_id, at)',
      'CREATE INDEX IF NOT EXISTS idx_quarantine_expires '
          'ON quarantine_envelopes (quarantine_expires_at)',
      'CREATE INDEX IF NOT EXISTS idx_quarantine_identity '
          'ON quarantine_envelopes (identity_fingerprint)',
    ];
    for (final String sql in statements) {
      await customStatement(sql);
    }
  }
}
