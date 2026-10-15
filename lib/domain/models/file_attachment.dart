import 'dart:typed_data';

import 'package:qbola/core/codec/byte_utils.dart';
import 'package:qbola/domain/models/envelope_constants.dart'
    show kAeadKeyBytes, kAeadTagBytes, kHintBytes, kNonceBytes;

/// Versión del descriptor de archivo adjunto.
const int kFileAttachmentVersionV1 = 1;

/// Versión 2: añade una **miniatura opcional** incrustada (imagen o primer
/// fotograma del vídeo) para que ambas partes la vean al instante, sin descargar
/// el archivo completo. Los descriptores sin miniatura siguen siendo v1.
const int kFileAttachmentVersionV2 = 2;

/// Versión 3: igual que la v2 pero la miniatura incluye el **tamaño real del
/// medio** (ancho × alto). Permite reservar la forma correcta en la burbuja
/// antes de tener la imagen (sin deformarla y sin saltos al hacer scroll).
const int kFileAttachmentVersionV3 = 3;

/// Bandera de `flags` (bit 0) en v2/v3: el descriptor incluye miniatura.
const int kFileAttachmentFlagThumbnail = 0x01;

/// Tope de la miniatura incrustada (bytes). Pequeña a propósito: viaja **inline**
/// dentro del sobre (≤64 KB) junto al resto del descriptor.
const int kMaxThumbnailBytes = 24 * 1024;

/// Longitud del campo `thumbLength` (u32) que precede a la miniatura.
const int kFileThumbnailLengthBytes = 4;

/// Longitud del bloque `thumbWidth` + `thumbHeight` (u16 cada uno) de la v3.
const int kFileThumbnailSizeBytes = 4;

/// **Miniatura de un adjunto**: bytes de la vista previa + tamaño real del medio.
///
/// El tamaño real (no el de la miniatura) es el que fija la forma de la burbuja:
/// así la vista previa nunca se deforma y ocupa el mismo espacio tanto antes
/// como después de cargar la imagen.
final class MediaThumbnail {
  MediaThumbnail({
    required Uint8List bytes,
    this.width = 0,
    this.height = 0,
  }) : bytes = Uint8List.fromList(bytes);

  /// Bytes de la vista previa (JPEG/PNG).
  final Uint8List bytes;

  /// Ancho real del medio en píxeles (`0` = desconocido).
  final int width;

  /// Alto real del medio en píxeles (`0` = desconocido).
  final int height;

  /// `true` si se conoce la forma real del medio.
  bool get hasSize => width > 0 && height > 0;

  /// Relación de aspecto (ancho / alto), o `null` si se desconoce.
  double? get aspect => hasSize ? width / height : null;
}


/// Longitud del identificador aleatorio del objeto en el relay de objetos.
const int kFileObjectIdBytes = 16;

/// Tope de tamaño de un adjunto (bytes).
///
/// Coincide con el límite de objeto del bucket del relay, menos el tag AEAD: el
/// objeto que se deposita es el **cifrado** (`texto || tag`), así que el tope en
/// claro debe dejar ese margen para no ser rechazado al subir.
const int kMaxAttachmentBytes = 50 * 1024 * 1024 - kAeadTagBytes;

/// Longitud máxima del nombre de archivo transportado (UTF-8).
const int kMaxFileNameBytes = 200;

/// Longitud máxima del tipo MIME transportado (UTF-8).
const int kMaxMimeBytes = 128;

/// **Descriptor de archivo adjunto (FileAttachment v1).**
///
/// Es lo único que viaja por el relay de sobres: un documento diminuto (≈102 B
/// + nombre + MIME) que cabe de sobra en un `Envelope v1` (≤64 KB). Contiene la
/// clave y el nonce con los que el archivo real —cifrado— vive en el bucket del
/// relay. El servidor nunca ve esta clave: va cifrada E2E dentro del sobre.
///
/// El archivo se cifra con XChaCha20-Poly1305 usando [fileKey] y [nonce], con
/// AAD `qbl-file1:<objectIdHex>` (ata el ciphertext a su objeto).
final class FileAttachment {
  FileAttachment({
    required Uint8List fileKey,
    required Uint8List nonce,
    required Uint8List objectId,
    required Uint8List recipientHint,
    required this.sizeBytes,
    required this.mimeType,
    required this.name,
    this.thumbnail,
  }) : _fileKey = Uint8List.fromList(fileKey),
       _nonce = Uint8List.fromList(nonce),
       _objectId = Uint8List.fromList(objectId),
       _recipientHint = Uint8List.fromList(recipientHint);

  /// Clave AEAD del archivo (32 bytes). Secreta: solo la conocen las dos partes.
  final Uint8List _fileKey;

  /// Nonce AEAD (24 bytes).
  final Uint8List _nonce;

  /// Identificador aleatorio del objeto en el bucket (16 bytes).
  final Uint8List _objectId;

  /// Hint del **destinatario** (16 bytes): primer segmento de la ruta del objeto.
  final Uint8List _recipientHint;

  /// Tamaño del archivo en claro (bytes).
  final int sizeBytes;

  /// Tipo MIME del archivo en claro (p. ej. `image/jpeg`).
  final String mimeType;

  /// Nombre de archivo original (para mostrarlo y abrirlo).
  final String name;

  /// Miniatura opcional (bytes + tamaño real del medio). `null` para documentos
  /// o si no se pudo generar. Nunca sustituye al archivo: es solo la vista previa.
  final MediaThumbnail? thumbnail;

  Uint8List get fileKey => Uint8List.fromList(_fileKey);
  Uint8List get nonce => Uint8List.fromList(_nonce);
  Uint8List get objectId => Uint8List.fromList(_objectId);
  Uint8List get recipientHint => Uint8List.fromList(_recipientHint);

  /// Identificador del objeto en hexadecimal (minúsculas).
  String get objectIdHex => _hex(_objectId);

  /// Hint del destinatario en hexadecimal (minúsculas).
  String get recipientHintHex => _hex(_recipientHint);

  /// Ruta del objeto dentro del bucket: `<hint_destinatario>/<objeto>`.
  String get objectPath => '$recipientHintHex/$objectIdHex';

  @override
  bool operator ==(Object other) =>
      other is FileAttachment &&
      other.sizeBytes == sizeBytes &&
      other.mimeType == mimeType &&
      other.name == name &&
      bytesEqual(other._fileKey, _fileKey) &&
      bytesEqual(other._nonce, _nonce) &&
      bytesEqual(other._objectId, _objectId) &&
      bytesEqual(other._recipientHint, _recipientHint) &&
      _thumbEqual(other.thumbnail, thumbnail);

  @override
  int get hashCode => Object.hash(
    bytesHash(_fileKey),
    bytesHash(_nonce),
    bytesHash(_objectId),
    bytesHash(_recipientHint),
    sizeBytes,
    mimeType,
    name,
    thumbnail == null ? 0 : bytesHash(thumbnail!.bytes),
    thumbnail?.width,
    thumbnail?.height,
  );

  static bool _thumbEqual(MediaThumbnail? a, MediaThumbnail? b) {
    if (a == null || b == null) {
      return a == null && b == null;
    }
    return a.width == b.width &&
        a.height == b.height &&
        bytesEqual(a.bytes, b.bytes);
  }

  @override
  String toString() =>
      'FileAttachment($name, $mimeType, $sizeBytes bytes, ${_hex(_objectId)})';

  static String _hex(List<int> bytes) =>
      bytes.map((int b) => b.toRadixString(16).padLeft(2, '0')).join();
}

/// Nombre esperado del campo MIME/AAD del archivo (separación de dominio).
const String kFileAttachmentAadPrefix = 'qbl-file1:';

/// `contentType` del blob local que guarda el descriptor del adjunto.
const String kFileDescriptorContentType = 'application/x-qbola-file';

/// Tamaños nominales usados por el codec (no cambiar sin subir de versión).
const int kFileAttachmentKeyBytes = kAeadKeyBytes;
const int kFileAttachmentNonceBytes = kNonceBytes;
const int kFileAttachmentHintBytes = kHintBytes;
