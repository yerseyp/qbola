import 'dart:io';

/// Uso de datos de un archivo concreto.
final class DataUsageEntry {
  const DataUsageEntry({required this.label, required this.bytes});

  /// Etiqueta visible (p. ej. "Identidad").
  final String label;

  /// Tamaño en bytes.
  final int bytes;
}

/// Uso total de datos de la app y su desglose por archivo.
final class DataUsage {
  const DataUsage({required this.totalBytes, required this.entries});

  /// Suma de todos los archivos.
  final int totalBytes;

  /// Archivos encontrados, ordenados de mayor a menor.
  final List<DataUsageEntry> entries;
}

/// Recorre [directory] (recursivo) y suma los tamaños de sus archivos.
///
/// Un directorio inexistente se trata como vacío. Es `dart:io` puro (sin
/// Flutter) para poder ejecutarse con `dart test`.
Future<DataUsage> measureDataUsage(Directory directory) async {
  if (!await directory.exists()) {
    return const DataUsage(totalBytes: 0, entries: <DataUsageEntry>[]);
  }

  final List<DataUsageEntry> entries = <DataUsageEntry>[];
  await for (final FileSystemEntity entity in directory.list(
    recursive: true,
    followLinks: false,
  )) {
    if (entity is! File) {
      continue;
    }
    entries.add(
      DataUsageEntry(
        label: _labelFor(entity.path, directory.path),
        bytes: await entity.length(),
      ),
    );
  }
  entries.sort(
    (DataUsageEntry a, DataUsageEntry b) => b.bytes.compareTo(a.bytes),
  );

  final int total = entries.fold<int>(
    0,
    (int sum, DataUsageEntry entry) => sum + entry.bytes,
  );
  return DataUsage(totalBytes: total, entries: entries);
}

/// Suma el tamaño de los archivos bajo [directory] (recursivo), sin detalle.
///
/// Un directorio inexistente se trata como vacío. `dart:io` puro, para poder
/// ejecutarse con `dart test`.
Future<int> measureDirectoryBytes(Directory directory) async {
  if (!await directory.exists()) {
    return 0;
  }
  int total = 0;
  await for (final FileSystemEntity entity in directory.list(
    recursive: true,
    followLinks: false,
  )) {
    if (entity is File) {
      total += await entity.length();
    }
  }
  return total;
}

/// Borra **el contenido** de [directory] sin eliminar el directorio raíz.
///
/// Es tolerante: si un archivo no se puede borrar (p. ej. está en uso), se
/// continúa con el resto en lugar de abortar toda la limpieza.
Future<void> clearDirectoryContents(Directory directory) async {
  if (!await directory.exists()) {
    return;
  }
  await for (final FileSystemEntity entity in directory.list(
    followLinks: false,
  )) {
    try {
      await entity.delete(recursive: true);
    } on FileSystemException {
      // Se ignora: limpiar el resto es mejor que no limpiar nada.
    }
  }
}

/// Formatea un tamaño en bytes de forma legible (`512 B`, `1,5 KB`, `1,0 MB`).
String formatByteSize(int bytes) {
  if (bytes < 1024) {
    return '$bytes B';
  }
  final double kb = bytes / 1024;
  if (kb < 1024) {
    return '${_decimal(kb)} KB';
  }
  return '${_decimal(kb / 1024)} MB';
}

String _decimal(double value) =>
    value.toStringAsFixed(1).replaceAll('.', ',');

/// Etiqueta amigable para un archivo dentro del directorio de datos.
String _labelFor(String filePath, String rootPath) {
  String relative = filePath.startsWith(rootPath)
      ? filePath.substring(rootPath.length)
      : filePath;
  relative = relative.replaceAll(r'\', '/');
  while (relative.startsWith('/')) {
    relative = relative.substring(1);
  }
  const Map<String, String> known = <String, String>{
    'identity.vault': 'Identidad',
    'contacts.vault': 'Contactos',
    'settings.json': 'Ajustes',
  };
  return known[relative] ?? relative;
}
