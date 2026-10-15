// Monitor de conectividad ICE/DTLS de una llamada (C3).
//
// Envuelve la `RTCPeerConnection`: escucha los estados ICE/peer y muestrea
// `getStats()` para (a) confirmar **media entrante** (RTP de audio) y (b)
// registrar el **candidate pair** seleccionado (tipo/protocolo/RTT, sin IPs).
// La lógica pura vive en `lib/domain/call/call_connectivity.dart`.
//
// Los parámetros de inyección son públicos y los campos privados; el lint
// `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';

import 'package:flutter/foundation.dart' show ValueNotifier, debugPrint;
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/domain/call/call_connectivity.dart';
import 'package:qbola/domain/call/call_media_metrics.dart';

/// Evento de conectividad relevante para la máquina de estados (C2).
enum IceConnectivityEvent {
  /// ICE/DTLS conectados (aún **sin** confirmar media).
  iceConnected,

  /// Media entrante confirmada: criterio real de `connected`.
  mediaConnected,

  /// ICE falló: se debe declarar la llamada fallida (sin esperar).
  failed,

  /// ICE se desconectó (puede ser transitorio; el controlador aplica gracia).
  disconnected,

  /// La conexión se cerró.
  closed,
}

/// Observa la conectividad de un `RTCPeerConnection` y emite [events].
final class IceConnectivityMonitor {
  IceConnectivityMonitor({
    required RTCPeerConnection pc,
    Clock clock = const SystemClock(),
    Duration pollInterval = const Duration(milliseconds: 700),
  }) : _pc = pc,
       _clock = clock,
       _pollInterval = pollInterval;

  final RTCPeerConnection _pc;
  final Clock _clock;
  final Duration _pollInterval;

  final StreamController<IceConnectivityEvent> _events =
      StreamController<IceConnectivityEvent>.broadcast();

  IceConnectivityReport _report = const IceConnectivityReport();

  DateTime? _startedAt;
  Timer? _poll;
  bool _iceReported = false;
  bool _mediaReported = false;
  bool _stopped = false;

  // --- Métricas de media (solo diagnóstico, C4) -----------------------------
  DateTime? _lastLogAt;
  DateTime? _prevSampleAt;
  int? _prevInBytes;
  int? _prevOutBytes;
  int? _prevInPackets;
  int? _prevOutPackets;
  int _totalInBytes = 0;
  int _totalOutBytes = 0;
  int _totalInPackets = 0;
  int _totalOutPackets = 0;
  double? _lastInPps;
  double? _lastOutPps;
  bool _codecLogged = false;
  bool _loggedSummary = false;

  /// Última auditoría de streams (diagnóstico, cada ~10 s).
  DateTime? _lastStreamAuditAt;

  /// Eventos de conectividad.
  Stream<IceConnectivityEvent> get events => _events.stream;

  /// Último informe (tipo de par, RTT, media...). Sin IPs.
  IceConnectivityReport get report => _report;

  /// Métricas **reales** de media (bitrate, pérdida, jitter, RTT), para el
  /// indicador de red. Se actualiza en cada sondeo; `null` antes de la media.
  final ValueNotifier<CallMediaMetrics?> mediaMetrics =
      ValueNotifier<CallMediaMetrics?>(null);

  /// Empieza a observar la conexión.
  void start() {
    _startedAt = _clock.now();
    _report = const IceConnectivityReport();
    _pc.onIceConnectionState = _onIceState;
    _pc.onConnectionState = _onPeerState;
    _poll = Timer.periodic(_pollInterval, (_) => unawaited(_sample()));
    unawaited(_sample());
  }

  /// Deja de observar y libera los callbacks.
  Future<void> stop() async {
    _stopped = true;
    _poll?.cancel();
    _poll = null;
    _pc.onIceConnectionState = null;
    _pc.onConnectionState = null;
    _logSummary();
    if (!_events.isClosed) {
      await _events.close();
    }
  }

  void _onIceState(RTCIceConnectionState state) {
    final IceConnectionPhase? phase = parseIceConnectionPhase(state.name);
    if (phase != null) {
      _report = _report.copyWith(icePhase: phase);
      _diag('ICE ${phase.name}');
    }
    switch (state) {
      case RTCIceConnectionState.RTCIceConnectionStateConnected:
      case RTCIceConnectionState.RTCIceConnectionStateCompleted:
        _emitIceConnected();
      case RTCIceConnectionState.RTCIceConnectionStateFailed:
        _emit(IceConnectivityEvent.failed);
      case RTCIceConnectionState.RTCIceConnectionStateDisconnected:
        _emit(IceConnectivityEvent.disconnected);
      case RTCIceConnectionState.RTCIceConnectionStateClosed:
        _emit(IceConnectivityEvent.closed);
      default:
        break;
    }
  }

  void _onPeerState(RTCPeerConnectionState state) {
    switch (state) {
      case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
        _emitIceConnected();
      case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
        _emit(IceConnectivityEvent.failed);
      case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
        _emit(IceConnectivityEvent.disconnected);
      case RTCPeerConnectionState.RTCPeerConnectionStateClosed:
        _emit(IceConnectivityEvent.closed);
      default:
        break;
    }
  }

  Future<void> _sample() async {
    if (_stopped) {
      return;
    }
    try {
      final List<StatsReport> stats = await _pc.getStats();
      final List<Map<Object?, Object?>> maps = flattenStats(
        stats.map(
          (StatsReport s) => (
            id: s.id,
            type: s.type,
            values: s.values.cast<Object?, Object?>(),
          ),
        ),
      );
      final IceSelectedPair? pair = parseSelectedPair(maps);
      final bool media = hasInboundAudio(maps);
      _report = _report.copyWith(
        selectedPair: pair,
        mediaFlowing: media || _report.mediaFlowing,
        connectionTime: media ? _report.connectionTime ?? _elapsed() : null,
      );
      _updateMetrics(maps); // publica métricas reales + diagnóstico
      _auditStreams(maps); // diagnóstico: atribuye el tráfico fuera del stream
      if (media && !_mediaReported) {
        _mediaReported = true;
        _diag('media entrante confirmada: $pair');
        _emit(IceConnectivityEvent.mediaConnected);
      }
    } catch (error) {
      // `getStats` puede fallar durante el cierre: se ignora.
      _diag('getStats falló: $error');
    }
  }

  /// Extrae las métricas reales de `getStats()`, calcula los bitrates (delta
  /// entre muestras) y las publica en [mediaMetrics]. También las registra como
  /// diagnóstico (máx. cada ~2 s). No altera el estado ni el protocolo.
  void _updateMetrics(List<Map<Object?, Object?>> maps) {
    final CallMediaCounters counters = parseMediaCounters(maps);
    final DateTime now = _clock.now();
    final Duration? dt = _prevSampleAt == null
        ? null
        : now.difference(_prevSampleAt!);
    final double? inKbps = _kbps(counters.inBytes, _prevInBytes, dt);
    final double? outKbps = _kbps(counters.outBytes, _prevOutBytes, dt);
    final double? inPps = _rate(counters.inPackets, _prevInPackets, dt);
    final double? outPps = _rate(counters.outPackets, _prevOutPackets, dt);
    _prevInBytes = counters.inBytes;
    _prevOutBytes = counters.outBytes;
    _prevInPackets = counters.inPackets;
    _prevOutPackets = counters.outPackets;
    _prevSampleAt = now;
    _totalInBytes = counters.inBytes;
    _totalOutBytes = counters.outBytes;
    _totalInPackets = counters.inPackets;
    _totalOutPackets = counters.outPackets;
    if (inPps != null) {
      _lastInPps = inPps;
    }
    if (outPps != null) {
      _lastOutPps = outPps;
    }

    // Codec de audio **negociado** y sus parámetros reales (una sola vez): es la
    // fuente de verdad del `ptime`/bitrate del códec, no lo que pidamos.
    if (!_codecLogged) {
      final ({String mimeType, String? fmtp})? codec =
          parseNegotiatedAudioCodec(maps);
      if (codec != null) {
        _codecLogged = true;
        _diag('codec negociado: ${codec.mimeType} fmtp=${codec.fmtp ?? '-'}');
      }
    }

    final int totalPackets = counters.inPackets + counters.lostPackets;
    final CallMediaMetrics metrics = CallMediaMetrics(
      elapsed: _elapsed() ?? Duration.zero,
      inBytes: counters.inBytes,
      outBytes: counters.outBytes,
      inPackets: counters.inPackets,
      outPackets: counters.outPackets,
      audioInPps: inPps,
      audioOutPps: outPps,
      jitterBufferMs: counters.jitterBufferMs,
      audioInKbps: inKbps,
      audioOutKbps: outKbps,
      packetLossPercent: totalPackets == 0
          ? null
          : counters.lostPackets * 100 / totalPackets,
      jitterMs: counters.jitterMs,
      roundTripMs: counters.roundTripMs,
      availableOutgoingBps: counters.availableOutgoingBps,
      usesRelay: counters.usesRelay,
      localCandidateType: counters.localCandidateType,
      remoteCandidateType: counters.remoteCandidateType,
    );
    mediaMetrics.value = metrics;

    // El sondeo es frecuente; el log se limita a ~2 s.
    if (_lastLogAt != null &&
        now.difference(_lastLogAt!) < const Duration(seconds: 2)) {
      return;
    }
    if (counters.inBytes == 0 && counters.outBytes == 0) {
      return;
    }
    _lastLogAt = now;
    _diag('stats $metrics');
  }

  /// **Diagnóstico** (solo debug): lista todos los streams RTP y los contadores
  /// del nivel de transporte/par. Sirve para atribuir el tráfico que aparece en
  /// la red pero **no** en el stream de audio (p. ej. RTCP, padding, 2.º SSRC).
  void _auditStreams(List<Map<Object?, Object?>> maps) {
    final DateTime now = _clock.now();
    if (_lastStreamAuditAt != null &&
        now.difference(_lastStreamAuditAt!) < const Duration(seconds: 10)) {
      return;
    }
    _lastStreamAuditAt = now;
    final List<String> rtp = <String>[];
    final List<String> transports = <String>[];
    final List<String> pairs = <String>[];
    for (final Map<Object?, Object?> m in maps) {
      final Object? type = m['type'];
      if (type == 'inbound-rtp' || type == 'outbound-rtp') {
        final bool inbound = type == 'inbound-rtp';
        rtp.add(
          '${m['id']}[${m['kind'] ?? m['mediaType']}]'
          ' b=${inbound ? m['bytesReceived'] : m['bytesSent']}'
          ' p=${inbound ? m['packetsReceived'] : m['packetsSent']}',
        );
      } else if (type == 'transport') {
        transports.add('b.in=${m['bytesReceived']} b.out=${m['bytesSent']}');
      } else if (type == 'candidate-pair' && m['nominated'] == true) {
        pairs.add('b.in=${m['bytesReceived']} b.out=${m['bytesSent']}');
      }
    }
    _diag('audit rtp(${rtp.length}): $rtp');
    if (transports.isNotEmpty) {
      _diag('audit transport: $transports');
    }
    if (pairs.isNotEmpty) {
      _diag('audit pair: $pairs');
    }
  }

  /// Resumen al terminar: duración y datos/bitrate promedio de la llamada.
  void _logSummary() {
    if (_loggedSummary) {
      return;
    }
    _loggedSummary = true;
    final Duration? d = _elapsed();
    if (d == null || d.inMilliseconds < 1000) {
      return;
    }
    final double ms = d.inMilliseconds.toDouble();
    // Por dónde fue realmente la llamada: `host`/`srflx`/`prflx` (directo) o
    // `relay` (TURN). Es el dato que dice si TURN haría falta de verdad (C8.6).
    final IceSelectedPair? pair = _report.selectedPair;
    final String route = pair == null
        ? 'desconocido'
        : '${pair.localType.name} → ${pair.remoteType.name}'
              '${pair.usesRelay ? ' (TURN)' : ''}';
    _diag(
      'resumen llamada: duracion=${d.inSeconds}s '
      'datos.in=${(_totalInBytes / 1024).toStringAsFixed(1)}KB '
      'datos.out=${(_totalOutBytes / 1024).toStringAsFixed(1)}KB '
      'audio.in.prom=${(_totalInBytes * 8 / ms).toStringAsFixed(1)}kbps '
      'audio.out.prom=${(_totalOutBytes * 8 / ms).toStringAsFixed(1)}kbps '
      'pkt.in=$_totalInPackets pkt.out=$_totalOutPackets '
      'pps.in=${_lastInPps?.toStringAsFixed(1)} pps.out=${_lastOutPps?.toStringAsFixed(1)} '
      'camino=$route',
    );
  }

  /// Tasa por segundo a partir del delta de un contador entero y el tiempo.
  double? _rate(int now, int? prev, Duration? dt) {
    if (prev == null || dt == null || dt.inMilliseconds <= 0) {
      return null;
    }
    final int delta = now - prev;
    return delta < 0 ? null : delta * 1000 / dt.inMilliseconds;
  }

  /// Bits por segundo → kbps a partir del delta de bytes y el tiempo transcurrido.
  double? _kbps(int nowBytes, int? prevBytes, Duration? dt) {
    if (prevBytes == null || dt == null || dt.inMilliseconds <= 0) {
      return null;
    }
    final int delta = nowBytes - prevBytes;
    return delta < 0 ? null : delta * 8 / dt.inMilliseconds;
  }

  Duration? _elapsed() {
    final DateTime? start = _startedAt;
    return start == null ? null : _clock.now().difference(start);
  }

  void _emitIceConnected() {
    if (_iceReported) {
      return;
    }
    _iceReported = true;
    _emit(IceConnectivityEvent.iceConnected);
  }

  void _emit(IceConnectivityEvent event) {
    if (_stopped || _events.isClosed) {
      return;
    }
    if (event == IceConnectivityEvent.failed ||
        event == IceConnectivityEvent.closed) {
      _stopped = true;
      _poll?.cancel();
      _poll = null;
    }
    _events.add(event);
  }
}

/// Diagnóstico de conectividad, **solo en debug**.
void _diag(String message) {
  assert(() {
    debugPrint('[QBOLA-CALL] $message');
    return true;
  }());
}
