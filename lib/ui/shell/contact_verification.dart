import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/ui/components/identity_status_badge.dart';

/// Traduce el estado de un contacto del dominio al estado visual de identidad.
///
/// Es un puente de la capa de UI: el dominio (`ContactStatus`) no debe conocer
/// los tipos de presentación.
IdentityVerificationState identityStateOf(Contact contact) =>
    switch (contact.status) {
      ContactStatus.accepted => IdentityVerificationState.verified,
      ContactStatus.changed => IdentityVerificationState.changed,
      _ => IdentityVerificationState.pending,
    };

/// Estado de identidad que se muestra en **listas** (contactos, selects…).
///
/// Solo se avisa cuando las claves del contacto **cambiaron** (aviso de
/// seguridad). Los estados «verificado» y «pendiente» ya no se rotulan: el
/// usuario no necesita esa etiqueta para conversar.
IdentityVerificationState? listIdentityStateOf(Contact contact) {
  final IdentityVerificationState state = identityStateOf(contact);
  return state == IdentityVerificationState.changed ? state : null;
}
