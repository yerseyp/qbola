import 'package:qbola/domain/models/identifiers.dart';

/// Conversación entre la identidad local y un contacto.
final class Conversation {
  Conversation({
    required this.id,
    required this.contactId,
    this.ephemeralTtl,
    this.lastMessageAt,
    this.unreadCount = 0,
  }) : assert(unreadCount >= 0, 'unreadCount no puede ser negativo');

  final ConversationId id;
  final ContactId contactId;

  /// Tiempo de vida de los mensajes temporales. `null` = desactivado.
  final Duration? ephemeralTtl;

  final DateTime? lastMessageAt;
  final int unreadCount;

  Conversation copyWith({
    Duration? ephemeralTtl,
    DateTime? lastMessageAt,
    int? unreadCount,
  }) => Conversation(
    id: id,
    contactId: contactId,
    ephemeralTtl: ephemeralTtl ?? this.ephemeralTtl,
    lastMessageAt: lastMessageAt ?? this.lastMessageAt,
    unreadCount: unreadCount ?? this.unreadCount,
  );

  @override
  bool operator ==(Object other) =>
      other is Conversation &&
      other.id == id &&
      other.contactId == contactId &&
      other.ephemeralTtl == ephemeralTtl &&
      other.lastMessageAt == lastMessageAt &&
      other.unreadCount == unreadCount;

  @override
  int get hashCode =>
      Object.hash(id, contactId, ephemeralTtl, lastMessageAt, unreadCount);

  @override
  String toString() => 'Conversation($id, contact: $contactId)';
}
