// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals

import 'dart:convert';
import 'dart:typed_data';

import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/contracts/blob_channel.dart';
import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/contracts/file_transfer.dart';
import 'package:qbola/domain/models/file_attachment.dart';
import 'package:qbola/infra/crypto/crypto_worker.dart';

/// Implementación del [FileTransfer] para el camino **Nearby/P2P** (C9.11).
///
/// Sustituye el bucket central por una transferencia **directa entre peers**: el
/// archivo se cifra en el cliente con una clave aleatoria por archivo y solo se
/// mueven bytes cifrados por el [BlobChannel]. El descriptor [FileAttachment]
/// (con la clave y el nonce) sigue viajando dentro del `Envelope v1` E2E, así que
/// el peer receptor —y cualquier relay— **nunca** ve el contenido.
///
/// Direccionamiento: el destinatario se resuelve a partir de su `recipientHint`
/// con [resolvePeerAddress] (p. ej. desde el directorio de peers descubiertos).
/// Si no hay dirección, la operación falla con [StorageFailure]: no hay ruta
/// directa.
final class PeerFileTransfer implements FileTransfer {
  PeerFileTransfer({
    required BlobChannel channel,
    required CryptoProvider crypto,
    required String? Function(Uint8List recipientHint) resolvePeerAddress,
    CryptoWorker? worker,
  }) : _channel = channel,
       _crypto = crypto,
       _resolvePeerAddress = resolvePeerAddress,
       _worker = worker;

  final BlobChannel _channel;
  final CryptoProvider _crypto;
  final String? Function(Uint8List recipientHint) _resolvePeerAddress;

  /// Worker opcional (PE3): el AEAD de adjuntos grandes fuera del hilo de UI.
  final CryptoWorker? _worker;

  @override
  Future<FileAttachment> upload({
    required Uint8List bytes,
    required String name,
    required String mimeType,
    required Uint8List recipientHint,
    FileUploadProgress? onProgress,
  }) async {
    if (bytes.isEmpty) {
      throw const StorageFailure('el archivo está vacío');
    }
    if (bytes.length > kMaxAttachmentBytes) {
      throw const StorageFailure('el archivo supera el tamaño máximo');
    }
    if (recipientHint.length != kFileAttachmentHintBytes) {
      throw const StorageFailure('hint de destinatario inválido');
    }
    final String? address = _resolvePeerAddress(recipientHint);
    if (address == null) {
      throw const StorageFailure(
        'el destinatario no está cerca: no hay ruta directa',
      );
    }

    final Uint8List objectId = _crypto.secureRandomBytes(kFileObjectIdBytes);
    final Uint8List key = _crypto.secureRandomBytes(_crypto.aeadKeyBytes);
    final Uint8List nonce = _crypto.secureRandomBytes(_crypto.aeadNonceBytes);
    final FileAttachment attachment = FileAttachment(
      fileKey: key,
      nonce: nonce,
      objectId: objectId,
      recipientHint: recipientHint,
      sizeBytes: bytes.length,
      mimeType: mimeType,
      name: name,
    );

    final Uint8List ciphertext = await _aeadEncrypt(
      plaintext: bytes,
      key: key,
      nonce: nonce,
      aad: _aad(attachment.objectIdHex),
    );
    await _channel.send(
      peerAddress: address,
      objectIdHex: attachment.objectIdHex,
      bytes: ciphertext,
      onProgress: onProgress,
    );
    return attachment;
  }

  @override
  Future<Uint8List> download(
    FileAttachment attachment, {
    FileDownloadProgress? onProgress,
  }) async {
    final String? address = _resolvePeerAddress(attachment.recipientHint);
    if (address == null) {
      throw const StorageFailure('el remitente no está cerca: no hay ruta directa');
    }
    final Uint8List ciphertext = await _channel.fetch(
      peerAddress: address,
      objectIdHex: attachment.objectIdHex,
      onProgress: onProgress,
    );
    return _aeadDecrypt(
      ciphertext: ciphertext,
      key: attachment.fileKey,
      nonce: attachment.nonce,
      aad: _aad(attachment.objectIdHex),
    );
  }

  /// No hay bucket central que limpiar: un blob P2P es efímero en el peer.
  @override
  Future<void> delete(FileAttachment attachment) async {}

  Uint8List _aad(String objectIdHex) =>
      Uint8List.fromList(utf8.encode('$kFileAttachmentAadPrefix$objectIdHex'));

  Future<Uint8List> _aeadEncrypt({
    required Uint8List plaintext,
    required Uint8List key,
    required Uint8List nonce,
    required Uint8List aad,
  }) {
    final CryptoWorker? worker = _worker;
    if (worker == null) {
      return Future<Uint8List>.value(
        _crypto.aeadEncrypt(
          plaintext: plaintext,
          key: key,
          nonce: nonce,
          aad: aad,
        ),
      );
    }
    return worker.aeadEncrypt(
      plaintext: plaintext,
      key: key,
      nonce: nonce,
      aad: aad,
    );
  }

  Future<Uint8List> _aeadDecrypt({
    required Uint8List ciphertext,
    required Uint8List key,
    required Uint8List nonce,
    required Uint8List aad,
  }) {
    final CryptoWorker? worker = _worker;
    if (worker == null) {
      return Future<Uint8List>.value(
        _crypto.aeadDecrypt(
          ciphertext: ciphertext,
          key: key,
          nonce: nonce,
          aad: aad,
        ),
      );
    }
    return worker.aeadDecrypt(
      ciphertext: ciphertext,
      key: key,
      nonce: nonce,
      aad: aad,
    );
  }
}
