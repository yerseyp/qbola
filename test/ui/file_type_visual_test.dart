import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/ui/components/file_type_visual.dart';

void main() {
  FileVisual resolve(String mime, String name) =>
      resolveFileVisual(mimeType: mime, fileName: name);

  test('PDF por MIME', () {
    final FileVisual v = resolve('application/pdf', 'presupuesto.pdf');
    expect(v.lane, FileVisualLane.seal);
    expect(v.glyph, 'PDF');
    expect(v.accent, QbolaFilePalette.pdf);
    expect(v.actionVerb, 'Abrir');
  });

  test('Word/Excel/PowerPoint usan la convención Office', () {
    expect(
      resolve(
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        'carta.docx',
      ).accent,
      QbolaFilePalette.word,
    );
    expect(
      resolve(
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        'datos.xlsx',
      ).accent,
      QbolaFilePalette.excel,
    );
    expect(
      resolve(
        'application/vnd.openxmlformats-officedocument.presentationml.presentation',
        'charla.pptx',
      ).accent,
      QbolaFilePalette.powerpoint,
    );
  });

  test('APK se identifica y ofrece Instalar', () {
    final FileVisual v = resolve(
      'application/vnd.android.package-archive',
      'qbola-update.apk',
    );
    expect(v.glyph, 'APK');
    expect(v.accent, QbolaFilePalette.application);
    expect(v.actionVerb, 'Instalar');
  });

  test('ZIP usa la familia archivo', () {
    expect(
      resolve('application/zip', 'fotos.zip').accent,
      QbolaFilePalette.archive,
    );
  });

  test('audio: mp3 y wav comparten familia y difieren en glifo', () {
    final FileVisual mp3 = resolve('audio/mpeg', 'cancion.mp3');
    final FileVisual wav = resolve('audio/wav', 'tema.wav');
    expect(mp3.accent, QbolaFilePalette.audio);
    expect(wav.accent, QbolaFilePalette.audio);
    expect(mp3.glyph, 'MP3');
    expect(wav.glyph, 'WAV');
    expect(mp3.actionVerb, 'Reproducir');
  });

  test('vídeo se distingue de imagen', () {
    final FileVisual video = resolve('video/mp4', 'clip.mp4');
    final FileVisual image = resolve('image/jpeg', 'foto.jpg');
    expect(video.lane, FileVisualLane.seal);
    expect(video.glyph, 'MP4');
    expect(video.actionVerb, 'Ver vídeo');
    expect(image.lane, FileVisualLane.canvas);
    expect(image.accent, isNull);
  });

  test('MIME genérico cae a la extensión', () {
    expect(
      resolve('application/octet-stream', 'contrato.docx').glyph,
      'DOCX',
    );
    expect(
      resolve('application/octet-stream', 'respaldo.7z').accent,
      QbolaFilePalette.archive,
    );
  });

  test('desconocido → FILE genérico', () {
    final FileVisual v = resolve('application/octet-stream', 'raro.xyz');
    expect(v.glyph, 'FILE');
    expect(v.family, FileVisualFamily.generic);
  });

  test('código por extensión → familia code (FV4)', () {
    final FileVisual v = resolve('application/octet-stream', 'main.dart');
    expect(v.family, FileVisualFamily.code);
    expect(v.glyph, 'DART');
    expect(v.accent, QbolaFilePalette.text);
  });

  test('código con MIME text/* sigue siendo code (la extensión manda)', () {
    expect(resolve('text/plain', 'script.py').family, FileVisualFamily.code);
  });

  test('JSON permanece en familia text', () {
    expect(
      resolve('application/json', 'config.json').family,
      FileVisualFamily.text,
    );
  });

  test('Office → familia office (FV5), conservando glifo y color', () {
    for (final String name in <String>[
      'carta.docx',
      'datos.xlsx',
      'datos.csv',
      'charla.pptx',
    ]) {
      expect(
        resolve('application/octet-stream', name).family,
        FileVisualFamily.office,
        reason: name,
      );
    }
    // También por MIME específico.
    expect(
      resolve(
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
        'carta.docx',
      ).family,
      FileVisualFamily.office,
    );
    expect(
      resolve(
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
        'datos.xlsx',
      ).family,
      FileVisualFamily.office,
    );
    expect(
      resolve(
        'application/vnd.openxmlformats-officedocument.presentationml.presentation',
        'charla.pptx',
      ).family,
      FileVisualFamily.office,
    );
  });

  test('glifos de 4 letras no se desbordan', () {
    for (final String name in <String>['a.docx', 'b.xlsx', 'c.pptx', 'd.webm']) {
      expect(resolve('application/octet-stream', name).glyph.length, lessThanOrEqualTo(4));
    }
  });
}
