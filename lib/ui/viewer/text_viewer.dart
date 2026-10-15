/// **FV4 · Visor de texto plano interno.**
///
/// Envoltorio fino sobre [TextReaderPage]: decodifica los bytes **ya
/// descifrados** (recibidos de la burbuja) y abre el lector compartido. Como el
/// resto de la familia FV, no conoce claves ni habla con el relay/Supabase.
///
/// Cubre la familia visual `text` que **no** es JSON: TXT, LOG, Markdown, RTF,
/// XML. El resaltado de sintaxis queda fuera de FV4 (ver
/// `docs/fv4-file-viewers.md`).
library;

import 'package:flutter/material.dart';
import 'package:qbola/ui/components/file_type_visual.dart';
import 'package:qbola/ui/viewer/file_viewer.dart';
import 'package:qbola/ui/viewer/text_reader.dart';

/// Visor interno de texto plano (familia `text`, **excluyendo** JSON).
final class TextViewer implements FileViewer {
  const TextViewer();

  @override
  bool supports(FileVisual visual) =>
      visual.family == FileVisualFamily.text && visual.glyph != 'JSON';

  @override
  Future<void> open(BuildContext context, FileViewerArgs args) {
    final FileViewerRouter? router = FileViewerScope.maybeOf(context);
    return openTextReader(
      context,
      TextReaderPage(
        name: args.name,
        decoded: decodeText(args.bytes),
        showLineNumbers: true,
        initialWrap: true,
        onOpenWithSystem: router == null
            ? null
            : () => router.fallback.open(context, args),
      ),
    );
  }
}
