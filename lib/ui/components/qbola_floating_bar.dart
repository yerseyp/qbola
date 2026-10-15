import 'package:flutter/material.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Sombra difusa y muy suave para las superficies flotantes de Qbolá (navbar,
/// compositor, barras): da profundidad sin que parezcan tarjetas pesadas.
List<BoxShadow> qbolaFloatingShadow(ColorScheme scheme, {double alpha = 0.10}) =>
    <BoxShadow>[
      BoxShadow(
        color: scheme.shadow.withValues(alpha: alpha),
        blurRadius: 14,
        offset: const Offset(0, 4),
      ),
    ];

/// Superficie **flotante** de Qbolá: margen exterior, esquinas redondeadas,
/// borde sutil y sombra suave, con el fondo visible alrededor.
///
/// Se usa para el navbar, el compositor y las barras de la conversación, de modo
/// que todas compartan el mismo lenguaje visual.
class QbolaFloatingBar extends StatelessWidget {
  const QbolaFloatingBar({
    super.key,
    required this.child,
    this.margin = EdgeInsets.zero,
    this.padding = EdgeInsets.zero,
    this.color,
    this.radius = QbolaRadius.xxl,
    this.border = true,
  });

  /// Elemento que vive dentro de la cápsula.
  final Widget child;

  /// Separación con los bordes de la pantalla (deja ver el fondo alrededor).
  final EdgeInsets margin;

  /// Relleno interno de la cápsula.
  final EdgeInsets padding;

  /// Color de la superficie; por defecto, superficie translúcida del tema.
  final Color? color;

  /// Radio de las esquinas.
  final double radius;

  /// Dibuja un borde sutil que separa la cápsula del fondo.
  final bool border;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: margin,
      child: Container(
        decoration: BoxDecoration(
          color: color ?? scheme.surface.withValues(alpha: 0.9),
          borderRadius: BorderRadius.circular(radius),
          border: border
              ? Border.all(color: scheme.outlineVariant.withValues(alpha: 0.6))
              : null,
          boxShadow: qbolaFloatingShadow(scheme),
        ),
        padding: padding,
        child: child,
      ),
    );
  }
}
