/// **FV2 · Reproductor de audio interno.**
///
/// Reproduce archivos de audio (MP3/WAV/M4A/AAC/OGG/FLAC…) **dentro** de Qbolá,
/// con progreso, duración, búsqueda, play/pausa y volumen. Está **separado** de
/// `AudioMessageBubble`: aquel es un mensaje de voz compacto en el chat; este es
/// el visor de un archivo adjunto. Los bytes llegan ya descifrados y se escriben
/// en un temporal que `just_audio` reproduce y que se borra al cerrar.
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:qbola/ui/components/file_type_visual.dart';
import 'package:qbola/ui/navigation/qbola_page_transitions.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';
import 'package:qbola/ui/viewer/file_viewer.dart';
import 'package:qbola/ui/viewer/viewer_temp_file.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

/// Reproductor interno de audio (familia `audio`).
///
/// Se llama `AudioViewer` (y no `AudioPlayer`) para no chocar con el
/// `AudioPlayer` de `just_audio`.
final class AudioViewer implements FileViewer {
  const AudioViewer();

  @override
  bool supports(FileVisual visual) => visual.family == FileVisualFamily.audio;

  @override
  Future<void> open(BuildContext context, FileViewerArgs args) {
    return Navigator.of(context).push<void>(
      QbolaPageRoute<void>(
        builder: (_) => _AudioViewerScreen(
          name: args.name,
          sizeBytes: args.sizeBytes,
          visual: args.visual,
          bytes: args.bytes,
        ),
      ),
    );
  }
}

/// Pantalla del reproductor de audio.
class _AudioViewerScreen extends StatefulWidget {
  const _AudioViewerScreen({
    required this.name,
    required this.sizeBytes,
    required this.visual,
    required this.bytes,
  });

  final String name;
  final int sizeBytes;
  final FileVisual visual;
  final Uint8List bytes;

  @override
  State<_AudioViewerScreen> createState() => _AudioViewerScreenState();
}

class _AudioViewerScreenState extends State<_AudioViewerScreen> {
  AudioPlayer? _player;
  File? _file;

  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration?>? _durationSub;

  bool _ready = false;
  bool _failed = false;
  bool _playing = false;
  Duration _position = Duration.zero;
  Duration? _duration;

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
    _stateSub?.cancel();
    _positionSub?.cancel();
    _durationSub?.cancel();
    _player?.dispose();
    final File? file = _file;
    if (file != null) {
      unawaited(file.delete().then((_) {}, onError: (Object _) {}));
    }
    unawaited(WakelockPlus.disable());
    super.dispose();
  }

  Future<void> _prepare() async {
    try {
      final File file = await writeViewerTempFile(
        name: widget.name,
        bytes: widget.bytes,
      );
      _file = file;
      final AudioPlayer player = AudioPlayer();
      _player = player;

      _stateSub = player.playerStateStream.listen((PlayerState state) {
        if (!mounted) {
          return;
        }
        final bool playing =
            state.playing &&
            state.processingState != ProcessingState.completed;
        setState(() => _playing = playing);
        // Mantén la pantalla encendida solo mientras suena.
        unawaited(playing ? WakelockPlus.enable() : WakelockPlus.disable());
        if (state.processingState == ProcessingState.completed) {
          unawaited(player.pause());
          unawaited(player.seek(Duration.zero));
        }
      });
      _positionSub = player.positionStream.listen((Duration position) {
        if (mounted) {
          setState(() => _position = position);
        }
      });
      _durationSub = player.durationStream.listen((Duration? duration) {
        if (mounted) {
          setState(() => _duration = duration);
        }
      });

      await player.setFilePath(file.path);
      await player.setVolume(_volume);
      if (!mounted) {
        return;
      }
      setState(() => _ready = true);
      await player.play();
    } catch (_) {
      if (mounted) {
        setState(() => _failed = true);
      }
    }
  }

  Future<void> _toggle() async {
    final AudioPlayer? player = _player;
    if (player == null) {
      return;
    }
    if (_playing) {
      await player.pause();
    } else {
      await player.play();
    }
  }

  Future<void> _seekTo(double milliseconds) async {
    await _player?.seek(Duration(milliseconds: milliseconds.round()));
    if (mounted) {
      setState(() => _seekValue = null);
    }
  }

  Future<void> _setVolume(double value) async {
    _volume = value;
    _muted = value <= 0.001;
    await _player?.setVolume(value);
    if (mounted) {
      setState(() {});
    }
  }

  void _toggleMute() => unawaited(_setVolume(_muted ? 1 : 0));

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final Color accent =
        widget.visual.accent ?? theme.colorScheme.primary;

    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
      ),
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: QbolaSpacing.xl,
            vertical: QbolaSpacing.lg,
          ),
          child: _failed
              ? const Center(child: Text('No se pudo reproducir el audio'))
              : Column(
                  children: <Widget>[
                    const Spacer(),
                    _SealDisc(glyph: widget.visual.glyph, accent: accent),
                    const SizedBox(height: QbolaSpacing.xxl),
                    Text(
                      widget.name,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: QbolaSpacing.xs),
                    Text(
                      '${widget.visual.glyph} · ${_formatBytes(widget.sizeBytes)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const Spacer(),
                    _buildProgress(theme, accent),
                    const SizedBox(height: QbolaSpacing.lg),
                    _buildTransport(accent),
                    const SizedBox(height: QbolaSpacing.lg),
                    _buildVolume(theme),
                    const Spacer(),
                  ],
                ),
        ),
      ),
    );
  }

  Widget _buildProgress(ThemeData theme, Color accent) {
    final Duration total = _duration ?? Duration.zero;
    final double maxMs = total.inMilliseconds <= 0
        ? 1
        : total.inMilliseconds.toDouble();
    final double posMs = (_seekValue ?? _position.inMilliseconds.toDouble())
        .clamp(0, maxMs);
    final Duration shown = _seekValue == null
        ? _position
        : Duration(milliseconds: posMs.round());

    return Column(
      children: <Widget>[
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 4,
            activeTrackColor: accent,
            thumbColor: accent,
          ),
          child: Slider(
            value: posMs,
            max: maxMs,
            onChanged: _ready
                ? (double v) => setState(() => _seekValue = v)
                : null,
            onChangeEnd: _seekTo,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: QbolaSpacing.sm),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: <Widget>[
              Text(_format(shown), style: theme.textTheme.labelSmall),
              Text(
                _duration == null ? '--:--' : _format(total),
                style: theme.textTheme.labelSmall,
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTransport(Color accent) {
    return IconButton.filled(
      onPressed: _ready ? _toggle : null,
      iconSize: 40,
      style: IconButton.styleFrom(
        backgroundColor: accent,
        foregroundColor: Colors.white,
        padding: const EdgeInsets.all(QbolaSpacing.lg),
      ),
      icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
      tooltip: _playing ? 'Pausar' : 'Reproducir',
    );
  }

  Widget _buildVolume(ThemeData theme) {
    return Row(
      children: <Widget>[
        IconButton(
          onPressed: _ready ? _toggleMute : null,
          icon: Icon(
            _muted
                ? Icons.volume_off
                : (_volume < 0.5 ? Icons.volume_down : Icons.volume_up),
          ),
          tooltip: _muted ? 'Activar sonido' : 'Silenciar',
        ),
        Expanded(
          child: Slider(
            value: _muted ? 0 : _volume,
            onChanged: _ready ? (double v) => unawaited(_setVolume(v)) : null,
          ),
        ),
      ],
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

/// Disco con el color y el glifo del formato (misma señal que el sello del chat).
class _SealDisc extends StatelessWidget {
  const _SealDisc({required this.glyph, required this.accent});

  final String glyph;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 128,
      height: 128,
      decoration: BoxDecoration(
        color: accent,
        shape: BoxShape.circle,
        boxShadow: <BoxShadow>[
          BoxShadow(
            color: accent.withValues(alpha: 0.35),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: Text(
        glyph,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 28,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.5,
        ),
      ),
    );
  }
}

/// Formatea un tamaño en bytes de forma compacta (`1,2 MB`, `340 KB`, `512 B`).
String _formatBytes(int bytes) {
  if (bytes < 1024) {
    return '$bytes B';
  }
  final double kb = bytes / 1024;
  if (kb < 1024) {
    return '${kb.toStringAsFixed(kb < 10 ? 1 : 0)} KB';
  }
  final double mb = kb / 1024;
  return '${mb.toStringAsFixed(mb < 10 ? 1 : 0)} MB';
}
