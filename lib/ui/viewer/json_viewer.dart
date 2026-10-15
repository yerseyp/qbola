/// **FV4 · Visor de JSON interno.**
///
/// Envoltorio fino sobre [TextReaderPage]: si el contenido es JSON **válido** y
/// pequeño se muestra **indentado**; si es inválido (p. ej. `.jsonc` con
/// comentarios) o grande, se muestra **como texto** sin romper. No conoce
/// claves ni habla con el relay/Supabase.
///
/// Ver `docs/fv4-file-viewers.md` §7.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:qbola/ui/components/file_type_visual.dart';
import 'package:qbola/ui/viewer/file_viewer.dart';
import 'package:qbola/ui/viewer/text_reader.dart';

/// Visor interno de JSON (glifo `JSON`).
final class JsonViewer implements FileViewer {
  const JsonViewer();

  @override
  bool supports(FileVisual visual) => visual.glyph == 'JSON';

  @override
  Future<void> open(BuildContext context, FileViewerArgs args) {
    final FileViewerRouter? router = FileViewerScope.maybeOf(context);
    return openTextReader(
      context,
      TextReaderPage(
        name: args.name,
        decoded: decodeJson(args.bytes),
        languageLabel: 'JSON',
        showLineNumbers: true,
        initialWrap: true,
        onOpenWithSystem: router == null
            ? null
            : () => router.fallback.open(context, args),
      ),
    );
  }
}

/// Formatea [bytes] como JSON indentado, o `null` si no procede.
///
/// Devuelve `null` cuando el archivo es binario, supera [kJsonPrettyMaxBytes] o
/// no es JSON válido; en esos casos el llamador lo muestra como texto plano.
String? formatJsonForDisplay(Uint8List bytes) {
  if (bytes.isEmpty || bytes.length > kJsonPrettyMaxBytes) {
    return null;
  }
  final String raw = utf8.decode(bytes, allowMalformed: true);
  final String source = raw.startsWith('\uFEFF') ? raw.substring(1) : raw;
  try {
    final Object? decoded = jsonDecode(source);
    return const JsonEncoder.withIndent('  ').convert(decoded);
  } catch (_) {
    return null;
  }
}

/// Resuelve el [DecodedText] del visor: indentado si es JSON válido y pequeño;
/// si no, texto plano (o modo binario) mediante [decodeText].
DecodedText decodeJson(Uint8List bytes) {
  if (looksBinary(bytes)) {
    return decodeText(bytes);
  }
  final String? pretty = formatJsonForDisplay(bytes);
  if (pretty == null) {
    return decodeText(bytes);
  }
  return DecodedText(
    text: pretty,
    binary: false,
    truncated: false,
    totalBytes: bytes.length,
    lineCount: pretty.split('\n').length,
  );
}
