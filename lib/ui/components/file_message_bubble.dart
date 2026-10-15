import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:qbola/domain/contracts/file_transfer.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/file_attachment.dart' show MediaThumbnail;
import 'package:qbola/ui/components/chat_bubble.dart';
import 'package:qbola/ui/components/file_type_visual.dart';
import 'package:qbola/ui/theme/qbola_colors.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';
import 'package:qbola/ui/viewer/file_viewer.dart';
import 'package:qbola/ui/viewer/system_file_viewer.dart';

/// Carga los bytes **descifrados** de un adjunto.
///
/// Recibe un callback opcional para informar del avance real de la descarga; el
/// propietario (el controlador de conversaciones) decide cómo obtenerlos.
typedef FileBytesLoader =
    Future<Uint8List?> Function(FileDownloadProgress? onProgress);

/// Burbuja de un **archivo adjunto** (documento, imagen o vídeo).
///
/// El contenido real vive cifrado en el relay de objetos; se descarga y
/// descifra de forma perezosa ([loadBytes]). Las imágenes se previsualizan; el
/// resto se abre con la app del sistema (p. ej. instalar un `.apk`).
class FileMessageBubble extends StatefulWidget {
  const FileMessageBubble({
    super.key,
    required this.direction,
    required this.contentType,
    required this.name,
    required this.mimeType,
    required this.sizeBytes,
    required this.loadBytes,
    this.thumbnailLoader,
    this.aspect,
    this.autoDownload = false,
    this.uploading = false,
    this.uploadProgress,
    this.timestamp,
    this.receipt,
    this.quote,
  });

  final ChatBubbleDirection direction;
  final MessageContentType contentType;

  /// Nombre del archivo (para mostrarlo y nombrar el temporal).
  final String name;

  /// Tipo MIME del archivo.
  final String mimeType;

  /// Tamaño en claro (bytes).
  final int sizeBytes;

  /// Carga perezosa de los bytes **descifrados** del adjunto.
  final FileBytesLoader loadBytes;

  /// Carga la **miniatura** incrustada en el descriptor (lectura local, sin
  /// red), o `null` si el adjunto no trae. Permite la vista previa instantánea.
  final Future<MediaThumbnail?> Function()? thumbnailLoader;

  /// Relación de aspecto (ancho / alto) del medio si **ya se conoce** de forma
  /// síncrona. Reserva la forma de la burbuja desde el primer fotograma: evita
  /// deformar la vista previa y evita saltos de scroll al volver a un mensaje.
  final double? aspect;

  /// `true` si la política de datos permite descargarlo **solo** (imágenes
  /// pequeñas en red no medida). El resto espera a que el usuario pulse.
  final bool autoDownload;

  /// `true` mientras el archivo **propio** se está subiendo (burbuja
  /// provisional): se muestra «Enviando… X %» y no se puede abrir todavía.
  final bool uploading;

  /// Avance (0..1) de la subida, o `null` si aún no se conoce.
  final double? uploadProgress;

  final String? timestamp;
  final Widget? receipt;

  /// Cita (responder) mostrada sobre el contenido, o `null`.
  final Widget? quote;

  @override
  State<FileMessageBubble> createState() => _FileMessageBubbleState();
}

class _FileMessageBubbleState extends State<FileMessageBubble> {
  Uint8List? _bytes;
  bool _loading = false;
  bool _failed = false;

  /// Miniatura incrustada ya cargada (vista previa instantánea).
  MediaThumbnail? _thumb;

  /// Porcentaje entero de descarga (0–100) o `null` si aún no se sabe.
  int? _percent;

  bool get _isImage => widget.contentType == MessageContentType.image;

  bool get _isVideo => widget.contentType == MessageContentType.video;

  /// Relación de aspecto conocida del medio (síncrona o de la miniatura ya
  /// cargada). `null` mientras no se sepa: entonces se usa un tamaño por defecto.
  double? get _aspect => widget.aspect ?? _thumb?.aspect;

  /// Porcentaje entero de **subida** (0–100) o `null` si aún no se conoce.
  int? get _uploadPercent {
    final double? value = widget.uploadProgress;
    return value == null ? null : (value * 100).round().clamp(0, 100);
  }

  /// Texto de la subida en curso («Enviando… 42 %»).
  String get _uploadLabel =>
      _uploadPercent == null ? 'Enviando…' : 'Enviando… $_uploadPercent %';

  /// Texto de estado de la tarjeta: subida, descarga, error o acción.
  String _statusLabel(FileVisual visual) {
    if (widget.uploading) {
      return _uploadLabel;
    }
    if (_loading) {
      return _percent == null ? 'Descargando…' : 'Descargando… $_percent %';
    }
    if (_failed) {
      return 'No se pudo descargar · Reintentar';
    }
    return '${_formatBytes(widget.sizeBytes)} · ${visual.actionVerb}';
  }

  @override
  void initState() {
    super.initState();
    // Las imágenes pequeñas en red no medida se descargan solas para poder
    // previsualizarlas; todo lo demás espera a que el usuario pulse (ahorro de
    // datos: nunca se baja un archivo grande sin pedirlo).
    if (_isImage && widget.autoDownload) {
      unawaited(_load());
    }
    unawaited(_loadThumbnail());
  }

  /// Carga la miniatura incrustada (lectura local del descriptor, sin red).
  Future<void> _loadThumbnail() async {
    final Future<MediaThumbnail?> Function()? loader = widget.thumbnailLoader;
    if (loader == null) {
      return;
    }
    try {
      final MediaThumbnail? thumb = await loader();
      if (!mounted || thumb == null || thumb.bytes.isEmpty) {
        return;
      }
      setState(() => _thumb = thumb);
    } catch (_) {
      // Sin miniatura: la burbuja cae en la tarjeta de siempre.
    }
  }

  /// Avance real de la descarga (lo emite el relay de objetos por streaming).
  void _onProgress(int received, int? total) {
    if (!mounted || total == null || total <= 0) {
      return;
    }
    final int percent = (received * 100 ~/ total).clamp(0, 100);
    if (percent == _percent) {
      return;
    }
    setState(() => _percent = percent);
  }

  Future<Uint8List?> _load() async {
    final Uint8List? current = _bytes;
    if (current != null) {
      return current;
    }
    if (_loading) {
      return null;
    }
    setState(() {
      _loading = true;
      _failed = false;
      _percent = null;
    });
    try {
      final Uint8List? bytes = await widget.loadBytes(_onProgress);
      if (!mounted) {
        return null;
      }
      setState(() {
        _bytes = bytes;
        _loading = false;
        _failed = bytes == null;
      });
      return bytes;
    } catch (_) {
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
      return null;
    }
  }

  /// Descarga (si hace falta) y **abre el archivo con el visor de Qbolá**.
  ///
  /// Delega en el [FileViewerRouter]: si hay un visor interno para su tipo, lo
  /// usa; si no, el visor de sistema (FV1). La burbuja solo gestiona la
  /// descarga/descifrado y su estado; no conoce formatos.
  ///
  /// Si la descarga falla no se avisa con un snackbar: la propia tarjeta ya
  /// queda en estado "No se pudo descargar · Reintentar".
  Future<void> _open() async {
    if (_failed && _bytes == null) {
      // Un fallo previo: reintenta al pulsar.
      setState(() => _failed = false);
    }
    final Uint8List? bytes = await _load();
    if (bytes == null || !mounted) {
      return;
    }
    final FileViewerRouter router =
        FileViewerScope.maybeOf(context) ?? buildQbolaFileViewers();
    await router.open(
      context,
      FileViewerArgs(
        name: widget.name,
        mimeType: widget.mimeType,
        sizeBytes: widget.sizeBytes,
        visual: _visual,
        bytes: bytes,
      ),
    );
  }

  /// Muestra la imagen a pantalla completa con el **visor interno** (FV2).
  ///
  /// Reutiliza los bytes ya descifrados ([_bytes]); si aún no están, los carga.
  /// No vuelve a descargar.
  void _viewImage() {
    final Uint8List? bytes = _bytes;
    if (bytes == null) {
      unawaited(_open());
      return;
    }
    final FileViewerRouter router =
        FileViewerScope.maybeOf(context) ?? buildQbolaFileViewers();
    unawaited(
      router.open(
        context,
        FileViewerArgs(
          name: widget.name,
          mimeType: widget.mimeType,
          sizeBytes: widget.sizeBytes,
          visual: _visual,
          bytes: bytes,
        ),
      ),
    );
  }

  /// Especificación visual del archivo (color + glifo), resuelta por MIME y
  /// extensión. Es pura y barata: se puede recalcular.
  FileVisual get _visual => resolveFileVisual(
    mimeType: widget.mimeType,
    fileName: widget.name,
  );

  @override
  Widget build(BuildContext context) {
    final QbolaColors qbola = QbolaColors.of(context);
    final bool outgoing = widget.direction == ChatBubbleDirection.outgoing;
    final Color foreground = outgoing
        ? qbola.onBubbleOutgoing
        : qbola.onBubbleIncoming;

    // Identidad visual del archivo (color + glifo): color por familia/formato y
    // glifo con la extensión exacta.
    final FileVisual visual = _visual;

    return ChatBubble(
      direction: widget.direction,
      timestamp: widget.timestamp,
      receipt: widget.receipt,
      quote: widget.quote,
      content: _isImage
          ? _buildImage(foreground)
          : (_isVideo && _thumb != null
                ? _thumbnailPreview(video: true)
                : _buildFileCard(foreground, visual)),
    );
  }

  /// Reserva la **forma real** del medio (si se conoce) dentro del tamaño máximo
  /// de la burbuja: la imagen se recorta como mucho, nunca se deforma, y ocupa el
  /// mismo espacio antes y después de cargar.
  Widget _shaped(Widget child) {
    final double? aspect = _aspect;
    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 260, maxWidth: 260),
      child: aspect == null
          ? child
          : AspectRatio(aspectRatio: aspect, child: child),
    );
  }

  Widget _buildImage(Color foreground) {
    // Subiendo: se muestra el avance (aún no hay bytes locales que previsualizar).
    if (widget.uploading) {
      return _placeholder(
        foreground,
        _uploadLabel,
        showSpinner: true,
        progress: widget.uploadProgress,
      );
    }
    final Uint8List? bytes = _bytes;
    if (bytes != null) {
      // PE4: decodifica a la resolución real de pantalla (260 px lógicos × DPR)
      // en vez de a resolución completa; ahorra memoria cuando hay muchas
      // imágenes en la lista. Solo se fija el ancho: el alto se deriva del
      // medio, así la miniatura no se deforma al decodificar.
      final int decodeWidth =
          (260 * MediaQuery.of(context).devicePixelRatio).round();
      return Semantics(
        image: true,
        label: widget.name,
        child: GestureDetector(
          onTap: _viewImage,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(QbolaRadius.md),
            child: _shaped(
              Image.memory(
                bytes,
                fit: BoxFit.cover,
                cacheWidth: decodeWidth,
                gaplessPlayback: true,
                errorBuilder: (_, _, _) =>
                    _placeholderSurface(foreground, 'No se pudo mostrar'),
              ),
            ),
          ),
        ),
      );
    }
    if (_thumb != null) {
      // Vista previa inmediata: la imagen completa aún no está local, así que
      // la miniatura se muestra atenuada con el botón de descarga encima.
      return _thumbnailPreview(video: false);
    }
    return GestureDetector(
      onTap: _loading ? null : _open,
      child: _placeholder(
        foreground,
        _failed ? 'No disponible' : 'Toca para descargar',
        showSpinner: _loading,
      ),
    );
  }

  /// Vista previa a partir de la **miniatura incrustada** (imagen o vídeo).
  ///
  /// Se muestra atenuada y con un indicador para dejar claro que todavía no es el
  /// original: al tocar se descarga (o se reproduce, si es vídeo) con el flujo de
  /// siempre.
  Widget _thumbnailPreview({required bool video}) {
    final MediaThumbnail? thumb = _thumb;
    if (thumb == null) {
      return const SizedBox.shrink();
    }
    // Solo se fija el ancho al decodificar: el alto se deriva del medio, así la
    // miniatura (imagen o vídeo) no se deforma.
    final int decodeWidth =
        (260 * MediaQuery.of(context).devicePixelRatio).round();
    return Semantics(
      image: true,
      label: widget.name,
      child: GestureDetector(
        onTap: (_loading || widget.uploading) ? null : _open,
        child: _shaped(
          ClipRRect(
            borderRadius: BorderRadius.circular(QbolaRadius.md),
            child: Stack(
              children: <Widget>[
                Image.memory(
                  thumb.bytes,
                  fit: BoxFit.cover,
                  cacheWidth: decodeWidth,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) =>
                      _placeholderSurface(Colors.white, 'No se pudo mostrar'),
                ),
                Positioned.fill(
                  child: ColoredBox(
                    color: Colors.black.withValues(alpha: 0.22),
                    child: Center(
                      child: _loading
                          ? SizedBox(
                              width: 30,
                              height: 30,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                value: _percent == null
                                    ? null
                                    : _percent! / 100,
                                valueColor:
                                    const AlwaysStoppedAnimation<Color>(
                                      Colors.white,
                                    ),
                              ),
                            )
                          : Container(
                              width: 44,
                              height: 44,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.black45,
                              ),
                              child: Icon(
                                video
                                    ? Icons.play_arrow_rounded
                                    : Icons.download_rounded,
                                color: Colors.white,
                                size: 26,
                              ),
                            ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _placeholder(
    Color foreground,
    String label, {
    bool showSpinner = false,
    double? progress,
  }) {
    final bool sized = _aspect == null;
    return _shaped(
      Container(
        width: sized ? 220 : null,
        height: sized ? 140 : null,
        decoration: BoxDecoration(
          color: foreground.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(QbolaRadius.md),
        ),
        alignment: Alignment.center,
        child: _placeholderContent(foreground, label, showSpinner, progress),
      ),
    );
  }

  /// Superficie de espera **sin** forma propia: para usar dentro de un [_shaped]
  /// ya existente (p. ej. cuando falla la decodificación de la imagen).
  Widget _placeholderSurface(Color foreground, String label) => Container(
    decoration: BoxDecoration(
      color: foreground.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(QbolaRadius.md),
    ),
    alignment: Alignment.center,
    child: _placeholderContent(foreground, label, false, null),
  );

  /// Contenido de la superficie de espera: rueda (o icono) + etiqueta.
  Widget _placeholderContent(
    Color foreground,
    String label,
    bool showSpinner,
    double? progress,
  ) => Column(
    mainAxisSize: MainAxisSize.min,
    children: <Widget>[
      if (showSpinner)
        SizedBox(
          width: 24,
          height: 24,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            value: progress,
            valueColor: AlwaysStoppedAnimation<Color>(foreground),
          ),
        )
      else
        Icon(Icons.image_outlined, color: foreground, size: 32),
      const SizedBox(height: QbolaSpacing.sm),
      Text(
        label,
        style: Theme.of(
          context,
        ).textTheme.labelSmall?.copyWith(color: foreground),
      ),
    ],
  );

  /// Icono de estado de la tarjeta: **progreso real** mientras descarga,
  /// **abrir** si ya está disponible localmente, **reintentar** si falló y
  /// **descargar** si todavía no está local.
  Widget _trailingIcon(Color foreground) {
    // Subiendo: anillo **determinado** con el avance real del envío.
    if (widget.uploading) {
      return SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          value: widget.uploadProgress,
          valueColor: AlwaysStoppedAnimation<Color>(foreground),
        ),
      );
    }
    if (_loading) {
      return SizedBox(
        width: 18,
        height: 18,
        child: CircularProgressIndicator(
          strokeWidth: 2,
          // Determinado si el servidor anuncia el tamaño; si no, indeterminado.
          value: _percent == null ? null : _percent! / 100,
          valueColor: AlwaysStoppedAnimation<Color>(foreground),
        ),
      );
    }
    if (_failed) {
      return Icon(Icons.refresh_rounded, color: foreground, size: 20);
    }
    return Icon(
      _bytes != null ? Icons.open_in_new_rounded : Icons.download_rounded,
      color: foreground,
      size: 20,
    );
  }

  Widget _buildFileCard(Color foreground, FileVisual visual) {
    return Semantics(
      button: true,
      label: '${visual.actionVerb} ${widget.name}',
      child: InkWell(
        onTap: (widget.uploading || _loading) ? null : _open,
        borderRadius: BorderRadius.circular(QbolaRadius.md),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 260),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              _SealChip(
                glyph: visual.glyph,
                accent: visual.accent ?? QbolaFilePalette.text,
              ),
              const SizedBox(width: QbolaSpacing.sm),
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      widget.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: foreground,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _statusLabel(visual),
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: foreground.withValues(alpha: 0.75),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: QbolaSpacing.sm),
              _trailingIcon(foreground),
            ],
          ),
        ),
      ),
    );
  }
}

/// **Sello de tipo de archivo**: chip cuadrado (44×44) con el glifo de la
/// extensión en blanco. El color lo aporta [QbolaFilePalette] según el tipo.
///
/// Es un elemento gráfico plano (sin sombra ni degradado): se lee como una
/// pieza única, no como una tarjeta anidada. El hairline blanco al 14 % separa
/// el sello del fondo de la burbuja (clave sobre la saliente índigo).
class _SealChip extends StatelessWidget {
  const _SealChip({required this.glyph, required this.accent});

  final String glyph;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: accent,
        borderRadius: BorderRadius.circular(QbolaRadius.md),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      alignment: Alignment.center,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: QbolaSpacing.xs),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            glyph,
            maxLines: 1,
            style: TextStyle(
              color: Colors.white,
              fontWeight: FontWeight.w700,
              fontSize: glyph.length >= 4 ? 11 : 13,
              letterSpacing: 0.4,
              height: 1,
            ),
          ),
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
