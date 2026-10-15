import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qbola/ui/components/chat_bubble.dart';
import 'package:qbola/ui/theme/qbola_colors.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Burbuja de un **mensaje de voz** (P2.4).
///
/// Los bytes del audio viven cifrados en el `BlobStore` local; se cargan de
/// forma perezosa ([loadBytes]) la primera vez que se pulsa reproducir, se
/// escriben en un fichero temporal y se reproducen con `just_audio`. El
/// temporal se borra al liberar la burbuja.
class AudioMessageBubble extends StatefulWidget {
  const AudioMessageBubble({
    super.key,
    required this.direction,
    required this.loadBytes,
    this.timestamp,
    this.receipt,
    this.quote,
  });

  /// Dirección de la burbuja (entrante/saliente).
  final ChatBubbleDirection direction;

  /// Carga perezosa del audio **descifrado** desde el almacén local.
  final Future<Uint8List?> Function() loadBytes;

  /// Hora corta mostrada al pie.
  final String? timestamp;

  /// Indicador de estado (p. ej. ✓); solo para salientes.
  final Widget? receipt;

  /// Cita (responder) mostrada sobre el contenido, o `null`.
  final Widget? quote;

  @override
  State<AudioMessageBubble> createState() => _AudioMessageBubbleState();
}

class _AudioMessageBubbleState extends State<AudioMessageBubble> {
  AudioPlayer? _player;
  StreamSubscription<PlayerState>? _stateSub;
  StreamSubscription<Duration>? _positionSub;
  StreamSubscription<Duration?>? _durationSub;

  String? _filePath;
  bool _preparing = false;
  bool _playing = false;
  bool _failed = false;
  Duration _position = Duration.zero;
  Duration? _duration;

  @override
  void dispose() {
    _stateSub?.cancel();
    _positionSub?.cancel();
    _durationSub?.cancel();
    _player?.dispose();
    final String? path = _filePath;
    if (path != null) {
      unawaited(File(path).delete().then((_) {}, onError: (Object _) {}));
    }
    super.dispose();
  }

  Future<AudioPlayer> _ensurePlayer() async {
    final AudioPlayer? existing = _player;
    if (existing != null) {
      return existing;
    }
    final AudioPlayer player = AudioPlayer();
    _player = player;
    _stateSub = player.playerStateStream.listen((PlayerState state) {
      if (mounted) {
        setState(() {
          _playing =
              state.playing &&
              state.processingState != ProcessingState.completed;
        });
      }
      // Al terminar, vuelve al inicio para poder repetir.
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
    return player;
  }

  Future<void> _toggle() async {
    if (_failed || _preparing) {
      return;
    }
    final AudioPlayer player = await _ensurePlayer();
    if (_playing) {
      await player.pause();
      return;
    }
    if (_filePath == null) {
      setState(() => _preparing = true);
      try {
        final Uint8List? bytes = await widget.loadBytes();
        if (bytes == null || bytes.isEmpty) {
          if (mounted) {
            setState(() {
              _failed = true;
              _preparing = false;
            });
          }
          return;
        }
        final Directory dir = await getTemporaryDirectory();
        final String path =
            '${dir.path}/qbola-voice-'
            '${DateTime.now().microsecondsSinceEpoch}.m4a';
        await File(path).writeAsBytes(bytes, flush: true);
        _filePath = path;
        await player.setFilePath(path);
      } catch (_) {
        if (mounted) {
          setState(() {
            _failed = true;
            _preparing = false;
          });
        }
        return;
      }
      if (!mounted) {
        return;
      }
      setState(() => _preparing = false);
    }
    await player.play();
  }

  /// `m:ss` del tiempo indicado.
  String _format(Duration value) {
    final int seconds = value.inSeconds;
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final QbolaColors qbola = QbolaColors.of(context);
    final bool outgoing = widget.direction == ChatBubbleDirection.outgoing;
    final Color foreground = outgoing
        ? qbola.onBubbleOutgoing
        : qbola.onBubbleIncoming;

    final Duration total = _duration ?? Duration.zero;
    final double progress = total.inMilliseconds == 0
        ? 0
        : (_position.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
    final String label = _failed
        ? 'Audio no disponible'
        : _duration == null
        ? 'Mensaje de voz'
        : '${_format(_position)} · ${_format(total)}';

    return ChatBubble(
      direction: widget.direction,
      timestamp: widget.timestamp,
      receipt: widget.receipt,
      quote: widget.quote,
      // Toda la burbuja alterna play/pausa (más fácil de pulsar que solo el
      // botón). La etiqueta de accesibilidad describe la acción.
      content: Semantics(
        button: true,
        label: _failed
            ? 'Audio no disponible'
            : (_playing ? 'Pausar' : 'Reproducir'),
        child: GestureDetector(
          onTap: _failed ? null : _toggle,
          behavior: HitTestBehavior.opaque,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _PlayIndicator(
                foreground: foreground,
                playing: _playing,
                preparing: _preparing,
              ),
              const SizedBox(width: QbolaSpacing.sm),
              SizedBox(
                width: 120,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(QbolaRadius.pill),
                      child: LinearProgressIndicator(
                        value: progress,
                        minHeight: 3,
                        backgroundColor: foreground.withValues(alpha: 0.24),
                        valueColor: AlwaysStoppedAnimation<Color>(foreground),
                      ),
                    ),
                    const SizedBox(height: QbolaSpacing.hair),
                    Text(
                      label,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: foreground.withValues(alpha: 0.75),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Indicador circular de reproducir/pausar/cargando de la burbuja de voz.
class _PlayIndicator extends StatelessWidget {
  const _PlayIndicator({
    required this.foreground,
    required this.playing,
    required this.preparing,
  });

  final Color foreground;
  final bool playing;
  final bool preparing;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      height: 36,
      decoration: BoxDecoration(
        color: foreground.withValues(alpha: 0.16),
        shape: BoxShape.circle,
      ),
      alignment: Alignment.center,
      child: preparing
          ? Padding(
              padding: const EdgeInsets.all(QbolaSpacing.sm),
              child: CircularProgressIndicator(
                strokeWidth: 2,
                valueColor: AlwaysStoppedAnimation<Color>(foreground),
              ),
            )
          : Icon(
              playing ? Icons.pause : Icons.play_arrow,
              color: foreground,
              size: 22,
            ),
    );
  }
}
