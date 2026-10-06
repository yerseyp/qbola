import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:qbola/ui/components/qbola_empty_state.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Resultado del escáner de QR.
sealed class QrScanResult {
  const QrScanResult();
}

/// Se detectó un QR con este texto crudo.
final class QrScanned extends QrScanResult {
  const QrScanned(this.text);

  final String text;
}

/// El usuario prefirió introducir el código a mano.
final class QrEnterManually extends QrScanResult {
  const QrEnterManually();
}

/// Pantalla de escaneo de QR de identidad (P1.5c).
///
/// Devuelve por `Navigator.pop` un [QrScanResult]. No interpreta ni verifica
/// nada: el flujo de verificación (`QrPayloadCodec` + `ContactRegistrar`) se
/// encarga. Ver `docs/p1-5-qr-contacto.md` §13.
class ScanQrScreen extends StatefulWidget {
  const ScanQrScreen({super.key});

  @override
  State<ScanQrScreen> createState() => _ScanQrScreenState();
}

class _ScanQrScreenState extends State<ScanQrScreen> {
  final MobileScannerController _controller = MobileScannerController(
    formats: const <BarcodeFormat>[BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );

  /// Evita devolver más de un resultado (la detección puede repetirse).
  bool _handled = false;

  bool _torchOn = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) {
      return;
    }
    for (final Barcode barcode in capture.barcodes) {
      final String? value = barcode.rawValue;
      if (value != null && value.isNotEmpty) {
        _handled = true;
        Navigator.of(context).pop(QrScanned(value));
        return;
      }
    }
  }

  Future<void> _toggleTorch() async {
    await _controller.toggleTorch();
    if (mounted) {
      setState(() => _torchOn = !_torchOn);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: Colors.white,
        elevation: 0,
        scrolledUnderElevation: 0,
        title: const Text('Escanear QR'),
      ),
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            errorBuilder: (context, error) => _CameraError(error: error),
          ),
          LayoutBuilder(
            builder: (BuildContext context, BoxConstraints constraints) {
              final double side = math.min(
                constraints.maxWidth * 0.68,
                280,
              );
              final Rect frame = Rect.fromCenter(
                center: Offset(
                  constraints.maxWidth / 2,
                  constraints.maxHeight * 0.42,
                ),
                width: side,
                height: side,
              );
              return CustomPaint(
                painter: _ScannerFramePainter(
                  frame: frame,
                  scrim: Colors.black.withValues(alpha: 0.62),
                  corner: scheme.primary,
                  border: Colors.white54,
                ),
              );
            },
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: _ScannerActions(
              torchOn: _torchOn,
              onToggleTorch: _toggleTorch,
              onEnterManually: () =>
                  Navigator.of(context).pop(const QrEnterManually()),
            ),
          ),
        ],
      ),
    );
  }
}

/// Acciones inferiores del escáner: instrucción, linterna y entrada manual.
class _ScannerActions extends StatelessWidget {
  const _ScannerActions({
    required this.torchOn,
    required this.onToggleTorch,
    required this.onEnterManually,
  });

  final bool torchOn;
  final VoidCallback onToggleTorch;
  final VoidCallback onEnterManually;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      color: Colors.black54,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(QbolaSpacing.xxl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              const Text(
                'Coloca el código QR dentro del área para escanearlo.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white),
              ),
              const SizedBox(height: QbolaSpacing.lg),
              OutlinedButton.icon(
                onPressed: onToggleTorch,
                icon: Icon(torchOn ? Icons.flash_on : Icons.flash_off),
                label: const Text('Linterna'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Colors.white54),
                ),
              ),
              TextButton(
                onPressed: onEnterManually,
                style: TextButton.styleFrom(foregroundColor: Colors.white),
                child: const Text('Introducir QR manualmente'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Oscurece todo salvo la ventana de escaneo y dibuja el marco con esquinas.
class _ScannerFramePainter extends CustomPainter {
  const _ScannerFramePainter({
    required this.frame,
    required this.scrim,
    required this.corner,
    required this.border,
  });

  final Rect frame;
  final Color scrim;
  final Color corner;
  final Color border;

  @override
  void paint(Canvas canvas, Size size) {
    final RRect window = RRect.fromRectAndRadius(
      frame,
      const Radius.circular(QbolaRadius.lg),
    );

    // Scrim con hueco.
    final Path path = Path.combine(
      PathOperation.difference,
      Path()..addRect(Offset.zero & size),
      Path()..addRRect(window),
    );
    canvas.drawPath(path, Paint()..color = scrim);

    // Marco tenue.
    canvas.drawRRect(
      window,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = border,
    );

    // Esquinas.
    final Paint cornerPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round
      ..color = corner;
    const double arm = 26;
    final double left = frame.left;
    final double top = frame.top;
    final double right = frame.right;
    final double bottom = frame.bottom;

    final Path corners = Path()
      ..moveTo(left, top + arm)
      ..lineTo(left, top)
      ..lineTo(left + arm, top)
      ..moveTo(right - arm, top)
      ..lineTo(right, top)
      ..lineTo(right, top + arm)
      ..moveTo(right, bottom - arm)
      ..lineTo(right, bottom)
      ..lineTo(right - arm, bottom)
      ..moveTo(left + arm, bottom)
      ..lineTo(left, bottom)
      ..lineTo(left, bottom - arm);
    canvas.drawPath(corners, cornerPaint);
  }

  @override
  bool shouldRepaint(covariant _ScannerFramePainter oldDelegate) =>
      oldDelegate.frame != frame ||
      oldDelegate.scrim != scrim ||
      oldDelegate.corner != corner ||
      oldDelegate.border != border;
}

class _CameraError extends StatelessWidget {
  const _CameraError({required this.error});

  final MobileScannerException error;

  @override
  Widget build(BuildContext context) {
    final bool permissionDenied =
        error.errorCode == MobileScannerErrorCode.permissionDenied;
    final String message = permissionDenied
        ? 'Permiso de cámara denegado.'
        : 'No se pudo abrir la cámara.';
    final String? detail = permissionDenied
        ? 'Actívalo en los ajustes del sistema para escanear el QR, '
              'o pega el código manualmente.'
        : error.errorDetails?.message;

    return QbolaEmptyState(
      icon: Icons.no_photography_outlined,
      title: message,
      message: detail,
    );
  }
}
