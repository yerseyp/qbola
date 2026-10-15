/// **FV6 · Lector de comprimidos (solo lectura, sin descomprimir).**
///
/// Un comprimido no se «abre»: se muestra su **contenido** (árbol de ficheros y
/// carpetas) leyendo solo la **tabla de contenidos**, sin extraer nada a disco.
/// Eso es más seguro y más rápido (no hay descompresión ni escritura).
///
/// Formato soportado nativamente: **ZIP**, que el paquete `archive` cubre y cuya
/// tabla de contenidos expone nombres y tamaños **sin descomprimir**. **RAR** y
/// **7Z** no tienen decodificador puro en Dart, así que [parseArchive] devuelve
/// `null` y el visor lo comunica (ver `docs/qbola-file-experience.md` §FV6).
///
/// El parser es **puro** (sin `BuildContext`) y acotado por límites de memoria.
library;

import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';
import 'package:qbola/ui/viewer/office_viewer_support.dart' show formatOfficeBytes;

/// Tope de entradas listadas (protección ante archivos con miles de ficheros).
const int kArchiveMaxEntries = 5000;

/// Tope de origen: por encima se delega en el sistema (ver `ArchiveViewer`).
///
/// A diferencia de FV5, el listado se hace en el **hilo de UI**: solo se lee la
/// tabla de contenidos (barata) y así se evita **duplicar** en un isolate un
/// búfer que puede ser grande (prioridad del proyecto: memoria/datos).
const int kArchiveMaxSourceBytes = 64 * 1024 * 1024; // 64 MiB

// --- Modelo ------------------------------------------------------------------

/// Entrada (fichero o carpeta) dentro de un comprimido.
final class ArchiveEntry {
  const ArchiveEntry({
    required this.path,
    required this.isDirectory,
    required this.sizeBytes,
  });

  /// Ruta relativa dentro del comprimido (sin barra inicial ni final).
  final String path;

  /// `true` si la entrada es una carpeta.
  final bool isDirectory;

  /// Tamaño **sin comprimir** en bytes (`0` en carpetas).
  final int sizeBytes;
}

/// Listado ya interpretado y acotado de un comprimido.
final class ArchiveListing {
  const ArchiveListing({
    required this.entries,
    required this.totalEntries,
    required this.truncated,
  });

  /// Entradas en orden de aparición (el árbol se arma en la vista).
  final List<ArchiveEntry> entries;

  /// Total de entradas del comprimido (puede superar `entries.length`).
  final int totalEntries;

  /// `true` si se recortó el listado por [kArchiveMaxEntries].
  final bool truncated;
}

// --- Parseo ------------------------------------------------------------------

/// Interpreta el **contenido** de un comprimido sin descomprimir sus ficheros.
///
/// Devuelve `null` si el formato no se reconoce (p. ej. RAR/7Z) o está corrupto.
ArchiveListing? parseArchive(Uint8List bytes) {
  final Archive? archive = _decode(bytes);
  if (archive == null || archive.files.isEmpty) {
    return null;
  }
  final int total = archive.files.length;
  final List<ArchiveEntry> entries = <ArchiveEntry>[];
  for (final ArchiveFile file in archive.files) {
    if (entries.length >= kArchiveMaxEntries) {
      break;
    }
    final String path = _normalize(file.name);
    if (path.isEmpty) {
      continue;
    }
    entries.add(
      ArchiveEntry(
        path: path,
        isDirectory: file.isDirectory,
        sizeBytes: file.isDirectory ? 0 : file.size,
      ),
    );
  }
  if (entries.isEmpty) {
    return null;
  }
  return ArchiveListing(
    entries: entries,
    totalEntries: total,
    truncated: total > entries.length,
  );
}

/// Decodifica por **firma** (magia), no por extensión: es más fiable.
Archive? _decode(Uint8List bytes) {
  try {
    if (_looksLikeZip(bytes)) {
      return ZipDecoder().decodeBytes(bytes);
    }
  } catch (_) {
    return null;
  }
  return null;
}

/// Firma ZIP: `PK` (`0x50 0x4B`).
bool _looksLikeZip(Uint8List bytes) =>
    bytes.length >= 4 && bytes[0] == 0x50 && bytes[1] == 0x4B;

/// Normaliza la ruta de una entrada: separadores `/`, sin `.`/`/` sobrantes.
String _normalize(String raw) {
  final List<String> parts = raw
      .replaceAll('\\', '/')
      .split('/')
      .where((String p) => p.isNotEmpty && p != '.')
      .toList();
  return parts.join('/');
}

// --- Árbol de presentación ---------------------------------------------------

/// Fila del árbol de contenido (con su profundidad) para la vista.
final class ArchiveRow {
  const ArchiveRow({
    required this.depth,
    required this.name,
    required this.isDirectory,
    required this.sizeBytes,
  });

  final int depth;
  final String name;
  final bool isDirectory;
  final int sizeBytes;
}

/// Convierte las entradas en un **árbol plano** (carpetas primero, ordenadas).
///
/// Las carpetas que el ZIP no declara explícitamente se deducen de las rutas.
List<ArchiveRow> buildArchiveRows(List<ArchiveEntry> entries) {
  final _Node root = _Node('');
  for (final ArchiveEntry entry in entries) {
    final List<String> parts = entry.path
        .split('/')
        .where((String p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) {
      continue;
    }
    _Node node = root;
    for (final String part in parts) {
      node = node.children.putIfAbsent(part, () => _Node(part));
    }
    if (entry.isDirectory) {
      node.explicitDirectory = true;
    } else {
      node.sizeBytes = entry.sizeBytes;
    }
  }
  final List<ArchiveRow> rows = <ArchiveRow>[];
  _flatten(root, 0, rows);
  return rows;
}

void _flatten(_Node node, int depth, List<ArchiveRow> out) {
  if (out.length >= kArchiveMaxEntries) {
    return;
  }
  final List<_Node> children = node.children.values.toList()
    ..sort((_Node a, _Node b) {
      if (a.isDirectory != b.isDirectory) {
        return a.isDirectory ? -1 : 1;
      }
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
  for (final _Node child in children) {
    if (out.length >= kArchiveMaxEntries) {
      return;
    }
    out.add(
      ArchiveRow(
        depth: depth,
        name: child.name,
        isDirectory: child.isDirectory,
        sizeBytes: child.isDirectory ? 0 : child.sizeBytes,
      ),
    );
    if (child.isDirectory) {
      _flatten(child, depth + 1, out);
    }
  }
}

final class _Node {
  _Node(this.name);

  final String name;

  /// `true` si el comprimido traía una entrada de carpeta con este nombre.
  bool explicitDirectory = false;

  int sizeBytes = 0;

  final Map<String, _Node> children = <String, _Node>{};

  bool get isDirectory => children.isNotEmpty || explicitDirectory;
}

// --- Vista -------------------------------------------------------------------

/// Página con el **contenido** del comprimido (árbol, sin descomprimir).
class ArchivePage extends StatelessWidget {
  const ArchivePage({
    super.key,
    required this.name,
    required this.listing,
    required this.sizeBytes,
  });

  final String name;
  final ArchiveListing listing;
  final int sizeBytes;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final List<ArchiveRow> rows = buildArchiveRows(listing.entries);
    final int folders = rows.where((ArchiveRow r) => r.isDirectory).length;

    return Scaffold(
      appBar: AppBar(
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: Column(
        children: <Widget>[
          _band(
            theme,
            '${rows.length - folders} archivo(s) · $folders carpeta(s) · '
            '${formatOfficeBytes(sizeBytes)} · sin descomprimir',
          ),
          if (listing.truncated)
            _band(
              theme,
              'Se muestran las primeras ${listing.entries.length} entradas '
              'de ${listing.totalEntries}.',
            ),
          Expanded(
            child: rows.isEmpty
                ? Center(
                    child: Text(
                      'El comprimido no contiene archivos legibles.',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.symmetric(
                      vertical: QbolaSpacing.xs,
                    ),
                    itemCount: rows.length,
                    itemBuilder: (BuildContext context, int index) =>
                        _ArchiveRowTile(row: rows[index], theme: theme),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _band(ThemeData theme, String text) => Container(
    width: double.infinity,
    color: theme.colorScheme.surfaceContainerHighest,
    padding: const EdgeInsets.symmetric(
      horizontal: QbolaSpacing.lg,
      vertical: QbolaSpacing.sm,
    ),
    child: Row(
      children: <Widget>[
        Icon(
          Icons.info_outline,
          size: 16,
          color: theme.colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: QbolaSpacing.xs),
        Expanded(
          child: Text(
            text,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    ),
  );
}

class _ArchiveRowTile extends StatelessWidget {
  const _ArchiveRowTile({required this.row, required this.theme});

  final ArchiveRow row;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = theme.colorScheme;
    return SizedBox(
      height: 44,
      child: Padding(
        padding: EdgeInsets.only(
          left: QbolaSpacing.lg + row.depth * 16,
          right: QbolaSpacing.lg,
        ),
        child: Row(
          children: <Widget>[
            Icon(
              row.isDirectory ? Icons.folder_rounded : Icons.description_outlined,
              size: 20,
              color: row.isDirectory ? scheme.primary : scheme.onSurfaceVariant,
            ),
            const SizedBox(width: QbolaSpacing.sm),
            Expanded(
              child: Text(
                row.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium,
              ),
            ),
            if (!row.isDirectory)
              Text(
                formatOfficeBytes(row.sizeBytes),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    );
  }
}
