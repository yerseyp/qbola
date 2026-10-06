import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/identity.dart';
import 'package:qbola/domain/models/value_types.dart';

/// Servicio de contactos.
///
/// Esqueleto de contrato: la implementación llegará en P1.
abstract class ContactService {
  /// Añade un contacto a partir de su tarjeta de identidad verificada.
  Future<Contact> addFromCard(IdentityCard card);

  /// Marca un contacto como verificado tras comparar el fingerprint.
  Future<void> verify(ContactId id, Fingerprint fingerprint);

  /// Bloquea un contacto (impide mensajes, llamadas y descubrimiento).
  Future<void> block(ContactId id);
}
