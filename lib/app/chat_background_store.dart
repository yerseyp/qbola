import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

/// Subcarpeta del directorio de datos donde viven las fotos de fondo elegidas.
const String kChatBackgroundDirectoryName = 'backgrounds';

/// Guarda la foto elegida como fondo y devuelve su ruta absoluta.
///
/// Cada guardado usa un nombre nuevo (marca de tiempo) para que la caché de
/// imágenes de Flutter no muestre la foto anterior. La foto queda en el
/// almacenamiento privado de la app, pero **sin cifrar** (igual que los
/// ajustes); ver `docs/qbola-1-0-ui-ux.md` §4.
Future<String> saveChatBackgroundImage(Uint8List bytes) async {
  final Directory directory = await _chatBackgroundDirectory();
  final String fileName = 'bg_${DateTime.now().millisecondsSinceEpoch}.img';
  final String path = '${directory.path}${Platform.pathSeparator}$fileName';
  await File(path).writeAsBytes(bytes, flush: true);
  return path;
}

/// Borra una foto de fondo si existe. Ignora rutas vacías.
Future<void> deleteChatBackgroundImage(String path) async {
  if (path.isEmpty) {
    return;
  }
  final File file = File(path);
  if (await file.exists()) {
    await file.delete();
  }
}

Future<Directory> _chatBackgroundDirectory() async {
  final Directory base = await getApplicationDocumentsDirectory();
  final Directory directory = Directory(
    '${base.path}${Platform.pathSeparator}$kChatBackgroundDirectoryName',
  );
  await directory.create(recursive: true);
  return directory;
}
