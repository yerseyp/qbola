/// **FV6 · Visor interno de comprimidos (ZIP / RAR / 7Z).**
///
/// Regla del proyecto: un comprimido **no se «abre»**, se muestra su
/// **contenido** (árbol de ficheros) **sin descomprimir**. Esto es más seguro y
/// más rápido (no hay extracción ni escritura a disco) y no toca el protocolo,
/// el cifrado ni el almacenamiento: el visor recibe los bytes **ya
/// descifrados** (ver `docs/qbola-file-experience.md` §FV6).
///
/// Nativamente solo se puede leer **ZIP** (el paquete `archive` no trae
/// decodificador de RAR/7Z). Para esos, se avisa y se ofrece abrir con el
/// sistema.
library;

import 'package:flutter/material.dart';
import 'package:qbola/ui/components/file_type_visual.dart';
import 'package:qbola/ui/viewer/archive_reader.dart';
import 'package:qbola/ui/viewer/file_viewer.dart';
import 'package:qbola/ui/viewer/office_viewer_support.dart';

/// Visor interno de comprimidos: cubre la familia `archive`
/// (ZIP/RAR/7Z/TAR/GZ).
final class ArchiveViewer implements FileViewer {
  const ArchiveViewer();

  @override
  bool supports(FileVisual visual) => visual.family == FileVisualFamily.archive;

  @override
  Future<void> open(BuildContext context, FileViewerArgs args) async {
    if (args.bytes.length > kArchiveMaxSourceBytes) {
      await showOfficeFallback(
        context,
        message: 'El comprimido es demasiado grande para ver su contenido aquí.',
        args: args,
      );
      return;
    }

    final ArchiveListing? listing = parseArchive(args.bytes);
    if (!context.mounted) {
      return;
    }
    if (listing == null) {
      await showOfficeFallback(
        context,
        message: _unsupportedMessage(args.visual),
        args: args,
      );
      return;
    }

    await pushViewerPage(
      context,
      ArchivePage(
        name: args.name,
        listing: listing,
        sizeBytes: args.sizeBytes,
      ),
    );
  }
}

/// Mensaje según el formato. RAR/7Z son legibles por herramientas externas, pero
/// Qbolá todavía no los interpreta en la propia app.
String _unsupportedMessage(FileVisual visual) => switch (visual.glyph) {
  'RAR' ||
  '7Z' =>
    'Todavía no se puede leer el contenido de un archivo ${visual.glyph} '
        'dentro de Qbolá. Se puede abrir con otra aplicación.',
  _ => 'No se pudo interpretar este comprimido.',
};
