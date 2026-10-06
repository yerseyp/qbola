import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/identity.dart';

/// Resultado de registrar una tarjeta frente a un contacto existente.
final class ContactRegistration {
  ContactRegistration({required this.contact, required this.identityChanged});

  /// El contacto resultante (nuevo o el existente sin cambios).
  final Contact contact;

  /// `true` si ya existía un contacto con el mismo `id` pero **otra** clave
  /// Ed25519/X25519: **no** se actualiza en silencio; requiere decisión del usuario.
  final bool identityChanged;
}

/// Alta y verificación de contactos a partir de una [IdentityCard] verificada.
///
/// No persiste: es lógica pura. La persistencia la aporta la fase de contacto
/// (contenedor cifrado). Ver `docs/p1-5-qr-contacto.md` §4.
final class ContactRegistrar {
  const ContactRegistrar();

  /// Construye un contacto nuevo a partir de la tarjeta.
  Contact buildFromCard({
    required IdentityCard card,
    required ContactSource source,
    required DateTime addedAt,
    ContactStatus status = ContactStatus.pending,
  }) => Contact(
    id: ContactId(card.id.value),
    alias: card.alias,
    signingKey: card.signingKey,
    exchangeKey: card.exchangeKey,
    fingerprint: card.fingerprint,
    status: status,
    source: source,
    addedAt: addedAt,
  );

  /// Registra una tarjeta frente a [existing] (contacto con el mismo `id`, o `null`).
  ContactRegistration register({
    required IdentityCard card,
    required Contact? existing,
    required ContactSource source,
    required DateTime addedAt,
  }) {
    if (existing == null) {
      return ContactRegistration(
        contact: buildFromCard(
          card: card,
          source: source,
          addedAt: addedAt,
        ),
        identityChanged: false,
      );
    }
    final sameKeys =
        existing.signingKey == card.signingKey &&
        existing.exchangeKey == card.exchangeKey;
    return ContactRegistration(
      contact: existing,
      identityChanged: !sameKeys,
    );
  }

  /// Marca el contacto como verificado tras confirmar el fingerprint fuera de banda.
  Contact markVerified(Contact contact, DateTime at) => contact.copyWith(
    status: ContactStatus.accepted,
    verifiedAt: at,
  );
}
