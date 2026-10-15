import 'dart:convert';
import 'dart:typed_data';

import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/models/file_attachment.dart';

/// Codec binario canónico del **descriptor de archivo adjunto**
/// (`FileAttachment`), en sus versiones 1 y 2.
///
/// Layout **v1** (offsets fijos, big-endian):
///
/// ```text
/// 0        version            (u8)  = 1
/// 1        flags              (u8)  = 0
/// 2..3     mimeLength         (u16)
/// 4..5     nameLength         (u16)
/// 6..13    sizeBytes          (u64)
/// 14..45   fileKey            (32)
/// 46..69   nonce              (24)
/// 70..85   objectId           (16)
/// 86..101  recipientHint      (16)
/// 102..    mime[mimeLength]   (UTF-8)
///          name[nameLength]   (UTF-8)
/// ```
///
/// La **v2** es idéntica y añade, al final, la miniatura opcional:
///
/// ```text
///          thumbLength        (u32)
///          thumb[thumbLength] (JPEG/PNG)
/// ```
///
/// La **v3** añade además el **tamaño real del medio**, para reservar la forma
/// de la burbuja sin deformar la vista previa:
///
/// ```text
///          thumbWidth         (u16)
///          thumbHeight        (u16)
/// ```
///
/// `flags` bit 0 indica que hay miniatura. Se emite v1 cuando no hay miniatura,
/// v2 si la hay sin tamaño conocido y v3 si se conoce el tamaño real. El
/// decodificador acepta las tres.
///
/// Fijo = 102 bytes. Con nombre y MIME típicos queda muy por debajo del tope del
/// sobre, así que el descriptor siempre cabe en el `Envelope v1`.
final class FileAttachmentCodec {
  const FileAttachmentCodec();

  /// Longitud de la parte fija del descriptor.
  static const int fixedBytes = 102;

  Uint8List encode(FileAttachment attachment) {
    final List<int> mimeBytes = _encodeText(
      attachment.mimeType,
      kMaxMimeBytes,
      'mimeType',
    );
    final List<int> nameBytes = _encodeText(
      attachment.name,
      kMaxFileNameBytes,
      'name',
    );
    final int size = attachment.sizeBytes;
    if (size < 0 || size > kMaxAttachmentBytes) {
      throw InvalidPayload('sizeBytes fuera de rango: $size');
    }
    final Uint8List key = attachment.fileKey;
    final Uint8List nonce = attachment.nonce;
    final Uint8List objectId = attachment.objectId;
    final Uint8List hint = attachment.recipientHint;
    if (key.length != kFileAttachmentKeyBytes) {
      throw InvalidPayload('fileKey debe tener $kFileAttachmentKeyBytes bytes');
    }
    if (nonce.length != kFileAttachmentNonceBytes) {
      throw InvalidPayload(
        'nonce debe tener $kFileAttachmentNonceBytes bytes',
      );
    }
    if (objectId.length != kFileObjectIdBytes) {
      throw InvalidPayload('objectId debe tener $kFileObjectIdBytes bytes');
    }
    if (hint.length != kFileAttachmentHintBytes) {
      throw InvalidPayload('recipientHint debe tener $kFileAttachmentHintBytes bytes');
    }

    final MediaThumbnail? thumb = attachment.thumbnail;
    final bool hasThumb = thumb != null && thumb.bytes.isNotEmpty;
    // Las dimensiones viajan como u16: si no caben, se omiten (v2 sin tamaño).
    final bool hasDims =
        hasThumb &&
        thumb.hasSize &&
        thumb.width <= 0xFFFF &&
        thumb.height <= 0xFFFF;
    if (hasThumb && thumb.bytes.length > kMaxThumbnailBytes) {
      throw InvalidPayload(
        'la miniatura excede $kMaxThumbnailBytes bytes: '
        '${thumb.bytes.length}',
      );
    }
    final int thumbPart = hasThumb
        ? kFileThumbnailLengthBytes +
              thumb.bytes.length +
              (hasDims ? kFileThumbnailSizeBytes : 0)
        : 0;

    final out = Uint8List(
      fixedBytes + mimeBytes.length + nameBytes.length + thumbPart,
    );
    final view = ByteData.sublistView(out);
    out[0] = !hasThumb
        ? kFileAttachmentVersionV1
        : (hasDims ? kFileAttachmentVersionV3 : kFileAttachmentVersionV2);
    out[1] = hasThumb ? kFileAttachmentFlagThumbnail : 0;
    view.setUint16(2, mimeBytes.length, Endian.big);
    view.setUint16(4, nameBytes.length, Endian.big);
    view.setUint64(6, size, Endian.big);
    out.setRange(14, 46, key);
    out.setRange(46, 70, nonce);
    out.setRange(70, 86, objectId);
    out.setRange(86, 102, hint);
    out.setRange(fixedBytes, fixedBytes + mimeBytes.length, mimeBytes);
    final int nameOffset = fixedBytes + mimeBytes.length;
    out.setRange(nameOffset, nameOffset + nameBytes.length, nameBytes);
    if (hasThumb) {
      final int thumbOffset = nameOffset + nameBytes.length;
      view.setUint32(thumbOffset, thumb.bytes.length, Endian.big);
      out.setRange(
        thumbOffset + kFileThumbnailLengthBytes,
        thumbOffset + kFileThumbnailLengthBytes + thumb.bytes.length,
        thumb.bytes,
      );
      if (hasDims) {
        final int dimsOffset =
            thumbOffset + kFileThumbnailLengthBytes + thumb.bytes.length;
        view.setUint16(dimsOffset, thumb.width, Endian.big);
        view.setUint16(dimsOffset + 2, thumb.height, Endian.big);
      }
    }
    return out;
  }

  FileAttachment decode(Uint8List bytes) {
    if (bytes.length < fixedBytes) {
      throw const InvalidPayload('descriptor de archivo truncado');
    }
    final int version = bytes[0];
    if (version != kFileAttachmentVersionV1 &&
        version != kFileAttachmentVersionV2 &&
        version != kFileAttachmentVersionV3) {
      throw UnsupportedVersion('FileAttachment v$version no soportado');
    }
    final int flags = bytes[1];
    if (version == kFileAttachmentVersionV1 && flags != 0) {
      throw const UnsupportedFlags('flags debe ser 0 en FileAttachment v1');
    }
    if (version != kFileAttachmentVersionV1 &&
        (flags & ~kFileAttachmentFlagThumbnail) != 0) {
      throw const UnsupportedFlags('flags desconocidos en FileAttachment');
    }
    final bool hasThumb = (flags & kFileAttachmentFlagThumbnail) != 0;
    if (version != kFileAttachmentVersionV1 && !hasThumb) {
      throw const InvalidPayload('descriptor con miniatura esperada');
    }
    // Solo la v3 transporta el tamaño real del medio.
    final bool hasDims = hasThumb && version == kFileAttachmentVersionV3;

    final view = ByteData.sublistView(bytes);
    final int mimeLength = view.getUint16(2, Endian.big);
    final int nameLength = view.getUint16(4, Endian.big);
    if (mimeLength > kMaxMimeBytes) {
      throw const InvalidPayload('mimeType demasiado largo');
    }
    if (nameLength > kMaxFileNameBytes) {
      throw const InvalidPayload('name demasiado largo');
    }
    final int base = fixedBytes + mimeLength + nameLength;
    int thumbLength = 0;
    if (hasThumb) {
      if (bytes.length < base + kFileThumbnailLengthBytes) {
        throw const InvalidPayload('descriptor de archivo truncado');
      }
      thumbLength = view.getUint32(base, Endian.big);
      if (thumbLength == 0 || thumbLength > kMaxThumbnailBytes) {
        throw InvalidPayload('miniatura fuera de rango: $thumbLength');
      }
    }
    final int expected =
        base +
        (hasThumb
            ? kFileThumbnailLengthBytes +
                  thumbLength +
                  (hasDims ? kFileThumbnailSizeBytes : 0)
            : 0);
    if (expected != bytes.length) {
      throw const InvalidPayload('longitudes de descriptor inconsistentes');
    }
    final int size = view.getUint64(6, Endian.big);
    if (size > kMaxAttachmentBytes) {
      throw InvalidPayload('sizeBytes fuera de rango: $size');
    }

    final String mimeType = _decodeText(
      Uint8List.sublistView(bytes, fixedBytes, fixedBytes + mimeLength),
      'mimeType',
    );
    final String name = _decodeText(
      Uint8List.sublistView(bytes, fixedBytes + mimeLength, base),
      'name',
    );

    MediaThumbnail? thumbnail;
    if (hasThumb) {
      final int thumbStart = base + kFileThumbnailLengthBytes;
      thumbnail = MediaThumbnail(
        bytes: Uint8List.fromList(
          Uint8List.sublistView(bytes, thumbStart, thumbStart + thumbLength),
        ),
        width: hasDims
            ? view.getUint16(thumbStart + thumbLength, Endian.big)
            : 0,
        height: hasDims
            ? view.getUint16(thumbStart + thumbLength + 2, Endian.big)
            : 0,
      );
    }

    return FileAttachment(
      fileKey: Uint8List.fromList(Uint8List.sublistView(bytes, 14, 46)),
      nonce: Uint8List.fromList(Uint8List.sublistView(bytes, 46, 70)),
      objectId: Uint8List.fromList(Uint8List.sublistView(bytes, 70, 86)),
      recipientHint: Uint8List.fromList(
        Uint8List.sublistView(bytes, 86, 102),
      ),
      sizeBytes: size,
      mimeType: mimeType,
      name: name,
      thumbnail: thumbnail,
    );
  }

  static List<int> _encodeText(String value, int max, String field) {
    final List<int> encoded = utf8.encode(value);
    if (encoded.isEmpty) {
      throw InvalidPayload('$field no puede estar vacío');
    }
    if (encoded.length > max) {
      throw InvalidPayload('$field excede $max bytes');
    }
    return encoded;
  }

  static String _decodeText(Uint8List bytes, String field) {
    if (bytes.isEmpty) {
      throw InvalidPayload('$field no puede estar vacío');
    }
    try {
      return utf8.decode(bytes);
    } on FormatException {
      throw InvalidPayload('$field no es UTF-8 válido');
    }
  }
}

/// Alias conservado por compatibilidad de nombre con la versión inicial del
/// codec (que solo entendía v1). Hoy admite v1 y v2.
typedef FileAttachmentCodecV1 = FileAttachmentCodec;
