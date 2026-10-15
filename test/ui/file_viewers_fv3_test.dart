import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/ui/components/file_type_visual.dart';
import 'package:qbola/ui/viewer/pdf_viewer.dart';
import 'package:qbola/ui/viewer/system_file_viewer.dart';

FileVisual _visual(String mime, String name) =>
    resolveFileVisual(mimeType: mime, fileName: name);

void main() {
  group('soporte PDF (FV3)', () {
    const PdfViewer pdf = PdfViewer();

    test('soporta PDF tanto por MIME como por extensión', () {
      expect(pdf.supports(_visual('application/pdf', 'manual.pdf')), isTrue);
      expect(pdf.supports(_visual('', 'manual.pdf')), isTrue);
      expect(
        pdf.supports(_visual('application/octet-stream', 'manual.PDF')),
        isTrue,
      );
    });

    test('no soporta otros formatos', () {
      expect(pdf.supports(_visual('image/png', 'foto.png')), isFalse);
      expect(pdf.supports(_visual('video/mp4', 'clip.mp4')), isFalse);
      expect(pdf.supports(_visual('audio/mpeg', 'tema.mp3')), isFalse);
      expect(pdf.supports(_visual('text/plain', 'a.txt')), isFalse);
      expect(pdf.supports(_visual('application/zip', 'a.zip')), isFalse);
      expect(
        pdf.supports(_visual('application/vnd.android.package-archive', 'a.apk')),
        isFalse,
      );
    });
  });

  group('registro en el router (FV3)', () {
    final router = buildQbolaFileViewers();

    test('PDF tiene visor interno', () {
      expect(
        router.hasInternalViewer(_visual('application/pdf', 'a.pdf')),
        isTrue,
      );
      expect(router.hasInternalViewer(_visual('', 'a.pdf')), isTrue);
    });
  });
}
