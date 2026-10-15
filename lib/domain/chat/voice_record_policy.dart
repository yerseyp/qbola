// Reglas del gesto de **grabación de voz** (estilo WhatsApp), en Dart puro.
//
// No conoce widgets ni la grabadora: solo decide, a partir del desplazamiento
// del dedo y del tiempo transcurrido, si la grabación se cancela, se bloquea o
// se envía al soltar. Así las cuatro reglas del gesto se pueden fijar con tests.

/// Qué hacer al **soltar** el dedo mientras se graba.
enum VoiceRecordRelease {
  /// Enviar el audio.
  send,

  /// Descartarlo (se deslizó a la izquierda, o fue demasiado corto).
  discard,

  /// No hacer nada: la grabación quedó **bloqueada** y sigue en curso.
  keep,
}

/// Deslizamiento horizontal (px lógicos) hacia la izquierda que **cancela**.
const double kVoiceRecordCancelDx = 90;

/// Deslizamiento vertical hacia arriba (px lógicos) que **bloquea**.
const double kVoiceRecordLockDy = 70;

/// Duración mínima de un mensaje de voz: por debajo se descarta (evita notas
/// vacías por un toque accidental).
const Duration kMinVoiceDuration = Duration(seconds: 1);

/// `true` si el desplazamiento horizontal [dx] cancela la grabación.
///
/// Una grabación **ya bloqueada** no se cancela con el dedo: se cierra con los
/// botones.
bool voiceRecordCancels({required double dx, required bool locked}) =>
    !locked && dx <= -kVoiceRecordCancelDx;

/// `true` si el desplazamiento vertical [dy] (hacia arriba) bloquea.
bool voiceRecordLocks({required double dy}) => dy <= -kVoiceRecordLockDy;

/// Decide el resultado de **soltar** el dedo.
VoiceRecordRelease voiceRecordRelease({
  required bool locked,
  required bool cancelling,
  required Duration elapsed,
  Duration minDuration = kMinVoiceDuration,
}) {
  if (locked) {
    return VoiceRecordRelease.keep;
  }
  if (cancelling || elapsed < minDuration) {
    return VoiceRecordRelease.discard;
  }
  return VoiceRecordRelease.send;
}
