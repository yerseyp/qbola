import 'dart:typed_data';

import 'package:qbola/domain/models/identity.dart';
import 'package:qbola/domain/models/username.dart';

/// Puerto del **servicio de `@username`** (descubrimiento por nombre exacto).
///
/// El username es solo un mecanismo de descubrimiento: **no** es la identidad.
/// Resolverlo devuelve la `IdentityCard` firmada, con la que el cliente inicia
/// una solicitud de contacto por el flujo E2E ya existente.
///
/// Las operaciones de escritura exigen la **clave privada de firma** de la
/// identidad (prueba de posesión); el mensaje canónico lo construye e firma la
/// implementación, no la UI.
///
/// Ver `docs/username-discovery.md`.
abstract class UsernameService {
  /// El `@username` propio, o `null` si todavía no tiene (o no hay sesión).
  ///
  /// Solo devuelve la fila **propia**: la tabla es invisible por RLS.
  Future<OwnUsername?> mine();

  /// Crea, cambia o actualiza el `@username` propio.
  ///
  /// [username] puede venir con `@` y mayúsculas; se normaliza antes de firmar.
  /// [discoverable] controla si otras personas pueden encontrarlo.
  Future<UsernameActionStatus> publish({
    required String username,
    required IdentityCard card,
    required bool discoverable,
    required Uint8List signingSecretKey,
  });

  /// Libera el `@username` propio (entra en cooldown de 90 días).
  ///
  /// La identidad, los contactos y las conversaciones **no** se tocan.
  Future<UsernameActionStatus> release({
    required String username,
    required IdentityCard card,
    required Uint8List signingSecretKey,
  });

  /// Resuelve un `@username` **exacto** (sin búsqueda parcial).
  Future<UsernameLookup> resolve(String username);
}
