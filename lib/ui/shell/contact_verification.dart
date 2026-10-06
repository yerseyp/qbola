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
