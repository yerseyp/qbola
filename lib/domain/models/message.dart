import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/value_types.dart';

/// Mensaje como entidad de dominio.
///
/// El contenido en claro vive en el almacén local (vía [payloadRef]); nunca es
/// parte de un [Envelope]. `seq` es un contador lógico (Lamport) por
/// conversación, estable para deduplicación y orden.
final class Message {
  Message({
    required this.id,
    required this.conversationId,
    required this.senderId,
    required this.recipientId,
    required this.seq,
    required this.createdAt,
    required this.contentType,
    this.expiresAt,
    this.payloadRef,
    this.replyTo,
  }) : assert(seq >= 0, 'seq no puede ser negativo');

  final MessageId id;
  final ConversationId conversationId;
  final IdentityId senderId;
  final IdentityId recipientId;

  /// Contador lógico (Lamport) por conversación.
  final int seq;

  final DateTime createdAt;

  /// Expiración local verificable. `null` = sin expiración.
  final DateTime? expiresAt;

  final MessageContentType contentType;

  /// Referencia al contenido cifrado local. `null` para mensajes sin payload.
  final BlobRef? payloadRef;

  /// Mensaje citado/respondido, si aplica.
  final MessageId? replyTo;

  Message copyWith({
    DateTime? expiresAt,
    BlobRef? payloadRef,
    MessageId? replyTo,
  }) => Message(
    id: id,
    conversationId: conversationId,
    senderId: senderId,
    recipientId: recipientId,
    seq: seq,
    createdAt: createdAt,
    contentType: contentType,
    expiresAt: expiresAt ?? this.expiresAt,
    payloadRef: payloadRef ?? this.payloadRef,
    replyTo: replyTo ?? this.replyTo,
  );

  @override
  bool operator ==(Object other) =>
      other is Message &&
      other.id == id &&
      other.conversationId == conversationId &&
      other.senderId == senderId &&
      other.recipientId == recipientId &&
      other.seq == seq &&
      other.createdAt == createdAt &&
      other.expiresAt == expiresAt &&
      other.contentType == contentType &&
      other.payloadRef == payloadRef &&
      other.replyTo == replyTo;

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
    payloadRef,
    replyTo,
  );

  @override
  String toString() => 'Message($id, seq: $seq, ${contentType.name})';
}
