/// Severidad de un error: determina si el sistema puede reintentar o no.
enum ErrorSeverity {
  /// El error puede resolverse reintentando o esperando mejores condiciones.
  recoverable,

  /// El error es irrecuperable para la operación concreta.
  permanent,
}

/// Base de todos los errores del núcleo.
///
/// Es parte del vocabulario compartido entre dominio e infraestructura.
abstract class AppError {
  const AppError(this.message);

  /// Descripción legible del error (sin datos sensibles).
  final String message;

  /// Indica si el error es recuperable.
  ErrorSeverity get severity;

  @override
  String toString() => '$runtimeType: $message';
}
