import 'package:flutter/material.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';
import 'package:qr_flutter/qr_flutter.dart';

/// Marco blanco reutilizable para mostrar un código QR de Qbolá.
///
/// Independientemente del tema, el QR se dibuja siempre en módulo oscuro sobre
/// blanco: es la condición para que cualquier cámara lo lea.
class QrPanel extends StatelessWidget {
  const QrPanel({
    super.key,
    required this.data,
    this.size = QbolaSizes.qrSize,
    this.caption,
    this.semanticLabel,
  });

  /// Contenido a codificar (el texto `qbola:card:`).
  final String data;

  /// Lado del QR en píxeles lógicos.
  final double size;

  /// Texto de apoyo bajo el código.
  final String? caption;

  /// Etiqueta accesible del código.
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Container(
          padding: const EdgeInsets.all(QbolaSpacing.lg),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(QbolaRadius.xl),
          ),
          child: QrImageView(
            data: data,
            version: QrVersions.auto,
            size: size,
            backgroundColor: Colors.white,
            semanticsLabel: semanticLabel ?? 'Código QR de Qbolá',
          ),
        ),
        if (caption != null) ...<Widget>[
          const SizedBox(height: QbolaSpacing.md),
          Text(
            caption!,
            textAlign: TextAlign.center,
            style: textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
          ),
        ],
      ],
    );
  }
}
