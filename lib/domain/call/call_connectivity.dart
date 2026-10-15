/// Conectividad de una llamada (C3): ICE, candidate pair y política de timeouts.
///
/// Dart puro y sin dependencias de `flutter_webrtc`: los parsers reciben mapas
/// genéricos (como los que produce `RTCPeerConnection.getStats()`), de modo que
/// son **testeables** sin dispositivo. El monitor que los alimenta vive en
/// `lib/infra/call/ice_connectivity_monitor.dart`.
///
/// **Privacidad:** este modelo **no** guarda direcciones IP; solo tipos de
/// candidato, protocolo, RTT y selección.
library;

import 'package:qbola/domain/call/call_state_machine.dart';
import 'package:qbola/domain/models/call_signal.dart';

// ---------------------------------------------------------------------------
// Timeouts separados (C3)
// ---------------------------------------------------------------------------

/// Señalización: esperando la `answer` del par (estado `outgoing`).
const Duration kCallSignalingTimeout = Duration(seconds: 30);

/// Llamada entrante sonando (estado `ringing`, sin respuesta local).
const Duration kCallRingTimeout = Duration(seconds: 45);

/// Negociación ICE/DTLS (estado `connecting`, ICE aún sin conectar).
const Duration kCallIceTimeout = Duration(seconds: 20);

/// ICE conectado pero **sin media** todavía (sub-fase de `connecting`).
const Duration kCallMediaTimeout = Duration(seconds: 10);

/// Gracia tras un `disconnected` transitorio antes de declarar fallo.
const Duration kCallDisconnectGrace = Duration(seconds: 5);

/// Fase de timeout activa según el estado.
enum CallTimeoutKind { none, signaling, ringing, ice, media }

/// Qué timeout corresponde al [state] actual.
///
/// Dentro de `connecting` se distinguen dos fases: ICE (`iceReached == false`)
/// y media (`iceReached == true`). **No** se usa un único 45 s para todo.
CallTimeoutKind callTimeoutKind(CallState state, {required bool iceReached}) {
  switch (state) {
    case CallState.outgoing:
      return CallTimeoutKind.signaling;
    case CallState.ringing:
      return CallTimeoutKind.ringing;
    case CallState.connecting:
      return iceReached ? CallTimeoutKind.media : CallTimeoutKind.ice;
    default:
      return CallTimeoutKind.none;
  }
}

/// Duración del [kind] de timeout.
Duration callTimeoutDuration(CallTimeoutKind kind) => switch (kind) {
  CallTimeoutKind.none => Duration.zero,
  CallTimeoutKind.signaling => kCallSignalingTimeout,
  CallTimeoutKind.ringing => kCallRingTimeout,
  CallTimeoutKind.ice => kCallIceTimeout,
  CallTimeoutKind.media => kCallMediaTimeout,
};

// ---------------------------------------------------------------------------
// Estados ICE
// ---------------------------------------------------------------------------

/// Fase de `iceConnectionState` (mapeada del enum de WebRTC).
enum IceConnectionPhase {
  newState,
  checking,
  connected,
  completed,
  failed,
  disconnected,
  closed,
}

/// Mapea el nombre del enum `RTCIceConnectionState` a [IceConnectionPhase].
IceConnectionPhase? parseIceConnectionPhase(String enumName) =>
    switch (enumName) {
      'RTCIceConnectionStateNew' => IceConnectionPhase.newState,
      'RTCIceConnectionStateChecking' => IceConnectionPhase.checking,
      'RTCIceConnectionStateConnected' => IceConnectionPhase.connected,
      'RTCIceConnectionStateCompleted' => IceConnectionPhase.completed,
      'RTCIceConnectionStateFailed' => IceConnectionPhase.failed,
      'RTCIceConnectionStateDisconnected' => IceConnectionPhase.disconnected,
      'RTCIceConnectionStateClosed' => IceConnectionPhase.closed,
      _ => null,
    };

/// Tipo de candidato ICE.
enum IceCandidateType { host, srflx, prflx, relay, unknown }

/// Protocolo de transporte del candidato.
enum IceTransportProtocol { udp, tcp, unknown }

/// Par de candidatos **seleccionado**, sin direcciones IP.
final class IceSelectedPair {
  const IceSelectedPair({
    required this.localType,
    required this.remoteType,
    required this.protocol,
    required this.roundTripMillis,
    required this.nominated,
  });

  final IceCandidateType localType;
  final IceCandidateType remoteType;
  final IceTransportProtocol protocol;

  /// RTT del par en milisegundos (`currentRoundTripTime`), si está disponible.
  final int? roundTripMillis;
  final bool nominated;

  /// `true` si hay un componente **relay** (TURN) implicado.
  bool get usesRelay =>
      localType == IceCandidateType.relay ||
      remoteType == IceCandidateType.relay;

  @override
  String toString() =>
      'IceSelectedPair(local: ${localType.name}, remote: ${remoteType.name}, '
      'proto: ${protocol.name}, rtt: ${roundTripMillis}ms, '
      'nominated: $nominated)';
}

/// Informe de conectividad de una llamada (sin IPs).
final class IceConnectivityReport {
  const IceConnectivityReport({
    this.icePhase = IceConnectionPhase.newState,
    this.selectedPair,
    this.mediaFlowing = false,
    this.connectionTime,
  });

  final IceConnectionPhase icePhase;
  final IceSelectedPair? selectedPair;

  /// Se recibió media entrante (RTP de audio) — el criterio real de `connected`.
  final bool mediaFlowing;

  /// Tiempo desde el inicio de la negociación hasta la primera media.
  final Duration? connectionTime;

  IceConnectivityReport copyWith({
    IceConnectionPhase? icePhase,
    IceSelectedPair? selectedPair,
    bool? mediaFlowing,
    Duration? connectionTime,
  }) => IceConnectivityReport(
    icePhase: icePhase ?? this.icePhase,
    selectedPair: selectedPair ?? this.selectedPair,
    mediaFlowing: mediaFlowing ?? this.mediaFlowing,
    connectionTime: connectionTime ?? this.connectionTime,
  );

  @override
  String toString() =>
      'IceConnectivityReport(phase: ${icePhase.name}, pair: $selectedPair, '
      'media: $mediaFlowing, time: ${connectionTime?.inMilliseconds}ms)';
}

// ---------------------------------------------------------------------------
// Parsers de estadísticas (puros)
// ---------------------------------------------------------------------------

/// Tipo de candidato a partir de `candidateType`.
IceCandidateType parseCandidateType(Object? raw) => switch (raw) {
  'host' => IceCandidateType.host,
  'srflx' => IceCandidateType.srflx,
  'prflx' => IceCandidateType.prflx,
  'relay' => IceCandidateType.relay,
  _ => IceCandidateType.unknown,
};

/// Protocolo a partir de `protocol`.
IceTransportProtocol parseTransportProtocol(Object? raw) => switch (raw) {
  'udp' => IceTransportProtocol.udp,
  'tcp' => IceTransportProtocol.tcp,
  _ => IceTransportProtocol.unknown,
};

/// Informe de estadísticas de `getStats()`: `id`, `type` y valores.
typedef StatsEntry = ({String id, String type, Map<Object?, Object?> values});

/// Aplana los informes de `getStats()` a mapas para [parseSelectedPair] y
/// [hasInboundAudio].
///
/// **Propaga el `id`** de cada informe: es la clave que enlazan
/// `localCandidateId`/`remoteCandidateId` de los `candidate-pair`. Si se omite,
/// los tipos de candidato quedan `unknown` (bug hallado en dispositivo, C4).
List<Map<Object?, Object?>> flattenStats(Iterable<StatsEntry> reports) =>
    reports
        .map(
          (StatsEntry report) => <Object?, Object?>{
            'id': report.id,
            'type': report.type,
            ...report.values,
          },
        )
        .toList();

/// Par de candidatos seleccionado a partir de las estadísticas de WebRTC.
///
/// Busca un `candidate-pair` con `state == succeeded`, resuelve sus candidatos
/// `local`/`remote` y devuelve tipos, protocolo y RTT. **Nunca** direcciones.
IceSelectedPair? parseSelectedPair(
  Iterable<Map<Object?, Object?>> stats,
) {
  final List<Map<Object?, Object?>> all = stats.toList();
  Map<Object?, Object?>? best;
  for (final Map<Object?, Object?> entry in all) {
    if (entry['type'] != 'candidate-pair') {
      continue;
    }
    if (entry['state'] != 'succeeded' && entry['state'] != 'in-progress') {
      continue;
    }
    final bool nominated = entry['nominated'] == true;
    best ??= entry;
    if (nominated) {
      best = entry;
      break;
    }
  }
  if (best == null) {
    return null;
  }
  final Map<Object?, Object?>? local = _findById(all, best['localCandidateId']);
  final Map<Object?, Object?>? remote = _findById(all, best['remoteCandidateId']);
  return IceSelectedPair(
    localType: parseCandidateType(local?['candidateType']),
    remoteType: parseCandidateType(remote?['candidateType']),
    protocol: parseTransportProtocol(
      local?['protocol'] ?? remote?['protocol'],
    ),
    roundTripMillis: _secondsToMillis(best['currentRoundTripTime']),
    nominated: best['nominated'] == true,
  );
}

/// `true` si hay RTP de **audio** entrante (media efectiva, no solo ICE).
///
/// El estado WebRTC se considera `connected` de verdad solo cuando esto es
/// `true` (evita falsos positivos de ICE en NAT/móvil).
bool hasInboundAudio(Iterable<Map<Object?, Object?>> stats) {
  for (final Map<Object?, Object?> entry in stats) {
    if (entry['type'] != 'inbound-rtp') {
      continue;
    }
    final Object? kind = entry['kind'] ?? entry['mediaType'];
    if (kind != 'audio') {
      continue;
    }
    final num received =
        (entry['bytesReceived'] as num?) ??
        (entry['packetsReceived'] as num?) ??
        0;
    if (received > 0) {
      return true;
    }
  }
  return false;
}

Map<Object?, Object?>? _findById(
  List<Map<Object?, Object?>> all,
  Object? id,
) {
  if (id == null) {
    return null;
  }
  for (final Map<Object?, Object?> entry in all) {
    if (entry['id'] == id) {
      return entry;
    }
  }
  return null;
}

int? _secondsToMillis(Object? raw) {
  if (raw is num) {
    return (raw * 1000).round();
  }
  return null;
}

// ---------------------------------------------------------------------------
// Buffer de candidatos ICE remotos (C4)
// ---------------------------------------------------------------------------

/// Qué hacer con un candidato ICE remoto recién recibido.
enum IceCandidateDisposition {
  /// Hay SDP remoto aplicado: se puede hacer `addCandidate` ya.
  apply,

  /// Aún no hay SDP remoto (p. ej. el receptor sigue en `ringing`): se retiene.
  buffered,

  /// Ya se aplicó o ya está retenido: no se procesa de nuevo.
  duplicate,
}

/// Retiene los candidatos ICE remotos que llegan **antes** de aplicar el SDP
/// remoto y los entrega en orden cuando ya se pueden aplicar.
///
/// Sin esto, los candidatos que llegan mientras el receptor aún suena
/// (`ringing`, con el peer connection todavía sin SDP remoto) se descartaban y
/// se perdía un camino de conectividad completo: la llamada solo conectaba en
/// un sentido (bug hallado en dispositivo durante C4).
///
/// Dart puro y sin `flutter_webrtc`: testeable sin dispositivo.
final class IceCandidateBuffer {
  /// `false` hasta que el SDP remoto está aplicado.
  bool _remoteReady = false;

  /// Candidatos retenidos por `callId`, en orden de llegada.
  final Map<String, List<CallSignal>> _pending = <String, List<CallSignal>>{};

  /// Claves ya vistas (retenidas o aplicadas), para no duplicar.
  final Set<String> _seen = <String>{};

  /// El SDP remoto ya está aplicado: los siguientes candidatos se aplican al
  /// instante y lo retenido se puede volcar con [flush].
  void markRemoteReady() {
    _remoteReady = true;
  }

  /// Descarta todo. Se invoca al terminar la llamada: el buffer no sobrevive.
  void reset() {
    _remoteReady = false;
    _pending.clear();
    _seen.clear();
  }

  /// Registra [signal] y decide su destino (ver [IceCandidateDisposition]).
  IceCandidateDisposition accept(CallSignal signal) {
    if (!_seen.add(_key(signal))) {
      return IceCandidateDisposition.duplicate;
    }
    if (!_remoteReady) {
      _pending.putIfAbsent(signal.callId, () => <CallSignal>[]).add(signal);
      return IceCandidateDisposition.buffered;
    }
    return IceCandidateDisposition.apply;
  }

  /// Candidatos retenidos para [callId], en orden de llegada; deja de retenerlos
  /// (no volverán a entregarse).
  List<CallSignal> flush(String callId) =>
      _pending.remove(callId) ?? const <CallSignal>[];

  /// Cuántos candidatos siguen retenidos para [callId].
  int pendingCount(String callId) => _pending[callId]?.length ?? 0;

  String _key(CallSignal signal) =>
      '${signal.callId}|${signal.sdpMid}|${signal.sdpMLineIndex}|'
      '${signal.candidate}';
}
