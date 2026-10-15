import 'package:just_audio/just_audio.dart';

/// Tono de llamada: *ringback* saliente / *ringtone* entrante, y la señal de
/// **ocupado**.
///
/// El tono de llamada suena **en bucle** mientras la llamada suena (saliente o
/// entrante) y se detiene al conectar o al terminar; la señal de **ocupado**
/// suena **una vez** al recibir `busy`. Es *best-effort*: si el audio falla, la
/// llamada sigue igual.
final class CallTone {
  /// Señal de "ocupado" (el par remoto está en otra llamada).
  static const String busyAsset =
      'assets/sounds/freesound_community-busy-signal_europe-105991.mp3';

  final AudioPlayer _player = AudioPlayer();

  /// Asset del tono en bucle que suena ahora (`null` si no hay ninguno).
  String? _ringtoneAsset;

  /// Hay algún sonido sonando (tono en bucle o señal de ocupado).
  bool _playing = false;

  /// Empieza a sonar el tono [asset] en bucle (idempotente por asset).
  ///
  /// Si ya suena otro tono (p. ej. el usuario cambió el ajuste, o venía de una
  /// señal de ocupado), lo reemplaza.
  Future<void> start(String asset) async {
    if (_playing && _ringtoneAsset == asset) {
      return;
    }
    _playing = true;
    _ringtoneAsset = asset;
    try {
      await _player.stop();
      await _player.setAsset(asset);
      await _player.setLoopMode(LoopMode.one);
      await _player.setVolume(0.7);
      await _player.play();
    } catch (_) {
      _playing = false;
      _ringtoneAsset = null;
    }
  }

  /// Reproduce la **señal de ocupado** una sola vez.
  Future<void> playBusy() async {
    _playing = true;
    _ringtoneAsset = null;
    try {
      await _player.stop();
      await _player.setAsset(busyAsset);
      await _player.setLoopMode(LoopMode.off);
      await _player.setVolume(0.7);
      await _player.play();
    } catch (_) {
      _playing = false;
    }
  }

  /// Detiene el tono (idempotente).
  Future<void> stop() async {
    if (!_playing) {
      return;
    }
    _playing = false;
    _ringtoneAsset = null;
    try {
      await _player.stop();
    } catch (_) {
      // Silencioso: el tono es opcional.
    }
  }

  Future<void> dispose() async {
    await stop();
    await _player.dispose();
  }
}
