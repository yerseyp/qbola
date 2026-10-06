import 'dart:typed_data';

import 'package:qbola/domain/models/value_types.dart';

/// Puerto de almacenamiento de blobs cifrados (medios y archivos).
///
/// Cada blob se cifra con su propia clave, envuelta por la clave maestra de
/// dispositivo (DMK). P0 no incluye implementación real.
abstract class BlobStore {
  /// Almacena [bytes] y devuelve su referencia.
  Future<BlobRef> put(Uint8List bytes, {required String contentType});

  /// Recupera y descifra el blob referenciado.
  Future<Uint8List> read(BlobRef ref);

  /// Elimina el blob y sus metadatos.
  Future<void> delete(BlobRef ref);
}
