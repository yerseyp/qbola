/// Acciones de la **notificación de llamada** que la app ejecuta de verdad.
///
/// La notificación entrante trae los botones Aceptar/Rechazar. Al pulsarlos, la
/// acción debe llegar al controlador de llamadas y **no** depender de que una
/// pantalla esté montada (ver FASE 2 de `docs/p2-6-llamadas-voz.md`).
///
/// `accept` responde la llamada entrante; `reject` la rechaza. Son estados y
/// efectos distintos de "colgar" una llamada ya conectada, que se ejecuta desde
/// el aviso persistente de [CallService] por el canal nativo.
enum CallNotificationAction { accept, reject }

/// Identificador de la acción **Aceptar** de la notificación de llamada.
const String kCallAcceptActionId = 'qbola_call_accept';

/// Identificador de la acción **Rechazar** de la notificación de llamada.
const String kCallRejectActionId = 'qbola_call_reject';

/// Traduce el identificador devuelto por la notificación a su acción.
///
/// Devuelve `null` para cualquier otro id (pulsación del cuerpo de la
/// notificación, acciones de otros avisos), que no debe ejecutar nada.
CallNotificationAction? callNotificationActionFromId(String? id) => switch (id) {
  kCallAcceptActionId => CallNotificationAction.accept,
  kCallRejectActionId => CallNotificationAction.reject,
  _ => null,
};

/// Ventana de validez de una acción pulsada en la notificación.
///
/// Una notificación **antigua** (el aviso entrante caduca a los 60 s) no debe
/// controlar una sesión nueva: si la acción llega más tarde que este margen, se
/// descarta y no se aplica a la llamada siguiente.
const Duration kCallActionFreshness = Duration(seconds: 45);

/// Enrutador de acciones de la notificación de llamada.
///
/// Es la **única vía** por la que una pulsación de Aceptar/Rechazar llega al
/// controlador de llamadas. Resuelve los tres escenarios de proceso:
///
/// - **App en primer plano o en segundo plano con el proceso vivo:** el plugin
///   entrega la respuesta a Dart y [submit] la reenvía al controlador.
/// - **Proceso terminado por Android:** al arrancar se recupera la acción de
///   lanzamiento y se guarda como *pendiente*; cuando el shell monta el
///   controlador, [attachHandler] la consume.
/// - **Acción que llega antes de que exista el controlador:** queda pendiente.
///
/// La lógica es pura y con reloj inyectable para poder probarse sin plataforma.
final class CallActionRouter {
  CallActionRouter({
    this.freshness = kCallActionFreshness,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  /// Margen de validez de una acción pendiente.
  final Duration freshness;

  final DateTime Function() _now;

  void Function(CallNotificationAction action)? _handler;
  CallNotificationAction? _pending;
  DateTime? _pendingAt;

  /// Registra (o retira con `null`) el manejador que ejecuta la acción.
  ///
  /// Al registrar uno y haber una acción **fresca** en espera, se ejecuta de
  /// inmediato: cubre el arranque en frío desde la notificación.
  void attachHandler(void Function(CallNotificationAction action)? handler) {
    _handler = handler;
    if (handler == null) {
      return;
    }
    final CallNotificationAction? pending = takePending();
    if (pending != null) {
      handler(pending);
    }
  }

  /// Recibe una acción pulsada en la notificación.
  ///
  /// Si ya hay manejador, se ejecuta **una sola vez**; si no, queda pendiente
  /// hasta que el controlador esté disponible.
  void submit(CallNotificationAction action) {
    final void Function(CallNotificationAction action)? handler = _handler;
    if (handler == null) {
      _pending = action;
      _pendingAt = _now();
      return;
    }
    _clearPending();
    handler(action);
  }

  /// Consume la acción pendiente si sigue siendo fresca; si no, la descarta.
  CallNotificationAction? takePending() {
    final CallNotificationAction? action = _pending;
    final DateTime? at = _pendingAt;
    _clearPending();
    if (action == null || at == null) {
      return null;
    }
    if (_now().difference(at) > freshness) {
      return null; // Notificación antigua: no controla una sesión nueva.
    }
    return action;
  }

  /// `true` si hay una acción pendiente (aún sin manejador o sin consumir).
  bool get hasPending => _pending != null;

  void _clearPending() {
    _pending = null;
    _pendingAt = null;
  }
}
