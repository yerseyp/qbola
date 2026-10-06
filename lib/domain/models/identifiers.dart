/// Identificadores tipados del dominio.
///
/// Objetivo: impedir que un `String` genérico pueda confundir conceptualmente
/// un `messageId` con un `identityId`, un `envelopeId` o un `fingerprint`.
/// Al ser clases nominales distintas, el compilador impide mezclarlas.
library;

/// Base de los identificadores tipados.
///
/// Dos identificadores de tipos distintos **nunca** son iguales, aunque su
/// valor textual coincida.
abstract class TypedId {
  const TypedId(this.value);

  /// Valor textual subyacente.
  final String value;

  /// Valida y normaliza un valor no vacío.
  static String requireNonEmpty(String raw, String name) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      throw ArgumentError.value(raw, name, 'no puede estar vacío');
    }
    return trimmed;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TypedId &&
          other.runtimeType == runtimeType &&
          other.value == value);

  @override
  int get hashCode => Object.hash(runtimeType, value);

  @override
  String toString() => '$runtimeType($value)';
}

/// Identificador público de identidad. Es el ID que representa la clave de
/// identidad (formato `qbl<version>:<payload>`; provisional, ver D6).
final class IdentityId extends TypedId {
  const IdentityId(super.value);

  factory IdentityId.parse(String raw) =>
      IdentityId(TypedId.requireNonEmpty(raw, 'IdentityId'));
}

/// Identificador de mensaje. En producción será un ULID (ordenable por tiempo).
final class MessageId extends TypedId {
  const MessageId(super.value);

  factory MessageId.parse(String raw) =>
      MessageId(TypedId.requireNonEmpty(raw, 'MessageId'));
}

/// Identificador de envelope (unidad que ve el transporte).
final class EnvelopeId extends TypedId {
  const EnvelopeId(super.value);

  factory EnvelopeId.parse(String raw) =>
      EnvelopeId(TypedId.requireNonEmpty(raw, 'EnvelopeId'));
}

/// Identificador de conversación.
final class ConversationId extends TypedId {
  const ConversationId(super.value);

  factory ConversationId.parse(String raw) =>
      ConversationId(TypedId.requireNonEmpty(raw, 'ConversationId'));
}

/// Identificador de contacto.
final class ContactId extends TypedId {
  const ContactId(super.value);

  factory ContactId.parse(String raw) =>
      ContactId(TypedId.requireNonEmpty(raw, 'ContactId'));
}

/// Identificador de recibo (entrega o lectura).
final class ReceiptId extends TypedId {
  const ReceiptId(super.value);

  factory ReceiptId.parse(String raw) =>
      ReceiptId(TypedId.requireNonEmpty(raw, 'ReceiptId'));
}
