import 'package:flutter/material.dart';

/// Escala tipográfica de Qbolá 1.0.
///
/// Qbolá usa la tipografía del sistema (SF Pro en iOS, Roboto en Android):
/// es la opción idiomática para una app de mensajería, arranca sin descargar
/// fuentes y garantiza legibilidad. Una fuente de marca propia queda
/// reservada para una fase posterior (ver `docs/qbola-1-0-ui-ux.md`).
///
/// Los identificadores y huellas digitales usan una fuente monoespaciada para
/// que cada carácter sea comparable de un vistazo.
abstract final class QbolaTypography {
  /// Familia monoespaciada para ID y huellas digitales.
  static const String monoFamily = 'monospace';

  /// Construye la escala completa a partir de un esquema de color.
  static TextTheme build(ColorScheme scheme) {
    final Color onSurface = scheme.onSurface;
    final Color muted = scheme.onSurfaceVariant;

    return TextTheme(
      // Marca / onboarding.
      displayLarge: TextStyle(
        fontSize: 34,
        height: 1.15,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
        color: onSurface,
      ),
      displaySmall: TextStyle(
        fontSize: 28,
        height: 1.2,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
        color: onSurface,
      ),
      headlineSmall: TextStyle(
        fontSize: 22,
        height: 1.3,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
        color: onSurface,
      ),
      // Cabeceras de pantalla y de sección.
      titleLarge: TextStyle(
        fontSize: 20,
        height: 1.3,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.1,
        color: onSurface,
      ),
      titleMedium: TextStyle(
        fontSize: 17,
        height: 1.35,
        fontWeight: FontWeight.w600,
        color: onSurface,
      ),
      titleSmall: TextStyle(
        fontSize: 15,
        height: 1.35,
        fontWeight: FontWeight.w600,
        color: onSurface,
      ),
      // Cuerpo.
      bodyLarge: TextStyle(
        fontSize: 16,
        height: 1.45,
        fontWeight: FontWeight.w400,
        color: onSurface,
      ),
      bodyMedium: TextStyle(
        fontSize: 15,
        height: 1.45,
        fontWeight: FontWeight.w400,
        color: onSurface,
      ),
      bodySmall: TextStyle(
        fontSize: 13,
        height: 1.4,
        fontWeight: FontWeight.w400,
        color: muted,
      ),
      // Etiquetas, botones y metadatos.
      labelLarge: TextStyle(
        fontSize: 15,
        height: 1.3,
        fontWeight: FontWeight.w600,
        letterSpacing: 0.1,
        color: onSurface,
      ),
      labelMedium: TextStyle(
        fontSize: 13,
        height: 1.3,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.2,
        color: muted,
      ),
      labelSmall: TextStyle(
        fontSize: 11,
        height: 1.3,
        fontWeight: FontWeight.w500,
        letterSpacing: 0.3,
        color: muted,
      ),
    );
  }

  /// Estilo monoespaciado para ID (`7F92…A81C`) y huellas (`A9:3F:21:…`).
  static TextStyle mono(
    ColorScheme scheme, {
    double fontSize = 13,
    FontWeight fontWeight = FontWeight.w400,
    Color? color,
  }) => TextStyle(
    fontFamily: monoFamily,
    fontSize: fontSize,
    height: 1.4,
    fontWeight: fontWeight,
    letterSpacing: 0.4,
    color: color ?? scheme.onSurface,
  );
}
