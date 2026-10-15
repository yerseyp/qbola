import 'dart:typed_data';

import 'package:qbola/domain/contracts/file_transfer.dart';
import 'package:qbola/domain/models/file_attachment.dart';
import 'package:qbola/infra/storage/attachment_cache.dart';

/// Resuelve el contenido **descifrado** de un adjunto con el orden que ahorra
/// datos: **caché persistente primero** y, solo si no está, descarga del relay.
///
/// Es pequeña y sin estado propio a propósito: así la garantía central de Qbolá
/// —*un archivo ya descargado no vuelve a consumir datos*— se puede probar con
/// un [FileTransfer] falso y una caché real sobre un directorio temporal.
final class AttachmentLoader {
  AttachmentLoader({required this.cache, required this.files});

  final AttachmentCache cache;
  final FileTransfer files;

  /// Devuelve los bytes de [attachment], sirviéndolos de la caché si ya están.
  ///
  /// Lanza si la descarga falla (el llamador decide cómo avisar). Al descargar,
  /// **guarda** el resultado para que la próxima vez no haya red de por medio.
  ///
  /// [onSource] informa de **dónde** salieron los bytes: `true` si de la caché
  /// (sin red) o `false` si hubo descarga. Sirve para medir el consumo real.
  Future<Uint8List> load(
    FileAttachment attachment, {
    String messageId = '',
    FileDownloadProgress? onProgress,
    void Function(bool fromCache)? onSource,
  }) async {
    final Uint8List? cached = await cache.read(attachment.objectPath);
    if (cached != null) {
      onSource?.call(true);
      return cached;
    }
    final Uint8List bytes = await files.download(
      attachment,
      onProgress: onProgress,
    );
    onSource?.call(false);
    await cache.put(
      objectPath: attachment.objectPath,
      messageId: messageId,
      bytes: bytes,
    );
    return bytes;
  }
}
