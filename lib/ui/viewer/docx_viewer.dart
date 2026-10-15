/// **FV5.1 · Visor interno de DOCX.**
///
/// Envoltorio fino: comprueba el tamaño, interpreta el documento **fuera del
/// hilo de UI** (isolate) y abre [DocxReaderPage]. Como el resto de la familia
/// FV, no conoce claves ni habla con el relay/Supabase (ver
/// `docs/fv5-office-viewers.md`).
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:qbola/ui/components/file_type_visual.dart';
import 'package:qbola/ui/viewer/docx_reader.dart';
import 'package:qbola/ui/viewer/file_viewer.dart';
import 'package:qbola/ui/viewer/office_viewer_support.dart';

/// Visor interno de documentos Word (`.docx`).
///
/// Cubre el glifo `DOCX`/`DOC` de la familia `office`. `.odt` comparte glifo y
/// llegará aquí, pero el parser lo rechazará (no es OOXML de Word) y se delegará
/// en el sistema.
final class DocxViewer implements FileViewer {
  const DocxViewer();

  @override
  bool supports(FileVisual visual) =>
      visual.family == FileVisualFamily.office &&
      (visual.glyph == 'DOCX' || visual.glyph == 'DOC');

  @override
  Future<void> open(BuildContext context, FileViewerArgs args) async {
    if (args.bytes.length > kOfficeMaxSourceBytes) {
      await showOfficeFallback(
        context,
        message: 'El documento es demasiado grande para previsualizarlo aquí.',
        args: args,
      );
      return;
    }

    final DocxDocument? document =
        await compute<Uint8List, DocxDocument?>(parseDocx, args.bytes);
    if (!context.mounted) {
      return;
    }
    if (document == null || document.blocks.isEmpty) {
      await showOfficeFallback(
        context,
        message: 'No se pudo interpretar este documento.',
        args: args,
      );
      return;
    }

    await pushViewerPage(
      context,
      DocxReaderPage(
        name: args.name,
        document: document,
        sizeBytes: args.sizeBytes,
      ),
    );
  }
}
