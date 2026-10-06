// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:qbola/app/app_services.dart';
import 'package:qbola/app/chat_session.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/conversation.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/envelope_constants.dart'
    show kMaxPayloadBodyBytesV2;
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/identity.dart';
import 'package:qbola/domain/models/message.dart';
import 'package:qbola/domain/models/outbox_entry.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/audio/voice_recorder.dart' show kVoiceMimeType;
import 'package:qbola/infra/messaging/outbox_drainer.dart';
import 'package:qbola/infra/messaging/relay_messaging.dart';

/// Mensaje tal como lo muestra la interfaz.
final class ChatMessage {
  const ChatMessage({
    required this.text,
    required this.isOutgoing,
    required this.sentAt,
    required this.state,
    this.id = '',
    this.contentType = MessageContentType.text,
    this.payloadRef,
  });

  /// Contenido en claro del mensaje (para audio, un placeholder).
  final String text;

  /// `true` si lo escribió la identidad local.
  final bool isOutgoing;

  /// Momento local de composición/recepción.
  final DateTime sentAt;

  /// Estado lógico del mensaje (ver [MessageState]).
  final MessageState state;

  /// Identificador canónico del mensaje (`MessageId`); vacío en memoria pura.
  final String id;

  /// Tipo de contenido (texto, audio…).
  final MessageContentType contentType;

  /// Referencia al blob local que respalda el contenido, si aplica.
  final BlobRef? payloadRef;
}

/// Conversación local con un contacto.
final class ContactConversation {
  ContactConversation({required this.contact});

  /// Contacto con el que se mantiene la conversación.
  final Contact contact;

  /// Mensajes en orden cronológico.
  final List<ChatMessage> messages = <ChatMessage>[];

  /// Mensajes recibidos sin leer (contador de la lista de chats).
  int unread = 0;

  /// Instante del último mensaje, o `null` si aún no hay ninguno.
  DateTime? get lastMessageAt => messages.isEmpty ? null : messages.last.sentAt;

  /// Texto de vista previa para la lista de chats.
  String get preview =>
      messages.isEmpty ? 'Sin mensajes todavía' : messages.last.text;
}

/// Conversaciones respaldadas por el almacén local cifrado (P2).
///
/// Carga conversaciones y mensajes desde la base SQLCipher y persiste los
/// envíos. El cuerpo de cada mensaje vive **cifrado** en el [ChatSession.blobs]
/// y `messages.payloadRef` lo referencia. El sellado y el transporte llegan en
/// P2.2: hasta entonces los salientes quedan en [MessageState.queued].
///
/// Si el almacén no puede abrirse (p. ej. sin DMK), degrada a memoria con
/// [warning] fijado, sin romper la UI.
final class ConversationsController extends ChangeNotifier {
  ConversationsController({
    required AppServices services,
    required Identity localIdentity,
    required List<Contact> Function() contacts,
    Uint8List Function()? signingSecretKey,
    Uint8List Function()? exchangeSecretKey,
    Future<void> Function(Contact contact)? onPendingContact,
    void Function(Contact contact)? onIncomingMessage,
    Clock clock = const SystemClock(),
  }) : _services = services,
       _localIdentity = localIdentity,
       _contacts = contacts,
       _signingSecretKey = signingSecretKey,
       _exchangeSecretKey = exchangeSecretKey,
       _onPendingContact = onPendingContact,
       _onIncomingMessage = onIncomingMessage,
       _clock = clock;

  /// Número máximo de mensajes cargados por conversación.
  static const int _pageSize = 200;

  /// Tope al recorrer una conversación para medir o vaciar descargas.
  static const int _mediaScanLimit = 50000;

  final AppServices _services;
  final Identity _localIdentity;
  final List<Contact> Function() _contacts;
  final Uint8List Function()? _signingSecretKey;
  final Uint8List Function()? _exchangeSecretKey;

  /// Callback de solicitudes de mensaje: registra el contacto `pending` de un
  /// remitente desconocido antes de que se persista su mensaje.
  final Future<void> Function(Contact contact)? _onPendingContact;

  /// Callback de **mensaje entrante nuevo**: la UI lo usa para sonar y mostrar
  /// el aviso del sistema (respetando silencio por chat y ajustes).
  final void Function(Contact contact)? _onIncomingMessage;
  final Clock _clock;

  /// Suscripción a los sobres entrantes ya persistidos por el relay.
  StreamSubscription<Envelope>? _relaySub;

  /// Suscripción a los cambios de la cola de salida (P2.3): refleja en la UI el
  /// estado real de envío (enviando, esperando acuse, reintentando, fallido…).
  StreamSubscription<OutboxEntry>? _outboxSub;

  final Map<String, ContactConversation> _byContactId =
      <String, ContactConversation>{};

  ChatSession? _session;

  /// `true` si la persistencia local está activa.
  bool get isPersistent => _session != null;

  String? _warning;

  /// Aviso de degradación (almacén no disponible), o `null` si todo va bien.
  String? get warning => _warning;

  /// Conversaciones con al menos un mensaje, ordenadas por actividad reciente.
  List<ContactConversation> get conversations {
    final List<ContactConversation> all = _byContactId.values
        .where(
          (ContactConversation conversation) =>
              conversation.messages.isNotEmpty,
        )
        .toList();
    all.sort((ContactConversation a, ContactConversation b) {
      final DateTime? left = a.lastMessageAt;
      final DateTime? right = b.lastMessageAt;
      if (left == null || right == null) {
        return 0;
      }
      return right.compareTo(left);
    });
    return all;
  }

  /// Devuelve (creando si hace falta) la conversación con [contact].
  ContactConversation conversationWith(Contact contact) =>
      _byContactId.putIfAbsent(
        contact.id.value,
        () => ContactConversation(contact: contact),
      );

  /// Abre el almacén local, carga las conversaciones y arranca el relay.
  ///
  /// Si el almacén no está disponible, deja el controlador en modo memoria. Si
  /// el relay no arranca (p. ej. sin red), la mensajería local sigue operativa y
  /// los salientes quedan en cola; se avisa por [warning].
  Future<void> load() async {
    await _disposeRelay();
    _byContactId.clear();
    try {
      final ChatSession session = await _services.openChat(
        localIdentity: _localIdentity,
        contacts: _contacts,
        signingSecretKey: _signingSecretKey,
        exchangeSecretKey: _exchangeSecretKey,
        onPendingContact: _onPendingContact,
      );
      _session = session;
      _warning = null;
      await _loadPersisted();

      final RelayMessaging? relay = session.relay;
      if (relay != null) {
        _relaySub = relay.received.listen(
          (Envelope _) => unawaited(_reloadIncoming()),
        );
        try {
          await relay.start();
        } catch (error) {
          _warning =
              'Relay no disponible (${_describe(error)}); los mensajes '
              'quedarán en cola.';
        }
      }

      // P2.3: drena la cola de salida (envía y reintenta con backoff).
      final OutboxDrainer? drainer = session.drainer;
      if (drainer != null) {
        _outboxSub = drainer.updates.listen(_onOutboxUpdate);
        await drainer.start();
      }
    } catch (error) {
      _session = null;
      _warning =
          'No se pudo abrir el almacén local; los mensajes no se '
          'conservarán entre reinicios: $error';
    }
    notifyListeners();
  }

  /// Añade un mensaje saliente y lo persiste (o queda solo en memoria si el
  /// almacén no está disponible).
  Future<void> sendText(Contact contact, String text) async {
    final String body = text.trim();
    if (body.isEmpty) {
      return;
    }
    final ChatSession? session = _session;
    if (session == null) {
      _append(contact, body, state: MessageState.local, sentAt: _clock.now());
      return;
    }
    try {
      final Uint8List bytes = Uint8List.fromList(utf8.encode(body));
      final BlobRef ref = await session.blobs.put(
        bytes,
        contentType: 'text/plain',
      );
      final Message message = await session.messaging.createOutgoing(
        recipient: contact.id,
        contentType: MessageContentType.text,
        payloadRef: ref,
      );
      _append(
        contact,
        body,
        state: MessageState.queued,
        sentAt: message.createdAt.toLocal(),
        id: message.id.value,
      );

      // P2.3: el envío lo hace el drainer (con reintentos y backoff); aquí solo
      // se le avisa para que intente ya.
      session.drainer?.kick();
    } catch (error) {
      _warning = 'No se pudo guardar el mensaje: $error';
      _append(contact, body, state: MessageState.failed, sentAt: _clock.now());
    }
  }

  /// Añade un **mensaje de voz** saliente y lo persiste/transmite (P2.4).
  ///
  /// Reutiliza el mismo camino que [sendText]: el audio se guarda cifrado en el
  /// [ChatSession.blobs] y viaja **inline** dentro del `Envelope v1`. Si supera
  /// el tope del sobre, se rechaza sin sellar nada. Ver `docs/p2-4-audio.md`.
  Future<void> sendAudio(Contact contact, Uint8List bytes) async {
    if (bytes.isEmpty) {
      return;
    }
    if (bytes.length > kMaxPayloadBodyBytesV2) {
      _warning = 'El mensaje de voz es demasiado largo para enviarlo.';
      notifyListeners();
      return;
    }
    final ChatSession? session = _session;
    if (session == null) {
      _append(
        contact,
        _audioPlaceholder,
        state: MessageState.local,
        sentAt: _clock.now(),
        contentType: MessageContentType.audio,
      );
      return;
    }
    try {
      final BlobRef ref = await session.blobs.put(
        bytes,
        contentType: kVoiceMimeType,
      );
      final Message message = await session.messaging.createOutgoing(
        recipient: contact.id,
        contentType: MessageContentType.audio,
        payloadRef: ref,
      );
      _append(
        contact,
        _audioPlaceholder,
        state: MessageState.queued,
        sentAt: message.createdAt.toLocal(),
        id: message.id.value,
        contentType: MessageContentType.audio,
        payloadRef: ref,
      );

      // P2.3: el envío lo hace el drainer (con reintentos y backoff).
      session.drainer?.kick();
    } catch (error) {
      _warning = 'No se pudo guardar el mensaje: $error';
      _append(
        contact,
        _audioPlaceholder,
        state: MessageState.failed,
        sentAt: _clock.now(),
        contentType: MessageContentType.audio,
      );
    }
  }

  /// Bytes **descifrados** del contenido de [message] desde el almacén local.
  ///
  /// `null` si no hay almacén, si el mensaje no tiene blob o si no se puede
  /// leer. Lo usa la burbuja de audio para reproducir.
  Future<Uint8List?> readPayload(ChatMessage message) async {
    final ChatSession? session = _session;
    final BlobRef? ref = message.payloadRef;
    if (session == null || ref == null) {
      return null;
    }
    try {
      return await session.blobs.read(ref);
    } catch (_) {
      return null;
    }
  }

  /// Descarta la conversación local con [contact] (p. ej. al eliminarlo).
  void removeConversationFor(Contact contact) {
    if (_byContactId.remove(contact.id.value) != null) {
      notifyListeners();
    }
  }

  /// **Vacía** la conversación con [contact]: borra sus mensajes y sus blobs,
  /// pero conserva el contacto. Devuelve `true` si se pudo aplicar.
  Future<bool> clearConversation(Contact contact) async {
    final ChatSession? session = _session;
    if (session == null) {
      conversationWith(contact).messages.clear();
      notifyListeners();
      return true;
    }
    try {
      final ConversationId? id = await _conversationIdFor(session, contact);
      if (id != null) {
        await _purgeMessages(session, id);
        await session.messages.deleteByConversation(id);
      }
      conversationWith(contact).messages.clear();
      notifyListeners();
      return true;
    } catch (error) {
      _warning = 'No se pudo vaciar la conversación: ${_describe(error)}';
      notifyListeners();
      return false;
    }
  }

  /// **Elimina** la conversación con [contact]: borra mensajes, blobs y la
  /// propia conversación. Devuelve `true` si se pudo aplicar.
  Future<bool> deleteConversation(Contact contact) async {
    final ChatSession? session = _session;
    if (session == null) {
      removeConversationFor(contact);
      return true;
    }
    try {
      final ConversationId? id = await _conversationIdFor(session, contact);
      if (id != null) {
        await _purgeMessages(session, id);
        await session.messages.deleteByConversation(id);
        await session.conversations.delete(id);
      }
      removeConversationFor(contact);
      return true;
    } catch (error) {
      _warning = 'No se pudo eliminar la conversación: ${_describe(error)}';
      notifyListeners();
      return false;
    }
  }

  /// ID de la conversación almacenada con [contact], o `null` si no hay fila.
  Future<ConversationId?> _conversationIdFor(
    ChatSession session,
    Contact contact,
  ) async {
    final List<Conversation> stored = await session.conversations.all();
    for (final Conversation conversation in stored) {
      if (conversation.contactId.value == contact.id.value) {
        return conversation.id;
      }
    }
    return null;
  }

  /// Borra los blobs de los mensajes de [conversationId] (libera su cuerpo).
  Future<void> _purgeMessages(
    ChatSession session,
    ConversationId conversationId,
  ) async {
    final List<Message> rows = await session.messages.byConversation(
      conversationId,
      limit: _mediaScanLimit,
    );
    for (final Message row in rows) {
      final BlobRef? ref = row.payloadRef;
      if (ref == null) {
        continue;
      }
      try {
        await session.blobs.delete(ref);
      } on Object {
        // El blob ya no estaba: no hay nada que liberar.
      }
    }
  }

  /// Bytes de la multimedia descargada (no cuenta los cuerpos de texto).
  ///
  /// El texto también vive en el almacén de blobs cifrado; aquí solo se suman
  /// los mensajes que no son de texto.
  Future<int> downloadedMediaBytes() async {
    final ChatSession? session = _session;
    if (session == null) {
      return 0;
    }
    int total = 0;
    for (final Message row in await _mediaMessages(session)) {
      total += row.payloadRef?.sizeBytes ?? 0;
    }
    return total;
  }

  /// Borra la multimedia descargada y devuelve los bytes liberados.
  ///
  /// Solo toca los blobs de mensajes que no son de texto, así que los cuerpos
  /// de texto se conservan. El mensaje permanece sin su copia descargada y
  /// podrá recuperarse cuando llegue el transporte.
  Future<int> clearDownloadedMedia() async {
    final ChatSession? session = _session;
    if (session == null) {
      return 0;
    }
    int freed = 0;
    for (final Message row in await _mediaMessages(session)) {
      final BlobRef? ref = row.payloadRef;
      if (ref == null) {
        continue;
      }
      try {
        await session.blobs.delete(ref);
        freed += ref.sizeBytes;
      } on Object {
        // El blob ya no estaba: no hay nada que liberar.
      }
    }
    return freed;
  }

  /// Mensajes con multimedia descargada, recorriendo todas las conversaciones.
  Future<List<Message>> _mediaMessages(ChatSession session) async {
    final List<Message> media = <Message>[];
    final List<Conversation> conversations = await session.conversations.all();
    for (final Conversation conversation in conversations) {
      final List<Message> rows = await session.messages.byConversation(
        conversation.id,
        limit: _mediaScanLimit,
      );
      for (final Message row in rows) {
        if (row.contentType != MessageContentType.text &&
            row.payloadRef != null) {
          media.add(row);
        }
      }
    }
    return media;
  }

  // ---------------------------------------------------------------------------

  /// Cancela las suscripciones y libera el relay y el drainer de la sesión.
  Future<void> _disposeRelay() async {
    final StreamSubscription<Envelope>? sub = _relaySub;
    _relaySub = null;
    await sub?.cancel();
    final StreamSubscription<OutboxEntry>? outboxSub = _outboxSub;
    _outboxSub = null;
    await outboxSub?.cancel();
    final ChatSession? session = _session;
    _session = null;
    await session?.drainer?.dispose();
    await session?.relay?.dispose();
  }

  /// Refresca las conversaciones cuando llega un mensaje entrante ya persistido.
  Future<void> _reloadIncoming() async {
    if (_session == null) {
      return;
    }
    // Conteo previo: lo que crezca es un mensaje entrante nuevo.
    final Map<String, int> before = <String, int>{
      for (final MapEntry<String, ContactConversation> entry
          in _byContactId.entries)
        entry.key: entry.value.messages.length,
    };
    try {
      await _loadPersisted();
    } catch (_) {
      // Se reintentará con el siguiente entrante; no rompe la UI.
    }
    _notifyIncoming(before);
    notifyListeners();
  }

  /// Avisa (una vez por conversación) de los entrantes nuevos.
  void _notifyIncoming(Map<String, int> before) {
    final void Function(Contact)? notify = _onIncomingMessage;
    if (notify == null) {
      return;
    }
    for (final ContactConversation conversation in _byContactId.values) {
      final int previous = before[conversation.contact.id.value] ?? 0;
      if (conversation.messages.length > previous) {
        notify(conversation.contact);
      }
    }
  }

  /// Marca como leída la conversación con [contact] (se abrió su chat).
  ///
  /// Deja el contador de la lista en cero y lo persiste.
  Future<void> markRead(Contact contact) async {
    final ContactConversation? conversation = _byContactId[contact.id.value];
    if (conversation == null || conversation.unread == 0) {
      return;
    }
    conversation.unread = 0;
    notifyListeners();
    final ChatSession? session = _session;
    if (session == null) {
      return;
    }
    try {
      final ConversationId? id = await _conversationIdFor(session, contact);
      if (id == null) {
        return;
      }
      final Conversation? stored = await session.conversations.findById(id);
      if (stored != null && stored.unreadCount != 0) {
        await session.conversations.upsert(stored.copyWith(unreadCount: 0));
      }
    } catch (_) {
      // El contador en memoria ya quedó en cero; se reintentará más tarde.
    }
  }

  /// Estado de la vista para el estado de la cola de salida (P2.3).
  MessageState _stateForOutbox(OutboxState state) => switch (state) {
    OutboxState.pending ||
    OutboxState.queued ||
    OutboxState.retryWait => MessageState.queued,
    OutboxState.sending => MessageState.sending,
    OutboxState.waitingAck => MessageState.waitingAck,
    OutboxState.delivered => MessageState.delivered,
    OutboxState.read => MessageState.read,
    OutboxState.expired => MessageState.expired,
    OutboxState.failed => MessageState.failed,
  };

  /// Refleja en la UI el estado de envío que reporta el drainer (P2.3).
  void _onOutboxUpdate(OutboxEntry entry) {
    final MessageState state = _stateForOutbox(entry.state);
    for (final ContactConversation conversation in _byContactId.values) {
      final List<ChatMessage> messages = conversation.messages;
      for (int i = 0; i < messages.length; i++) {
        final ChatMessage message = messages[i];
        if (!message.isOutgoing || message.id != entry.messageId.value) {
          continue;
        }
        if (message.state == state) {
          return;
        }
        messages[i] = ChatMessage(
          text: message.text,
          isOutgoing: true,
          sentAt: message.sentAt,
          state: state,
          id: message.id,
          contentType: message.contentType,
          payloadRef: message.payloadRef,
        );
        notifyListeners();
        return;
      }
    }
  }

  String _describe(Object error) =>
      error is DomainError ? error.message : error.toString();

  void _append(
    Contact contact,
    String text, {
    required MessageState state,
    required DateTime sentAt,
    String id = '',
    MessageContentType contentType = MessageContentType.text,
    BlobRef? payloadRef,
  }) {
    conversationWith(contact).messages.add(
      ChatMessage(
        text: text,
        isOutgoing: true,
        sentAt: sentAt,
        state: state,
        id: id,
        contentType: contentType,
        payloadRef: payloadRef,
      ),
    );
    notifyListeners();
  }

  /// Reconstruye las conversaciones desde el almacén local.
  Future<void> _loadPersisted() async {
    final ChatSession session = _session!;
    final List<Conversation> stored = await session.conversations.all();
    final List<Contact> contacts = _contacts();
    final Map<String, Contact> byId = <String, Contact>{
      for (final Contact contact in contacts) contact.id.value: contact,
    };
    for (final Conversation conversation in stored) {
      final Contact? contact = byId[conversation.contactId.value];
      if (contact == null) {
        // La conversación pertenece a un contacto ya no registrado.
        continue;
      }
      final ContactConversation view = ContactConversation(contact: contact);
      view.unread = conversation.unreadCount;
      final List<Message> rows = await session.messages.byConversation(
        conversation.id,
        limit: _pageSize,
      );
      for (final Message row in rows) {
        view.messages.add(await _toViewMessage(session, row));
      }
      _byContactId[contact.id.value] = view;
    }
  }

  Future<ChatMessage> _toViewMessage(ChatSession session, Message row) async {
    final bool outgoing = row.senderId == _localIdentity.id;
    // El estado de un saliente vive en la cola de salida (P2.3); el entrante
    // almacenado ya está recibido.
    MessageState state = MessageState.delivered;
    if (outgoing) {
      final OutboxEntry? entry = await session.outbox.findByMessageId(row.id);
      state = entry == null
          ? MessageState.queued
          : _stateForOutbox(entry.state);
    }
    return ChatMessage(
      text: await _plaintextOf(session, row),
      isOutgoing: outgoing,
      sentAt: row.createdAt.toLocal(),
      state: state,
      id: row.id.value,
      contentType: row.contentType,
      payloadRef: row.payloadRef,
    );
  }

  /// Texto del mensaje: descifra su blob para los de tipo texto.
  Future<String> _plaintextOf(ChatSession session, Message row) async {
    final BlobRef? ref = row.payloadRef;
    if (row.contentType != MessageContentType.text || ref == null) {
      return _placeholderFor(row.contentType);
    }
    try {
      return utf8.decode(await session.blobs.read(ref));
    } catch (_) {
      return '[mensaje ilegible]';
    }
  }

  String _placeholderFor(MessageContentType type) => switch (type) {
    MessageContentType.text => '',
    MessageContentType.audio => _audioPlaceholder,
    MessageContentType.image => '🖼️ Imagen',
    MessageContentType.video => '🎬 Video',
    MessageContentType.document => '📄 Documento',
    MessageContentType.contact => '👤 Contacto',
  };
}

/// Texto de vista previa de un mensaje de voz. La burbuja de audio no usa el
/// texto: lo reproduce desde el blob (ver `docs/p2-4-audio.md`).
const String _audioPlaceholder = '🎙️ Audio';
