import 'dart:convert';
import 'dart:typed_data';

import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/models/envelope_constants.dart'
    show kTtlMinSeconds;

/// Versión del descriptor de despertar de llamada.
const int kCallWakeVersionV1 = 1;

/// Tipo `ring`: invitación a llamar (aún sin SDP).
const String kCallWakeTypeRing = 'ring';

/// Vida útil del sobre de despertar: la **mínima** que admite el protocolo
/// ([kTtlMinSeconds] = 60 s), para que un aviso de llamada no despierte al
/// receptor cuando la llamada ya terminó.
const Duration kCallWakeTtl = Duration(seconds: kTtlMinSeconds);

/// **Descriptor de despertar de llamada (C8.2).**
///
/// Es el **cuerpo cifrado E2E** del sobre con `kind='call'`. Contiene lo mínimo
/// para que el receptor **despierte** y pueda **recuperar** la llamada; **no**
/// lleva SDP, ICE ni ningún dato de la sesión WebRTC — eso sigue viajando por el
/// canal Broadcast de señalización (`qbola-call-<conversationId>`).
///
/// El `callId` es el **mismo** que usan las señales del Broadcast: permite al
/// receptor correlacionar el aviso con la llamada (y descartar avisos viejos).
///
/// Serialización: JSON compacto UTF-8 `{"v":1,"t":"ring","id":<callId>,"ts":<ms>}`
/// (≈ 55 B). Deliberadamente legible y diminuto.
final class CallWake {
  const CallWake({
    required this.callId,
    required this.timestampMs,
    this.type = kCallWakeTypeRing,
    this.version = kCallWakeVersionV1,
  });

  /// Versión del descriptor.
  final int version;

  /// Tipo de despertar (`ring`).
  final String type;

  /// Identificador de la llamada (mismo que la señalización Broadcast).
  final String callId;

  /// Instante de emisión (ms, UTC). Ayuda a descartar avisos obsoletos.
  final int timestampMs;

  Uint8List encode() => Uint8List.fromList(
    utf8.encode(
      jsonEncode(<String, Object>{
        'v': version,
        't': type,
        'id': callId,
        'ts': timestampMs,
      }),
    ),
  );

  /// Decodifica un descriptor. Lanza [InvalidPayload] si está malformado.
  static CallWake decode(Uint8List bytes) {
    final Object? raw;
    try {
      raw = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw const InvalidPayload('despertar de llamada no es JSON UTF-8');
    }
    if (raw is! Map) {
      throw const InvalidPayload('despertar de llamada no es un objeto');
    }
    final Object? v = raw['v'];
    final Object? type = raw['t'];
    final Object? callId = raw['id'];
    final Object? ts = raw['ts'];
    if (v is! int || v != kCallWakeVersionV1) {
      throw UnsupportedVersion('versión de despertar ${v ?? '?'}');
    }
    if (type is! String || type.isEmpty) {
      throw const InvalidPayload('despertar de llamada sin tipo');
    }
    if (callId is! String || callId.isEmpty) {
      throw const InvalidPayload('despertar de llamada sin callId');
    }
    if (ts is! int) {
      throw const InvalidPayload('despertar de llamada sin instante');
    }
    return CallWake(
      callId: callId,
      timestampMs: ts,
      type: type,
      version: v,
    );
  }

  @override
  bool operator ==(Object other) =>
      other is CallWake &&
      other.version == version &&
      other.type == type &&
      other.callId == callId &&
      other.timestampMs == timestampMs;

  @override
  int get hashCode => Object.hash(version, type, callId, timestampMs);

  @override
  String toString() => 'CallWake($type, $callId, $timestampMs)';
}
