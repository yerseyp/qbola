import 'dart:io';
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:share_plus/share_plus.dart';

/// Lado del PNG exportado (Compartir / Guardar). Es la resolución con la que se
/// rasteriza el QR, no el tamaño en pantalla.
const double _exportSize = 1024;

/// Margen blanco alrededor del código (quiet zone): sin él, muchas cámaras no
/// reconocen el QR. Equivale al padding que `QrPanel` muestra en pantalla.
const double _exportPadding = _exportSize * 0.06;

/// Comparte el QR (`qbola:card:`) como imagen por la hoja nativa del sistema.
Future<void> shareQrImage(String data) async {
  final Uint8List bytes = await renderQrPng(data);
  final Directory dir = await getTemporaryDirectory();
  final File file = File('${dir.path}/qbola-qr.png');
  await file.writeAsBytes(bytes, flush: true);
  await SharePlus.instance.share(
    ShareParams(
      files: <XFile>[XFile(file.path, mimeType: 'image/png')],
      subject: 'Mi QR de Qbolá',
      text: 'Agrégame en Qbolá escaneando este código.',
    ),
  );
}

/// Guarda el QR como imagen en la galería del dispositivo.
Future<void> saveQrImage(String data) async {
  final Uint8List bytes = await renderQrPng(data);
  await Gal.putImageBytes(bytes, name: 'qbola-qr');
}

/// Copia el texto del código (`qbola:card:`) al portapapeles.
Future<void> copyQrText(String data) =>
    Clipboard.setData(ClipboardData(text: data));

/// Rasteriza el QR a PNG: módulos oscuros sobre blanco y con margen, para que
/// cualquier cámara lo lea independientemente del tema.
Future<Uint8List> renderQrPng(String data) async {
  final QrValidationResult result = QrValidator.validate(
    data: data,
    version: QrVersions.auto,
    errorCorrectionLevel: QrErrorCorrectLevel.M,
  );
  final QrCode? qr = result.qrCode;
  if (qr == null) {
    throw StateError('No se pudo generar el código QR.');
  }

  final PictureRecorder recorder = PictureRecorder();
  final Canvas canvas = Canvas(recorder);
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, _exportSize, _exportSize),
    Paint()..color = const Color(0xFFFFFFFF),
  );
  canvas.translate(_exportPadding, _exportPadding);
  final double inner = _exportSize - _exportPadding * 2;
  QrPainter.withQr(qr: qr).paint(canvas, Size(inner, inner));

  final Picture picture = recorder.endRecording();
  final Image image = await picture.toImage(
    _exportSize.toInt(),
    _exportSize.toInt(),
  );
  final ByteData? bytes = await image.toByteData(
    format: ImageByteFormat.png,
  );
  image.dispose();
  picture.dispose();
  if (bytes == null) {
    throw StateError('No se pudo generar el código QR.');
  }
  return bytes.buffer.asUint8List();
}

/// Mensaje en español para cada error de la galería.
String galMessage(GalExceptionType type) => switch (type) {
  GalExceptionType.accessDenied => 'Permiso de galería denegado.',
  GalExceptionType.notEnoughSpace => 'No hay espacio suficiente para guardar.',
  GalExceptionType.notSupportedFormat => 'Formato no soportado.',
  GalExceptionType.unexpected => 'No se pudo guardar el código QR.',
};
