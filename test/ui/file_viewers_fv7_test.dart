import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/ui/components/file_type_visual.dart';
import 'package:qbola/ui/viewer/apk_viewer.dart';
import 'package:qbola/ui/viewer/svg_viewer.dart';

FileVisual _visual(String mime, String name) =>
    resolveFileVisual(mimeType: mime, fileName: name);

const String _svg =
    '<svg xmlns="http://www.w3.org/2000/svg" width="10" height="10">'
    '<rect width="10" height="10" fill="#FF0000"/></svg>';

void main() {
  group('file_type_visual · SVG (FV7)', () {
    test('SVG se clasifica como imagen con sello (no lienzo)', () {
      final FileVisual byMime = _visual('image/svg+xml', 'logo.svg');
      expect(byMime.family, FileVisualFamily.image);
      expect(byMime.glyph, 'SVG');
      expect(byMime.lane, FileVisualLane.seal);

      // Sin MIME, la extensión decide.
      expect(_visual('', 'logo.svg').glyph, 'SVG');
    });
  });

  group('ApkViewer.supports (FV7)', () {
    const ApkViewer viewer = ApkViewer();

    test('acepta APK', () {
      expect(
        viewer.supports(
          _visual('application/vnd.android.package-archive', 'qbola.apk'),
        ),
        isTrue,
      );
      expect(viewer.supports(_visual('', 'qbola.apk')), isTrue);
    });

    test('rechaza otras familias', () {
      expect(viewer.supports(_visual('image/svg+xml', 'logo.svg')), isFalse);
      expect(viewer.supports(_visual('application/pdf', 'doc.pdf')), isFalse);
    });
  });

  group('SvgViewer.supports (FV7)', () {
    const SvgViewer viewer = SvgViewer();

    test('acepta SVG por MIME y por extensión', () {
      expect(viewer.supports(_visual('image/svg+xml', 'logo.svg')), isTrue);
      expect(viewer.supports(_visual('', 'logo.svg')), isTrue);
    });

    test('rechaza otras familias', () {
      expect(viewer.supports(_visual('image/png', 'foto.png')), isFalse);
      expect(viewer.supports(_visual('', 'qbola.apk')), isFalse);
    });
  });

  testWidgets('ApkPage muestra la ficha y la acción Instalar', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: ApkPage(
          name: 'qbola-update-arm64.apk',
          sizeBytes: 49800000,
          bytes: Uint8List.fromList(<int>[1, 2, 3]),
        ),
      ),
    );

    expect(find.text('qbola-update-arm64.apk'), findsWidgets);
    expect(find.text('Instalar'), findsOneWidget);
    expect(find.textContaining('Aplicación Android'), findsOneWidget);
  });

  testWidgets('SvgPage renderiza el SVG con su banda de información', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: SvgPage(
          name: 'logo.svg',
          sizeBytes: 2048,
          bytes: Uint8List.fromList(utf8.encode(_svg)),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('logo.svg'), findsOneWidget);
    expect(find.textContaining('Imagen vectorial (SVG)'), findsOneWidget);
  });
}
