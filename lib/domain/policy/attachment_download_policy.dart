/// Política de **ahorro de datos** para adjuntos.
///
/// Qbolá está pensado para redes móviles caras y lentas: **nada se descarga sin
/// que el usuario lo pida**, salvo imágenes pequeñas y solo cuando la red no es
/// medida. Es una función pura: no toca red, disco ni interfaz.
library;

import 'package:qbola/domain/models/connectivity.dart';
import 'package:qbola/domain/models/enums.dart';

/// Tamaño máximo de una imagen que se descarga **sola** en red no medida
/// (Wi-Fi/ethernet): 2 MiB.
const int kAutoImageUnmeteredBytes = 2 * 1024 * 1024;

/// Tamaño máximo de una imagen que se descarga **sola** en red medida
/// (datos móviles): 256 KiB.
const int kAutoImageMeteredBytes = 256 * 1024;

/// Cómo debe obtenerse el contenido de un adjunto.
enum AttachmentFetch {
  /// Ya está en la caché local: **nunca** se vuelve a descargar.
  cached,

  /// Puede descargarse en segundo plano (imagen pequeña en red adecuada).
  auto,

  /// Solo se descarga cuando el usuario lo pide (toca la tarjeta).
  manual,
}

/// Decide cómo obtener un adjunto.
///
/// Reglas (deliberadamente conservadoras):
///   * con copia local → [AttachmentFetch.cached];
///   * **imágenes**: `auto` solo si caben en el límite de la red actual
///     ([kAutoImageUnmeteredBytes] sin medir, [kAutoImageMeteredBytes] medida);
///   * **documentos, vídeo, audio, APK, ZIP y demás**: siempre
///     [AttachmentFetch.manual], incluso en Wi-Fi;
///   * sin internet, nunca `auto` (no tiene sentido intentarlo solos).
AttachmentFetch decideAttachmentFetch({
  required MessageContentType contentType,
  required int sizeBytes,
  required bool hasLocalCopy,
  required ConnectivityState connectivity,
}) {
  if (hasLocalCopy) {
    return AttachmentFetch.cached;
  }
  if (contentType != MessageContentType.image) {
    return AttachmentFetch.manual;
  }
  if (!connectivity.hasInternet) {
    return AttachmentFetch.manual;
  }
  final int limit = connectivity.isMetered
      ? kAutoImageMeteredBytes
      : kAutoImageUnmeteredBytes;
  return sizeBytes <= limit ? AttachmentFetch.auto : AttachmentFetch.manual;
}
