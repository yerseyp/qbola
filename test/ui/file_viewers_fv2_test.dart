import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/ui/components/file_type_visual.dart';
import 'package:qbola/ui/viewer/audio_viewer.dart';
import 'package:qbola/ui/viewer/image_viewer.dart';
import 'package:qbola/ui/viewer/system_file_viewer.dart';
import 'package:qbola/ui/viewer/video_viewer.dart';

FileVisual _visual(String mime, String name) =>
    resolveFileVisual(mimeType: mime, fileName: name);

void main() {
  group('soporte por familia (FV2)', () {
    const ImageViewer image = ImageViewer();
    const VideoViewer video = VideoViewer();
    const AudioViewer audio = AudioViewer();

    test('ImageViewer solo soporta imágenes', () {
      expect(image.supports(_visual('image/png', 'foto.png')), isTrue);
      expect(image.supports(_visual('', 'foto.jpg')), isTrue);
      expect(image.supports(_visual('video/mp4', 'clip.mp4')), isFalse);
      expect(image.supports(_visual('audio/mpeg', 'tema.mp3')), isFalse);
      expect(image.supports(_visual('application/pdf', 'doc.pdf')), isFalse);
    });

    test('VideoViewer solo soporta vídeo', () {
      expect(video.supports(_visual('video/mp4', 'clip.mp4')), isTrue);
      expect(video.supports(_visual('', 'clip.mkv')), isTrue);
      expect(video.supports(_visual('image/png', 'foto.png')), isFalse);
      expect(video.supports(_visual('audio/mpeg', 'tema.mp3')), isFalse);
    });

    test('AudioViewer solo soporta audio', () {
      expect(audio.supports(_visual('audio/mpeg', 'tema.mp3')), isTrue);
      expect(audio.supports(_visual('', 'tema.wav')), isTrue);
      expect(audio.supports(_visual('video/mp4', 'clip.mp4')), isFalse);
      expect(audio.supports(_visual('image/png', 'foto.png')), isFalse);
    });
  });

  group('registro en el router (FV2)', () {
    final router = buildQbolaFileViewers();

    test('imagen, vídeo y audio tienen visor interno', () {
      expect(router.hasInternalViewer(_visual('image/png', 'a.png')), isTrue);
      expect(router.hasInternalViewer(_visual('video/mp4', 'a.mp4')), isTrue);
      expect(router.hasInternalViewer(_visual('audio/mpeg', 'a.mp3')), isTrue);
    });

    test('APK y ZIP ya tienen visor interno (FV6/FV7)', () {
      expect(
        router.hasInternalViewer(
          _visual('application/vnd.android.package-archive', 'a.apk'),
        ),
        isTrue,
      );
      expect(
        router.hasInternalViewer(_visual('application/zip', 'a.zip')),
        isTrue,
      );
    });

    test('un formato sin visor interno delega en el sistema', () {
      expect(
        router.hasInternalViewer(_visual('application/octet-stream', 'raro.xyz')),
        isFalse,
      );
    });
  });
}
