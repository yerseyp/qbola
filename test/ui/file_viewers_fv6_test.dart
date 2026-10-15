import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/ui/components/file_type_visual.dart';
import 'package:qbola/ui/viewer/archive_reader.dart';
import 'package:qbola/ui/viewer/archive_viewer.dart';

/// Construye un ZIP en memoria a partir de `ruta → contenido`.
Uint8List _zip(Map<String, String> files) {
  final Archive archive = Archive();
  files.forEach((String path, String content) {
    archive.add(ArchiveFile.string(path, content));
  });
  return ZipEncoder().encodeBytes(archive);
}

FileVisual _visual(String mime, String name) =>
    resolveFileVisual(mimeType: mime, fileName: name);

void main() {
  group('parseArchive (FV6)', () {
    test('lista nombres y tamaños sin descomprimir', () {
      final ArchiveListing? listing = parseArchive(
        _zip(<String, String>{
          'README.md': 'hola',
          'lib/main.dart': 'void main() {}',
        }),
      );

      expect(listing, isNotNull);
      final Map<String, int> sizes = <String, int>{
        for (final ArchiveEntry e in listing!.entries) e.path: e.sizeBytes,
      };
      expect(sizes['README.md'], utf8.encode('hola').length);
      expect(sizes['lib/main.dart'], utf8.encode('void main() {}').length);
      expect(listing.totalEntries, 2);
      expect(listing.truncated, isFalse);
    });

    test('carpeta explícita (con barra final) se marca como directorio', () {
      final ArchiveListing? listing = parseArchive(
        _zip(<String, String>{'vacia/': '', 'nota.txt': 'x'}),
      );
      final ArchiveEntry folder = listing!.entries.firstWhere(
        (ArchiveEntry e) => e.path == 'vacia',
      );
      expect(folder.isDirectory, isTrue);
      expect(folder.sizeBytes, 0);
    });

    test('RAR/7Z/vacío no se interpretan (null)', () {
      expect(
        parseArchive(
          Uint8List.fromList(<int>[0x52, 0x61, 0x72, 0x21, 0x1A, 0x07, 0x00]),
        ),
        isNull,
      );
      expect(
        parseArchive(
          Uint8List.fromList(<int>[0x37, 0x7A, 0xBC, 0xAF, 0x27, 0x1C]),
        ),
        isNull,
      );
      expect(parseArchive(Uint8List(0)), isNull);
    });
  });

  group('buildArchiveRows (árbol de contenido)', () {
    test('carpetas primero, ordenadas, con profundidad', () {
      final ArchiveListing listing = parseArchive(
        _zip(<String, String>{
          'app.yaml': 'a',
          'lib/main.dart': 'b',
          'lib/ui/button.dart': 'c',
          'android/build.gradle': 'd',
        }),
      )!;

      final List<String> visible = buildArchiveRows(listing.entries)
          .map((ArchiveRow r) => '${r.depth}:${r.name}${r.isDirectory ? '/' : ''}')
          .toList();

      expect(visible, <String>[
        '0:android/',
        '1:build.gradle',
        '0:lib/',
        '1:ui/',
        '2:button.dart',
        '1:main.dart',
        '0:app.yaml',
      ]);
    });
  });

  group('ArchiveViewer.supports (FV6)', () {
    const ArchiveViewer viewer = ArchiveViewer();

    test('acepta la familia archive (ZIP/RAR/7Z/TAR/GZ)', () {
      expect(viewer.supports(_visual('application/zip', 'datos.zip')), isTrue);
      expect(viewer.supports(_visual('', 'datos.rar')), isTrue);
      expect(viewer.supports(_visual('', 'datos.7z')), isTrue);
      expect(viewer.supports(_visual('', 'datos.tar')), isTrue);
      expect(viewer.supports(_visual('', 'datos.gz')), isTrue);
    });

    test('rechaza otras familias', () {
      expect(viewer.supports(_visual('application/pdf', 'doc.pdf')), isFalse);
      expect(viewer.supports(_visual('text/plain', 'notas.txt')), isFalse);
      expect(viewer.supports(_visual('image/png', 'foto.png')), isFalse);
    });
  });

  testWidgets('ArchivePage muestra carpetas y archivos', (WidgetTester tester) async {
    final ArchiveListing listing = parseArchive(
      _zip(<String, String>{'lib/main.dart': 'x', 'README.md': 'y'}),
    )!;

    await tester.pumpWidget(
      MaterialApp(
        home: ArchivePage(
          name: 'proyecto-qbola.zip',
          listing: listing,
          sizeBytes: 48200,
        ),
      ),
    );

    expect(find.text('proyecto-qbola.zip'), findsOneWidget);
    expect(find.text('lib'), findsOneWidget);
    expect(find.text('main.dart'), findsOneWidget);
    expect(find.text('README.md'), findsOneWidget);
    expect(find.textContaining('sin descomprimir'), findsOneWidget);
  });
}
