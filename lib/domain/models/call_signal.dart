/// Tipo de señal de una llamada (Fase 7.1).
enum CallSignalType {
  /// Invitación a llamar (aún sin SDP).
  ring,

  /// Oferta SDP del llamante.
  offer,

  /// Respuesta SDP del llamado.
  answer,

  /// Candidato ICE (*trickle*).
  ice,

  /// Fin de la llamada.
  hangup,

  /// El destinatario está en otra llamada.
  busy,

  /// El par pone la llamada **en espera** (pausa).
  hold,

  /// El par **reanuda** la llamada tras una pausa.
  resume,
}

/// Señal intercambiada entre dos identidades para negociar una llamada.
///
/// Es un mensaje **plano y serializable**; el cifrado y la firma los aplica la
/// capa de transporte (`CallSignaling`). `callId` identifica la llamada concreta
/// para descartar señales de sesiones anteriores.
final class CallSignal {
  const CallSignal({
    required this.type,
    required this.callId,
    this.sdp,
    this.candidate,
    this.sdpMid,
    this.sdpMLineIndex,
    this.reason,
  });

  /// Invitación a llamar (sin SDP todavía).
  const CallSignal.ring(this.callId)
    : type = CallSignalType.ring,
      sdp = null,
      candidate = null,
      sdpMid = null,
      sdpMLineIndex = null,
      reason = null;

  /// Fin de la llamada.
  const CallSignal.hangup(this.callId, {this.reason})
    : type = CallSignalType.hangup,
      sdp = null,
      candidate = null,
      sdpMid = null,
      sdpMLineIndex = null;

  /// El par pone la llamada en espera (pausa).
  const CallSignal.hold(this.callId)
    : type = CallSignalType.hold,
      sdp = null,
      candidate = null,
      sdpMid = null,
      sdpMLineIndex = null,
      reason = null;

  /// El par reanuda la llamada tras una pausa.
  const CallSignal.resume(this.callId)
    : type = CallSignalType.resume,
      sdp = null,
      candidate = null,
      sdpMid = null,
      sdpMLineIndex = null,
      reason = null;

  final CallSignalType type;

  /// Identificador de la llamada.
  final String callId;

  /// SDP de una `offer`/`answer`.
  final String? sdp;

  /// Candidato ICE (*trickle*) y sus índices.
  final String? candidate;
  final String? sdpMid;
  final int? sdpMLineIndex;

  /// Motivo opcional (p. ej. en `hangup`).
  final String? reason;

  Map<String, dynamic> toJson() => <String, dynamic>{
    't': type.name,
    'id': callId,
    if (sdp != null) 'sdp': sdp,
    if (candidate != null) 'cand': candidate,
    if (sdpMid != null) 'mid': sdpMid,
    if (sdpMLineIndex != null) 'mline': sdpMLineIndex,
    if (reason != null) 'why': reason,
  };

  static CallSignal fromJson(Map<String, dynamic> json) => CallSignal(
    type: CallSignalType.values.firstWhere(
      (CallSignalType value) => value.name == json['t'],
      orElse: () => CallSignalType.hangup,
    ),
    callId: (json['id'] as String?) ?? '',
    sdp: json['sdp'] as String?,
    candidate: json['cand'] as String?,
    sdpMid: json['mid'] as String?,
    sdpMLineIndex: (json['mline'] as num?)?.toInt(),
    reason: json['why'] as String?,
  );
}
