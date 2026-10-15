import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:qbola/infra/transport/supabase_relay_client.dart'
    show kQbolaSupabaseAnonKey, kQbolaSupabaseUrl, kRelayKeepAlive;

/// Calidad de la conexión estimada a partir de la latencia medida al relay.
enum ConnectionQuality {
  excellent('Excelente'),
  good('Buena'),
  weak('Débil'),
  offline('Sin conexión');

  const ConnectionQuality(this.label);

  /// Etiqueta visible al usuario.
  final String label;
}

/// Qué se puede hacer con la conexión actual.
///
/// Cuanto más interactivo el medio, más sensible es al retardo: una videollamada
/// necesita mucho menos retardo que un mensaje de texto.
enum NetworkCapability {
  video('Vídeo'),
  call('Llamada'),
  audio('Audio'),
  text('Texto');

  const NetworkCapability(this.label);

  /// Etiqueta visible al usuario.
  final String label;
}

/// Veredicto de una [NetworkCapability] con la conexión actual.
enum CapabilityStatus {
  /// Se puede usar sin problemas.
  good,

  /// Funciona, pero justo: puede cortarse o tener retardo.
  limited,

  /// No se recomienda (o no hay conexión).
  poor,

  /// El medio **no existe todavía** (p. ej. vídeo, que llega en la Fase 8).
  unavailable,
}

/// Tipo de operación de red, para atribuir el consumo de datos.
///
/// Permite ver **dónde** se van los datos: en el overhead de la mensajería, en
/// los adjuntos o en la media de las llamadas.
enum TransferKind {
  /// Sobres del relay: texto, acuses, despertares de llamada y el descriptor de
  /// cada adjunto. Es el **overhead** de la mensajería.
  message('Mensajes/overhead'),

  /// Subida/descarga de un adjunto (foto, vídeo, documento, audio).
  attachment('Adjuntos'),

  /// Media de una llamada de voz (WebRTC, extremo a extremo).
  call('Llamadas');

  const TransferKind(this.label);

  /// Etiqueta visible al usuario.
  final String label;
}

/// Una transferencia concreta, para el registro de la sesión de medición.
final class TransferSample {
  const TransferSample({
    required this.kind,
    required this.outgoing,
    required this.bytes,
    required this.millis,
    required this.at,
    this.contactId,
  });

  final TransferKind kind;

  /// `true` si salió del dispositivo; `false` si entró.
  final bool outgoing;

  final int bytes;

  /// Duración medida de la transferencia (ms). `0` si no se midió tiempo.
  final int millis;

  final DateTime at;
  final String? contactId;

  /// Velocidad efectiva en **kbps** (bits por milisegundo = kbit/s), o `null` si
  /// no se midió el tiempo.
  double? get kbps => millis <= 0 ? null : bytes * 8 / millis;
}

/// Monitor de red de Qbolá: **latencia** al relay y **tráfico** (bytes).
///
/// - **Latencia**: sondea periódicamente el backend (Supabase) y mide el
///   ida/vuelta real; es la "velocidad de conexión" que ve el usuario.
/// - **Tráfico**: acumula los bytes de los sobres cifrados depositados y
///   recibidos del relay, en total y por contacto (su conversación).
///
/// Es un [ChangeNotifier]: la UI que lo escucha se reconstruye con cada
/// medición o mensaje. Se crea una vez (en la raíz de la app) y vive con ella.
class NetworkMonitor extends ChangeNotifier {
  NetworkMonitor({
    this.probeInterval = const Duration(seconds: 15),
    this.idleProbeInterval = const Duration(seconds: 120),
  });

  /// Frecuencia base del sondeo de latencia (con la app en uso).
  final Duration probeInterval;

  /// Frecuencia máxima del sondeo mientras la calidad se mantiene **estable**.
  ///
  /// El sondeo se espacia hasta aquí en reposo y vuelve a [probeInterval] en
  /// cuanto cambia la calidad o hay tráfico. Con datos muy limitados (Cuba)
  /// recorta a la cuarta parte las peticiones cuando no pasa nada.
  final Duration idleProbeInterval;

  static const Duration _probeTimeout = Duration(seconds: 5);

  // Keep-alive largo: `dart:io` cierra por defecto la conexión ociosa a los
  // 15 s, lo que obligaba a un handshake TLS nuevo en **cada** sondeo espaciado
  // (varios KB). Reutilizarla entre sondeos es el mayor ahorro de datos.
  final HttpClient _client = HttpClient()..idleTimeout = kRelayKeepAlive;
  Timer? _timer;
  bool _probing = false;
  bool _disposed = false;

  /// Sondeo activo (la app está en primer plano, dentro del shell).
  bool _active = false;

  /// Retardo hasta el próximo sondeo (arranca en [probeInterval]).
  Duration _nextDelay = const Duration(seconds: 15);

  int _sentBytes = 0;
  int _receivedBytes = 0;
  final Map<String, int> _byContact = <String, int>{};
  final Map<TransferKind, int> _outByKind = <TransferKind, int>{};
  final Map<TransferKind, int> _inByKind = <TransferKind, int>{};
  final List<TransferSample> _samples = <TransferSample>[];
  DateTime _sessionStartedAt = DateTime.now();
  Duration? _latency;

  /// Tope del registro de transferencias recientes (evita crecer sin fin).
  static const int _maxSamples = 300;

  /// Bytes enviados al relay.
  int get sentBytes => _sentBytes;

  /// Bytes recibidos del relay.
  int get receivedBytes => _receivedBytes;

  /// Total de bytes intercambiados con el relay (todos los chats).
  int get totalBytes => _sentBytes + _receivedBytes;

  /// Latencia medida al backend, o `null` si no hubo respuesta.
  Duration? get latency => _latency;

  /// Si el sondeo está en marcha (la app ya entró al shell).
  ///
  /// Fuera de ahí (onboarding, bloqueo, segundo plano) no tiene sentido mostrar
  /// el indicador: marcaría "Sin conexión" sin haber medido nada.
  bool get isActive => _active;

  /// Bytes intercambiados con [contactId] (ida y vuelta).
  int bytesFor(String contactId) => _byContact[contactId] ?? 0;

  /// Calidad derivada de [latency].
  ConnectionQuality get quality {
    final Duration? latency = _latency;
    if (latency == null) {
      return ConnectionQuality.offline;
    }
    final int milliseconds = latency.inMilliseconds;
    if (milliseconds < 150) {
      return ConnectionQuality.excellent;
    }
    if (milliseconds < 400) {
      return ConnectionQuality.good;
    }
    return ConnectionQuality.weak;
  }

  /// Veredicto de [capability] con la latencia medida.
  ///
  /// Es **orientativo**: se deriva del retardo, no de una prueba real de cada
  /// medio. `excellent` da todo por bueno; `good` deja el vídeo justo; `weak`
  /// solo aguanta el texto; `offline` no aguanta nada.
  CapabilityStatus statusFor(NetworkCapability capability) {
    switch (quality) {
      case ConnectionQuality.excellent:
        return CapabilityStatus.good;
      case ConnectionQuality.good:
        return capability == NetworkCapability.video
            ? CapabilityStatus.limited
            : CapabilityStatus.good;
      case ConnectionQuality.weak:
        return capability == NetworkCapability.text
            ? CapabilityStatus.limited
            : CapabilityStatus.poor;
      case ConnectionQuality.offline:
        return CapabilityStatus.poor;
    }
  }

  /// Si la conexión da para **todo** (todos los veredictos en verde).
  bool get supportsEverything => NetworkCapability.values.every(
    (NetworkCapability capability) =>
        statusFor(capability) == CapabilityStatus.good,
  );

  /// Registro de las transferencias recientes (la más nueva al final).
  List<TransferSample> get samples => List<TransferSample>.unmodifiable(_samples);

  /// Inicio de la sesión de medición actual (se reinicia con [resetSession]).
  DateTime get sessionStartedAt => _sessionStartedAt;

  /// Bytes enviados del tipo [kind] en la sesión.
  int bytesOut(TransferKind kind) => _outByKind[kind] ?? 0;

  /// Bytes recibidos del tipo [kind] en la sesión.
  int bytesIn(TransferKind kind) => _inByKind[kind] ?? 0;

  /// Registra el tráfico de un **sobre** (overhead de la mensajería).
  ///
  /// [contactId] es `null` cuando no se pudo atribuir a un contacto; [outgoing]
  /// distingue lo enviado de lo recibido.
  void recordTraffic(int bytes, {String? contactId, required bool outgoing}) =>
      recordTransfer(
        kind: TransferKind.message,
        outgoing: outgoing,
        bytes: bytes,
        contactId: contactId,
      );

  /// Registra una transferencia con su **tipo**, tamaño y duración opcional.
  ///
  /// Alimenta los totales (global, por tipo y por contacto) y el registro de la
  /// sesión de medición. [elapsed] es el tiempo medido de la operación, si se
  /// conoce (permite calcular la velocidad efectiva).
  void recordTransfer({
    required TransferKind kind,
    required bool outgoing,
    required int bytes,
    Duration? elapsed,
    String? contactId,
  }) {
    if (bytes <= 0) {
      return;
    }
    if (outgoing) {
      _sentBytes += bytes;
      _outByKind[kind] = (_outByKind[kind] ?? 0) + bytes;
    } else {
      _receivedBytes += bytes;
      _inByKind[kind] = (_inByKind[kind] ?? 0) + bytes;
    }
    if (contactId != null && contactId.isNotEmpty) {
      _byContact[contactId] = (_byContact[contactId] ?? 0) + bytes;
    }
    _samples.add(
      TransferSample(
        kind: kind,
        outgoing: outgoing,
        bytes: bytes,
        millis: elapsed?.inMilliseconds ?? 0,
        at: DateTime.now(),
        contactId: contactId,
      ),
    );
    if (_samples.length > _maxSamples) {
      _samples.removeRange(0, _samples.length - _maxSamples);
    }
    // Hay actividad: el indicador vuelve a ser relevante, así que el sondeo
    // retoma la cadencia base (el próximo ciclo, no de inmediato).
    _nextDelay = probeInterval;
    _notify();
  }

  /// Reinicia los contadores y el registro (empieza una **sesión de medición**).
  void resetSession() {
    _sentBytes = 0;
    _receivedBytes = 0;
    _byContact.clear();
    _outByKind.clear();
    _inByKind.clear();
    _samples.clear();
    _sessionStartedAt = DateTime.now();
    _notify();
  }

  /// Empieza el sondeo periódico de latencia.
  ///
  /// Autocontenido (no `Timer.periodic`) para poder **espaciar** el sondeo en
  /// reposo: menos peticiones cuando no pasa nada, sin perder el pulso.
  void start() {
    if (_active) {
      return;
    }
    _active = true;
    _nextDelay = probeInterval;
    unawaited(_cycle());
    _notify();
  }

  /// Detiene el sondeo (sin liberar el cliente HTTP).
  ///
  /// Se usa al pasar a **segundo plano**: ahí el indicador no se ve y el sondeo
  /// sería gasto de datos puro.
  void stop() {
    _active = false;
    _timer?.cancel();
    _timer = null;
    _notify();
  }

  /// Un sondeo seguido de la reprogramación del siguiente.
  Future<void> _cycle() async {
    await probe();
    if (!_active) {
      return;
    }
    _scheduleNext();
  }

  void _scheduleNext() {
    _timer?.cancel();
    if (!_active) {
      return;
    }
    _timer = Timer(_nextDelay, () => unawaited(_cycle()));
  }

  /// Mide el ida/vuelta al backend.
  ///
  /// Silencioso ante fallos: deja [latency] en `null` (sin conexión). Cualquier
  /// respuesta HTTP —aunque sea de error— cuenta como ida/vuelta válida, porque
  /// lo que se mide es el tiempo de red, no el resultado.
  Future<void> probe() async {
    if (_probing) {
      return;
    }
    _probing = true;
    final ConnectionQuality before = quality;
    final Stopwatch watch = Stopwatch()..start();
    try {
      final HttpClientRequest request = await _client
          .getUrl(Uri.parse('$kQbolaSupabaseUrl/auth/v1/health'))
          .timeout(_probeTimeout);
      request.headers.set('apikey', kQbolaSupabaseAnonKey);
      final HttpClientResponse response = await request.close().timeout(
        _probeTimeout,
      );
      watch.stop();
      _latency = watch.elapsed;
      await response.drain<void>();
    } on Object {
      _latency = null;
    } finally {
      _probing = false;
      _adaptDelay(before);
      _notify();
    }
  }

  /// Ajusta la cadencia del sondeo: se **espacia** mientras la calidad no cambie
  /// (reposo) y vuelve a [probeInterval] en cuanto cambia, para no perder de
  /// vista una conexión que empeora.
  void _adaptDelay(ConnectionQuality before) {
    if (quality != before) {
      _nextDelay = probeInterval;
      return;
    }
    final Duration candidate = _nextDelay * 2;
    _nextDelay = candidate > idleProbeInterval ? idleProbeInterval : candidate;
  }

  void _notify() {
    if (!_disposed) {
      notifyListeners();
    }
  }

  @override
  void dispose() {
    _disposed = true;
    stop();
    _client.close(force: true);
    super.dispose();
  }
}

/// Expone el [NetworkMonitor] a todo el árbol de widgets.
///
/// Al ser un [InheritedNotifier], los widgets que llaman a [of] se reconstruyen
/// cuando cambian las métricas. Se monta **sobre** el `MaterialApp` para que
/// también lo vean las rutas empujadas encima del shell.
class NetworkScope extends InheritedNotifier<NetworkMonitor> {
  const NetworkScope({
    super.key,
    required NetworkMonitor monitor,
    required super.child,
  }) : super(notifier: monitor);

  /// Devuelve el monitor y registra la dependencia.
  static NetworkMonitor of(BuildContext context) {
    final NetworkScope? scope = context
        .dependOnInheritedWidgetOfExactType<NetworkScope>();
    assert(scope != null, 'No se encontró NetworkScope en el árbol.');
    return scope!.notifier!;
  }
}
