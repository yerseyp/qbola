import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/conversation.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/identity.dart';
import 'package:qbola/domain/models/message.dart';
import 'package:qbola/domain/models/outbox_entry.dart';
import 'package:qbola/domain/models/routing.dart';

/// Persistencia de la identidad local.
abstract class IdentityRepository {
  Future<Identity?> load();

  Future<void> save(Identity identity);
}

/// Persistencia y consulta de contactos.
abstract class ContactRepository {
  Future<Contact?> findById(ContactId id);

  Future<List<Contact>> all();

  Future<void> upsert(Contact contact);

  Future<void> delete(ContactId id);
}

/// Persistencia y consulta de conversaciones.
abstract class ConversationRepository {
  Future<Conversation?> findById(ConversationId id);

  Future<List<Conversation>> all();

  Future<void> upsert(Conversation conversation);

  Future<void> delete(ConversationId id);
}

/// Persistencia y consulta de mensajes.
///
/// La deduplicación se realiza por [MessageId]: guardar dos veces el mismo id
/// no debe crear dos mensajes.
abstract class MessageRepository {
  Future<void> save(Message message);

  Future<Message?> findById(MessageId id);

  Future<bool> exists(MessageId id);

  Future<List<Message>> byConversation(
    ConversationId conversationId, {
    int limit,
    DateTime? before,
  });

  /// Elimina todos los mensajes de una conversación (vaciar/eliminar chat).
  Future<void> deleteByConversation(ConversationId conversationId);

  /// Elimina un mensaje concreto (p. ej. la limpieza de fotos de perfil ya
  /// absorbidas como avatar, que no son mensajes de chat).
  Future<void> deleteById(MessageId id);
}

/// Persistencia de la cola de salida.
abstract class OutboxRepository {
  Future<void> enqueue(OutboxEntry entry);

  /// Entradas **accionables** en [now], ordenadas por prioridad (mayor primero)
  /// y luego por `nextAttemptAt` (antes primero).
  ///
  /// Quedan fuera las de estado **terminal** (`waitingAck`, `delivered`,
  /// `read`, `failed`, `expired`), las expiradas y las programadas a futuro.
  /// Las terminales se conservan en la tabla como estado del mensaje.
  Future<List<OutboxEntry>> due(DateTime now, {int limit});

  /// Entradas ya **expiradas** en [now] (no accionables; para depurarlas).
  Future<List<OutboxEntry>> expired(DateTime now, {int limit});

  /// Entradas **en espera de reintento** (`retryWait`), sin filtrar por tiempo.
  /// Sirve para reanudarlas de inmediato al recuperar la conexión.
  Future<List<OutboxEntry>> retries({int limit});

  /// Entrada de [messageId], o `null` si no existe.
  Future<OutboxEntry?> findByMessageId(MessageId messageId);

  /// **Todas** las entradas de una sola consulta (PE4).
  ///
  /// Permite resolver el estado de muchos mensajes sin una consulta por mensaje
  /// (evita el N+1 al reconstruir conversaciones).
  Future<List<OutboxEntry>> all();

  Future<void> update(OutboxEntry entry);

  Future<void> remove(MessageId messageId);
}

/// Persistencia de la tabla de routing local.
abstract class RoutingRepository {
  Future<void> upsert(RoutingEntry entry);

  Future<List<RoutingEntry>> all();

  /// Elimina entradas expiradas en [now].
  Future<void> prune(DateTime now);
}
