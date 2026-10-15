/// **Sistema Visual de Tipos de Archivo Qbolá v1** (ver propuesta de diseño).
///
/// El protocolo E2E congela `MessageContentType` (text/audio/image/video/
/// document/contact) y **no se modifica**. La diferenciación visual se resuelve
/// aquí, en la capa UI, a partir del **MIME** y la **extensión** del archivo.
///
/// Triple señal (accesible, no depende solo del color):
///   1. **color** de familia/formato (planeado: silueta por familia en v1.1);
///   2. **glifo** con la extensión exacta ("PDF", "DOCX", "MP3", "APK");
///   3. **carril**: `seal` (sello compacto) o `canvas` (miniatura del contenido).
library;

import 'package:flutter/material.dart';

/// Paleta de **sellos** de Qbolá.
///
/// Rellenos sólidos medioscuros pensados para llevar el glifo en **blanco**:
/// así el contraste no depende del fondo de la burbuja y funciona igual sobre
/// `#F1F1F8` (entrante claro), `#1F1F2E` (entrante oscuro) y `#4F46E5`
/// (saliente índigo).
///
/// Lógica (estrategia híbrida aprobada): color = **formato** cuando existe una
/// convención universal aprendida (Office); si no, color = **familia**.
/// TODO el set apunta a contraste ≥ 4,5:1 con texto blanco.
abstract final class QbolaFilePalette {
  /// PDF — rojo (convención universal).
  static const Color pdf = Color(0xFFC4383C);

  /// Word (DOC/DOCX) — azul azure (convención; distinto del índigo de marca).
  static const Color word = Color(0xFF1D6FC2);

  /// Excel (XLS/XLSX/CSV) — verde (convención).
  static const Color excel = Color(0xFF17803D);

  /// PowerPoint (PPT/PPTX) — naranja tostado (convención).
  static const Color powerpoint = Color(0xFFB2540F);

  /// Comprimidos (ZIP/RAR/7Z/TAR/GZ) — oliva/oro apagado.
  static const Color archive = Color(0xFF7A6B10);

  /// Aplicaciones (APK) — turquesa (reutiliza el terciario de la marca).
  static const Color application = Color(0xFF0E7490);

  /// Audio (MP3/WAV/M4A/…) — violeta.
  static const Color audio = Color(0xFF6D3FD1);

  /// Vídeo (MP4/MOV/WEBM/…) — frambuesa.
  static const Color video = Color(0xFFA62A6E);

  /// Texto/código/genérico (TXT/JSON/XML/LOG/BIN/…) — pizarra.
  static const Color text = Color(0xFF5C6478);
}

/// Carril de presentación de un archivo.
enum FileVisualLane {
  /// Sello compacto (chip de color + glifo). Documentos, audios, archivos, etc.
  seal,

  /// Lienzo con la miniatura del contenido. Imágenes (y vídeo, a futuro).
  canvas,
}

/// Silueta del sello. Reservada para v1.1; hoy todos los sellos son cuadrados.
enum FileVisualSilhouette { none, fold, zip, bevel, bars }

/// Familia visual del archivo (para el detalle de forma/silueta).
enum FileVisualFamily {
  document,
  archive,
  application,
  audio,
  video,
  image,
  text,
  code,

  /// Formatos de Office (Word/Excel/PowerPoint y CSV). Valor **aditivo** (FV5):
  /// el color y el glifo siguen siendo los del formato concreto (Word azul,
  /// Excel verde, PowerPoint naranja); los visores distinguen por glifo.
  /// Ver `docs/fv5-office-viewers.md`.
  office,
  generic,
}

/// Especificación visual de un archivo.
final class FileVisual {
  const FileVisual({
    required this.lane,
    required this.family,
    required this.glyph,
    required this.actionVerb,
    this.accent,
    this.silhouette = FileVisualSilhouette.none,
  });

  /// Carril de presentación.
  final FileVisualLane lane;

  /// Familia visual.
  final FileVisualFamily family;

  /// Glifo del sello (extensión exacta, máx. 4 caracteres). "FILE" si no se sabe.
  final String glyph;

  /// Verbo de la acción principal mostrado en los metadatos.
  final String actionVerb;

  /// Color del sello. `null` en el carril `canvas` (la miniatura manda).
  final Color? accent;

  /// Silueta del sello (v1: siempre [FileVisualSilhouette.none]).
  final FileVisualSilhouette silhouette;
}

/// Resuelve la especificación visual de un archivo.
///
/// Regla: **MIME específico primero; si es genérico o vacío, extensión**;
/// si tampoco se reconoce, `generic`.
///
/// Es puramente de presentación: no toca protocolo, cifrado ni almacenamiento.
FileVisual resolveFileVisual({
  required String mimeType,
  required String fileName,
}) {
  final String mime = mimeType.trim().toLowerCase();
  final String ext = _extensionOf(fileName);

  // --- SVG (FV7): vector, no raster. Se clasifica como imagen, pero en carril
  // `seal` (en el chat se ve un sello, no una miniatura raster, que no sabría
  // decodificar el SVG); su visor interno lo renderiza a pantalla completa.
  if (mime == 'image/svg+xml' || ext == 'svg') {
    return _seal(
      'SVG',
      QbolaFilePalette.text,
      verb: 'Ver',
      family: FileVisualFamily.image,
    );
  }

  // --- Carril lienzo: imágenes (el contenido es la identidad) ---
  if (mime.startsWith('image/') || _isImageExt(ext)) {
    return FileVisual(
      lane: FileVisualLane.canvas,
      family: FileVisualFamily.image,
      glyph: _glyphFor(ext, fallback: 'IMG'),
      actionVerb: 'Ver',
    );
  }

  // --- MIME específico (manda sobre la extensión) ---
  if (mime == 'application/pdf') return _seal('PDF', QbolaFilePalette.pdf);
  if (mime == 'application/msword' ||
      mime == 'application/vnd.openxmlformats-officedocument.wordprocessingml.document') {
    return _seal('DOCX', QbolaFilePalette.word, family: FileVisualFamily.office);
  }
  if (mime == 'application/vnd.ms-excel' ||
      mime == 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet') {
    return _seal('XLSX', QbolaFilePalette.excel, family: FileVisualFamily.office);
  }
  if (mime == 'application/vnd.ms-powerpoint' ||
      mime == 'application/vnd.openxmlformats-officedocument.presentationml.presentation') {
    return _seal('PPTX', QbolaFilePalette.powerpoint, family: FileVisualFamily.office);
  }
  if (mime == 'application/vnd.android.package-archive') {
    return _seal(
      'APK',
      QbolaFilePalette.application,
      verb: 'Instalar',
      family: FileVisualFamily.application,
    );
  }
  if (mime == 'application/zip' ||
      mime == 'application/x-rar-compressed' ||
      mime == 'application/x-7z-compressed' ||
      mime == 'application/x-tar' ||
      mime == 'application/gzip') {
    return _seal(
      'ZIP',
      QbolaFilePalette.archive,
      family: FileVisualFamily.archive,
    );
  }
  if (mime.startsWith('audio/')) {
    return _seal(
      _glyphFor(ext, fallback: 'AUDIO'),
      QbolaFilePalette.audio,
      verb: 'Reproducir',
      family: FileVisualFamily.audio,
    );
  }
  if (mime.startsWith('video/')) {
    return _seal(
      _glyphFor(ext, fallback: 'VIDEO'),
      QbolaFilePalette.video,
      verb: 'Ver vídeo',
      family: FileVisualFamily.video,
    );
  }
  // --- Código: la **extensión** manda sobre MIME genérico (`text/*`, octet) ---
  // Va antes del carril `text/*` para que un `.py` con MIME `text/plain` no se
  // confunda con texto plano (FV4, ver docs/fv4-file-viewers.md §5).
  if (_isCodeExt(ext)) {
    return _seal(
      _glyphFor(ext, fallback: 'CODE'),
      QbolaFilePalette.text,
      family: FileVisualFamily.code,
    );
  }
  if (mime.startsWith('text/') || mime == 'application/json' || mime == 'application/xml') {
    return _seal(
      _glyphFor(ext, fallback: 'TXT'),
      QbolaFilePalette.text,
      family: FileVisualFamily.text,
    );
  }

  // --- Extensión (MIME genérico, vacío o desconocido) ---
  switch (ext) {
    case 'pdf':
      return _seal('PDF', QbolaFilePalette.pdf);
    case 'doc':
    case 'docx':
    case 'odt':
      return _seal('DOCX', QbolaFilePalette.word, family: FileVisualFamily.office);
    case 'xls':
    case 'xlsx':
    case 'csv':
    case 'ods':
      return _seal(
        _glyphFor(ext, fallback: 'XLSX'),
        QbolaFilePalette.excel,
        family: FileVisualFamily.office,
      );
    case 'ppt':
    case 'pptx':
    case 'odp':
      return _seal('PPTX', QbolaFilePalette.powerpoint, family: FileVisualFamily.office);
    case 'zip':
    case 'rar':
    case '7z':
    case 'tar':
    case 'gz':
      return _seal(
        _glyphFor(ext, fallback: 'ZIP'),
        QbolaFilePalette.archive,
        family: FileVisualFamily.archive,
      );
    case 'apk':
      return _seal(
        'APK',
        QbolaFilePalette.application,
        verb: 'Instalar',
        family: FileVisualFamily.application,
      );
    case 'mp3':
    case 'wav':
    case 'm4a':
    case 'aac':
    case 'ogg':
    case 'flac':
      return _seal(
        _glyphFor(ext, fallback: 'AUDIO'),
        QbolaFilePalette.audio,
        verb: 'Reproducir',
        family: FileVisualFamily.audio,
      );
    case 'mp4':
    case 'mov':
    case 'webm':
    case 'mkv':
    case 'avi':
      return _seal(
        _glyphFor(ext, fallback: 'VIDEO'),
        QbolaFilePalette.video,
        verb: 'Ver vídeo',
        family: FileVisualFamily.video,
      );
    case 'txt':
    case 'md':
    case 'rtf':
    case 'json':
    case 'xml':
    case 'log':
      return _seal(
        _glyphFor(ext, fallback: 'TXT'),
        QbolaFilePalette.text,
        family: FileVisualFamily.text,
      );
  }

  // --- Desconocido ---
  return _seal('FILE', QbolaFilePalette.text, family: FileVisualFamily.generic);
}

/// MIME **aproximado** a partir de la extensión del nombre.
///
/// La vista de un mensaje no guarda el MIME (viaja cifrado en el descriptor del
/// adjunto); para abrir el visor y añadir a la galería basta deducirlo del
/// nombre. Es puramente de presentación.
String mimeTypeForFile(String fileName) {
  switch (_extensionOf(fileName)) {
    case 'png':
      return 'image/png';
    case 'jpg' || 'jpeg':
      return 'image/jpeg';
    case 'gif':
      return 'image/gif';
    case 'webp':
      return 'image/webp';
    case 'heic':
      return 'image/heic';
    case 'svg':
      return 'image/svg+xml';
    case 'mp4':
      return 'video/mp4';
    case 'mov':
      return 'video/quicktime';
    case 'webm':
      return 'video/webm';
    case 'mkv':
      return 'video/x-matroska';
    case 'mp3':
      return 'audio/mpeg';
    case 'm4a':
      return 'audio/mp4';
    case 'wav':
      return 'audio/wav';
    case 'ogg':
      return 'audio/ogg';
    case 'pdf':
      return 'application/pdf';
    case 'zip':
      return 'application/zip';
    case 'apk':
      return 'application/vnd.android.package-archive';
    case 'txt':
      return 'text/plain';
    default:
      return 'application/octet-stream';
  }
}

FileVisual _seal(
  String glyph,
  Color accent, {
  String verb = 'Abrir',
  FileVisualFamily family = FileVisualFamily.document,
}) {
  return FileVisual(
    lane: FileVisualLane.seal,
    family: family,
    glyph: glyph,
    actionVerb: verb,
    accent: accent,
  );
}

bool _isImageExt(String ext) =>
    const <String>{'jpg', 'jpeg', 'png', 'webp', 'gif', 'heic', 'bmp', 'tif', 'tiff'}
        .contains(ext);

/// Extensiones tratadas como **código** (familia `code`, FV4). El conjunto está
/// congelado en `docs/fv4-file-viewers.md` §5: CSV y JSON quedan fuera.
bool _isCodeExt(String ext) => const <String>{
  'dart', 'py', 'js', 'ts', 'jsx', 'tsx', 'html', 'css', 'sql', 'java', 'kt',
  'c', 'h', 'cpp', 'hpp', 'cs', 'go', 'rs', 'php', 'rb', 'sh', 'yaml', 'yml',
  'toml', 'ini', 'gradle', 'swift', 'lua', 'pl', 'r',
}.contains(ext);

String _extensionOf(String fileName) {
  final int dot = fileName.lastIndexOf('.');
  if (dot < 0 || dot == fileName.length - 1) {
    return '';
  }
  return fileName.substring(dot + 1).toLowerCase();
}

/// Glifo canónico (≤4 caracteres) para [ext]; [fallback] si no hay extensión.
String _glyphFor(String ext, {required String fallback}) {
  if (ext.isEmpty) {
    return fallback;
  }
  const Map<String, String> canonical = <String, String>{
    'jpeg': 'JPG',
    'jpg': 'JPG',
    'tiff': 'TIF',
    'doc': 'DOC',
    'docx': 'DOCX',
    'xls': 'XLS',
    'xlsx': 'XLSX',
    'ppt': 'PPT',
    'pptx': 'PPTX',
    'mpeg': 'MP3',
    'mp3': 'MP3',
    'wav': 'WAV',
    'm4a': 'M4A',
    'aac': 'AAC',
    'ogg': 'OGG',
    'flac': 'FLAC',
    'mp4': 'MP4',
    'mov': 'MOV',
    'webm': 'WEBM',
    'mkv': 'MKV',
    'avi': 'AVI',
    'zip': 'ZIP',
    'rar': 'RAR',
    '7z': '7Z',
    'tar': 'TAR',
    'gz': 'GZ',
    'apk': 'APK',
    'pdf': 'PDF',
  };
  final String glyph = canonical[ext] ?? ext.toUpperCase();
  return glyph.length <= 4 ? glyph : glyph.substring(0, 4);
}
