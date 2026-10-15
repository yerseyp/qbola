/// **Política de `@username`** (espejo en Dart de la política del servidor).
///
/// El servidor es la **autoridad** (`public.qbola_username_normalize` /
/// `qbola_username_valid` + la tabla `username_reserved`): aquí se replica para
/// dar respuesta inmediata en la UI y para construir el mensaje canónico que se
/// firma. Ambas implementaciones deben coincidir en el resultado; si divergieran,
/// el servidor rechazaría la operación con `username_invalid`.
///
/// Nota de normalización: el servidor aplica además `NFKC`. Como el alfabeto
/// admitido es ASCII (`a-z0-9_`), NFKC es un no-op sobre cualquier valor que pase
/// [usernamePolicyError], así que el valor normalizado coincide en ambos lados.
library;

/// Longitud mínima del username normalizado.
const int kUsernameMinLength = 3;

/// Longitud máxima del username normalizado.
const int kUsernameMaxLength = 32;

/// Formato admitido: empieza y termina en alfanumérico, sin `__`.
final RegExp _kUsernamePattern = RegExp(r'^[a-z0-9]([a-z0-9_]*[a-z0-9])?$');

/// Debe contener al menos una letra o `_` (no se admiten solo dígitos).
final RegExp _kUsernameHasLetter = RegExp(r'[a-z_]');

/// Motivo por el que un username no es aceptable.
enum UsernamePolicyError {
  empty,
  tooShort,
  tooLong,
  invalidCharacters,
  digitsOnly,
  reserved,
}

/// Nombres no asignables (mismo conjunto que `public.username_reserved`).
///
/// `reserved` = marcas/servicio; `blocked` = abuso. La lista del servidor manda:
/// si aquí faltara alguno, el servidor devolvería `username_invalid`.
const Set<String> kReservedUsernames = <String>{
  // Reservados de servicio / suplantación.
  'qbola', 'qbolá', 'qb0la', 'admin', 'root', 'system', 'support', 'soporte',
  'help', 'ayuda', 'staff', 'mod', 'moderador', 'official', 'oficial',
  'verified', 'verificado', 'settings', 'ajustes', 'security', 'seguridad',
  'me', 'you', 'null', 'undefined', 'none', 'true', 'false', 'qbl', 'qbl1',
  // Bloqueados.
  'scam', 'phishing', 'estafa', 'porno', 'xxx', 'nazi', 'hitler', 'cocaina',
  'droga',
};

/// Normaliza lo que escribe el usuario: quita `@` iniciales, recorta y baja a
/// minúsculas (igual que el servidor sobre entradas ASCII).
String normalizeUsername(String input) {
  final String withoutAt = input.trim().replaceFirst(RegExp(r'^@+'), '');
  return withoutAt.trim().toLowerCase();
}

/// Valida un username **ya normalizado**; `null` si es aceptable.
UsernamePolicyError? usernamePolicyError(String normalized) {
  if (normalized.isEmpty) {
    return UsernamePolicyError.empty;
  }
  if (normalized.length < kUsernameMinLength) {
    return UsernamePolicyError.tooShort;
  }
  if (normalized.length > kUsernameMaxLength) {
    return UsernamePolicyError.tooLong;
  }
  if (!_kUsernamePattern.hasMatch(normalized) ||
      normalized.contains('__')) {
    return UsernamePolicyError.invalidCharacters;
  }
  if (!_kUsernameHasLetter.hasMatch(normalized)) {
    return UsernamePolicyError.digitsOnly;
  }
  if (kReservedUsernames.contains(normalized)) {
    return UsernamePolicyError.reserved;
  }
  return null;
}

/// `true` si [normalized] es un username aceptable.
bool isValidUsername(String normalized) =>
    usernamePolicyError(normalized) == null;
