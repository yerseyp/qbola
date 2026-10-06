import 'package:flutter/material.dart';
import 'package:qbola/ui/navigation/qbola_page_transitions.dart';
import 'package:qbola/ui/theme/qbola_colors.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';
import 'package:qbola/ui/theme/qbola_typography.dart';

/// Tema de Qbolá 1.0: dos [ThemeData] (claro y oscuro) construidos sobre el
/// mismo sistema de tokens.
///
/// Uso:
/// ```dart
/// MaterialApp(
///   theme: QbolaTheme.light(),
///   darkTheme: QbolaTheme.dark(),
///   themeMode: ThemeMode.system,
/// )
/// ```
///
/// Ver `docs/qbola-1-0-ui-ux.md`.
abstract final class QbolaTheme {
  /// Tema claro.
  static ThemeData light() => _build(Brightness.light);

  /// Tema oscuro (modo principal de Qbolá).
  static ThemeData dark() => _build(Brightness.dark);

  static ThemeData _build(Brightness brightness) {
    final bool isDark = brightness == Brightness.dark;
    final ColorScheme scheme = isDark
        ? QbolaColorScheme.dark
        : QbolaColorScheme.light;
    final QbolaColors qbola = isDark ? QbolaColors.dark : QbolaColors.light;
    final TextTheme textTheme = QbolaTypography.build(scheme);

    final RoundedRectangleBorder controlShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(QbolaRadius.md),
    );
    final RoundedRectangleBorder cardShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(QbolaRadius.lg),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: scheme,
      scaffoldBackgroundColor: scheme.surface,
      canvasColor: scheme.surface,
      dividerColor: scheme.outlineVariant,
      textTheme: textTheme,
      extensions: <ThemeExtension<dynamic>>[qbola],

      // --- Barra superior: plana, sin sombra, alineada a la izquierda. ---
      appBarTheme: AppBarThemeData(
        backgroundColor: scheme.surface,
        foregroundColor: scheme.onSurface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        toolbarHeight: QbolaSizes.appBarHeight,
        titleTextStyle: textTheme.titleLarge,
        iconTheme: IconThemeData(
          color: scheme.onSurface,
          size: QbolaSizes.iconMd,
        ),
      ),

      // --- Navegación inferior flotante (Chats · Contactos · Llamadas ·
      // Grupos). El shell la envuelve en un contenedor con margen y sombra;
      // aquí solo se define su superficie y el estilo minimalista. ---
      navigationBarTheme: NavigationBarThemeData(
        height: QbolaSizes.bottomNavHeight,
        backgroundColor: scheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        indicatorColor: scheme.primaryContainer,
        labelBehavior: NavigationDestinationLabelBehavior.onlyShowSelected,
        labelTextStyle: WidgetStateProperty.resolveWith<TextStyle?>((
          Set<WidgetState> states,
        ) {
          final bool selected = states.contains(WidgetState.selected);
          return textTheme.labelMedium?.copyWith(
            color: selected ? scheme.onSurface : scheme.onSurfaceVariant,
            fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith<IconThemeData?>((
          Set<WidgetState> states,
        ) {
          final bool selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: QbolaSizes.iconMd,
            color: selected
                ? scheme.onPrimaryContainer
                : scheme.onSurfaceVariant,
          );
        }),
      ),

      // --- Botones. ---
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, QbolaSizes.buttonHeight),
          padding: const EdgeInsets.symmetric(horizontal: QbolaSpacing.xxl),
          shape: controlShape,
          textStyle: textTheme.labelLarge,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, QbolaSizes.buttonHeight),
          padding: const EdgeInsets.symmetric(horizontal: QbolaSpacing.xxl),
          shape: controlShape,
          side: BorderSide(color: scheme.outline),
          foregroundColor: scheme.onSurface,
          textStyle: textTheme.labelLarge,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          minimumSize: const Size(0, QbolaSizes.touchTargetMin),
          shape: controlShape,
          foregroundColor: scheme.primary,
          textStyle: textTheme.labelLarge,
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          foregroundColor: scheme.onSurfaceVariant,
          minimumSize: const Size(
            QbolaSizes.touchTargetMin,
            QbolaSizes.touchTargetMin,
          ),
        ),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        elevation: 2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(QbolaRadius.lg),
        ),
      ),

      // --- Transición de pantalla: fundida, corta y sin rebotes (§5.7). ---
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: <TargetPlatform, PageTransitionsBuilder>{
          TargetPlatform.android: QbolaPageTransitionsBuilder(),
          TargetPlatform.iOS: QbolaPageTransitionsBuilder(),
          TargetPlatform.macOS: QbolaPageTransitionsBuilder(),
          TargetPlatform.windows: QbolaPageTransitionsBuilder(),
          TargetPlatform.linux: QbolaPageTransitionsBuilder(),
          TargetPlatform.fuchsia: QbolaPageTransitionsBuilder(),
        },
      ),

      // --- Campos de texto. ---
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: scheme.surfaceContainerHigh,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: QbolaSpacing.lg,
          vertical: QbolaSpacing.md,
        ),
        hintStyle: textTheme.bodyMedium?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
        labelStyle: textTheme.bodyMedium?.copyWith(
          color: scheme.onSurfaceVariant,
        ),
        errorStyle: textTheme.bodySmall?.copyWith(color: scheme.error),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(QbolaRadius.md),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(QbolaRadius.md),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(QbolaRadius.md),
          borderSide: BorderSide(color: scheme.primary, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(QbolaRadius.md),
          borderSide: BorderSide(color: scheme.error),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(QbolaRadius.md),
          borderSide: BorderSide(color: scheme.error, width: 1.5),
        ),
      ),

      // --- Contenedores. ---
      cardTheme: CardThemeData(
        color: scheme.surfaceContainer,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        clipBehavior: Clip.antiAlias,
        shape: cardShape,
      ),
      listTileTheme: ListTileThemeData(
        iconColor: scheme.onSurfaceVariant,
        textColor: scheme.onSurface,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: QbolaSpacing.lg,
          vertical: QbolaSpacing.xs,
        ),
        minVerticalPadding: QbolaSpacing.md,
        horizontalTitleGap: QbolaSpacing.md,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(QbolaRadius.md),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: QbolaSizes.hairline,
        space: QbolaSizes.hairline,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: scheme.surfaceContainerLow,
        surfaceTintColor: Colors.transparent,
        modalBackgroundColor: scheme.surfaceContainerLow,
        showDragHandle: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(QbolaRadius.xxl),
          ),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: scheme.surfaceContainerHigh,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: textTheme.titleLarge,
        contentTextStyle: textTheme.bodyMedium,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(QbolaRadius.xl),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: scheme.inverseSurface,
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: scheme.onInverseSurface,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(QbolaRadius.md),
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: scheme.primary,
        linearTrackColor: scheme.surfaceContainerHighest,
        circularTrackColor: scheme.surfaceContainerHighest,
      ),
    );
  }
}
