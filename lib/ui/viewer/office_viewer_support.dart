/// **FV5 · Apoyo común a los visores de Office (DOCX / XLSX / PPTX).**
///
/// Piezas compartidas por `DocxReaderPage`, `SheetPage` y `PptxPage`: paleta de
/// sesión (claro/oscuro), helper de navegación, aviso de respaldo y formateo de
/// tamaño. Nada de esto toca red, claves ni protocolo: ver
/// `docs/fv5-office-viewers.md`.
library;

import 'package:flutter/material.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';
import 'package:qbola/ui/viewer/file_viewer.dart';

/// Tamaño máximo de origen que FV5 intenta parsear (§7 del plan). Por encima, se
/// avisa y se delega en el visor del sistema.
const int kOfficeMaxSourceBytes = 16 * 1024 * 1024; // 16 MiB

/// Paleta de los visores de Office. Sigue el tema de la app, con anulación de
/// **sesión** (§9): igual que `TextReaderPage`, no se persiste.
final class OfficeTheme {
  const OfficeTheme({
    required this.bg,
    required this.surface,
    required this.ink,
    required this.faint,
    required this.line,
    required this.chip,
  });

  final Color bg;
  final Color surface;
  final Color ink;
  final Color faint;
  final Color line;
  final Color chip;

  static const OfficeTheme light = OfficeTheme(
    bg: Color(0xFFFAFAFB),
    surface: Color(0xFFFFFFFF),
    ink: Color(0xFF1F2330),
    faint: Color(0xFF8A90A0),
    line: Color(0xFFE3E5EC),
    chip: Color(0xFFEDEFF5),
  );

  static const OfficeTheme dark = OfficeTheme(
    bg: Color(0xFF12131A),
    surface: Color(0xFF1A1C26),
    ink: Color(0xFFE6E8EF),
    faint: Color(0xFF8B90A0),
    line: Color(0xFF2A2C38),
    chip: Color(0xFF1E2030),
  );

  /// Resuelve la paleta efectiva: [darkOverride] gana; si es `null`, sigue el
  /// *brightness* de la app.
  static OfficeTheme resolve(BuildContext context, bool? darkOverride) {
    final bool isDark =
        darkOverride ?? Theme.of(context).brightness == Brightness.dark;
    return isDark ? dark : light;
  }
}

/// Empuja [page] con la transición estándar de los visores de Qbolá.
Future<void> pushViewerPage(BuildContext context, Widget page) {
  return Navigator.of(context).push<void>(
    PageRouteBuilder<void>(
      opaque: true,
      transitionDuration: QbolaDurations.normal,
      reverseTransitionDuration: QbolaDurations.fast,
      pageBuilder: (_, _, _) => page,
      transitionsBuilder: (_, Animation<double> animation, _, Widget child) =>
          FadeTransition(opacity: animation, child: child),
    ),
  );
}

/// Aviso cuando un archivo no se puede previsualizar (demasiado grande, corrupto
/// o no soportado). Ofrece «Abrir con el sistema» si hay router disponible.
Future<void> showOfficeFallback(
  BuildContext context, {
  required String message,
  FileViewerArgs? args,
}) async {
  final FileViewerRouter? router = FileViewerScope.maybeOf(context);
  final bool canOpenWithSystem = args != null && router != null;
  await showDialog<void>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      title: const Text('No se pudo previsualizar'),
      content: Text(message),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(),
          child: const Text('Cerrar'),
        ),
        if (canOpenWithSystem)
          TextButton(
            onPressed: () {
              Navigator.of(dialogContext).pop();
              router.fallback.open(context, args);
            },
            child: const Text('Abrir con el sistema'),
          ),
      ],
    ),
  );
}

/// Botón de alternancia claro/oscuro para la barra superior.
IconButton officeThemeToggle({
  required bool isDark,
  required VoidCallback onToggle,
}) {
  return IconButton(
    tooltip: isDark ? 'Tema claro' : 'Tema oscuro',
    icon: Icon(isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
    onPressed: onToggle,
  );
}

/// Banda de aviso (vista parcial) reutilizable.
Widget officeNoticeBand(OfficeTheme theme, String text) {
  return Container(
    width: double.infinity,
    color: theme.chip,
    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
    child: Row(
      children: <Widget>[
        Icon(Icons.info_outline, size: 18, color: theme.faint),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: TextStyle(color: theme.faint, fontSize: 12.5),
          ),
        ),
      ],
    ),
  );
}

/// Formatea un tamaño en bytes de forma compacta (`1,2 MB`, `340 KB`, `512 B`).
String formatOfficeBytes(int bytes) {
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
