/// Cronómetro del **arranque en frío** y de la carga de la lista de
/// conversaciones (PE7).
///
/// Está **apagado** salvo que se compile con
/// `--dart-define=QBOLA_STARTUP_TRACE=true`: en producción no cuesta nada (el
/// `enabled` es constante y el compilador elimina las llamadas) ni ensucia el
/// log. Con el flag, cada hito sale por logcat como
/// `[QBOLA-START] <ms acumulados>  <etiqueta>`.
///
/// Vive en `core` (Dart puro) para que también lo pueda usar `infra` sin
/// invertir las dependencias (app → infra).
abstract final class StartupTrace {
  /// `true` solo en los builds de medición.
  static const bool enabled = bool.fromEnvironment('QBOLA_STARTUP_TRACE');

  /// Arranca en la **primera** marca (lo primero que hace `main`), así que los
  /// tiempos son «desde que el Dart empezó a correr», no desde el proceso.
  static final Stopwatch _watch = Stopwatch()..start();

  /// Tiempo acumulado desde la primera marca.
  static int get elapsedMs => _watch.elapsedMilliseconds;

  /// Anota un hito con el tiempo acumulado.
  static void mark(String label) {
    if (!enabled) {
      return;
    }
    // `print` (no `debugPrint`): este está *throttled* y mete pausas reales al
    // medir. Al ser un build de medición, se asume el coste del log.
    // ignore: avoid_print
    print('[QBOLA-START] ${elapsedMs.toString().padLeft(6)} ms  $label');
  }

  /// Ejecuta [body] midiéndolo y lo anota como `<etiqueta>: X ms`.
  static Future<T> measure<T>(String label, Future<T> Function() body) async {
    if (!enabled) {
      return body();
    }
    final Stopwatch watch = Stopwatch()..start();
    final T result = await body();
    // ignore: avoid_print
    print(
      '[QBOLA-START] ${elapsedMs.toString().padLeft(6)} ms  '
      '$label: ${watch.elapsedMilliseconds} ms',
    );
    return result;
  }
}
