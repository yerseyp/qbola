// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals
import 'dart:typed_data';

import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/core/codec/base32.dart';
import 'package:qbola/core/codec/byte_utils.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/contracts/blob_store.dart';
import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/contracts/local_store.dart';
import 'package:qbola/domain/contracts/repositories.dart';
import 'package:qbola/domain/identity/identity_fingerprint.dart';
import 'package:qbola/domain/identity/public_identity_id.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/conversation.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/envelope_constants.dart'
    show kMessageIdBytes;
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/identity.dart';
import 'package:qbola/domain/models/message.dart';
import 'package:qbola/domain/models/message_payload.dart';
import 'package:qbola/domain/models/outbox_entry.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/domain/services/messaging_service.dart';
import 'package:qbola/infra/audio/voice_recorder.dart' show kVoiceMimeType;
import 'package:qbola/infra/codec/envelope_service.dart';

/// Implementación de [MessagingService] sobre el almacén local (P2.1/P2.2).
///
/// **Salida (`createOutgoing`):** persiste de forma atómica mensaje,
/// conversación y entrada de outbox. No sella ni transmite (eso lo hace el
/// `OutboxScheduler` + transporte en P2.2).
///
/// **Entrada (`handleIncoming`):** valida y **abre** el `Envelope v1`, verifica
/// la conversación, deduplica por `messageId` y persiste cuerpo (blob) +
/// mensaje + conversación. El cuerpo en claro vive cifrado en el [BlobStore] y
/// el mensaje solo guarda su `payloadRef`.
final class LocalMessagingService implements MessagingService {
  LocalMessagingService({
    required LocalStore store,
    required Identity localIdentity,
    required List<Contact> Function() contacts,
    required ConversationRepository conversations,
    required MessageRepository messages,
    required OutboxRepository outbox,
    required BlobStore blobs,
    required EnvelopeService envelopes,
    required CryptoProvider crypto,
    required Clock clock,
    Uint8List Function()? exchangeSecretKey,
    Uint8List Function()? signingSecretKey,
    Future<void> Function(Contact contact)? onPendingContact,
  }) : _store = store,
       _localIdentity = localIdentity,
       _contacts = contacts,
       _conversations = conversations,
       _messages = messages,
       _outbox = outbox,
       _blobs = blobs,
       _envelopes = envelopes,
       _crypto = crypto,
       _clock = clock,
       _exchangeSecretKey = exchangeSecretKey,
       _signingSecretKey = signingSecretKey,
       _onPendingContact = onPendingContact;

  final LocalStore _store;
  final Identity _localIdentity;
  final List<Contact> Function() _contacts;
  final ConversationRepository _conversations;
  final MessageRepository _messages;
  final OutboxRepository _outbox;
  final BlobStore _blobs;
  final EnvelopeService _envelopes;
  final CryptoProvider _crypto;
  final Clock _clock;

  /// Material secreto para **abrir** sobres entrantes.
  ///
  /// Es una dependencia de sesión que se inyecta desde fuera (el propietario del
  /// material desbloqueado). Si es `null`, la recepción no está cableada todavía
  /// y [handleIncoming] falla de forma explícita, sin fallback silencioso.
  final Uint8List Function()? _exchangeSecretKey;

  /// Material secreto para **sellar** sobres salientes (clave Ed25519 de
  /// identidad). Igual que [_exchangeSecretKey], se inyecta desde el propietario
  /// del material desbloqueado. Si es `null`, [sealOutgoing] falla de forma
  /// explícita.
  final Uint8List Function()? _signingSecretKey;

  /// Aviso a la app cuando llega un mensaje de un **remitente desconocido**
  /// (solicitud de mensaje): permite persistir el contacto en estado `pending`
  /// y mostrarlo como solicitud. Si es `null`, el mensaje se guarda igual pero
  /// el contacto no queda registrado hasta que la app lo reciba por otra vía.
  final Future<void> Function(Contact contact)? _onPendingContact;

  // ---------------------------------------------------------------------------
  // Salida
  // ---------------------------------------------------------------------------

  @override
  Future<Message> createOutgoing({
    required ContactId recipient,
    required MessageContentType contentType,
    BlobRef? payloadRef,
  }) async {
    final Contact? contact = _contactById(recipient);
    if (contact == null) {
      throw InvalidContact('el contacto ${recipient.value} no está registrado');
    }
    final ConversationId conversationId = _envelopes.deriveConversationId(
      _localIdentity.signingKey,
      contact.signingKey,
    );
    final DateTime now = _clock.now();
    final Message message = Message(
      id: _newMessageId(),
      conversationId: conversationId,
      senderId: _localIdentity.id,
      recipientId: IdentityId(recipient.value),
      seq: await _nextSeq(conversationId),
      createdAt: now,
      contentType: contentType,
      payloadRef: payloadRef,
    );

    await _store.runInTransaction(() async {
      await _messages.save(message);
      await _conversations.upsert(
        Conversation(
          id: conversationId,
          contactId: contact.id,
          lastMessageAt: now,
          unreadCount: _unreadOf(await _conversations.findById(conversationId)),
        ),
      );
      await _outbox.enqueue(
        OutboxEntry(
          messageId: message.id,
          state: OutboxState.queued,
          priority: _priorityFor(contentType),
        ),
      );
    });
    return message;
  }

  /// Sella [message] como `Envelope v1` para entregarlo al transporte (P2.2).
  ///
  /// Lee el cuerpo del [BlobStore] y aplica `EnvelopeService.seal` con las
  /// claves públicas del contacto destinatario. **No** transmite: el `Transport`
  /// lo hace fuera. El cuerpo en claro nunca sale sin cifrar.
  Future<Envelope> sealOutgoing(Message message) async {
    final Uint8List Function()? signing = _signingSecretKey;
    if (signing == null) {
      throw StateError(
        'el envío no está cableado: falta la clave de firma de la identidad',
      );
    }
    final BlobRef? ref = message.payloadRef;
    if (ref == null) {
      throw const InvalidMessage('el mensaje saliente no tiene cuerpo');
    }
    final Contact? contact = _contactById(ContactId(message.recipientId.value));
    if (contact == null) {
      throw InvalidContact(
        'el contacto ${message.recipientId.value} no está registrado',
      );
    }
    final Uint8List body = await _blobs.read(ref);
    return _envelopes.seal(
      senderSigningKey: _localIdentity.signingKey,
      senderSigningSecretKey: signing(),
      senderExchangeKey: _localIdentity.exchangeKey,
      senderAlias: _localIdentity.alias.value,
      recipientSigningKey: contact.signingKey,
      recipientExchangeKey: contact.exchangeKey,
      messageId: message.id,
      conversationId: message.conversationId,
      contentType: message.contentType,
      body: body,
      seq: message.seq,
      createdAt: message.createdAt,
    );
  }

  // ---------------------------------------------------------------------------
  // Entrada
  // ---------------------------------------------------------------------------

  @override
  Future<void> handleIncoming(Envelope envelope) async {
    final Uint8List Function()? material = _exchangeSecretKey;
    if (material == null) {
      throw StateError(
        'la recepción no está cableada: falta el material de apertura '
        '(se inyecta con la identidad desbloqueada en P2.2 Paso 3)',
      );
    }

    // 1) Validación + apertura: verifica versión, destinatario, expiración,
    //    binding del remitente y firma ANTES de descifrar (Envelope v1 §12).
    //    Se admite remitente desconocido (solicitud de mensaje): en ese caso la
    //    firma se verifica con la clave que afirma el propio payload (TOFU).
    final MessagePayload payload = _envelopes.open(
      envelope: envelope,
      ownSigningKey: _localIdentity.signingKey,
      ownExchangeSecretKey: material(),
      resolveSenderSigningKey: _resolveSenderSigningKey,
      allowUnknownSender: true,
    );

    // 2) Resolución del remitente: contacto existente o solicitud nueva.
    final Contact? known = _contactByHint(envelope.senderHint.value);
    if (known != null && known.status == ContactStatus.blocked) {
      // Bloqueado: se descarta sin persistir (el ack posterior evita reintentos).
      return;
    }
    final Contact sender = known ?? _pendingContactFrom(payload);
    if (known == null) {
      await _onPendingContact?.call(sender);
    }

    // 3) La conversación debe ser la de (identidad local, remitente): evita que
    //    un sobre malformado cree una conversación con un id ajeno.
    final ConversationId expected = _envelopes.deriveConversationId(
      _localIdentity.signingKey,
      sender.signingKey,
    );
    if (payload.conversationId != expected) {
      throw const InvalidPayload(
        'conversationId no corresponde a la conversación local',
      );
    }

    // 4) Persistencia atómica + compensación.
    await _persistIncoming(sender, payload);
  }

  /// Construye el contacto `pending` de un remitente desconocido a partir de las
  /// claves que vienen en el sobre (ya verificadas: hint + firma).
  Contact _pendingContactFrom(MessagePayload payload) {
    final PublicExchangeKey? exchange = payload.senderExchangeKey;
    if (exchange == null) {
      throw const InvalidPayload(
        'remitente desconocido sin clave de intercambio (requiere v2)',
      );
    }
    final String rawAlias = payload.alias?.trim() ?? '';
    final String alias = rawAlias.isEmpty
        ? _provisionalAlias(payload.senderSigningKey)
        : rawAlias;
    return Contact(
      id: ContactId(
        buildPublicIdentityId(
          signingKey: payload.senderSigningKey,
          crypto: _crypto,
        ).value,
      ),
      alias: Alias(
        alias.length > Alias.maxLength
            ? alias.substring(0, Alias.maxLength)
            : alias,
      ),
      signingKey: payload.senderSigningKey,
      exchangeKey: exchange,
      fingerprint: computeIdentityFingerprint(
        signingKey: payload.senderSigningKey,
        crypto: _crypto,
      ),
      status: ContactStatus.pending,
      source: ContactSource.direct,
      addedAt: _clock.now().toUtc(),
    );
  }

  /// Nombre provisional cuando el remitente no incluyó alias: `Nuevo · ABCD`.
  String _provisionalAlias(PublicSigningKey signingKey) {
    final Fingerprint fingerprint = computeIdentityFingerprint(
      signingKey: signingKey,
      crypto: _crypto,
    );
    final String group = fingerprint.value.split('-').first;
    return 'Nuevo · $group';
  }

  /// Persiste cuerpo (blob), mensaje y conversación sin dejar residuos.
  ///
  /// El [BlobStore] y SQLite **no comparten transacción**, así que se usa un
  /// protocolo de compensación: si la transacción falla o detecta un duplicado,
  /// se elimina el blob recién escrito. Ventana residual documentada: una caída
  /// del proceso entre el `put` y el commit dejaría un blob huérfano (inocuo,
  /// no referenciado); se limpiará con el mantenimiento de P2.3.
  Future<void> _persistIncoming(Contact sender, MessagePayload payload) async {
    final BlobRef ref = await _blobs.put(
      payload.body,
      contentType: _blobContentType(payload.contentType),
    );

    final bool stored;
    try {
      stored = await _store.runInTransaction(() async {
        // Dedup por messageId (T9): un envelope reenviado no duplica.
        if (await _messages.exists(payload.messageId)) {
          return false;
        }
        await _messages.save(_incomingMessage(sender, payload, ref));
        await _upsertConversation(
          sender,
          payload.conversationId,
          payload.createdAt,
        );
        return true;
      });
    } catch (error) {
      // Rollback compensatorio: no dejar el blob huérfano si la transacción
      // no se confirmó.
      await _blobs.delete(ref);
      rethrow;
    }

    if (!stored) {
      await _blobs.delete(ref);
    }
  }

  Message _incomingMessage(
    Contact sender,
    MessagePayload payload,
    BlobRef ref,
  ) => Message(
    id: payload.messageId,
    conversationId: payload.conversationId,
    senderId: IdentityId(sender.id.value),
    recipientId: _localIdentity.id,
    seq: payload.seq,
    createdAt: payload.createdAt,
    expiresAt: payload.expiresAt,
    contentType: payload.contentType,
    payloadRef: ref,
    replyTo: payload.replyTo,
  );

  /// Crea o actualiza la conversación del remitente preservando el estado.
  Future<void> _upsertConversation(
    Contact sender,
    ConversationId conversationId,
    DateTime messageAt,
  ) async {
    final Conversation? existing = await _conversations.findById(conversationId);
    final DateTime? previous = existing?.lastMessageAt;
    await _conversations.upsert(
      Conversation(
        id: conversationId,
        contactId: sender.id,
        ephemeralTtl: existing?.ephemeralTtl,
        // No retroceder si llega un mensaje con fecha anterior.
        lastMessageAt: previous == null || messageAt.isAfter(previous)
            ? messageAt
            : previous,
        // Cada mensaje entrante nuevo suma un no leído (solo se llega aquí
        // cuando el dedup ya confirmó que el mensaje es nuevo).
        unreadCount: (existing?.unreadCount ?? 0) + 1,
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Interno
  // ---------------------------------------------------------------------------

  /// Binding `senderIdHint` → clave pública del contacto (nunca del envelope).
  Uint8List? _resolveSenderSigningKey(Uint8List senderIdHint) {
    for (final Contact contact in _contacts()) {
      if (bytesEqual(_envelopes.deriveHint(contact.signingKey), senderIdHint)) {
        return contact.signingKey.bytes;
      }
    }
    return null;
  }

  Contact? _contactById(ContactId id) {
    for (final Contact contact in _contacts()) {
      if (contact.id == id) {
        return contact;
      }
    }
    return null;
  }

  Contact? _contactByHint(String hintValue) {
    for (final Contact contact in _contacts()) {
      if (_envelopes.hintFor(contact.signingKey).value == hintValue) {
        return contact;
      }
    }
    return null;
  }

  int _unreadOf(Conversation? conversation) => conversation?.unreadCount ?? 0;

  /// Siguiente `seq` de la conversación: uno más que el último almacenado.
  Future<int> _nextSeq(ConversationId conversationId) async {
    final List<Message> last = await _messages.byConversation(
      conversationId,
      limit: 1,
    );
    return last.isEmpty ? 1 : last.last.seq + 1;
  }

  /// Identificador aleatorio canónico (16 bytes → Crockford Base32).
  MessageId _newMessageId() => MessageId(
    crockfordBase32Encode(_crypto.secureRandomBytes(kMessageIdBytes)),
  );

  String _blobContentType(MessageContentType type) => switch (type) {
    MessageContentType.text => 'text/plain',
    // Mensajes de voz (P2.4): AAC-LC en M4A. Ver `docs/p2-4-audio.md`.
    MessageContentType.audio => kVoiceMimeType,
    MessageContentType.image => 'image/*',
    MessageContentType.video => 'video/*',
    MessageContentType.document || MessageContentType.contact =>
      'application/octet-stream',
  };

  /// Prioridad de envío: texto > audio > media (ver [OutboxEntry.priority]).
  int _priorityFor(MessageContentType type) => switch (type) {
    MessageContentType.text => 10,
    MessageContentType.audio => 5,
    _ => 1,
  };
}
