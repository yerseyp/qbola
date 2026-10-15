/// Máquina de estados de una llamada 1:1 (C2).
///
/// Dart puro: sin Flutter, sin WebRTC, sin Supabase. Es la **única fuente de
/// verdad** de en qué estado está una llamada y qué transiciones son válidas.
/// La UI y el transporte **no** fijan el estado directamente: emiten eventos.
library;

/// Estado de una llamada.
///
/// `incoming` **no** es un estado: una llamada entrante nace en [ringing]. El
/// diagrama de diseño agrupa "incoming" como rama, no como estado.
enum CallState {
  /// Sin llamada.
  idle,

  /// Llamada saliente sonando en el otro lado (aún sin respuesta).
  outgoing,

  /// Llamada entrante sonando aquí (esperando aceptar/rechazar).
  ringing,

  /// Negociación ICE/DTLS (una vez aceptada por ambos).
  connecting,

  /// En curso: media fluyendo.
  connected,

  /// Cierre en curso (teardown).
  ending,

  /// Terminada normalmente.
  ended,

  /// Terminada por rechazo.
  rejected,

  /// El destinatario estaba en otra llamada.
  busy,

  /// Terminada por fallo de media/negociación.
  failed,

  /// Terminada por falta de respuesta.
  timeout,
}

/// Evento que puede disparar una transición.
enum CallEvent {
  /// El usuario inicia una llamada (saliente).
  startOutgoing,

  /// Llega una `ring`/`offer` entrante.
  incomingOffer,

  /// El usuario acepta la llamada entrante.
  accept,

  /// El usuario rechaza la llamada entrante.
  reject,

  /// El par remoto respondió (recibimos `answer`).
  remoteAccept,

  /// El par remoto rechazó (recibimos `hangup` con motivo de rechazo).
  remoteReject,

  /// El par remoto está ocupado (recibimos `busy`).
  remoteBusy,

  /// ICE conectó.
  ///
  /// **No** es `connected` (C3): confirma que ICE/DTLS están listos, pero la
  /// llamada solo se da por establecida con [mediaConnected] (RTP de audio
  /// entrante). Evita falsos positivos en NAT/móvil.
  iceConnected,

  /// La media está lista: RTP de audio entrante confirmado (criterio real de
  /// `connected`).
  mediaConnected,

  /// El usuario local cuelga/cancela.
  hangup,

  /// Cancela el intento saliente propio al **perder** el desempate de llamadas
  /// cruzadas (*glare*, C17), para adoptar la llamada entrante del ganador.
  /// No hay media todavía: `outgoing → idle`.
  abortOutgoing,

  /// El par remoto colgó.
  remoteHangup,

  /// Nadie respondió a tiempo.
  timeout,

  /// Fallo de media/negociación.
  error,

  /// El teardown terminó (evento interno).
  finish,

  /// Vuelve a [CallState.idle] desde un estado terminal (evento interno).
  reset,
}

/// Resultado de intentar una transición.
enum CallTransitionResult {
  /// La transición era válida y se aplicó.
  applied,

  /// La transición no es válida desde el estado actual: **se rechaza**.
  rejected,
}

/// Utilidades de clasificación de estados.
extension CallStateX on CallState {
  /// Estado final: la llamada ya terminó (por cualquier motivo).
  bool get isTerminal =>
      this == CallState.ended ||
      this == CallState.rejected ||
      this == CallState.busy ||
      this == CallState.failed ||
      this == CallState.timeout;

  /// Hay una llamada viva (no [idle] y no terminal).
  bool get isActive => this != CallState.idle && !isTerminal;
}

/// Máquina de estados de una llamada.
///
/// Todas las transiciones se aplican con [fire]. Una transición no declarada
/// para el estado actual se **rechaza** ([CallTransitionResult.rejected]) sin
/// cambiar el estado ni lanzar excepción.
final class CallStateMachine {
  CallStateMachine([CallState initial = CallState.idle]) : _state = initial;

  CallState _state;

  /// Estado actual.
  CallState get state => _state;

  /// Aplica [event] si la transición es válida; si no, la rechaza.
  CallTransitionResult fire(CallEvent event) {
    final CallState? next = _table[_state]?[event];
    if (next == null) {
      return CallTransitionResult.rejected;
    }
    _state = next;
    return CallTransitionResult.applied;
  }

  /// Tabla de transiciones válidas. Todo lo que no esté aquí se rechaza.
  ///
  /// Interpretaciones de diseño (C2):
  /// - Una llamada entrante nace en [CallState.ringing] (no hay estado
  ///   `incoming`).
  /// - [CallState.rejected] cubre el rechazo local (desde `ringing`) y el
  ///   rechazo remoto (desde `outgoing`).
  /// - Cualquier `hangup`/`remoteHangup` con la llamada viva pasa por
  ///   [CallState.ending] y luego [CallState.ended] (`finish`).
  /// - Los estados terminales solo admiten [CallEvent.reset] → [CallState.idle].
  static const Map<CallState, Map<CallEvent, CallState>> _table =
      <CallState, Map<CallEvent, CallState>>{
        CallState.idle: <CallEvent, CallState>{
          CallEvent.startOutgoing: CallState.outgoing,
          CallEvent.incomingOffer: CallState.ringing,
        },
        CallState.outgoing: <CallEvent, CallState>{
          CallEvent.remoteAccept: CallState.connecting,
          CallEvent.remoteReject: CallState.rejected,
          CallEvent.remoteBusy: CallState.busy,
          CallEvent.hangup: CallState.ending,
          CallEvent.abortOutgoing: CallState.idle,
          CallEvent.remoteHangup: CallState.ending,
          CallEvent.timeout: CallState.timeout,
          CallEvent.error: CallState.failed,
        },
        CallState.ringing: <CallEvent, CallState>{
          CallEvent.accept: CallState.connecting,
          CallEvent.reject: CallState.rejected,
          CallEvent.hangup: CallState.ending,
          CallEvent.remoteHangup: CallState.ending,
          CallEvent.timeout: CallState.timeout,
          CallEvent.error: CallState.failed,
        },
        CallState.connecting: <CallEvent, CallState>{
          // ICE conectado NO basta: se permanece negociando hasta tener media.
          CallEvent.iceConnected: CallState.connecting,
          CallEvent.mediaConnected: CallState.connected,
          CallEvent.hangup: CallState.ending,
          CallEvent.remoteHangup: CallState.ending,
          CallEvent.timeout: CallState.timeout,
          CallEvent.error: CallState.failed,
        },
        CallState.connected: <CallEvent, CallState>{
          CallEvent.hangup: CallState.ending,
          CallEvent.remoteHangup: CallState.ending,
          CallEvent.error: CallState.failed,
        },
        CallState.ending: <CallEvent, CallState>{
          CallEvent.finish: CallState.ended,
        },
        CallState.ended: <CallEvent, CallState>{CallEvent.reset: CallState.idle},
        CallState.rejected: <CallEvent, CallState>{
          CallEvent.reset: CallState.idle,
        },
        CallState.busy: <CallEvent, CallState>{CallEvent.reset: CallState.idle},
        CallState.failed: <CallEvent, CallState>{CallEvent.reset: CallState.idle},
        CallState.timeout: <CallEvent, CallState>{
          CallEvent.reset: CallState.idle,
        },
      };
}
