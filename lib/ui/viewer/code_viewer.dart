/// **FV4 · Visor de código interno.**
///
/// Envoltorio fino sobre [TextReaderPage] para la familia `code`
/// (`.dart`, `.py`, `.js`, `.html`, `.sql`…). Muestra el archivo con la etiqueta
/// de lenguaje detectado y **sin** ajuste de línea inicial (scroll horizontal).
/// El **resaltado de sintaxis** queda fuera de FV4 (ver
/// `docs/fv4-file-viewers.md`).
library;

import 'package:flutter/material.dart';
import 'package:qbola/ui/components/file_type_visual.dart';
import 'package:qbola/ui/viewer/file_viewer.dart';
import 'package:qbola/ui/viewer/text_reader.dart';

/// Visor interno de código fuente (familia `code`).
final class CodeViewer implements FileViewer {
  const CodeViewer();

  @override
  bool supports(FileVisual visual) => visual.family == FileVisualFamily.code;

  @override
  Future<void> open(BuildContext context, FileViewerArgs args) {
    final FileViewerRouter? router = FileViewerScope.maybeOf(context);
    return openTextReader(
      context,
      TextReaderPage(
        name: args.name,
        decoded: decodeText(args.bytes),
        languageLabel: languageLabelFor(args.name),
        showLineNumbers: true,
        initialWrap: false,
        onOpenWithSystem: router == null
            ? null
            : () => router.fallback.open(context, args),
      ),
    );
  }
}

/// Nombre legible del lenguaje a partir de la extensión de [fileName], o
/// `null` si no se reconoce. Mapeo **puro** (sin resaltado).
String? languageLabelFor(String fileName) {
  final int dot = fileName.lastIndexOf('.');
  if (dot < 0 || dot == fileName.length - 1) {
    return null;
  }
  final String ext = fileName.substring(dot + 1).toLowerCase();
  return const <String, String>{
    'dart': 'Dart',
    'py': 'Python',
    'js': 'JavaScript',
    'ts': 'TypeScript',
    'jsx': 'JSX',
    'tsx': 'TSX',
    'html': 'HTML',
    'css': 'CSS',
    'sql': 'SQL',
    'java': 'Java',
    'kt': 'Kotlin',
    'c': 'C',
    'h': 'C',
    'cpp': 'C++',
    'hpp': 'C++',
    'cs': 'C#',
    'go': 'Go',
    'rs': 'Rust',
    'php': 'PHP',
    'rb': 'Ruby',
    'sh': 'Shell',
    'yaml': 'YAML',
    'yml': 'YAML',
    'toml': 'TOML',
    'ini': 'INI',
    'gradle': 'Gradle',
    'swift': 'Swift',
    'lua': 'Lua',
    'pl': 'Perl',
    'r': 'R',
  }[ext];
}
