/// **FV2 · Visor de vídeo interno.**
///
/// Reproduce el vídeo **dentro** de Qbolá (nunca delega en un reproductor
/// externo). Los bytes llegan ya descifrados; se escriben en un temporal para
/// que `video_player` pueda abrirlo y se borran al cerrar.
///
/// Controles: play/pausa, búsqueda (seek), progreso, volumen/silencio y
/// pantalla completa con **rotación libre**; los controles se ocultan solos.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qbola/ui/components/file_type_visual.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';
import 'package:qbola/ui/viewer/file_viewer.dart';
import 'package:qbola/ui/viewer/viewer_temp_file.dart';
import 'package:video_player/video_player.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// Todas las orientaciones: el vídeo se adapta a como gire el dispositivo.
const List<DeviceOrientation> _allOrientations = <DeviceOrientation>[
  DeviceOrientation.portraitUp,
  DeviceOrientation.portraitDown,
  DeviceOrientation.landscapeLeft,
  DeviceOrientation.landscapeRight,
];

/// Visor interno de vídeo (familia `video`).
final class VideoViewer implements FileViewer {
  const VideoViewer();

  @override
  bool supports(FileVisual visual) => visual.family == FileVisualFamily.video;

  @override
  Future<void> open(BuildContext context, FileViewerArgs args) {
    return Navigator.of(context).push<void>(
      PageRouteBuilder<void>(
        opaque: true,
        transitionDuration: QbolaDurations.normal,
        reverseTransitionDuration: QbolaDurations.fast,
        pageBuilder: (_, _, _) =>
            _VideoViewerScreen(name: args.name, bytes: args.bytes),
        transitionsBuilder:
            (_, Animation<double> animation, _, Widget child) =>
                FadeTransition(opacity: animation, child: child),
      ),
    );
  }
}

/// Pantalla del reproductor: vídeo sobre negro con controles superpuestos.
class _VideoViewerScreen extends StatefulWidget {
  const _VideoViewerScreen({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;

  @override
  State<_VideoViewerScreen> createState() => _VideoViewerScreenState();
}

class _VideoViewerScreenState extends State<_VideoViewerScreen> {
  VideoPlayerController? _controller;
  File? _file;

  bool _ready = false;
  bool _failed = false;

  /// Barra de controles visible.
  bool _chromeVisible = true;
  Timer? _hideTimer;

  /// Posición mientras se arrastra el control de búsqueda (ms); `null` si no.
  double? _seekValue;

  double _volume = 1;
  bool _muted = false;

  @override
  void initState() {
    super.initState();
    unawaited(_prepare());
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _controller?.dispose();
    final File? file = _file;
    if (file != null) {
      unawaited(file.delete().then((_) {}, onError: (Object _) {}));
    }
    // Restaura el estado del sistema al salir del visor.
    unawaited(WakelockPlus.disable());
    unawaited(
      SystemChrome.setEnabledSystemUIMode(
        SystemUiMode.manual,
        overlays: SystemUiOverlay.values,
      ),
    );
    unawaited(
      SystemChrome.setPreferredOrientations(const <DeviceOrientation>[]),
    );
    super.dispose();
  }

  Future<void> _prepare() async {
    try {
      final File file = await writeViewerTempFile(
        name: widget.name,
        bytes: widget.bytes,
      );
      _file = file;
      final VideoPlayerController controller = VideoPlayerController.file(
        file,
      );
      await controller.initialize();
      await controller.setLooping(false);
      await controller.setVolume(_volume);
      if (!mounted) {
        await controller.dispose();
        return;
      }
      setState(() {
        _controller = controller;
        _ready = true;
      });
      await controller.play();
      _scheduleHide();
      unawaited(WakelockPlus.enable());
      unawaited(
        SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky),
      );
      unawaited(SystemChrome.setPreferredOrientations(_allOrientations));
    } catch (_) {
      if (mounted) {
        setState(() => _failed = true);
      }
    }
  }

  // --- Controles ---

  void _toggleChrome() {
    setState(() => _chromeVisible = !_chromeVisible);
    if (_chromeVisible) {
      _scheduleHide();
    } else {
      _hideTimer?.cancel();
    }
  }

  /// Oculta los controles tras unos segundos de inactividad durante la
  /// reproducción.
  void _scheduleHide() {
    _hideTimer?.cancel();
    _hideTimer = Timer(const Duration(seconds: 3), () {
      final VideoPlayerController? c = _controller;
      if (mounted && _chromeVisible && (c?.value.isPlaying ?? false)) {
        setState(() => _chromeVisible = false);
      }
    });
  }

  Future<void> _togglePlay() async {
    final VideoPlayerController? c = _controller;
    if (c == null) {
      return;
    }
    if (c.value.isPlaying) {
      await c.pause();
      _hideTimer?.cancel();
    } else {
      await c.play();
      _scheduleHide();
    }
    if (mounted) {
      setState(() {});
    }
  }

  Future<void> _seekTo(double milliseconds) async {
    final VideoPlayerController? c = _controller;
    if (c == null) {
      return;
    }
    await c.seekTo(Duration(milliseconds: milliseconds.round()));
    if (mounted) {
      setState(() => _seekValue = null);
    }
    _scheduleHide();
  }

  Future<void> _setVolume(double value) async {
    _volume = value;
    _muted = value <= 0.001;
    await _controller?.setVolume(value);
    if (mounted) {
      setState(() {});
    }
  }

  void _toggleMute() {
    unawaited(_setVolume(_muted ? 1 : 0));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          _buildVideo(),
          // Toque en cualquier punto (no control) para mostrar/ocultar.
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _toggleChrome,
              child: const SizedBox.expand(),
            ),
          ),
          _buildChrome(),
        ],
      ),
    );
  }

  Widget _buildVideo() {
    if (_failed) {
      return const Center(
        child: Text(
          'No se pudo reproducir el vídeo',
          style: TextStyle(color: Colors.white70),
        ),
      );
    }
    final VideoPlayerController? c = _controller;
    if (!_ready || c == null) {
      return const Center(
        child: CircularProgressIndicator(color: Colors.white),
      );
    }
    final double ratio = c.value.aspectRatio <= 0 ? 16 / 9 : c.value.aspectRatio;
    return Center(
      child: AspectRatio(
        aspectRatio: ratio,
        child: VideoPlayer(c),
      ),
    );
  }

  Widget _buildChrome() {
    final VideoPlayerController? c = _controller;
    if (c == null) {
      return const SizedBox.shrink();
    }
    return AnimatedOpacity(
      opacity: _chromeVisible ? 1 : 0,
      duration: QbolaDurations.normal,
      child: IgnorePointer(
        ignoring: !_chromeVisible,
        child: ValueListenableBuilder<VideoPlayerValue>(
          valueListenable: c,
          builder: (BuildContext context, VideoPlayerValue value, Widget? _) =>
              _buildControls(value),
        ),
      ),
    );
  }

  Widget _buildControls(VideoPlayerValue value) {
    final VideoPlayerController? c = _controller;
    if (c == null) {
      return const SizedBox.shrink();
    }
    final Duration total = value.duration;
    final double maxMs = total.inMilliseconds <= 0
        ? 1
        : total.inMilliseconds.toDouble();
    final double posMs = (_seekValue ?? value.position.inMilliseconds.toDouble())
        .clamp(0, maxMs);

    return Column(
      children: <Widget>[
        _buildTopBar(),
        const Spacer(),
        if (value.isBuffering)
          const Padding(
            padding: EdgeInsets.only(bottom: QbolaSpacing.md),
            child: CircularProgressIndicator(color: Colors.white),
          ),
        _buildBottomBar(value, c, posMs, maxMs),
      ],
    );
  }

  Widget _buildTopBar() {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: <Color>[Color(0xCC000000), Color(0x00000000)],
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: QbolaSpacing.xs,
            vertical: QbolaSpacing.xs,
          ),
          child: Row(
            children: <Widget>[
              IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.close),
                color: Colors.white,
                tooltip: 'Cerrar',
              ),
              Expanded(
                child: Text(
                  widget.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomBar(
    VideoPlayerValue value,
    VideoPlayerController c,
    double posMs,
    double maxMs,
  ) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.bottomCenter,
          end: Alignment.topCenter,
          colors: <Color>[Color(0xCC000000), Color(0x00000000)],
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: QbolaSpacing.md),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  trackHeight: 3,
                  thumbShape: const RoundSliderThumbShape(
                    enabledThumbRadius: 7,
                  ),
                  overlayShape: const RoundSliderOverlayShape(
                    overlayRadius: 14,
                  ),
                ),
                child: Slider(
                  value: posMs,
                  max: maxMs,
                  activeColor: Colors.white,
                  inactiveColor: Colors.white24,
                  onChangeStart: (_) => _hideTimer?.cancel(),
                  onChanged: (double v) => setState(() => _seekValue = v),
                  onChangeEnd: _seekTo,
                ),
              ),
              Row(
                children: <Widget>[
                  IconButton(
                    onPressed: _togglePlay,
                    icon: Icon(
                      value.isPlaying ? Icons.pause : Icons.play_arrow,
                    ),
                    color: Colors.white,
                    iconSize: 32,
                    tooltip: value.isPlaying ? 'Pausar' : 'Reproducir',
                  ),
                  Text(
                    '${_format(_seekValue == null ? value.position : Duration(milliseconds: posMs.round()))}'
                    ' / ${_format(value.duration)}',
                    style: const TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                  const Spacer(),
                  IconButton(
                    onPressed: _toggleMute,
                    icon: Icon(
                      _muted
                          ? Icons.volume_off
                          : (_volume < 0.5
                                ? Icons.volume_down
                                : Icons.volume_up),
                    ),
                    color: Colors.white,
                    tooltip: _muted ? 'Activar sonido' : 'Silenciar',
                  ),
                  SizedBox(
                    width: 108,
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 2,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 6,
                        ),
                        overlayShape: const RoundSliderOverlayShape(
                          overlayRadius: 12,
                        ),
                      ),
                      child: Slider(
                        value: _muted ? 0 : _volume,
                        activeColor: Colors.white,
                        inactiveColor: Colors.white24,
                        onChanged: (double v) => unawaited(_setVolume(v)),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: QbolaSpacing.xs),
            ],
          ),
        ),
      ),
    );
  }

  /// `m:ss` (o `h:mm:ss` si supera la hora).
  String _format(Duration value) {
    final int total = value.inSeconds;
    final int seconds = total % 60;
    final int minutes = (total ~/ 60) % 60;
    final int hours = total ~/ 3600;
    final String mm = minutes.toString().padLeft(hours > 0 ? 2 : 1, '0');
    final String ss = seconds.toString().padLeft(2, '0');
    return hours > 0 ? '$hours:$mm:$ss' : '$mm:$ss';
  }
}
