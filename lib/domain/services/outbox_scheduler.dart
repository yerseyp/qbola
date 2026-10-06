/// Planificador de la cola de salida.
///
/// Esqueleto de contrato: la implementación llegará en P3. La idempotencia es
/// obligatoria: reintentar el envío de un mensaje no debe duplicarlo.
abstract class OutboxScheduler {
  /// Arranca el ciclo de reintentos.
  Future<void> start();

  /// Detiene el ciclo de reintentos.
  Future<void> stop();

  /// Ejecuta un tick: selecciona entradas elegibles y las intenta enviar.
  Future<void> tick();
}
