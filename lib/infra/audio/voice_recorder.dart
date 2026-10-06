import 'package:record/record.dart';

/// Mensajes de voz (P2.4). Contrato y límites en `docs/p2-4-audio.md`.

/// Bitrate objetivo del mensaje de voz (bps). 24 kbps mono (AAC-LC): voz
/// inteligible con clips que caben en un único `Envelope v1`.
const int kVoiceBitRate = 24000;

/// Frecuencia de muestreo del mensaje de voz (Hz).
const int kVoiceSampleRate = 44100;

/// Duración máxima de un mensaje de voz **inline** (ver §2 del contrato).
/// Pasado este tiempo la grabación se detiene sola.
const Duration kMaxVoiceDuration = Duration(seconds: 20);

/// Extensión/contenedor del mensaje de voz (AAC-LC en M4A).
const String kVoiceFileExtension = 'm4a';

/// MIME del contenedor M4A. Es el `contentType` del blob local del audio.
const String kVoiceMimeType = 'audio/mp4';

/// Adaptador fino sobre `record`: graba mensajes de voz en M4A (AAC-LC).
///
/// No conoce el reloj, el almacén ni la UI: solo abre/micro y produce un
/// fichero temporal. La app decide cuándo enviarlo o descartarlo.
final class VoiceRecorder {
  VoiceRecorder([AudioRecorder? recorder])
    : _recorder = recorder ?? AudioRecorder();

  final AudioRecorder _recorder;

  /// Comprueba y, si hace falta, **solicita** el permiso de micrófono.
  Future<bool> ensurePermission() => _recorder.hasPermission();

  /// Empieza a grabar en [path] (debe terminar en [kVoiceFileExtension]).
  Future<void> start(String path) => _recorder.start(
    const RecordConfig(
      encoder: AudioEncoder.aacLc,
      bitRate: kVoiceBitRate,
      sampleRate: kVoiceSampleRate,
      numChannels: 1,
    ),
    path: path,
  );

  /// Detiene la grabación y devuelve la ruta del fichero, o `null`.
  Future<String?> stop() => _recorder.stop();

  /// Detiene la grabación y **borra** el fichero producido.
  Future<void> cancel() => _recorder.cancel();

  Future<void> dispose() => _recorder.dispose();
}
