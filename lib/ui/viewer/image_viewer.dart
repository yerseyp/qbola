/// **FV2 · Visor de imágenes interno.**
///
/// Muestra una imagen **ya descifrada** a pantalla completa. No vuelve a
/// descargar nada: recibe los bytes que el propietario de la burbuja ya obtuvo
/// y descifró. Como el resto de FV1/FV2, no conoce claves ni habla con Supabase.
///
/// Interacción:
///   * **pellizcar** para ampliar (`InteractiveViewer`);
///   * **doble toque** para alternar zoom (2,5×) / ajuste;
///   * **arrastrar** con el zoom activo para recorrer la imagen;
///   * **deslizar hacia abajo** (sin zoom) o el botón ✕ para cerrar;
///   * **toque simple** para mostrar/ocultar la barra (nombre + acciones).
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:qbola/ui/components/file_type_visual.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';
import 'package:qbola/ui/viewer/file_viewer.dart';
import 'package:qbola/ui/viewer/viewer_temp_file.dart';
import 'package:share_plus/share_plus.dart';

/// Visor interno de imágenes (carril `canvas` / familia `image`).
final class ImageViewer implements FileViewer {
  const ImageViewer();

  @override
  bool supports(FileVisual visual) => visual.family == FileVisualFamily.image;

  @override
  Future<void> open(BuildContext context, FileViewerArgs args) {
    return Navigator.of(context).push<void>(
      PageRouteBuilder<void>(
        opaque: true,
        transitionDuration: QbolaDurations.normal,
        reverseTransitionDuration: QbolaDurations.fast,
        pageBuilder: (_, _, _) => _ImageViewerScreen(
          name: args.name,
          mimeType: args.mimeType,
          bytes: args.bytes,
        ),
        transitionsBuilder:
            (_, Animation<double> animation, _, Widget child) =>
                FadeTransition(opacity: animation, child: child),
      ),
    );
  }
}

/// Pantalla a pantalla completa con fondo oscuro y zoom.
class _ImageViewerScreen extends StatefulWidget {
  const _ImageViewerScreen({
    required this.name,
    required this.mimeType,
    required this.bytes,
  });

  final String name;
  final String mimeType;
  final Uint8List bytes;

  @override
  State<_ImageViewerScreen> createState() => _ImageViewerScreenState();
}

class _ImageViewerScreenState extends State<_ImageViewerScreen>
    with SingleTickerProviderStateMixin {
  /// Transformación del lienzo (zoom + desplazamiento).
  final TransformationController _zoom = TransformationController();

  late final AnimationController _anim = AnimationController(
    vsync: this,
    duration: QbolaDurations.normal,
  );
  Animation<Matrix4>? _zoomTween;

  /// Escala actual del lienzo (1 = tamaño original).
  double _scale = 1;

  /// Desplazamiento vertical acumulado del gesto de cierre (px).
  double _dragDy = 0;

  /// `true` si el gesto en curso empezó sin zoom (candidato a cerrar).
  bool _dismissCandidate = false;

  /// Posición local del último doble toque (punto de anclaje del zoom).
  Offset _doubleTapPos = Offset.zero;

  /// Barra superior visible (nombre + acciones).
  bool _chromeVisible = true;

  @override
  void initState() {
    super.initState();
    _zoom.addListener(_onZoomChanged);
    _anim.addListener(_onAnimTick);
  }

  @override
  void dispose() {
    _zoom.removeListener(_onZoomChanged);
    _anim.dispose();
    _zoom.dispose();
    super.dispose();
  }

  void _onAnimTick() {
    final Animation<Matrix4>? tween = _zoomTween;
    if (tween != null) {
      _zoom.value = tween.value;
    }
  }

  /// Mantiene [_scale] al día para saber si hay zoom (y habilitar el arrastre).
  void _onZoomChanged() {
    final double scale = _zoom.value.getMaxScaleOnAxis();
    if ((scale - _scale).abs() > 0.001) {
      setState(() => _scale = scale);
    }
  }

  void _animateZoomTo(Matrix4 target) {
    _zoomTween = Matrix4Tween(begin: _zoom.value, end: target).animate(
      CurvedAnimation(parent: _anim, curve: QbolaCurves.standard),
    );
    _anim.forward(from: 0);
  }

  /// Doble toque: alterna entre 2,5× (anclado al punto tocado) y ajuste.
  void _onDoubleTap() {
    if (_scale > 1.01) {
      _animateZoomTo(Matrix4.identity());
      return;
    }
    const double target = 2.5;
    final Offset p = _doubleTapPos;
    _animateZoomTo(
      Matrix4.identity()
        ..translateByDouble(p.dx, p.dy, 0, 1)
        ..scaleByDouble(target, target, target, 1)
        ..translateByDouble(-p.dx, -p.dy, 0, 1),
    );
  }

  // --- Cierre por deslizamiento hacia abajo (solo sin zoom) ---

  void _onInteractionStart(ScaleStartDetails details) {
    _dismissCandidate = _scale <= 1.01;
  }

  void _onInteractionUpdate(ScaleUpdateDetails details) {
    if (!_dismissCandidate) {
      return;
    }
    final double dy = details.focalPointDelta.dy;
    if (dy == 0 && _dragDy == 0) {
      return;
    }
    // Solo hacia abajo: el gesto de cierre es descendente.
    setState(() => _dragDy = (_dragDy + dy).clamp(0, double.infinity));
  }

  void _onInteractionEnd(ScaleEndDetails details) {
    final bool wasCandidate = _dismissCandidate;
    _dismissCandidate = false;
    if (!wasCandidate) {
      return;
    }
    if (_dragDy > 110) {
      Navigator.of(context).maybePop();
      return;
    }
    if (_dragDy != 0) {
      setState(() => _dragDy = 0);
    }
  }

  void _toggleChrome() => setState(() => _chromeVisible = !_chromeVisible);

  void _close() => Navigator.of(context).maybePop();

  /// Guarda la imagen en la galería del dispositivo.
  Future<void> _save() async {
    try {
      await Gal.putImageBytes(widget.bytes, name: _galleryName(widget.name));
      if (mounted) {
        _snack('Imagen guardada en la galería.');
      }
    } catch (_) {
      if (mounted) {
        _snack('No se pudo guardar la imagen.');
      }
    }
  }

  /// Comparte la imagen por la hoja nativa del sistema.
  Future<void> _share() async {
    try {
      final File blob = await writeViewerTempFile(
        name: widget.name,
        bytes: widget.bytes,
      );
      await SharePlus.instance.share(
        ShareParams(
          files: <XFile>[XFile(blob.path, mimeType: widget.mimeType)],
          subject: widget.name,
        ),
      );
    } catch (_) {
      if (mounted) {
        _snack('No se pudo compartir la imagen.');
      }
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    // Al arrastrar para cerrar, el lienzo se atenúa y baja con el dedo.
    final double t = (_dragDy / 320).clamp(0.0, 1.0);

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Opacity(
            opacity: 1 - t * 0.6,
            child: Transform.translate(
              offset: Offset(0, _dragDy),
              child: GestureDetector(
                onTap: _toggleChrome,
                onDoubleTapDown: (TapDownDetails details) =>
                    _doubleTapPos = details.localPosition,
                onDoubleTap: _onDoubleTap,
                child: InteractiveViewer(
                  transformationController: _zoom,
                  minScale: 1,
                  maxScale: 6,
                  // Sin zoom no hay arrastre: así el gesto vertical queda libre
                  // para cerrar. Con zoom, el arrastre recorre la imagen.
                  panEnabled: _scale > 1.01,
                  onInteractionStart: _onInteractionStart,
                  onInteractionUpdate: _onInteractionUpdate,
                  onInteractionEnd: _onInteractionEnd,
                  child: Center(
                    child: Image.memory(
                      widget.bytes,
                      fit: BoxFit.contain,
                      gaplessPlayback: true,
                      errorBuilder: (_, _, _) => const _Notice(
                        icon: Icons.broken_image_outlined,
                        message: 'No se pudo mostrar la imagen',
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          _buildChrome(),
        ],
      ),
    );
  }

  Widget _buildChrome() {
    return AnimatedOpacity(
      opacity: _chromeVisible ? 1 : 0,
      duration: QbolaDurations.normal,
      child: IgnorePointer(
        ignoring: !_chromeVisible,
        child: Column(
          children: <Widget>[
            Container(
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
                        onPressed: _close,
                        icon: const Icon(Icons.close),
                        color: Colors.white,
                        tooltip: 'Cerrar',
                      ),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              widget.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            Text(
                              _formatBytes(widget.bytes.length),
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.7),
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        onPressed: _save,
                        icon: const Icon(Icons.download_rounded),
                        color: Colors.white,
                        tooltip: 'Guardar',
                      ),
                      IconButton(
                        onPressed: _share,
                        icon: const Icon(Icons.share_outlined),
                        color: Colors.white,
                        tooltip: 'Compartir',
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const Spacer(),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.only(bottom: QbolaSpacing.lg),
                child: Text(
                  'Pellizca o doble toque para ampliar',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.7),
                    fontSize: 12,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Aviso centrado sobre fondo oscuro (error de decodificación).
class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, color: Colors.white70, size: 40),
        const SizedBox(height: QbolaSpacing.sm),
        Text(message, style: const TextStyle(color: Colors.white70)),
      ],
    );
  }
}

/// Nombre sin extensión para la galería (la plataforma decide el formato).
String _galleryName(String fileName) {
  final int dot = fileName.lastIndexOf('.');
  return dot > 0 ? fileName.substring(0, dot) : fileName;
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
