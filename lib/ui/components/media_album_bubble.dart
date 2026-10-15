import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:qbola/domain/models/file_attachment.dart' show MediaThumbnail;
import 'package:qbola/ui/components/chat_bubble.dart';
import 'package:qbola/ui/components/file_message_bubble.dart' show FileBytesLoader;
import 'package:qbola/ui/components/file_type_visual.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';
import 'package:qbola/ui/viewer/file_viewer.dart';
import 'package:qbola/ui/viewer/system_file_viewer.dart';

/// Un elemento (imagen o vídeo) dentro de un álbum de la conversación.
///
/// Es la vista mínima que necesita la burbuja: no conoce identidades ni
/// transporte, solo cómo cargar su miniatura y sus bytes descifrados.
class AlbumMedia {
  const AlbumMedia({
    required this.name,
    required this.mimeType,
    required this.sizeBytes,
    required this.isVideo,
    required this.loadBytes,
    this.thumbnailLoader,
  });

  final String name;
  final String mimeType;
  final int sizeBytes;
  final bool isVideo;

  /// Carga perezosa de los bytes descifrados (para el visor a pantalla completa).
  final FileBytesLoader loadBytes;

  /// Carga la miniatura incrustada (lectura local, sin red), o `null`.
  final Future<MediaThumbnail?> Function()? thumbnailLoader;
}

/// Ancho total (lógico) del mosaico del álbum.
const double _kAlbumWidth = 242;

/// Separación entre celdas del álbum.
const double _kGap = 3;

/// Burbuja de un **álbum**: varias fotos/vídeos enviados juntos, mostrados como
/// una cuadrícula compacta (estilo Telegram/WhatsApp). Tocar una celda abre el
/// visor a pantalla completa con todos los elementos.
class MediaAlbumBubble extends StatefulWidget {
  const MediaAlbumBubble({
    super.key,
    required this.direction,
    required this.items,
    this.timestamp,
    this.receipt,
    this.quote,
  });

  final ChatBubbleDirection direction;
  final List<AlbumMedia> items;
  final String? timestamp;
  final Widget? receipt;
  final Widget? quote;

  @override
  State<MediaAlbumBubble> createState() => _MediaAlbumBubbleState();
}

class _MediaAlbumBubbleState extends State<MediaAlbumBubble> {
  late final List<MediaThumbnail?> _thumbs = List<MediaThumbnail?>.filled(
    widget.items.length,
    null,
  );

  @override
  void initState() {
    super.initState();
    unawaited(_loadThumbnails());
  }

  /// Carga todas las miniaturas (lectura local del descriptor, sin red).
  Future<void> _loadThumbnails() async {
    for (int i = 0; i < widget.items.length; i++) {
      final Future<MediaThumbnail?> Function()? loader =
          widget.items[i].thumbnailLoader;
      if (loader == null) {
        continue;
      }
      try {
        final MediaThumbnail? thumb = await loader();
        if (!mounted) {
          return;
        }
        if (thumb != null && thumb.bytes.isNotEmpty) {
          setState(() => _thumbs[i] = thumb);
        }
      } catch (_) {
        // Sin miniatura: la celda cae en su marcador.
      }
    }
  }

  void _openViewer(int index) {
    Navigator.of(context).push<void>(
      PageRouteBuilder<void>(
        opaque: true,
        transitionDuration: QbolaDurations.normal,
        reverseTransitionDuration: QbolaDurations.fast,
        pageBuilder: (_, _, _) => _AlbumViewerScreen(
          items: widget.items,
          thumbs: _thumbs,
          initialIndex: index,
        ),
        transitionsBuilder:
            (_, Animation<double> animation, _, Widget child) =>
                FadeTransition(opacity: animation, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ChatBubble(
      direction: widget.direction,
      timestamp: widget.timestamp,
      receipt: widget.receipt,
      quote: widget.quote,
      content: _mosaic(),
    );
  }

  /// Mosaico de celdas de **distinto tamaño** (estilo Telegram):
  ///   * 2 elementos → dos celdas iguales;
  ///   * 3 → una grande a la izquierda + dos pequeñas apiladas a la derecha;
  ///   * 4 o más → una grande + tres pequeñas (la última con «+N»).
  Widget _mosaic() {
    const double width = _kAlbumWidth;
    const double gap = _kGap;
    final int count = widget.items.length;

    if (count == 2) {
      final double cell = (width - gap) / 2;
      return ClipRRect(
        borderRadius: BorderRadius.circular(QbolaRadius.md),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            SizedBox(width: cell, height: cell, child: _cell(0)),
            const SizedBox(width: gap),
            SizedBox(width: cell, height: cell, child: _cell(1)),
          ],
        ),
      );
    }

    final bool overflow = count > 4;
    final int smallCount = count == 3 ? 2 : 3;
    final double bigWidth = count == 3 ? 150 : (width - gap) / 2;
    final double smallWidth = width - bigWidth - gap;
    final double height = count == 3 ? 150 : 168;
    final double smallHeight = (height - gap * (smallCount - 1)) / smallCount;

    final List<Widget> smalls = <Widget>[];
    for (int i = 1; i <= smallCount; i++) {
      if (i > 1) {
        smalls.add(const SizedBox(height: gap));
      }
      smalls.add(
        SizedBox(
          width: smallWidth,
          height: smallHeight,
          child: _cell(
            i,
            overflowCount: (overflow && i == smallCount) ? count - 4 : 0,
          ),
        ),
      );
    }

    return ClipRRect(
      borderRadius: BorderRadius.circular(QbolaRadius.md),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(width: bigWidth, height: height, child: _cell(0)),
          const SizedBox(width: gap),
          Column(mainAxisSize: MainAxisSize.min, children: smalls),
        ],
      ),
    );
  }

  Widget _cell(int index, {int overflowCount = 0}) {
    final AlbumMedia item = widget.items[index];
    final MediaThumbnail? thumb = _thumbs[index];
    // Solo se fija el ancho al decodificar (el alto se deriva): la celda se
    // recorta con `cover` sin deformar la miniatura.
    final int decodeWidth =
        (242 * MediaQuery.of(context).devicePixelRatio).round();

    return Semantics(
      button: true,
      image: true,
      label: item.name,
      child: GestureDetector(
        onTap: () => _openViewer(index),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            if (thumb != null)
              Image.memory(
                thumb.bytes,
                fit: BoxFit.cover,
                cacheWidth: decodeWidth,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) => _emptyCell(item),
              )
            else
              _emptyCell(item),
            if (item.isVideo)
              const Center(
                child: _RoundGlyph(icon: Icons.play_arrow_rounded),
              ),
            if (overflowCount > 0)
              ColoredBox(
                color: Colors.black.withValues(alpha: 0.45),
                child: Center(
                  child: Text(
                    '+$overflowCount',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _emptyCell(AlbumMedia item) => ColoredBox(
    color: Colors.black.withValues(alpha: 0.12),
    child: Center(
      child: Icon(
        item.isVideo ? Icons.videocam_outlined : Icons.image_outlined,
        color: Colors.white,
        size: 28,
      ),
    ),
  );
}

/// Círculo oscuro semitransparente con un glifo (play en los vídeos).
class _RoundGlyph extends StatelessWidget {
  const _RoundGlyph({required this.icon, this.size = 34});

  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: const BoxDecoration(
      shape: BoxShape.circle,
      color: Colors.black45,
    ),
    child: Icon(icon, color: Colors.white, size: size * 0.6),
  );
}

/// Visor a pantalla completa del álbum: se desliza entre los elementos y cada
/// uno se descarga/descifra al mostrarse (nunca antes).
class _AlbumViewerScreen extends StatefulWidget {
  const _AlbumViewerScreen({
    required this.items,
    required this.thumbs,
    required this.initialIndex,
  });

  final List<AlbumMedia> items;
  final List<MediaThumbnail?> thumbs;
  final int initialIndex;

  @override
  State<_AlbumViewerScreen> createState() => _AlbumViewerScreenState();
}

class _AlbumViewerScreenState extends State<_AlbumViewerScreen> {
  late final PageController _page = PageController(
    initialPage: widget.initialIndex,
  );
  late int _index = widget.initialIndex;

  final Map<int, Uint8List?> _bytes = <int, Uint8List?>{};
  final Set<int> _loading = <int>{};
  final Map<int, int> _percent = <int, int>{};

  @override
  void initState() {
    super.initState();
    // El elemento visible se carga solo; el resto, al deslizar hasta él.
    unawaited(_ensure(_index));
  }

  @override
  void dispose() {
    _page.dispose();
    super.dispose();
  }

  Future<void> _ensure(int index) async {
    if (_bytes.containsKey(index) || _loading.contains(index)) {
      return;
    }
    setState(() => _loading.add(index));
    try {
      final Uint8List? bytes = await widget.items[index].loadBytes((
        int received,
        int? total,
      ) {
        if (!mounted || total == null || total <= 0) {
          return;
        }
        final int percent = (received * 100 ~/ total).clamp(0, 100);
        if (_percent[index] == percent) {
          return;
        }
        setState(() => _percent[index] = percent);
      });
      if (!mounted) {
        return;
      }
      setState(() {
        _loading.remove(index);
        _bytes[index] = bytes;
      });
    } catch (_) {
      if (!mounted) {
        return;
      }
      setState(() => _loading.remove(index));
    }
  }

  Future<void> _openVideo(int index) async {
    await _ensure(index);
    final Uint8List? bytes = _bytes[index];
    if (bytes == null || !mounted) {
      return;
    }
    final AlbumMedia item = widget.items[index];
    final FileViewerRouter router =
        FileViewerScope.maybeOf(context) ?? buildQbolaFileViewers();
    await router.open(
      context,
      FileViewerArgs(
        name: item.name,
        mimeType: item.mimeType,
        sizeBytes: item.sizeBytes,
        visual: resolveFileVisual(mimeType: item.mimeType, fileName: item.name),
        bytes: bytes,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          PageView.builder(
            controller: _page,
            itemCount: widget.items.length,
            onPageChanged: (int index) {
              setState(() => _index = index);
              unawaited(_ensure(index));
            },
            itemBuilder: (BuildContext context, int index) => _buildPage(index),
          ),
          _topBar(),
        ],
      ),
    );
  }

  Widget _topBar() => SafeArea(
    bottom: false,
    child: Align(
      alignment: Alignment.topCenter,
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[Color(0xCC000000), Color(0x00000000)],
          ),
        ),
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
            const Spacer(),
            Text(
              '${_index + 1} / ${widget.items.length}',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
            const Spacer(),
            const SizedBox(width: 48),
          ],
        ),
      ),
    ),
  );

  Widget _buildPage(int index) {
    final AlbumMedia item = widget.items[index];
    final MediaThumbnail? thumb = widget.thumbs[index];
    final Uint8List? bytes = _bytes[index];

    if (item.isVideo) {
      return GestureDetector(
        onTap: () => unawaited(_openVideo(index)),
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            if (thumb != null)
              Image.memory(thumb.bytes, fit: BoxFit.contain)
            else
              const Center(
                child: Icon(
                  Icons.videocam_outlined,
                  color: Colors.white54,
                  size: 64,
                ),
              ),
            const Center(child: _RoundGlyph(icon: Icons.play_arrow_rounded, size: 64)),
          ],
        ),
      );
    }

    if (bytes != null) {
      return InteractiveViewer(
        minScale: 1,
        maxScale: 6,
        child: Center(
          child: Image.memory(
            bytes,
            fit: BoxFit.contain,
            gaplessPlayback: true,
          ),
        ),
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: <Widget>[
        if (thumb != null)
          Opacity(
            opacity: 0.35,
            child: Image.memory(thumb.bytes, fit: BoxFit.contain),
          ),
        Center(
          child: _loading.contains(index)
              ? SizedBox(
                  width: 44,
                  height: 44,
                  child: CircularProgressIndicator(
                    strokeWidth: 3,
                    value: _percent[index] == null
                        ? null
                        : _percent[index]! / 100,
                    valueColor: const AlwaysStoppedAnimation<Color>(
                      Colors.white,
                    ),
                  ),
                )
              : IconButton(
                  onPressed: () => unawaited(_ensure(index)),
                  icon: const Icon(Icons.download_rounded),
                  color: Colors.white,
                  iconSize: 44,
                  tooltip: 'Descargar',
                ),
        ),
      ],
    );
  }
}
