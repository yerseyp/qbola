import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/identifiers.dart';

/// Evento de confianza sobre un contacto.
///
/// Sirve para auditar cambios relevantes (por ejemplo, detección de cambio de
/// clave de identidad de un contacto).
final class TrustEvent {
  TrustEvent({
    required this.contactId,
    required this.type,
    required this.at,
    this.details,
  });

  final ContactId contactId;
  final TrustEventType type;
  final DateTime at;
  final String? details;

  @override
  bool operator ==(Object other) =>
      other is TrustEvent &&
      other.contactId == contactId &&
      other.type == type &&
      other.at == at &&
      other.details == details;

  @override
  int get hashCode => Object.hash(contactId, type, at, details);

  @override
  String toString() => 'TrustEvent($contactId, ${type.name})';
}
