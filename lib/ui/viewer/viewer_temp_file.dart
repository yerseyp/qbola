import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

/// Escribe [bytes] en un fichero temporal del visor y devuelve el fichero.
///
/// El archivo se ha **descifrado en memoria**; este temporal es solo el puente
/// hacia reproductores de plataforma (vídeo/audio) o hacia la hoja de compartir.
/// El llamador es dueño del fichero y debe borrarlo al terminar (`dispose`).
Future<File> writeViewerTempFile({
  required String name,
  required Uint8List bytes,
}) async {
  final Directory dir = await getTemporaryDirectory();
  final File file = File('${dir.path}/${safeViewerFileName(name)}');
  await file.writeAsBytes(bytes, flush: true);
  return file;
}

/// Nombre apto para el sistema de archivos (sin separadores ni comodines).
String safeViewerFileName(String name) {
  final String cleaned = name
      .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
      .trim();
  return cleaned.isEmpty ? 'qbola-adjunto' : cleaned;
}
