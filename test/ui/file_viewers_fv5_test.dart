import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/ui/components/file_type_visual.dart';
import 'package:qbola/ui/viewer/docx_viewer.dart';
import 'package:qbola/ui/viewer/pptx_viewer.dart';
import 'package:qbola/ui/viewer/sheet_viewer.dart';
import 'package:qbola/ui/viewer/system_file_viewer.dart';

FileVisual _visual(String mime, String name) =>
    resolveFileVisual(mimeType: mime, fileName: name);

void main() {
  group('DocxViewer.supports (FV5.1)', () {
    const DocxViewer viewer = DocxViewer();

    test('acepta DOCX/DOC de la familia office', () {
      expect(viewer.supports(_visual(
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        'carta.docx',
      )), isTrue);
      expect(viewer.supports(_visual('application/octet-stream', 'viejo.doc')), isTrue);
    });

    test('rechaza otros formatos de Office y familias', () {
      expect(viewer.supports(_visual('application/octet-stream', 'datos.xlsx')), isFalse);
      expect(viewer.supports(_visual('application/octet-stream', 'charla.pptx')), isFalse);
      expect(viewer.supports(_visual('application/octet-stream', 'datos.csv')), isFalse);
      expect(viewer.supports(_visual('text/plain', 'notas.txt')), isFalse);
      expect(viewer.supports(_visual('application/pdf', 'doc.pdf')), isFalse);
    });
  });

  group('SheetViewer.supports (FV5.2)', () {
    const SheetViewer viewer = SheetViewer();

    test('acepta XLSX/XLS/CSV/ODS de la familia office', () {
      expect(viewer.supports(_visual('application/octet-stream', 'datos.xlsx')), isTrue);
      expect(viewer.supports(_visual('application/octet-stream', 'viejo.xls')), isTrue);
      expect(viewer.supports(_visual('', 'datos.csv')), isTrue);
      expect(viewer.supports(_visual('', 'datos.ods')), isTrue);
    });

    test('rechaza DOCX/PPTX y otras familias', () {
      expect(viewer.supports(_visual('application/octet-stream', 'carta.docx')), isFalse);
      expect(viewer.supports(_visual('application/octet-stream', 'charla.pptx')), isFalse);
      expect(viewer.supports(_visual('text/plain', 'notas.txt')), isFalse);
    });
  });

  group('PptxViewer.supports (FV5.3)', () {
    const PptxViewer viewer = PptxViewer();

    test('acepta PPTX/PPT de la familia office', () {
      expect(viewer.supports(_visual('application/octet-stream', 'charla.pptx')), isTrue);
      expect(viewer.supports(_visual('application/octet-stream', 'viejo.ppt')), isTrue);
    });

    test('rechaza DOCX/XLSX y otras familias', () {
      expect(viewer.supports(_visual('application/octet-stream', 'carta.docx')), isFalse);
      expect(viewer.supports(_visual('application/octet-stream', 'datos.xlsx')), isFalse);
      expect(viewer.supports(_visual('text/plain', 'notas.txt')), isFalse);
    });
  });

  group('Router (FV5)', () {
    test('DOCX, XLSX/CSV y PPTX tienen visor interno', () {
      final router = buildQbolaFileViewers();
      expect(router.hasInternalViewer(_visual('', 'carta.docx')), isTrue);
      expect(router.hasInternalViewer(_visual('', 'datos.xlsx')), isTrue);
      expect(router.hasInternalViewer(_visual('', 'datos.csv')), isTrue);
      expect(router.hasInternalViewer(_visual('', 'charla.pptx')), isTrue);
    });

    test('familias ajenas no se ven afectadas', () {
      final router = buildQbolaFileViewers();
      expect(router.hasInternalViewer(_visual('text/plain', 'notas.txt')), isTrue);
      expect(router.hasInternalViewer(_visual('application/octet-stream', 'raro.xyz')), isFalse);
    });
  });
}
