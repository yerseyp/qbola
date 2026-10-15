import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:qbola/infra/call/turn_credentials.dart';

/// Configuración ICE (STUN/TURN) de las llamadas (Fase 7.1).
///
/// **STUN** es público y se fija por `--dart-define` (solo la URL, que no es
/// secreta):
///
/// ```
/// --dart-define=QBOLA_STUN_URL=stun:stun.example.org:3478
/// ```
///
/// **TURN** no se configura aquí: sus credenciales son **temporales** y las
/// emite el relay por llamada ([TurnCredentialsSource]). Así no hay usuario ni
/// contraseña dentro del APK y se pueden rotar cuando haga falta.
const String kStunUrl = String.fromEnvironment(
  'QBOLA_STUN_URL',
  defaultValue: 'stun:stun.l.google.com:19302',
);

/// Servidores ICE para [RTCPeerConnection].
///
/// Siempre incluye el STUN (para intentar la conexión **directa** P2P); añade
/// el TURN (de retransmisión) solo si hay credenciales vigentes.
List<Map<String, dynamic>> buildIceServers({TurnCredentials? turn}) =>
    <Map<String, dynamic>>[
      <String, dynamic>{
        'urls': <String>[kStunUrl],
      },
      if (turn != null)
        <String, dynamic>{
          'urls': turn.urls,
          'username': turn.username,
          'credential': turn.credential,
        },
    ];

/// Configuración completa del par.
Map<String, dynamic> buildRtcConfiguration({TurnCredentials? turn}) =>
    <String, dynamic>{
      'iceServers': buildIceServers(turn: turn),
      'sdpSemantics': 'unified-plan',
      // Sin bundlePolicy explícita: los valores por defecto del stack son
      // correctos para voz 1:1.
    };
