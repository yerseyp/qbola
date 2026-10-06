/// Nivel de log.
enum LogLevel { debug, info, warning, error }

/// Registro de eventos del sistema.
///
/// El núcleo depende de esta abstracción, no de una implementación concreta.
/// Nunca debe registrarse información sensible (claves, contenido de mensajes).
abstract class Logger {
  void debug(String message);

  void info(String message);

  void warning(String message);

  void error(String message, {Object? cause});
}

/// Implementación que descarta todo. Útil por defecto y en tests.
final class NoopLogger implements Logger {
  const NoopLogger();

  @override
  void debug(String message) {}

  @override
  void info(String message) {}

  @override
  void warning(String message) {}

  @override
  void error(String message, {Object? cause}) {}
}
