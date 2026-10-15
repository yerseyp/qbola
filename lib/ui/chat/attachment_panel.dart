import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:qbola/domain/models/file_attachment.dart' show MediaThumbnail;
import 'package:qbola/ui/chat/attachment_camera.dart';
import 'package:qbola/ui/chat/attachment_gallery.dart';
import 'package:qbola/ui/chat/attachment_shape.dart';
import 'package:qbola/ui/chat/attachment_thumbnail.dart';
import 'package:qbola/ui/components/file_type_visual.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Envía un adjunto con el flujo **ya existente** de la conversación.
///
/// [thumbnail] es la vista previa opcional (bytes + tamaño real del medio) que
/// viaja cifrada dentro del descriptor: permite ver la miniatura al instante en
/// ambos extremos, con la forma correcta.
typedef AttachmentSender = Future<void> Function({
  required Uint8List bytes,
  required String name,
  required String mimeType,
  MediaThumbnail? thumbnail,
});

/// Categorías del panel de adjuntos.
enum AttachmentCategory {
  camera(Icons.camera_alt_outlined, 'Cámara', true),
  gallery(Icons.photo_library_outlined, 'Galería', true),
  document(Icons.description_outlined, 'Archivo', false),
  contact(Icons.person_outline, 'Contacto', false),
  qr(Icons.qr_code_scanner, 'QR', false);

  const AttachmentCategory(this.icon, this.label, this.hasContent);

  final IconData icon;
  final String label;

  /// `true` si muestra contenido propio (cámara/galería); si no, es una acción
  /// que se ejecuta al pulsarla y cierra el panel.
  final bool hasContent;
}

/// Duración de la transición de entrada/salida del panel.
const Duration _panelTransition = Duration(milliseconds: 220);

/// Abre el panel de adjuntos con **efecto de perspectiva**.
///
/// Es un diálogo modal: el chat queda detrás sin moverse, el botón Atrás de
/// Android lo cierra y pulsar fuera también. No añade un segundo espacio
/// inferior (el área segura se respeta **dentro** del panel).
Future<void> showAttachmentPanel(
  BuildContext context, {
  required AttachmentSender onSend,
  required VoidCallback onPickDocument,
  required VoidCallback onPickContact,
  required VoidCallback onScanQr,
  required VoidCallback onUseSystemCamera,
}) => showGeneralDialog<void>(
  context: context,
  barrierDismissible: true,
  barrierLabel: 'Cerrar adjuntos',
  barrierColor: Colors.black.withValues(alpha: 0.45),
  transitionDuration: _panelTransition,
  pageBuilder: (BuildContext context, _, _) => AttachmentPanel(
    onSend: onSend,
    onPickDocument: onPickDocument,
    onPickContact: onPickContact,
    onScanQr: onScanQr,
    onUseSystemCamera: onUseSystemCamera,
  ),
  transitionBuilder:
      (
        BuildContext context,
        Animation<double> animation,
        _,
        Widget child,
      ) {
        final Animation<double> curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 1),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
);

/// Panel inferior de adjuntos: superficie en perspectiva con la cámara en vivo,
/// la galería con miniaturas reales y una barra de categorías.
class AttachmentPanel extends StatefulWidget {
  const AttachmentPanel({
    super.key,
    required this.onSend,
    required this.onPickDocument,
    required this.onPickContact,
    required this.onScanQr,
    required this.onUseSystemCamera,
  });

  final AttachmentSender onSend;
  final VoidCallback onPickDocument;
  final VoidCallback onPickContact;
  final VoidCallback onScanQr;
  final VoidCallback onUseSystemCamera;

  @override
  State<AttachmentPanel> createState() => _AttachmentPanelState();
}

class _AttachmentPanelState extends State<AttachmentPanel> {
  AttachmentCategory _category = AttachmentCategory.camera;
  List<AssetEntity> _selection = const <AssetEntity>[];
  bool _sending = false;

  void _close() => Navigator.of(context).maybePop();

  void _onCategory(AttachmentCategory category) {
    if (category.hasContent) {
      setState(() => _category = category);
      return;
    }
    // Categorías de acción: cierran el panel y delegan en el flujo existente
    // de la conversación (documento, contacto, QR).
    unawaited(_closeThenAction(category));
  }

  /// Cierra el panel y **espera a que termine de salir** antes de lanzar la
  /// acción (selector de contactos, selector de archivos, escáner).
  ///
  /// Si se abren a la vez, las dos rutas se pisan y el panel acaba reapareciendo
  /// con la cámara.
  Future<void> _closeThenAction(AttachmentCategory category) async {
    final VoidCallback action = switch (category) {
      AttachmentCategory.document => widget.onPickDocument,
      AttachmentCategory.contact => widget.onPickContact,
      AttachmentCategory.qr => widget.onScanQr,
      // Tienen contenido propio: nunca llegan aquí.
      AttachmentCategory.camera || AttachmentCategory.gallery => () {},
    };
    await Navigator.of(context).maybePop();
    await Future<void>.delayed(_panelTransition);
    action();
  }

  Future<void> _sendAndClose(
    Uint8List bytes,
    String name,
    String mime,
    MediaThumbnail? thumbnail,
  ) async {
    await widget.onSend(
      bytes: bytes,
      name: name,
      mimeType: mime,
      thumbnail: thumbnail,
    );
    if (mounted) {
      _close();
    }
  }

  Future<void> _sendSelection() async {
    if (_sending) {
      return;
    }
    setState(() => _sending = true);
    try {
      for (final AssetEntity asset in _selection) {
        final File? file = await asset.file;
        if (file == null) {
          continue;
        }
        final Uint8List bytes = await file.readAsBytes();
        final String name = asset.title ?? 'adjunto';
        await widget.onSend(
          bytes: bytes,
          name: name,
          mimeType: asset.mimeType ?? mimeTypeForFile(name),
          thumbnail: await _thumbnailForAsset(asset),
        );
      }
    } on Object {
      // Cada archivo ya reporta su propio resultado en la conversación.
    } finally {
      if (mounted) {
        _close();
      }
    }
  }

  /// Miniatura de un elemento de la galería.
  ///
  /// La aporta `photo_manager` (sirve igual para **imágenes y vídeos**, sin
  /// decodificar el original) y se normaliza a un JPEG pequeño en un isolate. Se
  /// declara el tamaño **real** del medio (no el del fotograma) para que la
  /// burbuja reserve la forma correcta.
  Future<MediaThumbnail?> _thumbnailForAsset(AssetEntity asset) async {
    if (asset.type == AssetType.audio) {
      return null;
    }
    final Uint8List? raw = await asset.thumbnailDataWithSize(
      const ThumbnailSize(320, 320),
      quality: 80,
    );
    return raw == null
        ? null
        : buildThumbnail(
            raw,
            mediaWidth: asset.width,
            mediaHeight: asset.height,
          );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final MediaQueryData mq = MediaQuery.of(context);
    final double height = (mq.size.height * 0.62).clamp(380.0, 640.0);
    // Relleno lateral suficiente para no salirse de la silueta en su parte
    // superior, que es la más estrecha.
    final double sideInset = QbolaSpacing.xl;

    return Align(
      alignment: Alignment.bottomCenter,
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: Stack(
          children: <Widget>[
            Positioned.fill(
              child: CustomPaint(
                painter: AttachmentPanelShape(
                  color: scheme.surfaceContainerLow,
                  shadowColor: scheme.shadow,
                ),
              ),
            ),
            Padding(
              padding: EdgeInsets.fromLTRB(
                sideInset,
                QbolaSpacing.md,
                sideInset,
                QbolaSpacing.sm + mq.padding.bottom,
              ),
              child: Column(
                children: <Widget>[
                  _header(theme, scheme),
                  const SizedBox(height: QbolaSpacing.sm),
                  Expanded(child: _content()),
                  const SizedBox(height: QbolaSpacing.sm),
                  _categoryBar(theme, scheme),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(ThemeData theme, ColorScheme scheme) {
    final bool canSend =
        _category == AttachmentCategory.gallery && _selection.isNotEmpty;
    return Row(
      children: <Widget>[
        // `Expanded` (en vez de `Text` + `Spacer`) para que el título ceda
        // espacio cuando la fuente del sistema es grande: con `Spacer` el Row
        // desbordaba a la derecha y se veía la franja amarilla/negra.
        Expanded(
          child: Text(
            'Adjuntar',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleMedium,
          ),
        ),
        if (canSend)
          FilledButton.icon(
            onPressed: _sending ? null : () => unawaited(_sendSelection()),
            icon: _sending
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.send_rounded, size: 18),
            label: Text(
              _sending ? 'Enviando…' : 'Enviar (${_selection.length})',
            ),
          ),
        IconButton(
          onPressed: _close,
          tooltip: 'Cerrar',
          visualDensity: VisualDensity.compact,
          icon: const Icon(Icons.close),
        ),
      ],
    );
  }

  Widget _content() => switch (_category) {
    AttachmentCategory.camera => AttachmentCameraView(
      onCapture:
          (Uint8List bytes, String name, String mime, MediaThumbnail? thumb) =>
              unawaited(_sendAndClose(bytes, name, mime, thumb)),
      onUseSystemCamera: () {
        _close();
        widget.onUseSystemCamera();
      },
    ),
    AttachmentCategory.gallery => AttachmentGalleryView(
      onSelectionChanged: (List<AssetEntity> selection) =>
          setState(() => _selection = selection),
    ),
    _ => const SizedBox.shrink(),
  };

  Widget _categoryBar(ThemeData theme, ColorScheme scheme) => Container(
    padding: const EdgeInsets.symmetric(
      horizontal: QbolaSpacing.xs,
      vertical: QbolaSpacing.xs,
    ),
    decoration: BoxDecoration(
      color: scheme.surfaceContainerHighest.withValues(alpha: 0.7),
      borderRadius: BorderRadius.circular(QbolaRadius.pill),
    ),
    child: Row(
      children: <Widget>[
        for (final AttachmentCategory category in AttachmentCategory.values)
          Expanded(
            child: _CategoryButton(
              category: category,
              theme: theme,
              scheme: scheme,
              selected: category.hasContent && category == _category,
              onTap: () => _onCategory(category),
            ),
          ),
      ],
    ),
  );
}

/// Botón de la barra de categorías: icono + etiqueta, con marca de selección.
class _CategoryButton extends StatelessWidget {
  const _CategoryButton({
    required this.category,
    required this.theme,
    required this.scheme,
    required this.selected,
    required this.onTap,
  });

  final AttachmentCategory category;
  final ThemeData theme;
  final ColorScheme scheme;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(QbolaRadius.md),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: QbolaSpacing.xs),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            curve: Curves.easeOut,
            padding: const EdgeInsets.all(QbolaSpacing.xs),
            decoration: BoxDecoration(
              color: selected ? scheme.primaryContainer : Colors.transparent,
              shape: BoxShape.circle,
            ),
            child: Icon(
              category.icon,
              size: 20,
              color: selected ? scheme.primary : scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            category.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: selected ? scheme.primary : scheme.onSurfaceVariant,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ],
      ),
    ),
  );
}
