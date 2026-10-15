import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/ui/viewer/docx_reader.dart';

/// Construye un `.docx` mínimo (ZIP con `word/document.xml`) para los tests.
Uint8List _buildDocx(
  String documentXml, {
  Map<String, List<int>> extra = const <String, List<int>>{},
}) {
  final Archive archive = Archive()
    ..add(ArchiveFile.string('word/document.xml', documentXml));
  extra.forEach((String path, List<int> data) {
    archive.add(ArchiveFile.bytes(path, data));
  });
  return ZipEncoder().encodeBytes(archive);
}

String _doc(String body) =>
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<w:document '
    'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main" '
    'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
    'xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main">'
    '<w:body>$body</w:body></w:document>';

void main() {
  group('parseDocx · estructura', () {
    test('encabezado, párrafo con formato, lista y tabla', () {
      final Uint8List bytes = _buildDocx(
        _doc(
          '<w:p><w:pPr><w:pStyle w:val="Heading1"/></w:pPr>'
          '<w:r><w:t>Titulo</w:t></w:r></w:p>'
          '<w:p><w:r><w:rPr><w:b/></w:rPr><w:t>Negrita</w:t></w:r>'
          '<w:r><w:t> normal</w:t></w:r></w:p>'
          '<w:p><w:pPr><w:numPr><w:ilvl w:val="0"/><w:numId w:val="1"/>'
          '</w:numPr></w:pPr><w:r><w:t>Elemento</w:t></w:r></w:p>'
          '<w:tbl><w:tr><w:tc><w:p><w:r><w:t>A</w:t></w:r></w:p></w:tc>'
          '<w:tc><w:p><w:r><w:t>B</w:t></w:r></w:p></w:tc></w:tr></w:tbl>',
        ),
      );

      final DocxDocument? document = parseDocx(bytes);
      expect(document, isNotNull);
      final List<DocxBlock> blocks = document!.blocks;

      expect(blocks[0], isA<DocxHeading>());
      expect((blocks[0] as DocxHeading).level, 1);
      expect((blocks[0] as DocxHeading).text, 'Titulo');

      final DocxParagraph paragraph = blocks[1] as DocxParagraph;
      expect(paragraph.runs.length, 2);
      expect(paragraph.runs[0].text, 'Negrita');
      expect(paragraph.runs[0].bold, isTrue);
      expect(paragraph.runs[1].text, ' normal');
      expect(paragraph.runs[1].bold, isFalse);

      expect(blocks[2], isA<DocxListItem>());
      expect((blocks[2] as DocxListItem).text, 'Elemento');

      final DocxTable table = blocks[3] as DocxTable;
      expect(table.rows, <List<String>>[
        <String>['A', 'B'],
      ]);
    });

    test('los toggles con w:val="0" no se marcan', () {
      final Uint8List bytes = _buildDocx(
        _doc(
          '<w:p><w:r><w:rPr><w:b w:val="0"/><w:i/><w:u w:val="single"/></w:rPr>'
          '<w:t>x</w:t></w:r></w:p>',
        ),
      );
      final DocxRun run = (parseDocx(bytes)!.blocks.single as DocxParagraph).runs.single;
      expect(run.bold, isFalse);
      expect(run.italic, isTrue);
      expect(run.underline, isTrue);
    });

    test('imagen embebida vía relaciones', () {
      final Uint8List png = Uint8List.fromList(<int>[137, 80, 78, 71, 1, 2, 3]);
      final Uint8List bytes = _buildDocx(
        _doc('<w:p><w:r><w:drawing><a:blip r:embed="rId9"/></w:drawing></w:r></w:p>'),
        extra: <String, List<int>>{
          'word/_rels/document.xml.rels': (
            '<Relationships><Relationship Id="rId9" '
            'Target="media/image1.png"/></Relationships>'
          ).codeUnits,
          'word/media/image1.png': png,
        },
      );
      final DocxDocument? document = parseDocx(bytes);
      expect(document, isNotNull);
      expect(
        document!.blocks.whereType<DocxImage>().length,
        1,
        reason: 'la imagen debe extraerse como bloque',
      );
    });
  });

  group('parseDocx · robustez', () {
    test('bytes que no son ZIP → null', () {
      expect(parseDocx(Uint8List.fromList(<int>[1, 2, 3, 4])), isNull);
    });

    test('ZIP sin word/document.xml → null', () {
      final Archive archive = Archive()
        ..add(ArchiveFile.string('otro.txt', 'hola'));
      expect(parseDocx(ZipEncoder().encodeBytes(archive)), isNull);
    });

    test('respeta maxBlocks y marca truncated', () {
      final String paragraphs =
          List<String>.generate(5, (int i) => '<w:p><w:r><w:t>p$i</w:t></w:r></w:p>')
              .join();
      final Uint8List bytes = _buildDocx(_doc(paragraphs));
      final DocxDocument? document =
          parseDocx(bytes, limits: const DocxLimits(maxBlocks: 2));
      expect(document!.blocks.length, 2);
      expect(document.truncated, isTrue);
    });

    test('documento vacío → bloques vacíos (sin truncar)', () {
      final DocxDocument? document = parseDocx(_buildDocx(_doc('')));
      expect(document, isNotNull);
      expect(document!.blocks, isEmpty);
      expect(document.truncated, isFalse);
    });
  });

  group('DocxReaderPage · presentación', () {
    testWidgets('renderiza encabezado, párrafo, lista y tabla', (
      WidgetTester tester,
    ) async {
      const DocxDocument document = DocxDocument(
        blocks: <DocxBlock>[
          DocxHeading(1, 'Título'),
          DocxParagraph(<DocxRun>[DocxRun('Hola mundo', bold: true)]),
          DocxListItem('Elemento de lista'),
          DocxTable(<List<String>>[
            <String>['A', 'B'],
          ]),
        ],
        truncated: false,
      );

      await tester.pumpWidget(
        const MaterialApp(
          home: DocxReaderPage(name: 'carta.docx', document: document, sizeBytes: 1234),
        ),
      );

      expect(find.text('Título'), findsOneWidget);
      expect(find.text('Hola mundo'), findsOneWidget);
      expect(find.text('Elemento de lista'), findsOneWidget);
      expect(find.text('A'), findsOneWidget);
      expect(find.text('B'), findsOneWidget);
      expect(find.textContaining('DOCX'), findsOneWidget);
    });

    testWidgets('muestra la banda de vista parcial', (WidgetTester tester) async {
      const DocxDocument document = DocxDocument(
        blocks: <DocxBlock>[DocxHeading(1, 'X')],
        truncated: true,
      );
      await tester.pumpWidget(
        const MaterialApp(
          home: DocxReaderPage(name: 'grande.docx', document: document),
        ),
      );
      expect(find.textContaining('se muestra una parte'), findsOneWidget);
    });
  });
}
