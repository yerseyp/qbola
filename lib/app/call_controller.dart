// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:qbola/app/network_monitor.dart';
import 'package:qbola/app/settings_controller.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/core/logging/startup_trace.dart';
import 'package:qbola/domain/call/call_connectivity.dart';
import 'package:qbola/domain/call/call_glare.dart';
import 'package:qbola/domain/call/call_media_metrics.dart';
import 'package:qbola/domain/call/call_notification_action.dart';
import 'package:qbola/domain/call/call_state_machine.dart';
import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/models/call_log.dart';
import 'package:qbola/domain/models/call_signal.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/infra/call/call_foreground.dart';
import 'package:qbola/infra/call/call_signal_sealer.dart';
import 'package:qbola/infra/call/call_signaling.dart';
import 'package:qbola/infra/call/call_tone.dart';
import 'package:qbola/infra/call/ice_config.dart';
import 'package:qbola/infra/call/ice_connectivity_monitor.dart';
import 'package:qbola/infra/call/opus_sdp.dart';
import 'package:qbola/infra/call/turn_credentials.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

export 'package:qbola/domain/call/call_connectivity.dart';
export 'package:qbola/domain/call/call_state_machine.dart';

/// Perfil de audio de una llamada de voz: micrófono **y** altavoz a la vez
/// (`playAndRecord`) en modo **voz** (`voiceChat`). Es lo que activa la
/// **cancelación de eco** y la supresión de ruido del sistema.
final AudioSessionConfiguration kVoiceCallAudio = AudioSessionConfiguration(
  avAudioSessionCategory: AVAudioSessionCategory.playAndRecord,
  avAudioSessionCategoryOptions:
      AVAudioSessionCategoryOptions.allowBluetooth |
      AVAudioSessionCategoryOptions.defaultToSpeaker,
  avAudioSessionMode: AVAudioSessionMode.voiceChat,
  androidAudioAttributes: AndroidAudioAttributes(
    contentType: AndroidAudioContentType.speech,
    usage: AndroidAudioUsage.voiceCommunication,
  ),
  androidAudioFocusGainType: AndroidAudioFocusGainType.gain,
  androidWillPauseWhenDucked: false,
);

/// Cada cuánto se **retransmite la `offer`** mientras la llamada suena (C8.4).
///
/// El canal Broadcast **no se persiste**: si el receptor estaba cerrado, la
/// `offer` inicial se pierde y, al despertar (push), no tiene SDP con el que
/// responder. Reenviarla periódicamente permite que la reciba al incorporarse.
const Duration kCallOfferResendInterval = Duration(seconds: 2);

/// Controla una llamada de voz 1:1: señalización, media y estado para la UI.
///
/// El estado **no** se fija directamente: se emiten [CallEvent] a
/// [CallStateMachine]. Solo las transiciones declaradas son válidas; las demás
/// se rechazan. Solo audio: el vídeo es Fase 8.
final class CallController extends ChangeNotifier {
  CallController({
    required CallSignaling signaling,
    required CryptoProvider crypto,
    NetworkMonitor? networkMonitor,
    TurnCredentialsSource? turnCredentials,
    CallForeground? foreground,
    String Function()? ringtoneAsset,
    Clock clock = const SystemClock(),
    Future<void> Function(Contact contact, String callId)? onOutgoingCall,
    Future<void> Function(CallLogEntry entry)? onCallLog,
  }) : _signaling = signaling,
       _crypto = crypto,
       _network = networkMonitor,
       _turn = turnCredentials,
       _foreground = foreground ?? CallForeground.none,
       _ringtoneAsset = ringtoneAsset ?? _defaultRingtoneAsset,
       _onOutgoingCall = onOutgoingCall,
       _onCallLog = onCallLog,
       _clock = clock;

  /// Tono de llamada por defecto si nadie inyecta el del usuario.
  static String _defaultRingtoneAsset() => CallRingtone.clasico.asset;

  final CallSignaling _signaling;
  final CryptoProvider _crypto;

  /// Monitor de red para **medir** los datos de la llamada (media P2P). Opcional.
  final NetworkMonitor? _network;

  /// Opcional (C8.2): al iniciar una llamada saliente deposita el sobre de
  /// despertar `kind='call'`, para que el destinatario se entere con la app
  /// cerrada. Sin él, la llamada solo se señaliza por Broadcast.
  final Future<void> Function(Contact contact, String callId)? _onOutgoingCall;

  /// Recibe una [CallLogEntry] al terminar cada llamada (registro local).
  final Future<void> Function(CallLogEntry entry)? _onCallLog;

  /// Credenciales TURN temporales (Fase 7.1). `null` = solo STUN.
  final TurnCredentialsSource? _turn;

  /// Devuelve el asset del tono de llamada elegido por el usuario.
  final String Function() _ringtoneAsset;

  /// Servicio en primer plano de la llamada (C7.3). No-op sin soporte.
  final CallForeground _foreground;

  /// `true` mientras el servicio en primer plano muestra la notificación.
  bool _foregroundShown = false;

  final Clock _clock;

  /// Máquina de estados (C2): única fuente de verdad del estado de la llamada.
  final CallStateMachine _machine = CallStateMachine();

  final StreamController<Contact> _ringing =
      StreamController<Contact>.broadcast();

  StreamSubscription<IncomingCallSignal>? _signalSub;
  StreamSubscription<IceConnectivityEvent>? _connectivitySub;

  /// Acciones de la notificación de llamada (C7.3).
  StreamSubscription<String>? _foregroundSub;
  Timer? _ticker;
  Timer? _timeoutTimer;
  Timer? _disconnectTimer;

  /// Retransmisión periódica de la `offer` mientras suena (C8.4).
  Timer? _offerResendTimer;

  /// SDP local de la `offer` en curso (lo que se retransmite en C8.4).
  String? _localOfferSdp;

  /// Candidatos ICE locales ya enviados en la llamada en curso (C8.4): se
  /// **reenvían** junto a la `offer` retransmitida, porque quien despierta
  /// tarde (app cerrada) no los recibió la primera vez.
  final List<CallSignal> _localIceSignals = <CallSignal>[];

  /// Momento del último envío del **lote** de candidatos ICE (C8.4/ahorro).
  ///
  /// Sirve para no reenviar candidatos que el par ya debería tener: al detectar
  /// progreso del par solo se reenvían si el último lote es "viejo".
  DateTime? _lastIceBatchAt;

  /// `true` cuando hay **evidencia de progreso del par** en esta llamada: llegó
  /// una señal del **mismo `callId`** que demuestra que recibió nuestra
  /// `offer` y está avanzando (`answer` o un candidato ICE suyo).
  ///
  /// Con esa evidencia se **detienen** las retransmisiones (ahorro de datos).
  bool _peerProgress = false;

  /// `true` cuando el usuario pulsó **Aceptar** sin tener aún el SDP (C8.4): la
  /// llamada llegó por despertar (push) y el `offer` se retransmite. En cuanto
  /// llegue, la aceptación se completa sola (ya no se queda en "no hace nada").
  bool _acceptPending = false;

  /// Acción pulsada en la **notificación de llamada** cuando todavía no hay
  /// llamada (arranque en frío, FASE 2). Se aplica en cuanto la llamada suena y
  /// caduca con [_pendingNotificationTimer] para que una notificación antigua no
  /// controle una sesión nueva.
  CallNotificationAction? _pendingNotificationAction;
  Timer? _pendingNotificationTimer;

  /// Fase de timeout activa (señalización/ring/ICE/media), separadas (C3).
  CallTimeoutKind _timeoutPhase = CallTimeoutKind.none;

  /// `true` cuando ICE ya conectó dentro de `connecting` (arranca el timeout de media).
  bool _iceReached = false;

  /// Monitor de conectividad (C3): ICE + media + candidate pair.
  IceConnectivityMonitor? _monitor;

  /// Métricas **reales** de la llamada en curso (bitrate, pérdida, jitter, RTT)
  /// para el indicador de red. `null` cuando no hay llamada o aún no hay media.
  final ValueNotifier<CallMediaMetrics?> mediaMetrics =
      ValueNotifier<CallMediaMetrics?>(null);

  /// Candidatos ICE remotos (C4): retiene los que llegan antes de aplicar el
  /// SDP remoto (p. ej. mientras el receptor suena) y los vacía después.
  final IceCandidateBuffer _candidateBuffer = IceCandidateBuffer();

  /// Fingerprints DTLS **efectivos** (C4): el que WebRTC realmente usa.
  String? _localFingerprint;
  String? _remoteFingerprint;
  bool? _remoteFingerprintMatches;

  /// Tono de llamada (ringback/ringtone) mientras suena.
  final CallTone _tone = CallTone();

  AudioSession? _audioSession;

  RTCPeerConnection? _pc;
  MediaStream? _localStream;

  Contact? _peer;
  String? _callId;
  CallSignal? _pendingOffer;
  bool _muted = false;
  bool _speaker = false;

  /// `true` mientras **nosotros** pusimos la llamada en espera (pausa).
  bool _held = false;

  /// `true` mientras el **par** puso la llamada en espera.
  bool _peerHeld = false;

  DateTime? _connectedAt;
  Duration _elapsed = Duration.zero;

  /// Sentido de la llamada en curso (para el registro). Se fija al arrancar.
  bool _outgoing = false;

  /// `true` si la llamada en curso llegó a estar conectada (media establecida).
  bool _wasConnected = false;

  /// Duración hablada de la llamada en curso, capturada antes del teardown.
  Duration _lastDuration = Duration.zero;

  /// Llamadas entrantes (para que el shell muestre la pantalla de llamada).
  Stream<Contact> get ringing => _ringing.stream;

  CallState get state => _machine.state;
  Contact? get peer => _peer;
  bool get muted => _muted;
  bool get speaker => _speaker;

  /// `true` mientras nosotros tenemos la llamada **en espera** (pausa).
  bool get held => _held;

  /// `true` mientras el par tiene la llamada **en espera**.
  bool get peerHeld => _peerHeld;

  /// `true` si la llamada está en espera por cualquiera de los dos lados.
  bool get onHold => _held || _peerHeld;

  Duration get elapsed => _elapsed;

  /// `true` si el usuario ya aceptó pero el SDP aún no llegó (C8.4): la UI puede
  /// mostrar "Conectando…" en lugar de "Llamada entrante".
  bool get acceptPending => _acceptPending;

  /// Informe de conectividad de la llamada (tipo de par, RTT, media). Sin IPs.
  IceConnectivityReport? get connectivity => _monitor?.report;

  /// Diagnóstico DTLS para C4: fingerprints **efectivos** y su coincidencia con
  /// el declarado (autenticado). No expone SDP ni IPs.
  ({String? local, String? remote, bool? matches})? get dtlsDiagnostics {
    if (_localFingerprint == null &&
        _remoteFingerprint == null &&
        _remoteFingerprintMatches == null) {
      return null;
    }
    return (
      local: _localFingerprint,
      remote: _remoteFingerprint,
      matches: _remoteFingerprintMatches,
    );
  }

  /// Hay una llamada viva (no `idle` ni terminal). Gate 5: solo una a la vez.
  bool get hasCall => _machine.state.isActive;

  /// Arranca la señalización y escucha llamadas entrantes.
  Future<void> start() async {
    // FASE 2 · Se atiende **primero** la acción Aceptar/Rechazar que llegó con el
    // Intent de la activity (arranque en frío). No puede esperar a la
    // señalización: `_signaling.start()` puede tardar segundos en conseguir el
    // token y suscribir los canales, y eso retrasaba el descolgado. Si la llamada
    // aún no está, la intención queda armada y se aplica al sonar.
    _foregroundSub = _foreground.actions.listen(_onForegroundAction);
    final String? pending = await _foreground.takePendingAction();
    if (pending != null) {
      _onForegroundAction(pending);
    }
    await _signaling.start();
    _signalSub = _signaling.incoming.listen(_onSignal);
    // Re-suscribe si se agregó un contacto con la app abierta.
    unawaited(_signaling.refreshContacts());
  }

  /// Acción pulsada en la **notificación de llamada** (C7.3 / FASE 2).
  ///
  /// `mute`/`hold`/`end` vienen del aviso persistente de la llamada en curso;
  /// `accept`/`reject` del aviso de llamada entrante (Aceptar/Rechazar).
  void _onForegroundAction(String action) {
    switch (action) {
      case 'mute':
        unawaited(toggleMute());
      case 'hold':
        unawaited(toggleHold());
      case 'end':
        unawaited(hangup());
      case 'accept':
        unawaited(acceptFromNotification());
      case 'reject':
        unawaited(rejectFromNotification());
    }
  }

  /// Re-suscribe los canales de llamada de contactos nuevos (bug C18): si se
  /// empareja un contacto con la app abierta, sin esto su canal no existía y ni
  /// se podía llamar (la `offer` no salía) ni recibir hasta reiniciar.
  Future<void> refreshContacts() => _signaling.refreshContacts();

  // ---------------------------------------------------------------------------
  // Acciones de la UI
  // ---------------------------------------------------------------------------

  /// Llama a [contact] (saliente).
  Future<void> call(Contact contact) async {
    if (hasCall) {
      return;
    }
    StartupTrace.mark('call: pulsada');
    // Normaliza un estado terminal previo antes de arrancar. Si la pantalla de
    // la llamada anterior no llegó a resetear (su timer de 2 s no se ejecutó),
    // la máquina queda en `ended` y `startOutgoing` no aplicaría: la nueva
    // llamada nacería muerta y su propia CallScreen la desharía a los 2 s.
    reset();
    // Asegura el canal del contacto antes de enviar la oferta: si es nuevo
    // (emparejado con la app abierta) aún no estaba suscrito y la señal no
    // salía (bug C18).
    await _signaling.refreshContacts();
    _peer = contact;
    _callId = _newCallId();
    _pendingOffer = null;
    _outgoing = true;
    _wasConnected = false;
    _lastDuration = Duration.zero;
    _transition(CallEvent.startOutgoing); // idle → outgoing
    // C8.2: avisa al destinatario con un sobre `kind='call'` para que despierte
    // aunque tenga la app cerrada. **Siempre** se envía: puede omitirse solo con
    // la garantía de que el receptor recibirá la `offer` por Broadcast, y hoy no
    // existe (que el contacto figure «en línea» no prueba que su canal esté
    // suscrito; que el nuestro esté listo no dice nada del suyo). Se conserva.
    final String wakeCallId = _callId!;
    unawaited(() async {
      try {
        await _onOutgoingCall?.call(contact, wakeCallId);
      } catch (error) {
        debugPrint('[QBOLA-CALL] aviso de llamada falló: $error');
      }
    }());
    try {
      await _openPeer(contact);
      final RTCSessionDescription offer = _withLocalAudioTuning(
        await _pc!.createOffer(),
      );
      await _pc!.setLocalDescription(offer);
      await _captureLocalFingerprint();
      // C8.4: se guarda el SDP local para poder **retransmitirlo** mientras
      // suena, por si el receptor estaba cerrado y se incorpora al despertar.
      _localOfferSdp = offer.sdp;
      await _send(contact, CallSignalType.offer, sdp: _localOfferSdp);
      StartupTrace.mark('call: oferta enviada');
      _startOfferResend();
      // Permanece en `outgoing` hasta recibir la `answer` (remoteAccept).
    } catch (error) {
      debugPrint('[QBOLA-CALL] fallo al iniciar: $error');
      await _fail();
    }
  }

  /// Acepta la llamada entrante.
  ///
  /// Si la llamada llegó **por despertar** (push) todavía no hay SDP: en ese
  /// caso se marca [acceptPending] y se espera a la re-oferta del llamante
  /// (C8.4), que completa la aceptación sola ([_completeAccept]).
  Future<void> accept() async {
    final Contact? contact = _peer;
    if (_machine.state != CallState.ringing || contact == null) {
      return;
    }
    final CallSignal? offer = _pendingOffer;
    if (offer == null) {
      // Sin SDP todavía (despertar por push): se espera la re-oferta.
      _acceptPending = true;
      debugPrint('[QBOLA-CALL] aceptar sin SDP: esperando re-oferta');
      notifyListeners();
      return;
    }
    await _completeAccept(contact, offer);
  }

  /// Completa la aceptación con el SDP del llamante ya recibido (C8.4).
  ///
  /// El paso a `connecting` es **inmediato** (deja de sonar y la pantalla pasa a
  /// «Conectando…»); **no** espera a la negociación de media, que incluye la
  /// credencial TURN (red, hasta 2 s), `getUserMedia` y el SDP. Antes esa
  /// transición ocurría al final, así que el usuario veía «Llamada entrante»
  /// durante toda la espera aunque ya hubiera descolgado.
  Future<void> _completeAccept(Contact contact, CallSignal offer) async {
    if (_machine.state != CallState.ringing) {
      return;
    }
    _transition(CallEvent.accept); // ringing → connecting (ya mismo)
    try {
      await _openPeer(contact);
      await _pc!.setRemoteDescription(
        RTCSessionDescription(offer.sdp, 'offer'),
      );
      _candidateBuffer.markRemoteReady(); // Ya se pueden aplicar candidatos.
      await _captureRemoteFingerprint(offer.sdp ?? '');
      final RTCSessionDescription answer = _withLocalAudioTuning(
        await _pc!.createAnswer(),
      );
      await _pc!.setLocalDescription(answer);
      await _captureLocalFingerprint();
      _acceptPending = false;
      await _send(contact, CallSignalType.answer, sdp: answer.sdp);
      // Candidatos llegados mientras sonaba: ahora sí se aplican (C4).
      await _flushIce();
    } catch (error) {
      debugPrint('[QBOLA-CALL] fallo al aceptar: $error');
      await _fail();
    }
  }

  /// Aplica los ajustes locales de audio de Opus al SDP (Etapas 3 y 4).
  ///
  /// `ptime` (si [kOpusPtimeMs] > 0) y tope de bitrate (si
  /// [kOpusMaxAverageBitrateBps] > 0). Con ambos en 0 devuelve el SDP **sin
  /// cambios**. Si se reescribe, se registra para poder auditar el SDP negociado.
  RTCSessionDescription _withLocalAudioTuning(RTCSessionDescription local) {
    final String? sdp = local.sdp;
    if (sdp == null ||
        (kOpusPtimeMs <= 0 && kOpusMaxAverageBitrateBps <= 0)) {
      return local;
    }
    String munged = sdp;
    if (kOpusPtimeMs > 0) {
      munged = applyOpusPtime(
        munged,
        ptimeMs: kOpusPtimeMs,
        maxPtimeMs: kOpusMaxPtimeMs,
      );
    }
    if (kOpusMaxAverageBitrateBps > 0) {
      munged = applyOpusBitrate(
        munged,
        maxAverageBitrateBps: kOpusMaxAverageBitrateBps,
      );
    }
    if (munged == sdp) {
      _diag('ajustes de audio: no se encontró Opus en el SDP (sin cambios)');
      return local;
    }
    _diag('SDP local con ${_audioTuningSummary()}');
    return RTCSessionDescription(munged, local.type);
  }

  /// Resumen legible de los ajustes de audio activos (para el log de auditoría).
  String _audioTuningSummary() {
    final List<String> parts = <String>[
      if (kOpusPtimeMs > 0)
        'ptime=${kOpusPtimeMs}ms maxptime=${kOpusMaxPtimeMs}ms',
      if (kOpusMaxAverageBitrateBps > 0)
        'maxaveragebitrate=${kOpusMaxAverageBitrateBps}bps',
    ];
    return parts.join(' ');
  }

  /// Arranca la retransmisión periódica de la `offer` (C8.4, saliente).
  ///
  /// Se reenvía la `offer` para que quien despierta con la app cerrada la
  /// reciba. Los **candidatos ICE** viajan solo en el **primer** reenvío (y, si
  /// el par tarda, al detectar su progreso): no se repiten cada ciclo, que era
  /// gasto de datos puro. En cuanto hay **progreso del par** (recibió la oferta
  /// y avanza), se detiene todo reenvío.
  void _startOfferResend() {
    _offerResendTimer?.cancel();
    int tick = 0;
    _offerResendTimer = Timer.periodic(kCallOfferResendInterval, (Timer _) {
      final Contact? peer = _peer;
      final String? sdp = _localOfferSdp;
      if (_machine.state != CallState.outgoing || peer == null || sdp == null) {
        _stopOfferResend();
        return;
      }
      // El par ya demostró que recibió la oferta y está avanzando: no hay nada
      // que retransmitir.
      if (_peerProgress) {
        _stopOfferResend();
        return;
      }
      tick++;
      unawaited(_send(peer, CallSignalType.offer, sdp: sdp));
      if (tick == 1) {
        _sendIceBatch(peer);
      }
    });
  }

  /// Reenvía **una vez** los candidatos ICE locales ya reunidos.
  ///
  /// Cubre a quien despierta tarde (app cerrada): cuando por fin se incorpora,
  /// necesita los candidatos que se enviaron mientras estaba ausente. Se
  /// recuerda el momento del envío para no repetirlo si el par no lo necesita.
  void _sendIceBatch(Contact peer) {
    if (_localIceSignals.isEmpty) {
      return;
    }
    _lastIceBatchAt = _clock.now();
    for (final CallSignal ice in _localIceSignals) {
      unawaited(_signaling.send(peer, ice));
    }
  }

  /// ¿Conviene reenviar ahora el lote de candidatos al confirmarse el progreso?
  ///
  /// Solo si el último lote es **anterior** a un ciclo de reenvío: si se acaba
  /// de enviar, el par ya lo tiene y repetirlo sería gasto innecesario.
  bool _shouldResendIceOnProgress() {
    final DateTime? last = _lastIceBatchAt;
    if (last == null) {
      return true;
    }
    return _clock.now().difference(last) >= kCallOfferResendInterval;
  }

  /// Detiene la retransmisión de la `offer` (ya hay `answer` o terminó).
  void _stopOfferResend() {
    _offerResendTimer?.cancel();
    _offerResendTimer = null;
  }

  /// Rechaza la llamada entrante.
  Future<void> reject() async {
    if (_machine.state != CallState.ringing) {
      return;
    }
    await _send(_peer, CallSignalType.hangup, reason: 'rechazada');
    await _teardown();
    _transition(CallEvent.reject); // ringing → rejected
  }

  /// **Despertar de llamada** (C8.3a): la app recibió un sobre `kind='call'`
  /// (con la app cerrada no llegó la oferta por Broadcast). Muestra la llamada
  /// entrante: suena, con Aceptar/Rechazar.
  ///
  /// Todavía **sin SDP**: aceptar podrá conectar cuando el llamante reofrezca
  /// (C8.4). Si ya es **nuestra** llamada, no hace nada.
  ///
  /// El `callId` es único por llamada, y el sobre viaja por el relay: puede
  /// llegar **tarde** (red lenta) o **duplicado**, incluso con la llamada ya
  /// `connecting`/`connected`. Tratarlo como invitación nueva respondería
  /// `busy` (política de *glare*: estado no reemplazable) y cortaría la llamada
  /// en curso. Por eso basta con que coincida el `callId`.
  Future<void> onIncomingWake(Contact from, String callId) async {
    if (callId.isEmpty) {
      return;
    }
    if (_callId == callId) {
      return;
    }
    await _handleInvitation(
      from,
      CallSignal(type: CallSignalType.ring, callId: callId),
    );
  }

  /// **Aceptar** desde la notificación de llamada (FASE 2).
  ///
  /// Si la llamada ya está sonando, acepta de inmediato (una sola vez: la
  /// máquina de estados rechaza la segunda). Si todavía no llegó al controlador
  /// —proceso reabierto en frío—, deja la intención armada y acepta en cuanto
  /// suene. Nunca intercepta una llamada distinta ya activa.
  Future<void> acceptFromNotification() async {
    if (_machine.state == CallState.ringing) {
      await accept();
      return;
    }
    // Solo se arma si no hay llamada (arranque en frío). Con otra llamada activa
    // o con una ya terminada, la pulsación no debe afectar a nada.
    if (_machine.state != CallState.idle) {
      return;
    }
    _armNotificationAction(CallNotificationAction.accept);
  }

  /// **Rechazar** desde la notificación de llamada (FASE 2).
  ///
  /// Distinto de *colgar* una llamada conectada: rechaza la entrante, envía la
  /// señal de rechazo y no abre ninguna pantalla que pida rechazar otra vez.
  Future<void> rejectFromNotification() async {
    if (_machine.state == CallState.ringing) {
      await reject();
      return;
    }
    if (_machine.state != CallState.idle) {
      return;
    }
    _armNotificationAction(CallNotificationAction.reject);
  }

  /// Arma una acción de la notificación para cuando la llamada suene.
  void _armNotificationAction(CallNotificationAction action) {
    _pendingNotificationAction = action;
    _pendingNotificationTimer?.cancel();
    // Una notificación antigua no debe controlar una sesión nueva: la intención
    // caduca con el mismo margen que el aviso entrante.
    _pendingNotificationTimer = Timer(kCallActionFreshness, () {
      _pendingNotificationAction = null;
      _pendingNotificationTimer = null;
    });
  }

  /// Consume y limpia la acción de notificación pendiente (una sola vez).
  CallNotificationAction? _consumeNotificationAction() {
    final CallNotificationAction? action = _pendingNotificationAction;
    _pendingNotificationAction = null;
    _pendingNotificationTimer?.cancel();
    _pendingNotificationTimer = null;
    return action;
  }

  /// Termina la llamada (o cancela la saliente). **Idempotente** (Gate 3).
  Future<void> hangup({String reason = 'finalizada'}) async {
    if (!hasCall || _machine.state == CallState.ending) {
      return; // Ya terminada o en cierre: no hace nada (idempotente).
    }
    await _send(_peer, CallSignalType.hangup, reason: reason);
    _transition(CallEvent.hangup); // → ending
    await _teardown();
    _transition(CallEvent.finish); // ending → ended
  }

  /// Silencia o reactiva el micrófono.
  Future<void> toggleMute() async {
    _muted = !_muted;
    _syncLocalAudio();
    _syncForeground(_machine.state);
    notifyListeners();
  }

  /// Pone o quita la llamada **en espera** (pausa, "hold" real).
  Future<void> toggleHold() =>
      _held ? resume() : hold();

  /// Pone la llamada en espera: corta el audio en ambos sentidos y avisa al par.
  ///
  /// Solo tiene efecto con la llamada **en curso** y estando ya conectada. El
  /// par recibe `hold`, ve "En espera" y **no** necesita hacer nada: al pausar
  /// nosotros cortamos tanto lo que enviamos como lo que reproducimos.
  Future<void> hold() async {
    if (_held || _machine.state != CallState.connected) {
      return;
    }
    _held = true;
    _syncLocalAudio();
    await _syncRemoteAudio();
    await _send(_peer, CallSignalType.hold);
    _syncForeground(_machine.state);
    notifyListeners();
  }

  /// Reanuda la llamada tras una pausa y avisa al par.
  Future<void> resume() async {
    if (!_held) {
      return;
    }
    _held = false;
    _syncLocalAudio();
    await _syncRemoteAudio();
    await _send(_peer, CallSignalType.resume);
    _syncForeground(_machine.state);
    notifyListeners();
  }

  /// Aplica el estado de captura del micrófono (respetando silencio y pausa).
  void _syncLocalAudio() {
    final MediaStream? stream = _localStream;
    if (stream == null) {
      return;
    }
    final bool enabled = !_muted && !_held;
    for (final MediaStreamTrack track in stream.getAudioTracks()) {
      track.enabled = enabled;
    }
  }

  /// Habilita/deshabilita la **reproducción** del audio remoto (pausa).
  ///
  /// Best-effort: si no se puede acceder a los receptores, al menos no se
  /// transmite (el par ya no nos oye).
  Future<void> _syncRemoteAudio() async {
    final bool enabled = !_held;
    try {
      final List<RTCRtpReceiver> receivers =
          await _pc?.getReceivers() ?? const <RTCRtpReceiver>[];
      for (final RTCRtpReceiver receiver in receivers) {
        final MediaStreamTrack? track = receiver.track;
        if (track != null && track.kind == 'audio') {
          track.enabled = enabled;
        }
      }
    } catch (_) {
      // Best-effort.
    }
  }

  /// Alterna altavoz / auricular.
  Future<void> toggleSpeaker() async {
    _speaker = !_speaker;
    try {
      await Helper.setSpeakerphoneOn(_speaker);
    } catch (_) {
      // Enrutado best-effort: si falla, el audio sigue por la ruta por defecto.
    }
    notifyListeners();
  }

  /// Vuelve a `idle` tras cerrar la pantalla de una llamada terminada.
  void reset() {
    if (!_machine.state.isTerminal) {
      return;
    }
    _peer = null;
    _callId = null;
    _pendingOffer = null;
    _acceptPending = false;
    _transition(CallEvent.reset); // terminal → idle
  }

  @override
  Future<void> dispose() async {
    _timeoutTimer?.cancel();
    _pendingNotificationTimer?.cancel();
    await _signalSub?.cancel();
    await _foregroundSub?.cancel();
    _foregroundShown = false;
    await _foreground.stop();
    await _teardown();
    await _tone.dispose();
    await _signaling.dispose();
    await _ringing.close();
    mediaMetrics.dispose();
    super.dispose();
  }

  // ---------------------------------------------------------------------------
  // Señalización entrante
  // ---------------------------------------------------------------------------

  void _onSignal(IncomingCallSignal event) {
    unawaited(_handleSignal(event));
  }

  Future<void> _handleSignal(IncomingCallSignal event) async {
    final Contact from = event.from;
    final CallSignal signal = event.signal;
    // Progreso del par (mismo `callId`): un `answer` o un candidato ICE suyo
    // demuestran que recibió la `offer` y está avanzando. Con eso se detienen
    // las retransmisiones; si su lote de candidatos quedó viejo, se reenvía una
    // vez (quien despertó tarde puede no haberlo recibido).
    if (!_peerProgress &&
        signal.callId == _callId &&
        _callId != null &&
        (signal.type == CallSignalType.answer ||
            signal.type == CallSignalType.ice)) {
      _peerProgress = true;
      _stopOfferResend();
      final Contact? peer = _peer;
      if (_outgoing && peer != null && _shouldResendIceOnProgress()) {
        _sendIceBatch(peer);
      }
    }
    switch (signal.type) {
      case CallSignalType.ring:
        await _handleInvitation(from, signal);

      case CallSignalType.offer:
        if (signal.callId == _callId) {
          // Misma llamada. Mientras suena sirve para aceptar; **después** es una
          // copia de la retransmisión (C8.4) y se ignora: tratarla como
          // invitación respondería `busy` y cortaría la llamada recién aceptada.
          if (_machine.state == CallState.ringing) {
            // La oferta llega tras el ring: se guarda para cuando se acepte.
            _pendingOffer = signal;
            // C8.4: si el usuario ya pulsó Aceptar (llegó sin SDP por el push),
            // se completa la aceptación ahora que por fin hay con qué.
            if (_acceptPending) {
              await _completeAccept(from, signal);
            }
          }
        } else {
          await _handleInvitation(from, signal, offer: signal);
        }

      case CallSignalType.answer:
        if (signal.callId == _callId && _pc != null) {
          StartupTrace.mark('call: answer recibido');
          _transition(CallEvent.remoteAccept); // outgoing → connecting
          await _pc!.setRemoteDescription(
            RTCSessionDescription(signal.sdp, 'answer'),
          );
          _candidateBuffer.markRemoteReady(); // Ya se pueden aplicar candidatos.
          await _captureRemoteFingerprint(signal.sdp ?? '');
          // Candidatos que llegaron antes de la answer (C4).
          await _flushIce();
        }

      case CallSignalType.ice:
        await _handleRemoteIce(signal);

      case CallSignalType.hangup:
        if (signal.callId != _callId) {
          return;
        }
        if (_machine.state == CallState.outgoing && signal.reason == 'rechazada') {
          await _teardown();
          _transition(CallEvent.remoteReject); // outgoing → rejected
        } else {
          _transition(CallEvent.remoteHangup); // → ending
          await _teardown();
          _transition(CallEvent.finish); // ending → ended
        }

      case CallSignalType.busy:
        if (signal.callId == _callId) {
          await _teardown();
          _transition(CallEvent.remoteBusy); // outgoing → busy
        }

      case CallSignalType.hold:
        // El par nos pone en espera: solo se refleja en la UI ("En espera").
        if (signal.callId == _callId && !_peerHeld) {
          _peerHeld = true;
          _syncForeground(_machine.state);
          notifyListeners();
        }

      case CallSignalType.resume:
        if (signal.callId == _callId && _peerHeld) {
          _peerHeld = false;
          _syncForeground(_machine.state);
          notifyListeners();
        }
    }
  }

  /// Invitación entrante (`ring`/`offer`): aplica la política de *glare* (C17).
  ///
  /// - **Ganador** del desempate: **ignora** la invitación (su saliente sigue;
  ///   **no** responde `busy`: el perdedor cancelará su propio intento).
  /// - **Perdedor**: cancela su intento —avisa con `hangup` de su `callId`,
  ///   libera recursos y lo marca terminado— y adopta esta llamada (`ringing`).
  /// - **No reemplazable** (`ringing`/`connecting`/`connected`/`ending`):
  ///   responde `busy`.
  /// - `idle`/terminal: la adopta como llamada entrante normal.
  Future<void> _handleInvitation(
    Contact from,
    CallSignal signal, {
    CallSignal? offer,
  }) async {
    final InvitationAction action = resolveInvitation(
      state: _machine.state,
      sameCallId: signal.callId == _callId,
      localSigningKey: _signaling.localSigningKeyBytes,
      remoteSigningKey: from.signingKey.bytes,
    );
    switch (action) {
      case InvitationAction.ignoreKeepOutgoing:
        return;
      case InvitationAction.busy:
        await _signaling.send(
          from,
          CallSignal(type: CallSignalType.busy, callId: signal.callId),
        );
        return;
      case InvitationAction.abandonAndAdopt:
        await _abandonOutgoingForGlare();
      case InvitationAction.adopt:
        break;
    }
    if (_machine.state.isTerminal) {
      _transition(CallEvent.reset); // terminal → idle (es una llamada nueva)
    }
    _peer = from;
    _callId = signal.callId;
    _pendingOffer = offer;
    // C8.4: es una llamada nueva; la aceptación en espera de otra no aplica.
    _acceptPending = false;
    _outgoing = false;
    _wasConnected = false;
    _lastDuration = Duration.zero;
    _peerProgress = false;
    _lastIceBatchAt = null;
    _transition(CallEvent.incomingOffer); // idle → ringing
    // FASE 2: si el usuario pulsó Aceptar/Rechazar en la notificación antes de
    // que la llamada llegara al controlador (arranque en frío), se aplica ahora
    // y no se le vuelve a pedir nada en pantalla.
    final CallNotificationAction? pending = _consumeNotificationAction();
    if (pending == CallNotificationAction.reject) {
      await reject(); // Rechazo real, sin abrir la pantalla.
      return;
    }
    StartupTrace.mark('call: entrante (timbra)');
    _ringing.add(from);
    if (pending == CallNotificationAction.accept) {
      await accept(); // Aceptación real: no exige una segunda pulsación.
    }
  }

  /// Cancela el intento saliente propio al **perder** el desempate de *glare*
  /// (C17): avisa al par, libera recursos y deja el `callId` terminado.
  ///
  /// Enviar el `hangup` marca el `callId` como terminado en el guard (y limpia
  /// su cola de envío): las señales tardías de esa llamada se descartan.
  Future<void> _abandonOutgoingForGlare() async {
    final String? abandoned = _callId;
    final Contact? peer = _peer;
    if (abandoned != null && peer != null) {
      await _signaling.send(peer, CallSignal.hangup(abandoned));
    }
    await _teardown();
    _transition(CallEvent.abortOutgoing); // outgoing → idle
  }

  /// Candidato ICE remoto (C4): se aplica si el SDP remoto ya está listo; si
  /// no (p. ej. el receptor sigue en `ringing`), queda retenido para el flush.
  Future<void> _handleRemoteIce(CallSignal signal) async {
    if (_machine.state.isTerminal) {
      return; // Señal tardía de una llamada ya cerrada (Gate 4).
    }
    switch (_candidateBuffer.accept(signal)) {
      case IceCandidateDisposition.duplicate:
      case IceCandidateDisposition.buffered:
        return;
      case IceCandidateDisposition.apply:
        final RTCPeerConnection? pc = _pc;
        if (pc != null && signal.callId == _callId) {
          await _applyIce(pc, signal);
        }
    }
  }

  /// Vacía el buffer de candidatos tempranos, ya con el SDP remoto aplicado.
  Future<void> _flushIce() async {
    final RTCPeerConnection? pc = _pc;
    final String? callId = _callId;
    if (pc == null || callId == null) {
      return;
    }
    for (final CallSignal candidate in _candidateBuffer.flush(callId)) {
      await _applyIce(pc, candidate);
    }
  }

  Future<void> _applyIce(RTCPeerConnection pc, CallSignal signal) async {
    try {
      await pc.addCandidate(
        RTCIceCandidate(signal.candidate, signal.sdpMid, signal.sdpMLineIndex),
      );
    } catch (_) {
      // Candidato no aplicable (tardío o no válido): se ignora.
    }
  }

  // ---------------------------------------------------------------------------
  // Media
  // ---------------------------------------------------------------------------

  Future<void> _openPeer(Contact contact) async {
    _localFingerprint = null;
    _remoteFingerprint = null;
    _remoteFingerprintMatches = null;
    _localIceSignals.clear();
    _lastIceBatchAt = null;
    _peerProgress = false;
    await _configureAudioSession();
    // Credenciales TURN temporales del relay: si fallan, se sigue con STUN.
    // `get()` **nunca lanza** y su tope es de 2 s (C8.5i). Se pide **en paralelo**
    // con el permiso/inicialización del micrófono (independientes) para no sumar
    // sus tiempos: antes la llamada esperaba a TURN *antes* de abrir el micro.
    final Future<TurnCredentials?> turnFuture =
        _turn?.get() ?? Future<TurnCredentials?>.value(null);
    _localStream = await navigator.mediaDevices.getUserMedia(
      <String, dynamic>{
        'audio': <String, dynamic>{
          'echoCancellation': true,
          'noiseSuppression': true,
          'autoGainControl': true,
        },
        'video': false,
      },
    );
    final TurnCredentials? turn = await turnFuture;
    final RTCPeerConnection pc = await createPeerConnection(
      buildRtcConfiguration(turn: turn),
    );
    _pc = pc;
    for (final MediaStreamTrack track in _localStream!.getAudioTracks()) {
      await pc.addTrack(track, _localStream!);
    }
    pc.onIceCandidate = (RTCIceCandidate candidate) {
      if (candidate.candidate == null || _callId == null) {
        return;
      }
      // Sin `await` (callback síncrono): el orden lo garantiza la cola interna
      // de `CallSignaling` (C4), que asigna `seq` de forma síncrona al invocar.
      final CallSignal ice = CallSignal(
        type: CallSignalType.ice,
        callId: _callId!,
        candidate: candidate.candidate,
        sdpMid: candidate.sdpMid,
        sdpMLineIndex: candidate.sdpMLineIndex,
      );
      // C8.4: se recuerda para poder reenviarlo junto a la `offer`.
      _localIceSignals.add(ice);
      _signaling.send(contact, ice);
    };
    // Conectividad (C3): ICE → media → candidate pair, fuera del transporte.
    final IceConnectivityMonitor monitor = IceConnectivityMonitor(
      pc: pc,
      clock: _clock,
    );
    _monitor = monitor;
    _connectivitySub = monitor.events.listen(_onConnectivityEvent);
    monitor.mediaMetrics.addListener(_onMediaMetrics);
    monitor.start();
    try {
      await Helper.setSpeakerphoneOn(_speaker);
    } catch (_) {
      // Enrutado best-effort.
    }
  }

  /// Reexpone las métricas del monitor (para el indicador de red).
  void _onMediaMetrics() {
    mediaMetrics.value = _monitor?.mediaMetrics.value;
  }

  /// Traduce los eventos de conectividad a eventos de la máquina (C2/C3).
  void _onConnectivityEvent(IceConnectivityEvent event) {
    switch (event) {
      case IceConnectivityEvent.iceConnected:
        // ICE listo: **no** es `connected`; se pasa al timeout de media.
        _iceReached = true;
        _cancelDisconnectGrace();
        if (_machine.state == CallState.connecting) {
          _transition(CallEvent.iceConnected); // connecting → connecting (self)
        }

      case IceConnectivityEvent.mediaConnected:
        _cancelDisconnectGrace();
        _transition(CallEvent.mediaConnected); // connecting → connected

      case IceConnectivityEvent.disconnected:
        _startDisconnectGrace();

      case IceConnectivityEvent.failed:
      case IceConnectivityEvent.closed:
        // Sin TURN, si el P2P falla se declara `failed` (no se espera sin fin).
        if (hasCall && _machine.state != CallState.ending) {
          unawaited(_fail());
        }
    }
  }

  /// `disconnected` puede ser transitorio: da una gracia corta antes de fallar.
  void _startDisconnectGrace() {
    if (!hasCall || _disconnectTimer != null) {
      return;
    }
    _disconnectTimer = Timer(kCallDisconnectGrace, () {
      _disconnectTimer = null;
      if (hasCall &&
          (_machine.state == CallState.connecting ||
              _machine.state == CallState.connected)) {
        unawaited(_fail());
      }
    });
  }

  void _cancelDisconnectGrace() {
    _disconnectTimer?.cancel();
    _disconnectTimer = null;
  }

  /// Captura el fingerprint DTLS **efectivo local** (el que WebRTC usa).
  Future<void> _captureLocalFingerprint() async {
    try {
      final RTCSessionDescription? description =
          await _pc?.getLocalDescription();
      final String? sdp = description?.sdp;
      _localFingerprint = sdp == null
          ? null
          : CallSignalSealer.extractDtlsFingerprint(sdp);
    } catch (error) {
      _diag('no se pudo leer localDescription: $error');
    }
  }

  /// Comprueba que el fingerprint que WebRTC **usa** para el SDP remoto
  /// coincide con el **declarado/autenticado** (el del SDP firmado). C4.
  Future<void> _captureRemoteFingerprint(String signedSdp) async {
    try {
      final RTCSessionDescription? description =
          await _pc?.getRemoteDescription();
      final String? sdp = description?.sdp;
      _remoteFingerprint = sdp == null
          ? null
          : CallSignalSealer.extractDtlsFingerprint(sdp);
      final String? declared = CallSignalSealer.extractDtlsFingerprint(
        signedSdp,
      );
      _remoteFingerprintMatches =
          _remoteFingerprint != null && _remoteFingerprint == declared;
      _diag(
        'DTLS remote efectivo=$_remoteFingerprint declarado=$declared '
        'match=$_remoteFingerprintMatches',
      );
    } catch (error) {
      _diag('no se pudo leer remoteDescription: $error');
    }
  }

  /// Fallo de media/negociación: cierra y pasa a `failed`.
  Future<void> _fail() async {
    if (!hasCall) {
      return;
    }
    await _teardown();
    _transition(CallEvent.error); // → failed
  }

  /// Registra en el monitor de red los bytes de la **media** de la llamada en
  /// curso (subida y bajada), atribuidos al contacto.
  void _recordCallData() {
    final NetworkMonitor? network = _network;
    final CallMediaMetrics? metrics = mediaMetrics.value;
    if (network == null || metrics == null) {
      return;
    }
    final String? contactId = _peer?.id.value;
    if (metrics.outBytes > 0) {
      network.recordTransfer(
        kind: TransferKind.call,
        outgoing: true,
        bytes: metrics.outBytes,
        contactId: contactId,
      );
    }
    if (metrics.inBytes > 0) {
      network.recordTransfer(
        kind: TransferKind.call,
        outgoing: false,
        bytes: metrics.inBytes,
        contactId: contactId,
      );
    }
  }

  Future<void> _teardown() async {
    // Captura la duración hablada antes de resetear el cronómetro: la entrada
    // del registro se emite al pasar a estado terminal (después del teardown).
    final DateTime? connectedAt = _connectedAt;
    if (connectedAt != null) {
      _lastDuration = _clock.now().difference(connectedAt);
    }
    // Medición: datos consumidos por la media de la llamada (P2P).
    _recordCallData();
    _timeoutTimer?.cancel();
    _timeoutTimer = null;
    _timeoutPhase = CallTimeoutKind.none;
    _iceReached = false;
    // C8.4: la retransmisión de la `offer` y la aceptación en espera no
    // sobreviven a la llamada.
    _stopOfferResend();
    _acceptPending = false;
    _localOfferSdp = null;
    _localIceSignals.clear();
    // El buffer de candidatos no sobrevive a la llamada (C4).
    _candidateBuffer.reset();
    _disconnectTimer?.cancel();
    _disconnectTimer = null;
    await _connectivitySub?.cancel();
    _connectivitySub = null;
    final IceConnectivityMonitor? monitor = _monitor;
    monitor?.mediaMetrics.removeListener(_onMediaMetrics);
    _monitor = null;
    mediaMetrics.value = null;
    await monitor?.stop();
    await _tone.stop();
    final AudioSession? session = _audioSession;
    _audioSession = null;
    try {
      await session?.setActive(false);
    } catch (_) {
      // Best-effort.
    }
    _ticker?.cancel();
    _ticker = null;
    _connectedAt = null;
    _elapsed = Duration.zero;
    _muted = false;
    _held = false;
    _peerHeld = false;
    try {
      await _localStream?.dispose();
    } catch (_) {
      // Best-effort.
    }
    _localStream = null;
    try {
      final RTCPeerConnection? pc = _pc;
      _pc = null;
      pc?.onIceCandidate = null;
      pc?.onConnectionState = null;
      await pc?.close();
    } catch (_) {
      // Best-effort.
    }
    try {
      await WakelockPlus.disable();
    } catch (_) {
      // Best-effort.
    }
    try {
      await Helper.setSpeakerphoneOn(false);
    } catch (_) {
      // Best-effort.
    }
    _speaker = false;
  }

  Future<void> _send(
    Contact? contact,
    CallSignalType type, {
    String? sdp,
    String? reason,
  }) async {
    final String? callId = _callId;
    if (contact == null || callId == null) {
      return;
    }
    await _signaling.send(
      contact,
      CallSignal(type: type, callId: callId, sdp: sdp, reason: reason),
    );
  }

  // ---------------------------------------------------------------------------
  // Transiciones y efectos
  // ---------------------------------------------------------------------------

  /// Aplica [event] a la máquina y sincroniza los efectos del nuevo estado.
  void _transition(CallEvent event) {
    final CallState before = _machine.state;
    if (_machine.fire(event) != CallTransitionResult.applied) {
      return;
    }
    _diag('estado ${before.name} → ${_machine.state.name} (${event.name})');
    _settle();
  }

  void _settle() {
    final CallState current = _machine.state;

    // Tono: suena en saliente y entrante; el estado `busy` tiene su propia
    // señal; en cualquier otro estado se corta.
    if (current == CallState.outgoing || current == CallState.ringing) {
      unawaited(_tone.start(_ringtoneAsset()));
    } else if (current == CallState.busy) {
      unawaited(_tone.playBusy());
    } else {
      unawaited(_tone.stop());
    }

    if (current != CallState.outgoing) {
      // Ya no suena la saliente (answer/terminal/…): no hay que retransmitir.
      _stopOfferResend();
    }

    _syncForeground(current);

    _syncTimeout(current);

    if (current == CallState.connected) {
      StartupTrace.mark('call: conectada');
      _wasConnected = true;
      _startTicker();
      unawaited(WakelockPlus.enable());
    }
    if (current.isTerminal) {
      _stopTicker();
      _emitCallLog();
    }

    notifyListeners();
  }

  /// Registra la llamada que acaba de terminar (una sola vez, al entrar en un
  /// estado terminal). Ver `docs/call-log.md`.
  void _emitCallLog() {
    final Contact? peer = _peer;
    final String? callId = _callId;
    final Future<void> Function(CallLogEntry entry)? onCallLog = _onCallLog;
    if (peer == null || callId == null || onCallLog == null) {
      return;
    }
    final CallOutcome outcome = callOutcomeFrom(
      state: _machine.state,
      outgoing: _outgoing,
      wasConnected: _wasConnected,
    );
    unawaited(
      onCallLog(
        CallLogEntry(
          id: callId,
          contactId: peer.id.value,
          alias: peer.alias.value,
          direction: _outgoing
              ? CallDirection.outgoing
              : CallDirection.incoming,
          outcome: outcome,
          at: _clock.now(),
          duration: outcome.wasConnected ? _lastDuration : Duration.zero,
        ),
      ),
    );
  }

  /// Refleja la llamada en la **notificación persistente** del sistema (C7.3).
  ///
  /// Best-effort: si el sistema bloquea el servicio, la llamada sigue igual.
  void _syncForeground(CallState state) {
    final String? alias = _peer?.alias.value;
    if (alias == null || !state.isActive) {
      if (_foregroundShown) {
        _foregroundShown = false;
        unawaited(_foreground.stop());
      }
      return;
    }
    _foregroundShown = true;
    unawaited(
      _foreground.show(
        alias: alias,
        state: _foregroundLabel(state),
        muted: _muted,
        held: _held,
      ),
    );
  }

  /// Texto de la notificación de llamada.
  String _foregroundLabel(CallState state) {
    if (onHold) {
      return 'En espera';
    }
    return switch (state) {
      CallState.outgoing => 'Llamando…',
      CallState.ringing => 'Llamada entrante',
      CallState.connecting => 'Conectando…',
      CallState.ending => 'Finalizando…',
      CallState.connected => _formatElapsed(_elapsed),
      _ => '',
    };
  }

  static String _formatElapsed(Duration value) {
    final int seconds = value.inSeconds;
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  /// Gate 2 (C3): timeouts **separados** por fase (señalización/ring/ICE/media),
  /// no un único 45 s. El timer corre mientras la llamada no esté conectada ni
  /// terminada.
  void _syncTimeout(CallState current) {
    final CallTimeoutKind kind = callTimeoutKind(
      current,
      iceReached: _iceReached,
    );
    if (kind == _timeoutPhase && kind != CallTimeoutKind.none) {
      return; // Ya corre el timeout correcto para esta fase.
    }
    _timeoutTimer?.cancel();
    _timeoutTimer = null;
    _timeoutPhase = kind;
    if (kind != CallTimeoutKind.none) {
      _timeoutTimer = Timer(
        callTimeoutDuration(kind),
        () => unawaited(_onTimeout()),
      );
    }
  }

  Future<void> _onTimeout() async {
    _timeoutTimer = null;
    if (!hasCall) {
      return;
    }
    await _send(_peer, CallSignalType.hangup, reason: 'sin respuesta');
    await _teardown();
    _transition(CallEvent.timeout);
  }

  void _startTicker() {
    if (_ticker != null) {
      return;
    }
    _connectedAt = _clock.now();
    _elapsed = Duration.zero;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      final DateTime? start = _connectedAt;
      if (start != null) {
        _elapsed = _clock.now().difference(start);
        // Mantiene el cronómetro de la notificación al día (C7.3).
        _syncForeground(_machine.state);
        notifyListeners();
      }
    });
  }

  void _stopTicker() {
    _ticker?.cancel();
    _ticker = null;
    _connectedAt = null;
  }

  /// Configura el **modo de voz** del sistema (micrófono + altavoz) para que el
  /// audio no se retroalimente (cancelación de eco).
  Future<void> _configureAudioSession() async {
    try {
      final AudioSession session = await AudioSession.instance;
      await session.configure(kVoiceCallAudio);
      await session.setActive(true);
      _audioSession = session;
    } catch (_) {
      // Best-effort: sin sesión configurada, la llamada sigue (con más eco).
    }
  }

  String _newCallId() {
    final List<int> bytes = _crypto.secureRandomBytes(8);
    return bytes
        .map((int b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
  }
}

/// Diagnóstico de llamadas, **solo en debug**.
void _diag(String message) {
  assert(() {
    debugPrint('[QBOLA-CALL] $message');
    return true;
  }());
}
