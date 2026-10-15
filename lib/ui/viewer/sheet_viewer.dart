/// **FV5.2 · Visor interno de XLSX y CSV.**
///
/// Envoltorio fino: comprueba el tamaño, interpreta la hoja **fuera del hilo de
/// UI** (isolate) y abre [SheetPage]. Como el resto de la familia FV, no conoce
/// claves ni habla con el relay/Supabase (ver `docs/fv5-office-viewers.md`).
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:qbola/ui/components/file_type_visual.dart';
import 'package:qbola/ui/viewer/file_viewer.dart';
import 'package:qbola/ui/viewer/office_viewer_support.dart';
import 'package:qbola/ui/viewer/sheet_reader.dart';
import 'package:qbola/ui/viewer/viewer_temp_file.dart';
import 'package:share_plus/share_plus.dart';

/// Visor interno de hojas de cálculo (`.xlsx`, `.csv`; `.ods` cae al sistema).
final class SheetViewer implements FileViewer {
  const SheetViewer();

  @override
  bool supports(FileVisual visual) =>
      visual.family == FileVisualFamily.office &&
      (visual.glyph == 'XLSX' ||
          visual.glyph == 'XLS' ||
          visual.glyph == 'CSV' ||
          visual.glyph == 'ODS');

  @override
  Future<void> open(BuildContext context, FileViewerArgs args) async {
    if (args.bytes.length > kOfficeMaxSourceBytes) {
      await showOfficeFallback(
        context,
        message: 'La hoja es demasiado grande para previsualizarla aquí.',
        args: args,
      );
      return;
    }

    final SheetWorkbook? workbook = await compute<SheetParseRequest, SheetWorkbook?>(
      parseWorkbookRequest,
      SheetParseRequest(bytes: args.bytes, fileName: args.name),
    );
    if (!context.mounted) {
      return;
    }
    if (workbook == null || workbook.sheets.isEmpty) {
      await showOfficeFallback(
        context,
        message: 'No se pudo interpretar esta hoja de cálculo.',
        args: args,
      );
      return;
    }

    await pushViewerPage(
      context,
      SheetPage(
        name: args.name,
        workbook: workbook,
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
