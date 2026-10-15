import 'package:flutter/material.dart';

/// Paleta base de Qbolá.
///
/// El acento de marca es el índigo 600 (`#4F46E5`), continuidad directa con
/// lo ya construido en el onboarding. Los neutros están **tintados** hacia el
/// índigo: nunca se usa negro ni gris puro. Ver `docs/qbola-1-0-ui-ux.md`.
abstract final class QbolaPalette {
  // --- Acento de marca (índigo) ---
  static const Color indigo50 = Color(0xFFEEF0FF);
  static const Color indigo100 = Color(0xFFE0E3FF);
  static const Color indigo200 = Color(0xFFC7CCFE);
  static const Color indigo300 = Color(0xFFA5AAF9);
  static const Color indigo400 = Color(0xFF8286F8);
  static const Color indigo500 = Color(0xFF6366F1);
  static const Color indigo600 = Color(0xFF4F46E5);
  static const Color indigo700 = Color(0xFF4338CA);
  static const Color indigo800 = Color(0xFF3730A3);
  static const Color indigo900 = Color(0xFF312E81);
  static const Color indigo950 = Color(0xFF1E1B4B);

  // --- Violeta (acento de estado "leído": ✓✓ sobre la burbuja saliente) ---
  // Más magenta que el índigo de marca: se distingue de la burbuja y se lee
  // como morado en vez de azul.
  static const Color violet500 = Color(0xFF8B5CF6);

  // --- Acuses de recibo (✓✓ sobre la burbuja saliente) ---
  // Entregado: rosado intenso. Leído: rojo intenso. Ambos saturados para
  // destacar sobre el índigo de la burbuja; el gris queda para "enviado".
  static const Color receiptDelivered = Color(0xFFFF4081);
  static const Color receiptRead = Color(0xFFFF1744);

  // --- Neutros claros (tintados) ---
  static const Color n0 = Color(0xFFFFFFFF);
  static const Color n50 = Color(0xFFF7F7FC);
  static const Color n100 = Color(0xFFF1F1F8);
  static const Color n200 = Color(0xFFEAEAF4);
  static const Color n300 = Color(0xFFE3E3EF);
  static const Color n400 = Color(0xFFC8C8DA);
  static const Color n600 = Color(0xFF56566B);
  static const Color n900 = Color(0xFF14141F);

  // --- Neutros oscuros (tintados) ---
  static const Color d0 = Color(0xFF0B0B12);
  static const Color d50 = Color(0xFF12121C);
  static const Color d100 = Color(0xFF15151F);
  static const Color d150 = Color(0xFF181826);
  static const Color d200 = Color(0xFF1F1F2E);
  static const Color d300 = Color(0xFF272738);
  static const Color d600 = Color(0xFF2A2A3C);
  static const Color d500 = Color(0xFF3B3B52);
  static const Color dText = Color(0xFFECECF5);
  static const Color dMuted = Color(0xFFA6A6BE);

  // --- Estados de identidad ---
  static const Color verifiedLight = Color(0xFF059669);
  static const Color verifiedDark = Color(0xFF4ADE80);
  static const Color pendingLight = Color(0xFFB45309);
  static const Color pendingDark = Color(0xFFFBBF24);
  static const Color changedLight = Color(0xFFDC2626);
  static const Color changedDark = Color(0xFFFF8A8A);
}

/// Esquemas de color Material 3 de Qbolá, construidos de forma explícita
/// (sin `fromSeed`) para tener control total de superficies y contrastes.
abstract final class QbolaColorScheme {
  /// Esquema claro.
  static const ColorScheme light = ColorScheme(
    brightness: Brightness.light,
    primary: QbolaPalette.indigo600,
    onPrimary: QbolaPalette.n0,
    primaryContainer: QbolaPalette.indigo100,
    onPrimaryContainer: QbolaPalette.indigo950,
    secondary: Color(0xFF565C8A),
    onSecondary: QbolaPalette.n0,
    secondaryContainer: Color(0xFFE1E3F5),
    onSecondaryContainer: Color(0xFF14172B),
    tertiary: Color(0xFF0E7490),
    onTertiary: QbolaPalette.n0,
    tertiaryContainer: Color(0xFFCFF3FB),
    onTertiaryContainer: Color(0xFF05333F),
    error: Color(0xFFDC2626),
    onError: QbolaPalette.n0,
    errorContainer: Color(0xFFFEE2E2),
    onErrorContainer: Color(0xFF7F1D1D),
    surface: QbolaPalette.n0,
    onSurface: QbolaPalette.n900,
    onSurfaceVariant: QbolaPalette.n600,
    surfaceContainerLowest: QbolaPalette.n0,
    surfaceContainerLow: QbolaPalette.n50,
    surfaceContainer: QbolaPalette.n100,
    surfaceContainerHigh: QbolaPalette.n200,
    surfaceContainerHighest: QbolaPalette.n300,
    outline: QbolaPalette.n400,
    outlineVariant: QbolaPalette.n300,
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    inverseSurface: QbolaPalette.n900,
    onInverseSurface: QbolaPalette.indigo50,
    inversePrimary: QbolaPalette.indigo300,
    surfaceTint: QbolaPalette.indigo600,
  );

  /// Esquema oscuro (modo principal de Qbolá).
  static const ColorScheme dark = ColorScheme(
    brightness: Brightness.dark,
    primary: QbolaPalette.indigo400,
    onPrimary: Color(0xFF1A1740),
    primaryContainer: Color(0xFF2E2A78),
    onPrimaryContainer: Color(0xFFDFE0FF),
    secondary: Color(0xFFBFC2E0),
    onSecondary: Color(0xFF2A2D45),
    secondaryContainer: Color(0xFF3E4260),
    onSecondaryContainer: Color(0xFFE0E1F5),
    tertiary: Color(0xFF67D8EC),
    onTertiary: Color(0xFF003544),
    tertiaryContainer: Color(0xFF0B4A5A),
    onTertiaryContainer: Color(0xFFC2F0FA),
    error: QbolaPalette.changedDark,
    onError: Color(0xFF4A0E0E),
    errorContainer: Color(0xFF5A1E1E),
    onErrorContainer: Color(0xFFFFDAD9),
    surface: QbolaPalette.d50,
    onSurface: QbolaPalette.dText,
    onSurfaceVariant: QbolaPalette.dMuted,
    surfaceContainerLowest: QbolaPalette.d0,
    surfaceContainerLow: QbolaPalette.d100,
    surfaceContainer: QbolaPalette.d150,
    surfaceContainerHigh: QbolaPalette.d200,
    surfaceContainerHighest: QbolaPalette.d300,
    outline: QbolaPalette.d500,
    outlineVariant: QbolaPalette.d600,
    shadow: Color(0xFF000000),
    scrim: Color(0xFF000000),
    inverseSurface: QbolaPalette.dText,
    onInverseSurface: QbolaPalette.d0,
    inversePrimary: QbolaPalette.indigo600,
    surfaceTint: QbolaPalette.indigo400,
  );
}

/// Colores semánticos de Qbolá que Material 3 no cubre.
///
/// Se exponen como [ThemeExtension] para que estén disponibles en claro y
/// oscuro con la misma API:
///
/// ```dart
/// final qbola = QbolaColors.of(context);
/// Icon(Icons.verified, color: qbola.verified);
/// ```
@immutable
final class QbolaColors extends ThemeExtension<QbolaColors> {
  const QbolaColors({
    required this.verified,
    required this.verifiedContainer,
    required this.onVerifiedContainer,
    required this.pending,
    required this.pendingContainer,
    required this.onPendingContainer,
    required this.identityChanged,
    required this.identityChangedContainer,
    required this.onIdentityChangedContainer,
    required this.bubbleIncoming,
    required this.onBubbleIncoming,
    required this.bubbleOutgoing,
    required this.onBubbleOutgoing,
    required this.online,
  });

  /// Color del estado "identidad verificada".
  final Color verified;

  /// Fondo del badge "identidad verificada".
  final Color verifiedContainer;

  /// Texto/icono sobre [verifiedContainer].
  final Color onVerifiedContainer;

  /// Color del estado "verificación pendiente".
  final Color pending;

  /// Fondo del badge "verificación pendiente".
  final Color pendingContainer;

  /// Texto/icono sobre [pendingContainer].
  final Color onPendingContainer;

  /// Color del estado "identidad modificada" (alerta de seguridad).
  final Color identityChanged;

  /// Fondo del badge "identidad modificada".
  final Color identityChangedContainer;

  /// Texto/icono sobre [identityChangedContainer].
  final Color onIdentityChangedContainer;

  /// Fondo de una burbuja de mensaje entrante.
  final Color bubbleIncoming;

  /// Texto sobre [bubbleIncoming].
  final Color onBubbleIncoming;

  /// Fondo de una burbuja de mensaje saliente.
  final Color bubbleOutgoing;

  /// Texto sobre [bubbleOutgoing].
  final Color onBubbleOutgoing;

  /// Punto de presencia "en línea".
  final Color online;

  /// Variante clara.
  static const QbolaColors light = QbolaColors(
    verified: QbolaPalette.verifiedLight,
    verifiedContainer: Color(0xFFD8F5E6),
    onVerifiedContainer: Color(0xFF064E3B),
    pending: QbolaPalette.pendingLight,
    pendingContainer: Color(0xFFFDF0CE),
    onPendingContainer: Color(0xFF6B3D0A),
    identityChanged: QbolaPalette.changedLight,
    identityChangedContainer: Color(0xFFFDE0E0),
    onIdentityChangedContainer: Color(0xFF7F1D1D),
    bubbleIncoming: QbolaPalette.n100,
    onBubbleIncoming: QbolaPalette.n900,
    bubbleOutgoing: QbolaPalette.indigo600,
    onBubbleOutgoing: QbolaPalette.n0,
    online: QbolaPalette.verifiedLight,
  );

  /// Variante oscura.
  static const QbolaColors dark = QbolaColors(
    verified: QbolaPalette.verifiedDark,
    verifiedContainer: Color(0xFF10362B),
    onVerifiedContainer: Color(0xFFA7F3CE),
    pending: QbolaPalette.pendingDark,
    pendingContainer: Color(0xFF3E2F0C),
    onPendingContainer: Color(0xFFFBDF9A),
    identityChanged: QbolaPalette.changedDark,
    identityChangedContainer: Color(0xFF421B1D),
    onIdentityChangedContainer: Color(0xFFFFC9C4),
    bubbleIncoming: QbolaPalette.d200,
    onBubbleIncoming: QbolaPalette.dText,
    bubbleOutgoing: QbolaPalette.indigo600,
    onBubbleOutgoing: QbolaPalette.n0,
    online: QbolaPalette.verifiedDark,
  );

  /// Acceso a los colores semánticos del tema activo.
  static QbolaColors of(BuildContext context) =>
      Theme.of(context).extension<QbolaColors>() ??
      (Theme.of(context).brightness == Brightness.dark ? dark : light);

  @override
  QbolaColors copyWith({
    Color? verified,
    Color? verifiedContainer,
    Color? onVerifiedContainer,
    Color? pending,
    Color? pendingContainer,
    Color? onPendingContainer,
    Color? identityChanged,
    Color? identityChangedContainer,
    Color? onIdentityChangedContainer,
    Color? bubbleIncoming,
    Color? onBubbleIncoming,
    Color? bubbleOutgoing,
    Color? onBubbleOutgoing,
    Color? online,
  }) => QbolaColors(
    verified: verified ?? this.verified,
    verifiedContainer: verifiedContainer ?? this.verifiedContainer,
    onVerifiedContainer: onVerifiedContainer ?? this.onVerifiedContainer,
    pending: pending ?? this.pending,
    pendingContainer: pendingContainer ?? this.pendingContainer,
    onPendingContainer: onPendingContainer ?? this.onPendingContainer,
    identityChanged: identityChanged ?? this.identityChanged,
    identityChangedContainer:
        identityChangedContainer ?? this.identityChangedContainer,
    onIdentityChangedContainer:
        onIdentityChangedContainer ?? this.onIdentityChangedContainer,
    bubbleIncoming: bubbleIncoming ?? this.bubbleIncoming,
    onBubbleIncoming: onBubbleIncoming ?? this.onBubbleIncoming,
    bubbleOutgoing: bubbleOutgoing ?? this.bubbleOutgoing,
    onBubbleOutgoing: onBubbleOutgoing ?? this.onBubbleOutgoing,
    online: online ?? this.online,
  );

  @override
  QbolaColors lerp(covariant QbolaColors? other, double t) {
    if (other == null) {
      return this;
    }
    return QbolaColors(
      verified: Color.lerp(verified, other.verified, t)!,
      verifiedContainer: Color.lerp(
        verifiedContainer,
        other.verifiedContainer,
        t,
      )!,
      onVerifiedContainer: Color.lerp(
        onVerifiedContainer,
        other.onVerifiedContainer,
        t,
      )!,
      pending: Color.lerp(pending, other.pending, t)!,
      pendingContainer: Color.lerp(pendingContainer, other.pendingContainer, t)!,
      onPendingContainer: Color.lerp(
        onPendingContainer,
        other.onPendingContainer,
        t,
      )!,
      identityChanged: Color.lerp(identityChanged, other.identityChanged, t)!,
      identityChangedContainer: Color.lerp(
        identityChangedContainer,
        other.identityChangedContainer,
        t,
      )!,
      onIdentityChangedContainer: Color.lerp(
        onIdentityChangedContainer,
        other.onIdentityChangedContainer,
        t,
      )!,
      bubbleIncoming: Color.lerp(bubbleIncoming, other.bubbleIncoming, t)!,
      onBubbleIncoming: Color.lerp(
        onBubbleIncoming,
        other.onBubbleIncoming,
        t,
      )!,
      bubbleOutgoing: Color.lerp(bubbleOutgoing, other.bubbleOutgoing, t)!,
      onBubbleOutgoing: Color.lerp(
        onBubbleOutgoing,
        other.onBubbleOutgoing,
        t,
      )!,
      online: Color.lerp(online, other.online, t)!,
    );
  }
}
