import 'dart:typed_data';

import 'package:qbola/domain/contracts/file_transfer.dart'
    show FileDownloadProgress, FileUploadProgress;

/// Canal de transferencia de blobs **entre peers** (C9.11).
///
/// Abstrae el transporte concreto (TCP en LAN, futuro BLE) para poder probar la
/// transferencia de adjuntos sin red. La implementación real solo mueve bytes
/// **ya cifrados**: no conoce claves ni contenido (relay ciego, spec §16).
abstract interface class BlobChannel {
  /// Envía [bytes] al peer [peerAddress], identificados por [objectIdHex].
  Future<void> send({
    required String peerAddress,
    required String objectIdHex,
    required Uint8List bytes,
    FileUploadProgress? onProgress,
  });

  /// Recupera del peer [peerAddress] el objeto [objectIdHex].
  Future<Uint8List> fetch({
    required String peerAddress,
    required String objectIdHex,
    FileDownloadProgress? onProgress,
  });
}
