import 'dart:async';
import 'dart:typed_data';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:qbola/domain/models/file_attachment.dart' show MediaThumbnail;
import 'package:qbola/ui/chat/attachment_thumbnail.dart';
import 'package:qbola/ui/components/file_type_visual.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Foto capturada: ya en bytes, con su nombre, tipo MIME y **miniatura** (con el
/// tamaño real del medio, o `null` si no se pudo generar) resueltos.
typedef CapturedPhoto =
    void Function(
      Uint8List bytes,
      String name,
      String mimeType,
      MediaThumbnail? thumbnail,
    );

/// Vista previa **real** de la cámara dentro del panel de adjuntos.
///
/// Gestiona el permiso, la inicialización, la captura y el ciclo de vida:
/// pausa la previsualización cuando la app pasa a segundo plano y la reanuda al
/// volver (sin recrear el controlador en cada reconstrucción). Si no hay cámara
/// o el permiso se deniega, muestra una alternativa elegante —nunca una
/// superficie negra— con la opción de usar la cámara del sistema.
class AttachmentCameraView extends StatefulWidget {
  const AttachmentCameraView({
    super.key,
    required this.onCapture,
    this.onUseSystemCamera,
  });

  /// Foto capturada.
  final CapturedPhoto onCapture;

  /// Alternativa cuando la cámara integrada no está disponible.
  final VoidCallback? onUseSystemCamera;

  @override
  State<AttachmentCameraView> createState() => _AttachmentCameraViewState();
}

class _AttachmentCameraViewState extends State<AttachmentCameraView>
    with WidgetsBindingObserver {
  CameraController? _controller;
  bool _initializing = true;
  bool _capturing = false;

  /// Mensaje cuando no se puede previsualizar (permiso o hardware).
  String? _error;

  /// `true` si el fallo fue por permiso denegado (accionable en Ajustes).
  bool _permissionDenied = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_initialize());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // Solo se libera al cerrar definitivamente el panel.
    unawaited(_controller?.dispose());
    _controller = null;
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final CameraController? controller = _controller;
    if (controller != null && controller.value.isInitialized) {
      // Evita mantener la cámara activa en segundo plano sin recrear el
      // controlador.
      if (state == AppLifecycleState.inactive ||
          state == AppLifecycleState.paused ||
          state == AppLifecycleState.hidden) {
        unawaited(controller.pausePreview());
      } else if (state == AppLifecycleState.resumed) {
        unawaited(controller.resumePreview());
      }
      return;
    }
    // Si la inicialización falló (p. ej. permiso denegado) y el usuario vuelve
    // de Ajustes, se reintenta sin que tenga que pulsar nada.
    if (state == AppLifecycleState.resumed && _error != null && !_initializing) {
      unawaited(_initialize());
    }
  }

  /// Inicializa la cámara una sola vez (no en cada rebuild).
  Future<void> _initialize() async {
    setState(() {
      _initializing = true;
      _error = null;
      _permissionDenied = false;
    });
    try {
      final List<CameraDescription> cameras = await availableCameras();
      if (cameras.isEmpty) {
        throw CameraException('NoCamera', 'No hay cámara disponible.');
      }
      final CameraDescription description = cameras.firstWhere(
        (CameraDescription c) => c.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      final CameraController controller = CameraController(
        description,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await controller.initialize();
      if (!mounted) {
        unawaited(controller.dispose());
        return;
      }
      setState(() {
        _controller = controller;
        _initializing = false;
      });
    } on CameraException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _initializing = false;
        _permissionDenied =
            error.code == 'CameraAccessDenied' ||
            error.code == 'CameraAccessDeniedWithoutPrompt' ||
            error.code == 'CameraAccessRestricted';
        _error = _permissionDenied
            ? 'Qbolá necesita permiso para usar la cámara.'
            : 'No se pudo iniciar la cámara.';
      });
    } on Object {
      if (mounted) {
        setState(() {
          _initializing = false;
          _error = 'No se pudo iniciar la cámara.';
        });
      }
    }
  }

  Future<void> _capture() async {
    final CameraController? controller = _controller;
    if (controller == null || _capturing || !controller.value.isInitialized) {
      return;
    }
    setState(() => _capturing = true);
    try {
      final XFile photo = await controller.takePicture();
      final Uint8List bytes = await photo.readAsBytes();
      if (!mounted) {
        return;
      }
      // Miniatura para la vista previa instantánea (en un isolate).
      final MediaThumbnail? thumbnail = await buildThumbnail(bytes);
      if (!mounted) {
        return;
      }
      widget.onCapture(
        bytes,
        photo.name,
        photo.mimeType ?? mimeTypeForFile(photo.name),
        thumbnail,
      );
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo tomar la foto.')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _capturing = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    const BorderRadius radius = BorderRadius.all(
      Radius.circular(QbolaRadius.lg),
    );

    if (_initializing) {
      return _surface(
        scheme,
        radius,
        const Center(child: CircularProgressIndicator()),
      );
    }
    final CameraController? controller = _controller;
    if (_error != null || controller == null) {
      return _surface(scheme, radius, _fallback(scheme));
    }

    return ClipRRect(
      borderRadius: radius,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          // Relación 3:4 con relleno "cover" (sin deformar la imagen).
          FittedBox(
            fit: BoxFit.cover,
            clipBehavior: Clip.hardEdge,
            child: SizedBox(
              width: controller.value.previewSize?.height ?? 720,
              height: controller.value.previewSize?.width ?? 960,
              child: CameraPreview(controller),
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: QbolaSpacing.md,
            child: Center(child: _captureButton(scheme)),
          ),
        ],
      ),
    );
  }

  Widget _surface(ColorScheme scheme, BorderRadius radius, Widget child) =>
      Container(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHighest,
          borderRadius: radius,
        ),
        child: child,
      );

  /// Botón de captura circular, claramente identificable.
  Widget _captureButton(ColorScheme scheme) => Semantics(
    button: true,
    label: 'Tomar foto',
    child: GestureDetector(
      onTap: _capture,
      child: Container(
        width: 72,
        height: 72,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: scheme.primary,
          border: Border.all(
            color: scheme.onPrimary.withValues(alpha: 0.85),
            width: 4,
          ),
        ),
        alignment: Alignment.center,
        child: _capturing
            ? const SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Icon(Icons.photo_camera, color: scheme.onPrimary, size: 28),
      ),
    ),
  );

  /// Alternativa cuando la cámara integrada falla (permiso o hardware).
  Widget _fallback(ColorScheme scheme) => Padding(
    padding: const EdgeInsets.all(QbolaSpacing.lg),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        Icon(Icons.no_photography_outlined, size: 32, color: scheme.outline),
        const SizedBox(height: QbolaSpacing.sm),
        Text(
          _error ?? 'Cámara no disponible.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: QbolaSpacing.lg),
        Wrap(
          spacing: QbolaSpacing.sm,
          runSpacing: QbolaSpacing.sm,
          alignment: WrapAlignment.center,
          children: <Widget>[
            OutlinedButton.icon(
              onPressed: _initialize,
              icon: const Icon(Icons.refresh),
              label: const Text('Reintentar'),
            ),
            if (widget.onUseSystemCamera != null)
              FilledButton.icon(
                onPressed: widget.onUseSystemCamera,
                icon: const Icon(Icons.photo_camera_outlined),
                label: const Text('Cámara del sistema'),
              ),
          ],
        ),
        if (_permissionDenied) ...<Widget>[
          const SizedBox(height: QbolaSpacing.sm),
          Text(
            'Puedes conceder el permiso desde Ajustes → Aplicaciones → Qbolá.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.labelSmall,
          ),
        ],
      ],
    ),
  );
}
