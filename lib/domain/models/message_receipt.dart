import 'dart:convert';
import 'dart:typed_data';

import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/models/identifiers.dart';

/// Versión del descriptor de acuse (T8).
const int kMessageReceiptVersionV1 = 1;

/// Tipo de acuse: **entregado** (el mensaje llegó al dispositivo del otro).
const String kReceiptWireDelivered = 'delivered';

/// Tipo de acuse: **leído** (el otro abrió la conversación).
const String kReceiptWireRead = 'read';

/// Tipo de acuse de entrega/lectura.
enum ReceiptKind { delivered, read }

/// **Descriptor de acuse de entrega/lectura (T8).**
///
/// Es el **cuerpo cifrado E2E** del sobre con `contentType = receipt` (wire 8).
/// Viaja como un sobre normal (`kind='msg'`) en dirección receptor → emisor y
/// **no** se muestra en el chat: solo actualiza el estado del mensaje citado en
/// el emisor (✓✓ gris al entregar, ✓✓ morado al leer).
///
/// Referencia el mensaje original por su [messageId] (estable y deduplicable),
/// no por el `envelopeId`.
///
/// Serialización: JSON compacto UTF-8 `{"v":1,"t":"delivered","id":<messageId>}`.
final class MessageReceipt {
  const MessageReceipt({
    required this.kind,
    required this.messageId,
    this.version = kMessageReceiptVersionV1,
  });

  /// Versión del descriptor.
  final int version;

  /// Tipo de acuse.
  final ReceiptKind kind;

  /// Identificador del mensaje acusado.
  final MessageId messageId;

  /// Cadena en el cable del tipo de acuse.
  String get wireType => switch (kind) {
    ReceiptKind.delivered => kReceiptWireDelivered,
    ReceiptKind.read => kReceiptWireRead,
  };

  Uint8List encode() => Uint8List.fromList(
    utf8.encode(
      jsonEncode(<String, Object>{
        'v': version,
        't': wireType,
        'id': messageId.value,
      }),
    ),
  );

  /// Decodifica un descriptor. Lanza [InvalidPayload] si está malformado.
  static MessageReceipt decode(Uint8List bytes) {
    final Object? raw;
    try {
      raw = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw const InvalidPayload('acuse no es JSON UTF-8');
    }
    if (raw is! Map) {
      throw const InvalidPayload('acuse no es un objeto');
    }
    final Object? v = raw['v'];
    final Object? type = raw['t'];
    final Object? id = raw['id'];
    if (v is! int || v != kMessageReceiptVersionV1) {
      throw UnsupportedVersion('versión de acuse ${v ?? '?'}');
    }
    final ReceiptKind kind;
    if (type == kReceiptWireDelivered) {
      kind = ReceiptKind.delivered;
    } else if (type == kReceiptWireRead) {
      kind = ReceiptKind.read;
    } else {
      throw const InvalidPayload('acuse con tipo desconocido');
    }
    if (id is! String || id.isEmpty) {
      throw const InvalidPayload('acuse sin messageId');
    }
    return MessageReceipt(kind: kind, messageId: MessageId(id), version: v);
  }

  @override
  bool operator ==(Object other) =>
      other is MessageReceipt &&
      other.version == version &&
      other.kind == kind &&
      other.messageId == messageId;

  @override
  int get hashCode => Object.hash(version, kind, messageId);

  @override
  String toString() => 'MessageReceipt(${kind.name}, $messageId)';
}
