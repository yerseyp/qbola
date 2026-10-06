// Genera los activos de marca de Qbola a partir del logo `.webp`.
//
// Uso: `dart run tool/generate_brand_assets.dart`
// Entrada:  assets/branding/qbola-logo.webp      (símbolo, con fondo)
//           assets/branding/qbola-wordmark.webp  (nombre, sin fondo)
// Salidas:
//   assets/branding/qbola-logo.png             (1024², RGBA) — símbolo/icono
//   assets/branding/qbola-icon-foreground.png  (1024², RGBA) — capa foreground
//   assets/branding/qbola-icon-background.png  (1024², RGBA) — capa background
//   assets/branding/qbola-wordmark.png         (1024², RGBA) — nombre (splash/marca)
//
// El icono de launcher es un asset **distinto** del wordmark: el primero
// respeta el área segura del Android Adaptive Icon (ver
// `docs/qbola-1-0-ui-ux.md` §9.1). Este script no forma parte del build de la
// app: es una herramienta de desarrollo y sus salidas se versionan.
import 'dart:io';
import 'dart:math' as math;

import 'package:image/image.dart' as img;

const String _source = 'assets/branding/qbola-logo.webp';
const String _wordmarkSource = 'assets/branding/qbola-wordmark.webp';
const String _brandTarget = 'assets/branding/qbola-logo.png';
const String _wordmarkTarget = 'assets/branding/qbola-wordmark.png';
const String _foregroundTarget = 'assets/branding/qbola-icon-foreground.png';
const String _backgroundTarget = 'assets/branding/qbola-icon-background.png';
const int _size = 1024;

/// Fracción central del lienzo garantizada frente a la máscara del adaptive
/// icon (72×72 dp de 108×108 dp ≈ 0.667). Se usa un valor algo más conservador.
const double _safeZoneFraction = 0.66;

/// Fracción del lienzo que ocupa el wordmark. La máscara del splash de
/// Android 12 solo garantiza el centro del área del icono, por eso se deja más
/// margen: así el nombre se ve completo y nunca queda recortado.
const double _wordmarkSafeFraction = 0.62;

/// Umbral de alpha para considerar un píxel "con contenido".
const int _alphaThreshold = 16;

void main() {
  final img.Image? logo = _decode(_source);
  final img.Image? wordmark = _decode(_wordmarkSource);
  if (logo == null || wordmark == null) {
    return;
  }

  _writeBrandLogo(logo);
  _writeLauncherLayers(logo);
  _writeWordmark(wordmark);
}

/// Decodifica [path] o informa del error y devuelve `null`.
img.Image? _decode(String path) {
  final File file = File(path);
  if (!file.existsSync()) {
    stderr.writeln('No existe $path');
    exitCode = 1;
    return null;
  }
  final img.Image? decoded = img.decodeImage(file.readAsBytesSync());
  if (decoded == null) {
    stderr.writeln('No se pudo decodificar $path');
    exitCode = 1;
  }
  return decoded;
}

/// Logo de marca (splash, welcome, perfil, QR, compartir): 1024² RGBA sin
/// recortar, para no alterar los usos existentes.
void _writeBrandLogo(img.Image source) {
  final resized = img.copyResize(
    source,
    width: _size,
    height: _size,
    interpolation: img.Interpolation.cubic,
  );
  File(_brandTarget).writeAsBytesSync(img.encodePng(resized));
  stdout.writeln('Escrito $_brandTarget (${resized.width}x${resized.height})');
}

/// Capas del adaptive icon: `foreground` (logo encuadrado en el área segura) y
/// `background` (lienzo transparente), para que el símbolo parezca flotante.
void _writeLauncherLayers(img.Image source) {
  final bounds = _alphaBounds(source);
  if (bounds == null) {
    stderr.writeln('El logo no tiene píxeles con contenido.');
    exitCode = 1;
    return;
  }

  final content = img.copyCrop(
    source,
    x: bounds.left,
    y: bounds.top,
    width: bounds.width,
    height: bounds.height,
  );

  final int maxSide = (_size * _safeZoneFraction).round();
  final double scale = maxSide / math.max(content.width, content.height);
  final int targetWidth = math.max(1, (content.width * scale).round());
  final int targetHeight = math.max(1, (content.height * scale).round());

  final foreground = img.Image(width: _size, height: _size, numChannels: 4);
  img.compositeImage(
    foreground,
    img.copyResize(
      content,
      width: targetWidth,
      height: targetHeight,
      interpolation: img.Interpolation.cubic,
    ),
    center: true,
  );
  File(_foregroundTarget).writeAsBytesSync(img.encodePng(foreground));
  stdout.writeln(
    'Escrito $_foregroundTarget '
    '(artwork ${targetWidth}x$targetHeight en lienzo ${_size}x$_size)',
  );

  final background = img.Image(width: _size, height: _size, numChannels: 4);
  File(_backgroundTarget).writeAsBytesSync(img.encodePng(background));
  stdout.writeln('Escrito $_backgroundTarget (transparente)');
}

/// Wordmark (nombre sin fondo) para el splash nativo y la marca en la app:
/// se centra en un lienzo cuadrado con margen de seguridad para que la máscara
/// del splash de Android 12 no lo recorte.
void _writeWordmark(img.Image source) {
  final bounds = _alphaBounds(source);
  if (bounds == null) {
    stderr.writeln('El wordmark no tiene píxeles con contenido.');
    exitCode = 1;
    return;
  }

  final content = img.copyCrop(
    source,
    x: bounds.left,
    y: bounds.top,
    width: bounds.width,
    height: bounds.height,
  );

  final int maxSide = (_size * _wordmarkSafeFraction).round();
  final double scale = maxSide / math.max(content.width, content.height);
  final int targetWidth = math.max(1, (content.width * scale).round());
  final int targetHeight = math.max(1, (content.height * scale).round());

  final wordmark = img.Image(width: _size, height: _size, numChannels: 4);
  img.compositeImage(
    wordmark,
    img.copyResize(
      content,
      width: targetWidth,
      height: targetHeight,
      interpolation: img.Interpolation.cubic,
    ),
    center: true,
  );
  File(_wordmarkTarget).writeAsBytesSync(img.encodePng(wordmark));
  stdout.writeln(
    'Escrito $_wordmarkTarget '
    '(nombre ${targetWidth}x$targetHeight en lienzo ${_size}x$_size)',
  );
}

/// Caja envolvente de los píxeles con alpha por encima del umbral.
_Rect? _alphaBounds(img.Image image) {
  int minX = image.width;
  int minY = image.height;
  int maxX = -1;
  int maxY = -1;

  for (int y = 0; y < image.height; y++) {
    for (int x = 0; x < image.width; x++) {
      if (image.getPixel(x, y).a > _alphaThreshold) {
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
  }

  if (maxX < 0 || maxY < 0) {
    return null;
  }
  return _Rect(minX, minY, maxX - minX + 1, maxY - minY + 1);
}

/// Rectángulo simple para la caja envolvente del contenido.
final class _Rect {
  const _Rect(this.left, this.top, this.width, this.height);

  final int left;
  final int top;
  final int width;
  final int height;
}
