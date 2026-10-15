// Cola de tareas asíncronas serializada **por clave** (C4).
//
// Garantiza que las tareas de una misma clave se ejecuten en el orden en que se
// encolaron, sin bloquear a otras claves. En la señalización de llamadas la
// clave es el `callId`: así el orden de envío coincide con el de `seq`, aunque
// los ICE se generen en callbacks concurrentes (bug hallado en dispositivo:
// la oferta, con `seq` menor, llegaba después que ICEs con `seq` mayor y el
// guard anti-replay la descartaba).
//
// No conoce el transporte ni el protocolo: es Dart puro y testeable.
//
// El parámetro de inyección es público (`onError`) y el campo privado; el lint
// `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals

/// Ejecuta tareas asíncronas en orden estricto **dentro de cada clave**.
final class KeyedTaskQueue {
  KeyedTaskQueue({void Function(Object error)? onError}) : _onError = onError;

  /// Notificado cuando una tarea falla (la cola sigue funcionando).
  final void Function(Object error)? _onError;

  /// Último eslabón de la cadena por clave.
  final Map<String, Future<void>> _tails = <String, Future<void>>{};

  /// Encola [task] bajo [key]: se ejecuta cuando termina la anterior de esa
  /// clave. Devuelve un `Future` que completa al terminar [task] (nunca falla:
  /// los errores se reportan por [onError]).
  Future<void> add(String key, Future<void> Function() task) {
    final Future<void> previous = _tails[key] ?? Future<void>.value();
    final Future<void> next = previous
        // Un fallo anterior no debe impedir que se ejecute la siguiente tarea.
        .catchError((Object _) {})
        .then((_) => task())
        .catchError((Object error) => _onError?.call(error));
    _tails[key] = next;
    return next;
  }

  /// Olvida la cola de [key] (p. ej. al terminar la llamada). Las tareas ya
  /// encoladas siguen ejecutándose.
  void remove(String key) {
    _tails.remove(key);
  }

  /// Olvida todas las colas.
  void clear() {
    _tails.clear();
  }
}
