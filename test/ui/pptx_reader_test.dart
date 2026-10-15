import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/ui/viewer/pptx_reader.dart';

Uint8List _pptx(Map<String, List<int>> files) {
  final Archive archive = Archive();
  files.forEach((String path, List<int> data) {
    archive.add(ArchiveFile.bytes(path, data));
  });
  return ZipEncoder().encodeBytes(archive);
}

void main() {
  group('parsePptx · estructura', () {
    test('respeta el orden de las diapositivas y agrupa texto por forma', () {
      final Uint8List bytes = _pptx(<String, List<int>>{
        'ppt/presentation.xml': _bytes(
          '<p:presentation xmlns:p="p" xmlns:r="r">'
          '<p:sldIdLst>'
          '<p:sldId id="256" r:id="rId2"/>'
          '<p:sldId id="257" r:id="rId3"/>'
          '</p:sldIdLst></p:presentation>',
        ),
        'ppt/_rels/presentation.xml.rels': _bytes(
          '<Relationships>'
          '<Relationship Id="rId2" Target="slides/slide1.xml"/>'
          '<Relationship Id="rId3" Target="slides/slide2.xml"/>'
          '</Relationships>',
        ),
        'ppt/slides/slide1.xml': _bytes(
          '<p:sld xmlns:p="p" xmlns:a="a" xmlns:r="r"><p:cSld><p:spTree>'
          '<p:sp><p:txBody>'
          '<a:p><a:r><a:t>Titulo</a:t></a:r></a:p>'
          '<a:p><a:r><a:t>Subtitulo</a:t></a:r></a:p>'
          '</p:txBody></p:sp>'
          '</p:spTree></p:cSld></p:sld>',
        ),
        'ppt/slides/slide2.xml': _bytes(
          '<p:sld xmlns:p="p" xmlns:a="a" xmlns:r="r"><p:cSld><p:spTree>'
          '<p:sp><p:txBody><a:p><a:r><a:t>Segunda</a:t></a:r></a:p>'
          '</p:txBody></p:sp>'
          '</p:spTree></p:cSld></p:sld>',
        ),
      });

      final PptxDeck? deck = parsePptx(bytes);
      expect(deck, isNotNull);
      expect(deck!.slides.length, 2);
      expect(deck.slides[0].texts, <String>['Titulo\nSubtitulo']);
      expect(deck.slides[1].texts, <String>['Segunda']);
    });

    test('extrae imágenes embebidas vía relaciones de la diapositiva', () {
      final Uint8List png = Uint8List.fromList(<int>[137, 80, 78, 71, 9, 9]);
      final Uint8List bytes = _pptx(<String, List<int>>{
        'ppt/presentation.xml':
            _bytes('<p:presentation xmlns:p="p"><p:sldIdLst/></p:presentation>'),
        'ppt/slides/slide1.xml': _bytes(
          '<p:sld xmlns:p="p" xmlns:a="a" xmlns:r="r"><p:cSld><p:spTree>'
          '<p:pic><a:blip r:embed="rId1"/></p:pic>'
          '</p:spTree></p:cSld></p:sld>',
        ),
        'ppt/slides/_rels/slide1.xml.rels': _bytes(
          '<Relationships><Relationship Id="rId1" Target="../media/image1.png"/>'
          '</Relationships>',
        ),
        'ppt/media/image1.png': png,
      });

      final PptxDeck? deck = parsePptx(bytes);
      expect(deck, isNotNull);
      expect(deck!.slides.single.images.length, 1);
    });

    test('respeta maxSlides y marca truncated', () {
      final Map<String, List<int>> files = <String, List<int>>{
        'ppt/presentation.xml': _bytes(
          '<p:presentation xmlns:p="p" xmlns:r="r"><p:sldIdLst>'
          '<p:sldId id="1" r:id="rId1"/>'
          '<p:sldId id="2" r:id="rId2"/>'
          '</p:sldIdLst></p:presentation>',
        ),
        'ppt/_rels/presentation.xml.rels': _bytes(
          '<Relationships>'
          '<Relationship Id="rId1" Target="slides/slide1.xml"/>'
          '<Relationship Id="rId2" Target="slides/slide2.xml"/>'
          '</Relationships>',
        ),
      };
      for (int i = 1; i <= 2; i++) {
        files['ppt/slides/slide$i.xml'] = _bytes(
          '<p:sld xmlns:p="p" xmlns:a="a"><p:cSld><p:spTree>'
          '<p:sp><p:txBody><a:p><a:r><a:t>d$i</a:t></a:r></a:p></p:txBody></p:sp>'
          '</p:spTree></p:cSld></p:sld>',
        );
      }
      final PptxDeck? deck =
          parsePptx(_pptx(files), limits: const PptxLimits(maxSlides: 1));
      expect(deck!.slides.length, 1);
      expect(deck.truncated, isTrue);
    });

    test('bytes que no son ZIP → null', () {
      expect(parsePptx(Uint8List.fromList(<int>[1, 2, 3])), isNull);
    });

    test('ZIP sin ppt/presentation.xml → null', () {
      expect(
        parsePptx(_pptx(<String, List<int>>{'otro.txt': _bytes('x')})),
        isNull,
      );
    });
  });

  group('PptxPage · presentación', () {
    const PptxDeck deck = PptxDeck(
      slides: <PptxSlide>[
        PptxSlide(texts: <String>['Titulo'], images: <Uint8List>[]),
        PptxSlide(texts: <String>['Segunda'], images: <Uint8List>[]),
      ],
      truncated: false,
    );

    testWidgets('muestra la primera diapositiva y el indicador', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: PptxPage(name: 'charla.pptx', deck: deck, sizeBytes: 4096),
        ),
      );

      expect(find.text('Titulo'), findsOneWidget);
      expect(find.text('1 / 2'), findsOneWidget);
    });
  });
}

List<int> _bytes(String text) => text.codeUnits;
