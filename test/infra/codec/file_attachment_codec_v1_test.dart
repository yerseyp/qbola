import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/models/file_attachment.dart';
import 'package:qbola/infra/codec/file_attachment_codec_v1.dart';

Uint8List _bytes(int length, int seed) =>
    Uint8List.fromList(List.generate(length, (i) => (seed + i) & 0xFF));

FileAttachment _attachment({
  String name = 'actualizacion.apk',
  String mimeType = 'application/vnd.android.package-archive',
  int sizeBytes = 3 * 1024 * 1024,
  MediaThumbnail? thumbnail,
}) => FileAttachment(
  fileKey: _bytes(kFileAttachmentKeyBytes, 1),
  nonce: _bytes(kFileAttachmentNonceBytes, 2),
  objectId: _bytes(kFileObjectIdBytes, 3),
  recipientHint: _bytes(kFileAttachmentHintBytes, 4),
  sizeBytes: sizeBytes,
  mimeType: mimeType,
  name: name,
  thumbnail: thumbnail,
);

/// Miniatura de prueba con tamaño real del medio.
MediaThumbnail _thumb(int length, int seed, {int width = 0, int height = 0}) =>
    MediaThumbnail(
      bytes: _bytes(length, seed),
      width: width,
      height: height,
    );

void main() {
  const FileAttachmentCodecV1 codec = FileAttachmentCodecV1();

  test('round-trip preserva todos los campos', () {
    final FileAttachment original = _attachment();
    final FileAttachment decoded = codec.decode(codec.encode(original));
    expect(decoded, original);
  });

  test('round-trip con nombre no ASCII (acentos y emoji)', () {
    final FileAttachment original = _attachment(
      name: 'Presupuesto ñandú 📄.pdf',
      mimeType: 'application/pdf',
    );
    final FileAttachment decoded = codec.decode(codec.encode(original));
    expect(decoded.name, original.name);
    expect(decoded.mimeType, 'application/pdf');
    expect(decoded, original);
  });

  test('el descriptor cabe de sobra en un sobre', () {
    final Uint8List bytes = codec.encode(_attachment());
    // Muy por debajo del tope del cuerpo del Envelope v1 (~64 KB).
    expect(bytes.length, lessThan(1024));
  });

  test('objectPath usa hint y objeto en hex', () {
    final FileAttachment attachment = _attachment();
    expect(
      attachment.objectPath,
      '${attachment.recipientHintHex}/${attachment.objectIdHex}',
    );
    expect(attachment.recipientHintHex.length, 32);
    expect(attachment.objectIdHex.length, 32);
  });

  test('rechaza una versión no soportada', () {
    final Uint8List bytes = codec.encode(_attachment());
    bytes[0] = 99;
    expect(() => codec.decode(bytes), throwsA(isA<UnsupportedVersion>()));
  });

  test('rechaza un descriptor truncado', () {
    final Uint8List bytes = codec.encode(_attachment());
    final Uint8List truncated = Uint8List.sublistView(
      bytes,
      0,
      bytes.length - 1,
    );
    expect(() => codec.decode(truncated), throwsA(isA<InvalidPayload>()));
  });

  test('rechaza un nombre que excede el tope', () {
    final String tooLong = 'a' * (kMaxFileNameBytes + 1);
    expect(
      () => codec.encode(_attachment(name: tooLong)),
      throwsA(isA<InvalidPayload>()),
    );
  });

  test('el AAD del objeto usa el prefijo y el id en hex', () {
    final FileAttachment attachment = _attachment();
    expect(
      utf8.encode('$kFileAttachmentAadPrefix${attachment.objectIdHex}').length,
      kFileAttachmentAadPrefix.length + 32,
    );
  });

  test('sin miniatura emite v1 (compatible hacia atrás)', () {
    final Uint8List bytes = codec.encode(_attachment());
    expect(bytes[0], kFileAttachmentVersionV1);
    expect(bytes[1], 0);
    expect(codec.decode(bytes).thumbnail, isNull);
  });

  test('round-trip v3 preserva la miniatura y el tamaño real', () {
    final MediaThumbnail thumb = _thumb(
      600,
      7,
      width: 1080,
      height: 1920,
    );
    final FileAttachment original = _attachment(
      name: 'foto.jpg',
      mimeType: 'image/jpeg',
      sizeBytes: 1024 * 1024,
      thumbnail: thumb,
    );
    final Uint8List bytes = codec.encode(original);
    expect(bytes[0], kFileAttachmentVersionV3);
    expect(bytes[1], kFileAttachmentFlagThumbnail);
    final FileAttachment decoded = codec.decode(bytes);
    expect(decoded, original);
    expect(decoded.thumbnail!.bytes, thumb.bytes);
    expect(decoded.thumbnail!.width, 1080);
    expect(decoded.thumbnail!.height, 1920);
    expect(decoded.thumbnail!.aspect, 1080 / 1920);
  });

  test('miniatura sin tamaño conocido se emite como v2', () {
    final FileAttachment original = _attachment(thumbnail: _thumb(128, 3));
    final Uint8List bytes = codec.encode(original);
    expect(bytes[0], kFileAttachmentVersionV2);
    final FileAttachment decoded = codec.decode(bytes);
    expect(decoded.thumbnail!.hasSize, isFalse);
    expect(decoded.thumbnail!.aspect, isNull);
  });

  test('un descriptor v2 sin miniatura se rechaza', () {
    final Uint8List bytes = codec.encode(_attachment());
    bytes[0] = kFileAttachmentVersionV2;
    expect(() => codec.decode(bytes), throwsA(isA<InvalidPayload>()));
  });

  test('una miniatura que excede el tope se rechaza al codificar', () {
    expect(
      () => codec.encode(
        _attachment(thumbnail: _thumb(kMaxThumbnailBytes + 1, 9)),
      ),
      throwsA(isA<InvalidPayload>()),
    );
  });

  test('un descriptor con longitud inconsistente se rechaza', () {
    final Uint8List bytes = codec.encode(
      _attachment(thumbnail: _thumb(64, 5, width: 640, height: 480)),
    );
    final Uint8List truncated = Uint8List.sublistView(
      bytes,
      0,
      bytes.length - 1,
    );
    expect(() => codec.decode(truncated), throwsA(isA<InvalidPayload>()));
  });
}
