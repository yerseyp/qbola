import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:qbola/infra/storage/data_usage.dart';
import 'package:qbola/infra/storage/local_blob_store.dart'
    show kBlobStoreDirectoryName;
import 'package:qbola/infra/storage/local_store.dart' show kLocalStoreFileName;
import 'package:qbola/infra/storage/settings_store.dart';

export 'package:qbola/infra/storage/data_usage.dart';

/// Mide el uso de datos de la app, resolviendo el directorio de datos (DTO-12).
///
/// La resolución del directorio vive en la capa de app (como el resto de usos de
/// `path_provider`); [measureDataUsage] queda puro y testeable.
Future<DataUsage> measureAppDataUsage() async =>
    measureDataUsage(await getApplicationDocumentsDirectory());

/// Mide la caché de la app (directorio temporal de la plataforma).
Future<int> measureAppCacheBytes() async =>
    measureDirectoryBytes(await getTemporaryDirectory());

/// Mide el contenido multimedia: los blobs cifrados de los mensajes.
Future<int> measureAppMediaBytes() async {
  final Directory base = await getApplicationDocumentsDirectory();
  return measureDirectoryBytes(
    Directory('${base.path}${Platform.pathSeparator}$kBlobStoreDirectoryName'),
  );
}

/// Borra la caché y devuelve cuántos bytes se liberaron realmente.
Future<int> clearAppCache() async {
  final Directory directory = await getTemporaryDirectory();
  final int before = await measureDirectoryBytes(directory);
  await clearDirectoryContents(directory);
  final int after = await measureDirectoryBytes(directory);
  return before - after;
}

/// Estado de un almacén de la app en disco.
final class StorageItem {
  const StorageItem({
    required this.label,
    required this.fileName,
    required this.exists,
    required this.bytes,
    required this.encrypted,
  });

  /// Nombre visible (p. ej. "Identidad").
  final String label;

  /// Ruta relativa dentro del directorio de datos.
  final String fileName;

  /// Si ya existe en disco.
  final bool exists;

  /// Tamaño en bytes.
  final int bytes;

  /// Si su contenido está **cifrado** en reposo.
  final bool encrypted;
}

/// Describe los almacenes de la app: existencia, tamaño y cifrado.
///
/// Es la fuente del panel **Seguridad → Almacenamiento seguro**. Los nombres de
/// archivo se toman de cada almacén para no duplicar la ruta.
Future<List<StorageItem>> describeAppStorage() async {
  final Directory base = await getApplicationDocumentsDirectory();

  Future<StorageItem> describe(
    String fileName,
    String label, {
    required bool encrypted,
    bool isDirectory = false,
  }) async {
    final String path = '${base.path}${Platform.pathSeparator}$fileName';
    if (isDirectory) {
      final Directory directory = Directory(path);
      return StorageItem(
        label: label,
        fileName: fileName,
        exists: await directory.exists(),
        bytes: await measureDirectoryBytes(directory),
        encrypted: encrypted,
      );
    }
    final File file = File(path);
    final bool exists = await file.exists();
    return StorageItem(
      label: label,
      fileName: fileName,
      exists: exists,
      bytes: exists ? await file.length() : 0,
      encrypted: encrypted,
    );
  }

  return <StorageItem>[
    await describe('identity.vault', 'Identidad', encrypted: true),
    await describe('contacts.vault', 'Contactos', encrypted: true),
    await describe(kLocalStoreFileName, 'Mensajes', encrypted: true),
    await describe(
      kBlobStoreDirectoryName,
      'Multimedia',
      encrypted: true,
      isDirectory: true,
    ),
    // Los ajustes no contienen datos sensibles: se guardan en claro.
    await describe(SettingsStore.fileName, 'Ajustes', encrypted: false),
  ];
}
