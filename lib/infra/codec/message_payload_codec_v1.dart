import 'dart:convert';
import 'dart:typed_data';

import 'package:qbola/core/codec/base32.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/models/envelope_constants.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/message_payload.dart';
import 'package:qbola/domain/models/value_types.dart';

/// Codec binario canónico de **MessagePayload** (v1 y v2).
///
/// - **v1** (126 bytes fijos + body): layout congelado en
///   `docs/p1-1-envelope-v1.md` §2.1.
/// - **v2** (159 bytes fijos + alias + body): añade `senderExchangeKey` (32 B)
///   y un `alias` variable (≤ [kMaxAliasBytes]). Necesario para las
///   **solicitudes de mensaje**: el receptor puede responder a un remitente que
///   todavía no es contacto. Ver `docs/p2-2-paso3-supabase.md` §14.
///
/// Los identificadores se codifican en Crockford Base32 canónico (Anexo G.2).
final class MessagePayloadCodecV1 {
  const MessagePayloadCodecV1();

  Uint8List encode(MessagePayload payload) {
    switch (payload.payloadVersion) {
      case kPayloadVersionV1:
        if (payload.senderExchangeKey != null || payload.alias != null) {
          throw const InvalidPayload(
            'v1 no admite senderExchangeKey ni alias',
          );
        }
        return _encodeV1(payload);
      case kPayloadVersionV2:
        final PublicExchangeKey? exchange = payload.senderExchangeKey;
        if (exchange == null || exchange.length != kX25519PublicKeyBytes) {
          throw const InvalidPayload(
            'v2 requiere senderExchangeKey de $kX25519PublicKeyBytes bytes',
          );
        }
        return _encodeV2(payload, exchange);
      default:
        throw UnsupportedVersion(
          'payloadVersion ${payload.payloadVersion} no soportado',
        );
    }
  }

  MessagePayload decode(Uint8List bytes) {
    if (bytes.isEmpty) {
      throw const InvalidPayload('payload vacío');
    }
    final int version = bytes[0];
    switch (version) {
      case kPayloadVersionV1:
        return _decodeV1(bytes);
      case kPayloadVersionV2:
        return _decodeV2(bytes);
      default:
        throw UnsupportedVersion('payloadVersion $version no soportado');
    }
  }

  // ---------------------------------------------------------------------------
  // v1
  // ---------------------------------------------------------------------------

  Uint8List _encodeV1(MessagePayload payload) {
    if (payload.payloadFlags != 0) {
      throw const UnsupportedFlags('payloadFlags debe ser 0 en v1');
    }
    final envelopeId = _idToBytes(
      payload.envelopeId.value,
      kEnvelopeIdBytes,
      'envelopeId',
    );
    final messageId = _idToBytes(
      payload.messageId.value,
      kMessageIdBytes,
      'messageId',
    );
    final conversationId = _idToBytes(
      payload.conversationId.value,
      kConversationIdBytes,
      'conversationId',
    );
    final senderKey = _requireKey(
      payload.senderSigningKey.bytes,
      kEd25519PublicKeyBytes,
      'senderSigningKey',
    );
    final replyTo = _replyToBytes(payload);

    final body = payload.body;
    if (body.length > kMaxPayloadBodyBytes) {
      throw InvalidPayload('body excede $kMaxPayloadBodyBytes bytes');
    }

    final out = Uint8List(kPayloadFixedBytesV1 + body.length);
    final view = ByteData.sublistView(out);
    out[0] = kPayloadVersionV1;
    out[1] = messageContentTypeToWire(payload.contentType);
    view.setUint16(2, 0, Endian.big);
    out.setRange(4, 20, envelopeId);
    out.setRange(20, 36, messageId);
    out.setRange(36, 52, conversationId);
    out.setRange(52, 84, senderKey);
    view.setUint64(84, payload.seq, Endian.big);
    view.setUint64(
      92,
      payload.createdAt.toUtc().millisecondsSinceEpoch,
      Endian.big,
    );
    view.setUint64(
      100,
      payload.expiresAt?.toUtc().millisecondsSinceEpoch ?? 0,
      Endian.big,
    );
    out.setRange(108, 124, replyTo);
    view.setUint16(124, body.length, Endian.big);
    out.setRange(126, 126 + body.length, body);
    return out;
  }

  MessagePayload _decodeV1(Uint8List bytes) {
    if (bytes.length < kPayloadFixedBytesV1) {
      throw const InvalidPayload('payload truncado');
    }
    final view = ByteData.sublistView(bytes);
    if (view.getUint16(2, Endian.big) != 0) {
      throw const UnsupportedFlags('payloadFlags debe ser 0 en v1');
    }
    final bodyLength = view.getUint16(124, Endian.big);
    if (kPayloadFixedBytesV1 + bodyLength != bytes.length) {
      throw const InvalidPayload('bodyLength inconsistente');
    }
    final replyToBytes = Uint8List.sublistView(bytes, 108, 124);
    final expiresAtMs = view.getUint64(100, Endian.big);

    return MessagePayload(
      payloadVersion: kPayloadVersionV1,
      contentType: messageContentTypeFromWire(bytes[1]),
      envelopeId: EnvelopeId(
        crockfordBase32Encode(Uint8List.sublistView(bytes, 4, 20)),
      ),
      messageId: MessageId(
        crockfordBase32Encode(Uint8List.sublistView(bytes, 20, 36)),
      ),
      conversationId: ConversationId(
        crockfordBase32Encode(Uint8List.sublistView(bytes, 36, 52)),
      ),
      senderSigningKey: PublicSigningKey(
        Uint8List.fromList(Uint8List.sublistView(bytes, 52, 84)),
      ),
      seq: view.getUint64(84, Endian.big),
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        view.getUint64(92, Endian.big),
        isUtc: true,
      ),
      expiresAt: expiresAtMs == 0
          ? null
          : DateTime.fromMillisecondsSinceEpoch(expiresAtMs, isUtc: true),
      replyTo: _replyToId(replyToBytes),
      body: Uint8List.fromList(
        Uint8List.sublistView(bytes, 126, 126 + bodyLength),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // v2
  // ---------------------------------------------------------------------------

  Uint8List _encodeV2(MessagePayload payload, PublicExchangeKey exchange) {
    if (payload.payloadFlags != 0) {
      throw const UnsupportedFlags('payloadFlags debe ser 0 en v2');
    }
    final envelopeId = _idToBytes(
      payload.envelopeId.value,
      kEnvelopeIdBytes,
      'envelopeId',
    );
    final messageId = _idToBytes(
      payload.messageId.value,
      kMessageIdBytes,
      'messageId',
    );
    final conversationId = _idToBytes(
      payload.conversationId.value,
      kConversationIdBytes,
      'conversationId',
    );
    final senderKey = _requireKey(
      payload.senderSigningKey.bytes,
      kEd25519PublicKeyBytes,
      'senderSigningKey',
    );
    final exchangeKey = _requireKey(
      exchange.bytes,
      kX25519PublicKeyBytes,
      'senderExchangeKey',
    );
    final replyTo = _replyToBytes(payload);

    final Uint8List aliasBytes = _encodeAlias(payload.alias);
    final body = payload.body;
    if (body.length > kMaxPayloadBodyBytesV2) {
      throw InvalidPayload('body excede $kMaxPayloadBodyBytesV2 bytes');
    }

    final int bodyLengthOffset = 157 + aliasBytes.length;
    final out = Uint8List(
      kPayloadFixedBytesV2 + aliasBytes.length + body.length,
    );
    final view = ByteData.sublistView(out);
    out[0] = kPayloadVersionV2;
    out[1] = messageContentTypeToWire(payload.contentType);
    view.setUint16(2, 0, Endian.big);
    out.setRange(4, 20, envelopeId);
    out.setRange(20, 36, messageId);
    out.setRange(36, 52, conversationId);
    out.setRange(52, 84, senderKey);
    out.setRange(84, 116, exchangeKey);
    view.setUint64(116, payload.seq, Endian.big);
    view.setUint64(
      124,
      payload.createdAt.toUtc().millisecondsSinceEpoch,
      Endian.big,
    );
    view.setUint64(
      132,
      payload.expiresAt?.toUtc().millisecondsSinceEpoch ?? 0,
      Endian.big,
    );
    out.setRange(140, 156, replyTo);
    out[156] = aliasBytes.length;
    out.setRange(157, 157 + aliasBytes.length, aliasBytes);
    view.setUint16(bodyLengthOffset, body.length, Endian.big);
    out.setRange(bodyLengthOffset + 2, out.length, body);
    return out;
  }

  MessagePayload _decodeV2(Uint8List bytes) {
    if (bytes.length < kPayloadFixedBytesV2) {
      throw const InvalidPayload('payload truncado');
    }
    final view = ByteData.sublistView(bytes);
    if (view.getUint16(2, Endian.big) != 0) {
      throw const UnsupportedFlags('payloadFlags debe ser 0 en v2');
    }
    final int aliasLength = bytes[156];
    if (aliasLength > kMaxAliasBytes) {
      throw const InvalidPayload('alias demasiado largo');
    }
    final int bodyLengthOffset = 157 + aliasLength;
    if (bytes.length < bodyLengthOffset + 2) {
      throw const InvalidPayload('payload truncado (alias/body)');
    }
    final bodyLength = view.getUint16(bodyLengthOffset, Endian.big);
    if (kPayloadFixedBytesV2 + aliasLength + bodyLength != bytes.length) {
      throw const InvalidPayload('bodyLength inconsistente');
    }

    final String alias;
    try {
      alias = utf8.decode(
        Uint8List.sublistView(bytes, 157, 157 + aliasLength),
      );
    } on FormatException {
      throw const InvalidPayload('alias no es UTF-8 válido');
    }

    final replyToBytes = Uint8List.sublistView(bytes, 140, 156);
    final expiresAtMs = view.getUint64(132, Endian.big);
    final int bodyStart = bodyLengthOffset + 2;

    return MessagePayload(
      payloadVersion: kPayloadVersionV2,
      contentType: messageContentTypeFromWire(bytes[1]),
      envelopeId: EnvelopeId(
        crockfordBase32Encode(Uint8List.sublistView(bytes, 4, 20)),
      ),
      messageId: MessageId(
        crockfordBase32Encode(Uint8List.sublistView(bytes, 20, 36)),
      ),
      conversationId: ConversationId(
        crockfordBase32Encode(Uint8List.sublistView(bytes, 36, 52)),
      ),
      senderSigningKey: PublicSigningKey(
        Uint8List.fromList(Uint8List.sublistView(bytes, 52, 84)),
      ),
      senderExchangeKey: PublicExchangeKey(
        Uint8List.fromList(Uint8List.sublistView(bytes, 84, 116)),
      ),
      alias: alias.isEmpty ? null : alias,
      seq: view.getUint64(116, Endian.big),
      createdAt: DateTime.fromMillisecondsSinceEpoch(
        view.getUint64(124, Endian.big),
        isUtc: true,
      ),
      expiresAt: expiresAtMs == 0
          ? null
          : DateTime.fromMillisecondsSinceEpoch(expiresAtMs, isUtc: true),
      replyTo: _replyToId(replyToBytes),
      body: Uint8List.fromList(
        Uint8List.sublistView(bytes, bodyStart, bodyStart + bodyLength),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Interno
  // ---------------------------------------------------------------------------

  /// Alias a bytes UTF-8, truncado a [kMaxAliasBytes] sin partir un carácter.
  static Uint8List _encodeAlias(String? alias) {
    if (alias == null || alias.isEmpty) {
      return Uint8List(0);
    }
    final List<int> raw = utf8.encode(alias);
    if (raw.length <= kMaxAliasBytes) {
      return Uint8List.fromList(raw);
    }
    // Trunca por puntos de código para no dejar UTF-8 inválido.
    final StringBuffer buffer = StringBuffer();
    int used = 0;
    for (final int rune in alias.runes) {
      final List<int> encoded = utf8.encode(String.fromCharCode(rune));
      if (used + encoded.length > kMaxAliasBytes) {
        break;
      }
      buffer.writeCharCode(rune);
      used += encoded.length;
    }
    return Uint8List.fromList(utf8.encode(buffer.toString()));
  }

  static Uint8List _requireKey(Uint8List bytes, int expected, String field) {
    if (bytes.length != expected) {
      throw InvalidPayload('$field debe tener $expected bytes');
    }
    return bytes;
  }

  static Uint8List _replyToBytes(MessagePayload payload) => payload.replyTo ==
          null
      ? Uint8List(kMessageIdBytes)
      : _idToBytes(payload.replyTo!.value, kMessageIdBytes, 'replyTo');

  static MessageId? _replyToId(Uint8List bytes) => bytes.every((int b) => b == 0)
      ? null
      : MessageId(crockfordBase32Encode(bytes));

  static Uint8List _idToBytes(String value, int expected, String field) {
    try {
      return crockfordBase32Decode(value, expectedBytes: expected);
    } on FormatException catch (e) {
      throw InvalidPayload('$field no es Crockford canónico: ${e.message}');
    }
  }
}
