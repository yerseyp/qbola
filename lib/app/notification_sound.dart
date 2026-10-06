import 'package:just_audio/just_audio.dart';

/// Reproduce el sonido de "mensaje nuevo".
///
/// Usa `just_audio` con un único reproductor reutilizado: preparar el asset una
/// vez y luego rebobinarlo en cada aviso es lo más barato. Es *best-effort*: si
/// el audio falla (o la plataforma no lo soporta), no afecta a la mensajería.
final class NotificationSound {
  NotificationSound();

  /// Asset del sonido de notificación.
  static const String asset = 'assets/sounds/notificacion.mp3';

  final AudioPlayer _player = AudioPlayer();
  bool _ready = false;

  /// Reproduce el sonido desde el principio.
  Future<void> play() async {
    try {
      if (!_ready) {
        await _player.setAsset(asset);
        _ready = true;
      }
      await _player.seek(Duration.zero);
      await _player.play();
    } catch (_) {
      // Silencioso: el sonido es opcional.
    }
  }

  Future<void> dispose() => _player.dispose();
}
