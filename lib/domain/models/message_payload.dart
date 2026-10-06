import 'dart:typed_data';

import 'package:qbola/core/codec/byte_utils.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/value_types.dart';

/// Payload interno (**MessagePayload v1**) del `Provisional E2EE Envelope v1`.
///
/// Viaja **cifrado** dentro del ciphertext. Ver `docs/p1-1-envelope-v1.md` §2.1.
///
/// `envelopeId` incrustado aquí es la invariante anti-splicing I3: debe coincidir
/// con el `envelopeId` del header tras el descifrado.
final class MessagePayload {
  MessagePayload({
    required this.contentType,
    required this.envelopeId,
    required this.messageId,
    required this.conversationId,
    required this.senderSigningKey,
    required this.seq,
    required this.createdAt,
    required Uint8List body,
    this.expiresAt,
    this.replyTo,
    this.senderExchangeKey,
    this.alias,
    this.payloadVersion = 1,
    this.payloadFlags = 0,
  }) : assert(payloadVersion >= 0 && payloadVersion <= 255),
       assert(payloadFlags >= 0 && payloadFlags <= 0xFFFF),
       assert(seq >= 0, 'seq no puede ser negativo'),
       _body = Uint8List.fromList(body);

  final int payloadVersion;
  final MessageContentType contentType;
  final int payloadFlags;

  /// Debe coincidir con `header.envelopeId` (invariante I3).
  final EnvelopeId envelopeId;

  final MessageId messageId;
  final ConversationId conversationId;

  /// Solo consistencia post-descifrado; **nunca** fuente de confianza.
  final PublicSigningKey senderSigningKey;

  /// Clave X25519 del remitente (v2+). Permite **responderle** aunque aún no
  /// sea contacto: sin ella el receptor no podría sellar de vuelta.
  final PublicExchangeKey? senderExchangeKey;

  /// Alias del remitente (v2+), para mostrar la solicitud con un nombre.
  final String? alias;

  final int seq;
  final DateTime createdAt;
  final DateTime? expiresAt;
  final MessageId? replyTo;

  final Uint8List _body;

  Uint8List get body => Uint8List.fromList(_body);

  @override
  bool operator ==(Object other) =>
      other is MessagePayload &&
      other.payloadVersion == payloadVersion &&
      other.contentType == contentType &&
      other.payloadFlags == payloadFlags &&
      other.envelopeId == envelopeId &&
      other.messageId == messageId &&
      other.conversationId == conversationId &&
      other.senderSigningKey == senderSigningKey &&
      other.seq == seq &&
      other.createdAt == createdAt &&
      other.expiresAt == expiresAt &&
      other.replyTo == replyTo &&
      bytesEqual(other._body, _body);

  @override
  int get hashCode => Object.hash(
    payloadVersion,
    contentType,
    payloadFlags,
    envelopeId,
    messageId,
    conversationId,
    senderSigningKey,
    senderExchangeKey,
    alias,
    seq,
    createdAt,
    expiresAt,
    replyTo,
    bytesHash(_body),
  );

  @override
  String toString() =>
      'MessagePayload($messageId, ${contentType.name}, ${_body.length} bytes)';
}
