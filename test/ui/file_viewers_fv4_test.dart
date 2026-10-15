import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/ui/components/file_type_visual.dart';
import 'package:qbola/ui/viewer/code_viewer.dart';
import 'package:qbola/ui/viewer/file_viewer.dart';
import 'package:qbola/ui/viewer/json_viewer.dart';
import 'package:qbola/ui/viewer/system_file_viewer.dart';
import 'package:qbola/ui/viewer/text_reader.dart';
import 'package:qbola/ui/viewer/text_viewer.dart';

FileVisual _visual(String mime, String name) =>
    resolveFileVisual(mimeType: mime, fileName: name);

Uint8List _bytes(String s) => Uint8List.fromList(utf8.encode(s));

FileViewerArgs _args(String mime, String name, String content) => FileViewerArgs(
  name: name,
  mimeType: mime,
  sizeBytes: content.length,
  visual: _visual(mime, name),
  bytes: _bytes(content),
);

void main() {
  // --- §16 · Enrutado y clasificación ---------------------------------------

  group('clasificación de código (FV4.0)', () {
    test('las extensiones de código usan la familia code', () {
      for (final String name in <String>[
        'main.dart',
        'app.py',
        'index.js',
        'styles.css',
        'query.sql',
        'conf.yaml',
      ]) {
        expect(
          _visual('application/octet-stream', name).family,
          FileVisualFamily.code,
          reason: name,
        );
      }
    });

    test('código con MIME text/* no se confunde con texto plano', () {
      expect(_visual('text/plain', 'script.py').family, FileVisualFamily.code);
      expect(_visual('text/x-dart', 'lib.dart').family, FileVisualFamily.code);
    });

    test('JSON sigue en familia text con glifo JSON', () {
      final FileVisual v = _visual('application/json', 'config.json');
      expect(v.family, FileVisualFamily.text);
      expect(v.glyph, 'JSON');
    });

    test('CSV mantiene el color de hoja de cálculo (familia office, FV5)', () {
      expect(_visual('', 'datos.csv').accent, QbolaFilePalette.excel);
      expect(_visual('', 'datos.csv').family, FileVisualFamily.office);
    });
  });

  group('soporte por visor (FV4.1–FV4.3)', () {
    const TextViewer text = TextViewer();
    const JsonViewer json = JsonViewer();
    const CodeViewer code = CodeViewer();

    test('TextViewer cubre text sin JSON, ni código', () {
      expect(text.supports(_visual('text/plain', 'notas.txt')), isTrue);
      expect(text.supports(_visual('', 'app.log')), isTrue);
      expect(text.supports(_visual('', 'README.md')), isTrue);
      expect(text.supports(_visual('application/json', 'a.json')), isFalse);
      expect(text.supports(_visual('', 'main.dart')), isFalse);
    });

    test('JsonViewer solo cubre JSON', () {
      expect(json.supports(_visual('application/json', 'a.json')), isTrue);
      expect(json.supports(_visual('text/plain', 'a.txt')), isFalse);
      expect(json.supports(_visual('', 'a.dart')), isFalse);
    });

    test('CodeViewer solo cubre código', () {
      expect(code.supports(_visual('', 'main.dart')), isTrue);
      expect(code.supports(_visual('text/plain', 'a.py')), isTrue);
      expect(code.supports(_visual('text/plain', 'a.txt')), isFalse);
      expect(code.supports(_visual('application/json', 'a.json')), isFalse);
    });

    test('languageLabelFor mapea extensiones conocidas', () {
      expect(languageLabelFor('main.dart'), 'Dart');
      expect(languageLabelFor('a.py'), 'Python');
      expect(languageLabelFor('sin_extension'), isNull);
    });
  });

  group('registro en el router (FV4)', () {
    final router = buildQbolaFileViewers();

    test('texto, JSON y código tienen visor interno (CSV lo toma FV5)', () {
      expect(router.hasInternalViewer(_visual('text/plain', 'a.txt')), isTrue);
      expect(
        router.hasInternalViewer(_visual('application/json', 'a.json')),
        isTrue,
      );
      expect(router.hasInternalViewer(_visual('', 'a.dart')), isTrue);
      // CSV ya tiene visor interno desde FV5 (SheetViewer).
      expect(router.hasInternalViewer(_visual('', 'a.csv')), isTrue);
    });
  });

  // --- §16 · Decodificación y límites ---------------------------------------

  group('decodeText (FV4.1)', () {
    test('UTF-8 normal: cuenta de líneas y sin truncar', () {
      final DecodedText d = decodeText(_bytes('hola\nmundo'));
      expect(d.text, 'hola\nmundo');
      expect(d.binary, isFalse);
      expect(d.truncated, isFalse);
      expect(d.lineCount, 2);
    });

    test('descarta el BOM inicial', () {
      final Uint8List withBom = Uint8List.fromList(<int>[
        0xEF, 0xBB, 0xBF,
        ...utf8.encode('contenido'),
      ]);
      expect(decodeText(withBom).text, 'contenido');
    });

    test('UTF-8 malformado no rompe (allowMalformed)', () {
      final DecodedText d = decodeText(
        Uint8List.fromList(<int>[0x41, 0xFF, 0xFE, 0x42]),
      );
      expect(d.binary, isFalse);
      expect(d.text.contains('A'), isTrue);
    });

    test('detecta binario por NUL', () {
      final DecodedText d = decodeText(
        Uint8List.fromList(<int>[0x41, 0x00, 0x42]),
      );
      expect(d.binary, isTrue);
      expect(d.note, isNotNull);
    });

    test('> 1 MiB → vista parcial', () {
      final DecodedText d = decodeText(_bytes('a' * (kTextFullRenderMaxBytes + 10)));
      expect(d.truncated, isTrue);
      expect(d.note, isNotNull);
    });

    test('demasiadas líneas → vista parcial con tope de líneas', () {
      final String many = List<String>.generate(
        kTextPartialMaxLines + 500,
        (int _) => 'x',
      ).join('\n');
      final DecodedText d = decodeText(_bytes(many));
      expect(d.truncated, isTrue);
      expect(d.lineCount, kTextPartialMaxLines);
    });
  });

  // --- §16 · JSON ------------------------------------------------------------

  group('JSON (FV4.2)', () {
    test('JSON válido y pequeño se indenta', () {
      final String? pretty = formatJsonForDisplay(_bytes('{"a":1,"b":2}'));
      expect(pretty, isNotNull);
      expect(pretty!.contains('\n'), isTrue);
    });

    test('JSON inválido devuelve null (se muestra como texto)', () {
      expect(formatJsonForDisplay(_bytes('{no soy json}')), isNull);
    });

    test('JSON válido pero grande no se indenta', () {
      final String big =
          '[${List<String>.generate(50000, (int i) => i.toString()).join(',')}]';
      expect(big.length, greaterThan(kJsonPrettyMaxBytes));
      expect(formatJsonForDisplay(_bytes(big)), isNull);
    });

    test('decodeJson cae a texto cuando es inválido', () {
      final DecodedText d = decodeJson(_bytes('{roto}'));
      expect(d.binary, isFalse);
      expect(d.text, '{roto}');
    });
  });

  // --- §16 · UI --------------------------------------------------------------

  group('TextReaderPage (FV4.1)', () {
    testWidgets('muestra números de línea', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: TextReaderPage(
            name: 'notas.txt',
            decoded: decodeText(_bytes('alpha\nbeta\ngamma')),
          ),
        ),
      );
      await tester.pump();
      expect(find.text('1'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
      expect(find.text('3'), findsOneWidget);
    });

    testWidgets('el wrap inicial se propaga a las líneas', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: TextReaderPage(
            key: const ValueKey<String>('code'),
            name: 'main.dart',
            decoded: decodeText(_bytes('hola')),
            initialWrap: false,
          ),
        ),
      );
      await tester.pump();
      expect(tester.widget<Text>(find.text('hola')).softWrap, isFalse);

      await tester.pumpWidget(
        MaterialApp(
          home: TextReaderPage(
            key: const ValueKey<String>('text'),
            name: 'notas.txt',
            decoded: decodeText(_bytes('hola')),
            initialWrap: true,
          ),
        ),
      );
      await tester.pump();
      expect(tester.widget<Text>(find.text('hola')).softWrap, isTrue);
    });

    testWidgets('modo binario ofrece abrir con el sistema', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: TextReaderPage(
            name: 'dump.bin',
            decoded: decodeText(Uint8List.fromList(<int>[0x00, 0x01, 0x02])),
            onOpenWithSystem: () {},
          ),
        ),
      );
      await tester.pump();
      expect(find.textContaining('no parece texto legible'), findsOneWidget);
      expect(find.text('Abrir con el sistema'), findsOneWidget);
    });
  });

  testWidgets('CodeViewer abre con etiqueta de lenguaje', (tester) async {
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (BuildContext c) {
            ctx = c;
            return const SizedBox();
          },
        ),
      ),
    );

    // No se espera el future: `open` resuelve al **cerrar** la ruta.
    unawaited(const CodeViewer().open(ctx, _args('', 'main.dart', 'void main() {}')));
    await tester.pumpAndSettle();

    expect(find.text('main.dart'), findsOneWidget);
    expect(find.textContaining('Dart'), findsWidgets);
  });
}
