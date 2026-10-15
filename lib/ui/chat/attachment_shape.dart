import 'package:flutter/material.dart';

/// Silueta **en perspectiva** del panel de adjuntos.
///
/// Pinta solo el fondo y su sombra: la base ocupa todo el ancho y la parte
/// superior es algo más estrecha (laterales inclinados) con esquinas
/// redondeadas. Los hijos del panel **no** se recortan ni deforman: se dibujan
/// rectangulares por encima de esta superficie.
class AttachmentPanelShape extends CustomPainter {
  const AttachmentPanelShape({required this.color, required this.shadowColor});

  /// Color de la superficie del panel.
  final Color color;

  /// Color de la sombra proyectada (difusa y suave).
  final Color shadowColor;

  /// Cuánto se estrecha **cada** lateral en la parte superior (fracción del
  /// ancho). Con 0.045 la parte alta es ~9 % más estrecha que la base.
  static const double topInsetFactor = 0.045;

  /// Radio de las esquinas superiores.
  static const double topRadius = 30;

  /// Radio de las esquinas inferiores.
  static const double bottomRadius = 26;

  /// Relleno lateral que necesita el contenido para no salirse de la silueta
  /// en su punto más estrecho (la parte superior).
  static double contentInset(double width) => width * topInsetFactor;

  /// Traza la silueta para un tamaño dado.
  static Path pathFor(Size size) {
    final double w = size.width;
    final double h = size.height;
    final double inset = w * topInsetFactor;
    const double tr = topRadius;
    const double br = bottomRadius;
    return Path()
      ..moveTo(br, h)
      ..lineTo(w - br, h)
      ..quadraticBezierTo(w, h, w, h - br)
      ..lineTo(w - inset, tr) // lateral derecho, inclinado hacia dentro
      ..quadraticBezierTo(w - inset, 0, w - inset - tr, 0)
      ..lineTo(inset + tr, 0)
      ..quadraticBezierTo(inset, 0, inset, tr)
      ..lineTo(0, h - br) // lateral izquierdo, inclinado hacia dentro
      ..quadraticBezierTo(0, h, br, h)
      ..close();
  }

  @override
  void paint(Canvas canvas, Size size) {
    final Path path = pathFor(size);
    // Sombra difusa primero (no hay nada bajo el panel que ocultar).
    canvas.drawShadow(path, shadowColor, 12, false);
    canvas.drawPath(path, Paint()..color = color);
  }

  @override
  bool shouldRepaint(AttachmentPanelShape oldDelegate) =>
      oldDelegate.color != color || oldDelegate.shadowColor != shadowColor;
}
