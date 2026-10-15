/// **FV5.3 · Visor interno de PPTX.**
///
/// Envoltorio fino: comprueba el tamaño, interpreta la presentación **fuera del
/// hilo de UI** (isolate) y abre [PptxPage]. Como el resto de la familia FV, no
/// conoce claves ni habla con el relay/Supabase (ver
/// `docs/fv5-office-viewers.md`).
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:qbola/ui/components/file_type_visual.dart';
import 'package:qbola/ui/viewer/file_viewer.dart';
import 'package:qbola/ui/viewer/office_viewer_support.dart';
import 'package:qbola/ui/viewer/pptx_reader.dart';
import 'package:qbola/ui/viewer/viewer_temp_file.dart';
import 'package:share_plus/share_plus.dart';

/// Visor interno de presentaciones (`.pptx`; `.ppt`/`.odp` caen al sistema).
final class PptxViewer implements FileViewer {
  const PptxViewer();

  @override
  bool supports(FileVisual visual) =>
      visual.family == FileVisualFamily.office &&
      (visual.glyph == 'PPTX' || visual.glyph == 'PPT');

  @override
  Future<void> open(BuildContext context, FileViewerArgs args) async {
    if (args.bytes.length > kOfficeMaxSourceBytes) {
      await showOfficeFallback(
        context,
        message: 'La presentación es demasiado grande para previsualizarla aquí.',
        args: args,
      );
      return;
    }

    final PptxDeck? deck = await compute<PptxParseRequest, PptxDeck?>(
      parsePptxRequest,
      PptxParseRequest(bytes: args.bytes),
    );
    if (!context.mounted) {
      return;
    }
    if (deck == null || deck.slides.isEmpty) {
      await showOfficeFallback(
        context,
        message: 'No se pudo interpretar esta presentación.',
        args: args,
      );
      return;
    }

    await pushViewerPage(
      context,
      PptxPage(
        name: args.name,
        deck: deck,
        sizeBytes: args.sizeBytes,
        onShare: () => _share(args),
      ),
    );
  }

  Future<void> _share(FileViewerArgs args) async {
    final String path = (await writeViewerTempFile(
      name: args.name,
      bytes: args.bytes,
    )).path;
    await SharePlus.instance.share(
      ShareParams(files: <XFile>[XFile(path, mimeType: args.mimeType)]),
    );
  }
}
