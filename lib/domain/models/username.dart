import 'package:qbola/domain/models/identity.dart';

/// Estado/resultado de una operación de `@username` en el servidor.
///
/// Los valores del servidor (`username_publish` / `username_release`) se mapean
/// aquí; `unavailable` agrupa fallos de red o respuestas inesperadas.
enum UsernameActionStatus {
  /// La operación se aplicó.
  ok,

  /// El nombre no cumple la política (formato o lista de reservados).
  usernameInvalid,

  /// El nombre ya pertenece a otra identidad.
  usernameTaken,

  /// El nombre está en **cooldown** (liberado hace menos de 90 días).
  usernameUnavailable,

  /// Se superó el límite de cambios (2 cada 30 días).
  tooManyChanges,

  /// La firma Ed25519 no verifica (o no se envió).
  signatureInvalid,

  /// La tarjeta no corresponde a la identidad enrolada en este dispositivo.
  keyMismatch,

  /// La tarjeta enviada no es válida.
  cardInvalid,

  /// La sesión actual no tiene un dispositivo enrolado (falta el alta T4).
  deviceNotEnrolled,

  /// No hay sesión de relay (todavía no se ha iniciado).
  noSession,

  /// El username no existe (solo para liberar).
  notFound,

  /// Fallo de red o respuesta inesperada.
  unavailable,
}

/// Resultado de **resolver** un `@username` exacto.
enum UsernameLookupStatus {
  /// Existe y es descubrible.
  found,

  /// No existe **o** no es descubrible (indistinguible a propósito).
  notFound,

  /// Se superó el límite de consultas (cuenta o IP).
  limited,

  /// Fallo de red o respuesta inesperada.
  unavailable,
}

/// `@username` propio del usuario (lo que devuelve `username_mine()`).
final class OwnUsername {
  const OwnUsername({required this.username, required this.discoverable});

  /// Username normalizado.
  final String username;

  /// Si otras personas pueden encontrarlo.
  final bool discoverable;
}

/// `@username` resuelto: la tarjeta de identidad (firmada y ya verificada).
final class UsernameResolution {
  const UsernameResolution({required this.username, required this.card});

  /// Username normalizado que se resolvió.
  final String username;

  /// Tarjeta de identidad del dueño (su firma ya fue verificada).
  final IdentityCard card;
}

/// Resultado completo de una resolución (incluye los casos de error).
final class UsernameLookup {
  const UsernameLookup.found(UsernameResolution this.resolution)
    : status = UsernameLookupStatus.found;

  const UsernameLookup.notFound()
    : status = UsernameLookupStatus.notFound,
      resolution = null;

  const UsernameLookup.limited()
    : status = UsernameLookupStatus.limited,
      resolution = null;

  const UsernameLookup.unavailable()
    : status = UsernameLookupStatus.unavailable,
      resolution = null;

  final UsernameLookupStatus status;

  /// Solo no `null` cuando [status] es [UsernameLookupStatus.found].
  final UsernameResolution? resolution;
}
