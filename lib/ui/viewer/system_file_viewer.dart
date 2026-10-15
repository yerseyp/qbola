import 'dart:io';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qbola/ui/components/file_type_visual.dart';
import 'package:qbola/ui/viewer/apk_viewer.dart';
import 'package:qbola/ui/viewer/archive_viewer.dart';
import 'package:qbola/ui/viewer/audio_viewer.dart';
import 'package:qbola/ui/viewer/code_viewer.dart';
import 'package:qbola/ui/viewer/docx_viewer.dart';
import 'package:qbola/ui/viewer/file_viewer.dart';
import 'package:qbola/ui/viewer/image_viewer.dart';
import 'package:qbola/ui/viewer/json_viewer.dart';
import 'package:qbola/ui/viewer/pdf_viewer.dart';
import 'package:qbola/ui/viewer/pptx_viewer.dart';
import 'package:qbola/ui/viewer/sheet_viewer.dart';
import 'package:qbola/ui/viewer/svg_viewer.dart';
import 'package:qbola/ui/viewer/text_viewer.dart';
import 'package:qbola/ui/viewer/video_viewer.dart';

/// Visor de **último recurso**: escribe el archivo descifrado en un temporal y
/// delega en el sistema (abrir con la app elegida, instalar un APK, etc.).
///
/// Es el comportamiento histórico de la burbuja de archivo, ahora encapsulado
/// como [FileViewer] para que los visores internos (FV2+) puedan sustituirlo
/// por formato sin tocar la mensajería.
final class SystemFileViewer implements FileViewer {
  const SystemFileViewer();

  @override
  bool supports(FileVisual visual) => true;

  @override
  Future<void> open(BuildContext context, FileViewerArgs args) async {
    final Directory dir = await getTemporaryDirectory();
    final String path = '${dir.path}/${_safeName(args.name)}';
    await File(path).writeAsBytes(args.bytes, flush: true);
    final OpenResult result = await OpenFilex.open(path, type: args.mimeType);
    if (result.type != ResultType.done && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('No se pudo abrir el archivo: ${result.message}'),
        ),
      );
    }
  }

  /// Nombre apto para el sistema de archivos (sin separadores ni comodines).
  static String _safeName(String name) {
    final String cleaned = name
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .trim();
    return cleaned.isEmpty ? 'qbola-adjunto' : cleaned;
  }
}

/// Construye el router de visores de Qbolá.
///
/// **FV2–FV7**: ya hay visores internos para **imagen, vídeo, audio, PDF, texto
/// (`TextViewer`/`JsonViewer`/`CodeViewer`), Office
/// (`DocxViewer`/`SheetViewer`/`PptxViewer`), comprimidos (`ArchiveViewer`),
/// APK (`ApkViewer`) y SVG (`SvgViewer`)**; el resto de formatos siguen cayendo
/// en [SystemFileViewer]. El orden importa: el primero que declare soportar el
/// tipo gana.
///
/// ```text
/// FV2 · ImageViewer, VideoViewer, AudioViewer   ✅
/// FV3 · PdfViewer                               ✅
/// FV4 · CodeViewer, JsonViewer, TextViewer      ✅ (búsqueda: FV4.4)
/// FV5 · DocxViewer, SheetViewer, PptxViewer     ✅ (DOCX/XLSX/CSV/PPTX)
/// FV6 · ArchiveViewer                           ✅ (ZIP; RAR/7Z avisan)
/// FV7 · ApkViewer, SvgViewer                    ✅ (APK: ficha + instalar; SVG: render)
/// FV9 · Siluetas v1.1
/// ```
FileViewerRouter buildQbolaFileViewers() => const FileViewerRouter(
  viewers: <FileViewer>[
    ImageViewer(),
    VideoViewer(),
    AudioViewer(),
    PdfViewer(),
    DocxViewer(),
    SheetViewer(),
    PptxViewer(),
    ArchiveViewer(),
    ApkViewer(),
    SvgViewer(),
    CodeViewer(),
    JsonViewer(),
    TextViewer(),
  ],
  fallback: SystemFileViewer(),
);
