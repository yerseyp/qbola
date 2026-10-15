import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:qbola/domain/models/file_attachment.dart'
    show MediaThumbnail, kMaxThumbnailBytes;

/// Lado mayor por defecto de la miniatura (píxeles).
const int kThumbnailMaxSide = 320;

/// Genera una **miniatura JPEG** normalizada a partir de los bytes de una imagen
/// (o del fotograma que ya haya producido la galería para un vídeo).
///
/// Se ejecuta en un isolate ([compute]) para no bloquear la interfaz aunque el
/// original sea grande. La miniatura conserva la relación de aspecto del original
/// y viaja junto al **tamaño real del medio** ([mediaWidth] × [mediaHeight]), que
/// es lo que fija la forma de la burbuja en el chat.
///
/// Devuelve `null` si no se puede decodificar o si no cabe en
/// [kMaxThumbnailBytes]: en ese caso el adjunto se envía sin miniatura (la
/// burbuja cae en la tarjeta de siempre).
Future<MediaThumbnail?> buildThumbnail(
  Uint8List bytes, {
  int maxSide = kThumbnailMaxSide,
  int mediaWidth = 0,
  int mediaHeight = 0,
}) => compute(
  _thumbnailEntry,
  _ThumbnailRequest(bytes, maxSide, mediaWidth, mediaHeight),
);

class _ThumbnailRequest {
  const _ThumbnailRequest(
    this.bytes,
    this.maxSide,
    this.mediaWidth,
    this.mediaHeight,
  );

  final Uint8List bytes;
  final int maxSide;
  final int mediaWidth;
  final int mediaHeight;
}

/// Punto de entrada del isolate: decodifica, redimensiona y recomprime.
MediaThumbnail? _thumbnailEntry(_ThumbnailRequest request) {
  try {
    final img.Image? decoded = img.decodeImage(request.bytes);
    if (decoded == null) {
      return null;
    }
    // Tamaño real del medio: el que declare quien llama (p. ej. un vídeo) o el
    // de la propia imagen decodificada.
    final int width = request.mediaWidth > 0
        ? request.mediaWidth
        : decoded.width;
    final int height = request.mediaHeight > 0
        ? request.mediaHeight
        : decoded.height;

    img.Image scaled = _resize(decoded, request.maxSide);
    // Primera pasada: buena calidad. Si no cabe, baja tamaño y calidad.
    Uint8List out = img.encodeJpg(scaled, quality: 70);
    if (out.length > kMaxThumbnailBytes) {
      scaled = _resize(
        decoded,
        (request.maxSide ~/ 2).clamp(96, request.maxSide),
      );
      out = img.encodeJpg(scaled, quality: 55);
      if (out.length > kMaxThumbnailBytes) {
        return null;
      }
    }
    return MediaThumbnail(bytes: out, width: width, height: height);
  } on Object {
    return null;
  }
}

img.Image _resize(img.Image image, int maxSide) => image.width >= image.height
    ? img.copyResize(image, width: maxSide)
    : img.copyResize(image, height: maxSide);
