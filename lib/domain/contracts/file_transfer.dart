import 'dart:typed_data';

import 'package:qbola/domain/models/file_attachment.dart';

/// Notificación de avance de una descarga.
///
/// [received] son los bytes ya recibidos y [total] el tamaño total anunciado por
/// el servidor (`null` si no lo declara). Se invoca también con `received == 0`
/// al arrancar. Es puro cálculo: el dominio no sabe de UI ni de red.
typedef FileDownloadProgress = void Function(int received, int? total);

/// Notificación de avance de una **subida**.
///
/// [sent] son los bytes ya entregados al transporte y [total] el tamaño total
/// que se va a enviar (normalmente conocido). Se invoca también con `sent == 0`
/// al arrancar. Permite que la interfaz muestre el **porcentaje de envío**, igual
/// que [FileDownloadProgress] hace con la descarga.
typedef FileUploadProgress = void Function(int sent, int? total);

/// Puerto del **relay de objetos ciego** (adjuntos grandes).
///
/// El contenido **nunca** viaja en claro: [upload] cifra en el cliente con una
/// clave aleatoria por archivo y deposita solo ciphertext en el bucket; [download]
/// lo trae y lo descifra. El servidor no conoce claves ni contenido.
///
/// El único dato que cruza el relay de sobres es el [FileAttachment] (descriptor
/// diminuto), y lo hace **dentro** del `Envelope v1` ya cifrado E2E.
abstract class FileTransfer {
  /// Cifra [bytes], lo deposita en el buzón de [recipientHint] y devuelve el
  /// descriptor que el destinatario necesita para recuperarlo.
  ///
  /// [onProgress] recibe el avance real de la transferencia sin cambiar el
  /// contrato: quien no lo necesite lo omite.
  Future<FileAttachment> upload({
    required Uint8List bytes,
    required String name,
    required String mimeType,
    required Uint8List recipientHint,
    FileUploadProgress? onProgress,
  });

  /// Descarga y descifra el archivo descrito por [attachment].
  ///
  /// [onProgress] recibe el avance real de la transferencia sin cambiar el
  /// contrato: quien no lo necesite lo omite.
  Future<Uint8List> download(
    FileAttachment attachment, {
    FileDownloadProgress? onProgress,
  });

  /// Elimina el objeto del bucket (limpieza best-effort del emisor).
  Future<void> delete(FileAttachment attachment);
}
