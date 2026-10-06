/// Puerto de almacenamiento local transaccional.
///
/// Implementación prevista: SQLite cifrado con SQLCipher (D7, aprobada).
/// P0 no incluye ninguna implementación real.
abstract class LocalStore {
  /// Inicializa el almacén (abre la base de datos, aplica migraciones).
  Future<void> initialize();

  /// Ejecuta [action] dentro de una transacción atómica.
  Future<T> runInTransaction<T>(Future<T> Function() action);

  /// Cierra el almacén de forma ordenada.
  Future<void> close();
}
