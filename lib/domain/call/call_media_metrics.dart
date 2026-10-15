// Métricas **reales** de una llamada (voz) derivadas de `getStats()` de WebRTC.
//
// Sustituyen la heurística «latencia al relay» del indicador de red por datos
// del propio medio: bitrate de audio, pérdida de paquetes, jitter, RTT del par
// y ancho de banda disponible. Es Dart puro y testeable: aquí solo viven el
// valor, los umbrales y el parser de contadores; los bitrates (que necesitan dos
// muestras) los calcula el monitor.

import 'package:qbola/domain/call/call_connectivity.dart';

/// Calidad de la **llamada** según métricas reales (peor de pérdida/jitter/RTT).
enum CallQuality {
  excellent('Excelente'),
  good('Buena'),
  fair('Justa'),
  poor('Pobre');

  const CallQuality(this.label);

  /// Etiqueta visible al usuario.
  final String label;
}

/// Umbrales (límite superior de cada nivel). `excellent` por debajo del primero.
const double kCallLossGood = 1; // %
const double kCallLossFair = 3;
const double kCallLossPoor = 5;
const double kCallJitterGood = 30; // ms
const double kCallJitterFair = 50;
const double kCallJitterPoor = 80;
const int kCallRttGood = 150; // ms
const int kCallRttFair = 300;
const int kCallRttPoor = 500;

/// Veredicto de calidad a partir de lo disponible. Toma el **peor** de los tres
/// indicadores; un indicador ausente no penaliza.
CallQuality callQualityOf({
  double? packetLossPercent,
  double? jitterMs,
  int? roundTripMs,
}) {
  final int level = <int>[
    _level(packetLossPercent, kCallLossGood, kCallLossFair, kCallLossPoor),
    _level(jitterMs, kCallJitterGood, kCallJitterFair, kCallJitterPoor),
    _level(
      roundTripMs?.toDouble(),
      kCallRttGood.toDouble(),
      kCallRttFair.toDouble(),
      kCallRttPoor.toDouble(),
    ),
  ].reduce((int a, int b) => a > b ? a : b);
  return CallQuality.values[level];
}

int _level(double? value, double good, double fair, double poor) {
  if (value == null) {
    return 0;
  }
  if (value < good) {
    return 0;
  }
  if (value < fair) {
    return 1;
  }
  if (value < poor) {
    return 2;
  }
  return 3;
}

/// Foto de las métricas de la llamada en un instante.
final class CallMediaMetrics {
  const CallMediaMetrics({
    required this.elapsed,
    this.inBytes = 0,
    this.outBytes = 0,
    this.inPackets = 0,
    this.outPackets = 0,
    this.audioInPps,
    this.audioOutPps,
    this.jitterBufferMs,
    this.audioInKbps,
    this.audioOutKbps,
    this.packetLossPercent,
    this.jitterMs,
    this.roundTripMs,
    this.availableOutgoingBps,
    this.usesRelay = false,
    this.localCandidateType,
    this.remoteCandidateType,
  });

  /// Tiempo desde el inicio de la negociación.
  final Duration elapsed;

  /// Bytes RTP recibidos/enviados por la llamada (datos usados).
  final int inBytes;
  final int outBytes;

  /// Paquetes RTP recibidos/enviados (acumulado). Permiten medir el `ptime`
  /// **efectivo**: con el bitrate, `paquetes/segundo` da el tamaño de paquete.
  final int inPackets;
  final int outPackets;

  /// Paquetes por segundo (calculado entre dos muestras consecutivas).
  final double? audioInPps;
  final double? audioOutPps;

  /// Retardo medio del **jitter buffer** de entrada, en ms (si el stack lo
  /// reporta: `jitterBufferDelay` / `jitterBufferEmittedCount`).
  final double? jitterBufferMs;

  /// Bitrate de audio entrante/saliente, en kbps (necesita dos muestras).
  final double? audioInKbps;
  final double? audioOutKbps;

  /// Pérdida de paquetes entrantes, en % (0..100).
  final double? packetLossPercent;

  /// Jitter RTP entrante, en ms.
  final double? jitterMs;

  /// RTT del par seleccionado, en ms.
  final int? roundTripMs;

  /// Ancho de banda saliente estimado por WebRTC, en bits/s.
  final int? availableOutgoingBps;

  /// `true` si el par pasa por **relay** (TURN), no directo P2P.
  final bool usesRelay;

  /// Tipo del candidato **local** del par seleccionado (`host`/`srflx`/`prflx`/
  /// `relay`), o `null` mientras no haya par. Con [remoteCandidateType] dice por
  /// dónde fue realmente la llamada (p. ej. `srflx → srflx`).
  final IceCandidateType? localCandidateType;
  final IceCandidateType? remoteCandidateType;

  /// Veredicto de calidad (peor de pérdida/jitter/RTT).
  CallQuality get quality => callQualityOf(
    packetLossPercent: packetLossPercent,
    jitterMs: jitterMs,
    roundTripMs: roundTripMs,
  );

  @override
  String toString() =>
      'CallMediaMetrics(t=${elapsed.inSeconds}s, in=${audioInKbps?.toStringAsFixed(1)}kbps, '
      'out=${audioOutKbps?.toStringAsFixed(1)}kbps, loss=${packetLossPercent?.toStringAsFixed(1)}%, '
      'jitter=${jitterMs?.toStringAsFixed(1)}ms, rtt=${roundTripMs}ms, '
      'bytes=$inBytes/$outBytes, pps=${audioInPps?.toStringAsFixed(1)}/${audioOutPps?.toStringAsFixed(1)}, '
      'pkts=$inPackets/$outPackets, jb=${jitterBufferMs?.toStringAsFixed(1)}ms, relay=$usesRelay, '
      'par=${localCandidateType?.name}→${remoteCandidateType?.name})';
}

/// Contadores **crudos** de una muestra de `getStats()`.
///
/// No incluye bitrates: se calculan comparando dos muestras consecutivas.
final class CallMediaCounters {
  const CallMediaCounters({
    required this.inBytes,
    required this.outBytes,
    required this.inPackets,
    required this.outPackets,
    required this.lostPackets,
    this.jitterMs,
    this.jitterBufferMs,
    this.roundTripMs,
    this.availableOutgoingBps,
    this.usesRelay = false,
    this.localCandidateType,
    this.remoteCandidateType,
  });

  final int inBytes;
  final int outBytes;
  final int inPackets;
  final int outPackets;
  final int lostPackets;
  final double? jitterMs;
  final double? jitterBufferMs;
  final int? roundTripMs;
  final int? availableOutgoingBps;
  final bool usesRelay;

  /// Tipos del par seleccionado (para saber si la ruta es directa o relay).
  final IceCandidateType? localCandidateType;
  final IceCandidateType? remoteCandidateType;
}

/// Extrae los contadores de audio y del par seleccionado de `getStats()`.
CallMediaCounters parseMediaCounters(Iterable<Map<Object?, Object?>> stats) {
  final List<Map<Object?, Object?>> all = stats.toList();
  final Map<Object?, Object?>? inRtp = _audio(all, 'inbound-rtp');
  final Map<Object?, Object?>? outRtp = _audio(all, 'outbound-rtp');
  final IceSelectedPair? pair = parseSelectedPair(all);
  final Map<Object?, Object?>? pairReport = _pairReport(all);
  final double? jitterSeconds = _double(inRtp?['jitter']);
  return CallMediaCounters(
    inBytes: _int(inRtp?['bytesReceived']) ?? 0,
    outBytes: _int(outRtp?['bytesSent']) ?? 0,
    inPackets: _int(inRtp?['packetsReceived']) ?? 0,
    outPackets: _int(outRtp?['packetsSent']) ?? 0,
    lostPackets: _int(inRtp?['packetsLost']) ?? 0,
    jitterMs: jitterSeconds == null ? null : jitterSeconds * 1000,
    jitterBufferMs: _jitterBufferMs(inRtp),
    roundTripMs: pair?.roundTripMillis,
    availableOutgoingBps: _int(pairReport?['availableOutgoingBitrate']),
    usesRelay: pair?.usesRelay ?? false,
    localCandidateType: pair?.localType,
    remoteCandidateType: pair?.remoteType,
  );
}

/// Primer informe `inbound-rtp`/`outbound-rtp` de audio (o sin `kind`).
Map<Object?, Object?>? _audio(
  List<Map<Object?, Object?>> all,
  String type,
) {
  for (final Map<Object?, Object?> entry in all) {
    if (entry['type'] != type) {
      continue;
    }
    final Object? kind = entry['kind'] ?? entry['mediaType'];
    if (kind == null || kind == 'audio') {
      return entry;
    }
  }
  return null;
}

/// Informe del `candidate-pair` nominado y correcto (o el primero).
Map<Object?, Object?>? _pairReport(List<Map<Object?, Object?>> all) {
  Map<Object?, Object?>? fallback;
  for (final Map<Object?, Object?> entry in all) {
    if (entry['type'] != 'candidate-pair') {
      continue;
    }
    if (entry['nominated'] == true && entry['state'] == 'succeeded') {
      return entry;
    }
    fallback ??= entry;
  }
  return fallback;
}

int? _int(Object? value) => value is num ? value.toInt() : null;

double? _double(Object? value) => value is num ? value.toDouble() : null;

/// Retardo medio del jitter buffer de entrada (ms) a partir de los contadores
/// acumulados `jitterBufferDelay` (s) y `jitterBufferEmittedCount`.
double? _jitterBufferMs(Map<Object?, Object?>? inRtp) {
  final double? delaySeconds = _double(inRtp?['jitterBufferDelay']);
  final double? emitted = _double(inRtp?['jitterBufferEmittedCount']);
  if (delaySeconds == null || emitted == null || emitted <= 0) {
    return null;
  }
  return delaySeconds / emitted * 1000;
}

/// Codec de audio **negociado** (`codec` stat), con su `sdpFmtpLine` si lo trae.
///
/// El `fmtp` es donde viven los parámetros reales de Opus (`useinbandfec`,
/// `minptime`, `maxaveragebitrate`…). Devuelve `null` si no hay ninguno.
({String mimeType, String? fmtp})? parseNegotiatedAudioCodec(
  Iterable<Map<Object?, Object?>> stats,
) {
  for (final Map<Object?, Object?> entry in stats) {
    if (entry['type'] != 'codec') {
      continue;
    }
    final Object? kind = entry['kind'] ?? entry['mediaType'];
    final Object? mime = entry['mimeType'];
    if (mime is! String || !mime.toLowerCase().contains('audio')) {
      continue;
    }
    if (kind is String && kind.isNotEmpty && kind != 'audio') {
      continue;
    }
    final Object? fmtp = entry['sdpFmtpLine'];
    return (mimeType: mime, fmtp: fmtp is String ? fmtp : null);
  }
  return null;
}
