// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/contracts/file_transfer.dart';
import 'package:qbola/domain/models/file_attachment.dart';
import 'package:qbola/infra/crypto/crypto_worker.dart';
import 'package:supabase/supabase.dart';

/// Nombre del bucket privado del relay de objetos (ver migración 0026).
const String kQbolaFilesBucket = 'qbola-files';

/// Vigencia de la URL firmada con la que se hace el streaming de descarga.
///
/// Debe cubrir el tiempo de la transferencia; si expira a mitad, la descarga se
/// corta y el usuario puede reintentar (se pide una URL nueva).
const int _signedUrlTtlSeconds = 60 * 60;

/// Frontera del `multipart/form-data` de subida. Es fija porque cada petición es
/// efímera y de un solo uso; se expone (junto con los constructores del cuerpo)
/// para poder verificarla en tests sin red.
const String uploadMultipartBoundary = 'qbola-upload-7MA4YWxkTrZu0gW';

/// Parte del cuerpo `multipart/form-data` **previa** al archivo: el campo
/// `cacheControl` y las cabeceras del fichero (nombre vacío, igual que el SDK de
/// Supabase). Se replica el formato del SDK para que el servidor lo acepte.
List<int> buildUploadPreamble(String boundary) => utf8.encode(
  '--$boundary\r\n'
  'content-disposition: form-data; name="cacheControl"\r\n'
  '\r\n'
  '0\r\n'
  '--$boundary\r\n'
  'content-disposition: form-data; name=""; filename=""\r\n'
  'content-type: application/octet-stream\r\n'
  '\r\n',
);

/// Cierre del cuerpo `multipart/form-data` (tras el archivo).
List<int> buildUploadEpilogue(String boundary) =>
    utf8.encode('\r\n--$boundary--\r\n');

/// Implementación real del [FileTransfer] sobre **Supabase Storage**.
///
/// El relay de objetos sigue siendo **ciego**: aquí solo se mueven bytes
/// cifrados. La clave de cada archivo es aleatoria y viaja únicamente dentro del
/// `Envelope v1` (E2E); el servidor jamás la ve ni puede descifrar el objeto.
///
/// Formato del objeto en el bucket: `ciphertext||tag` (sin framing propio), ya
/// que la clave y el nonce viajan en el descriptor, no dentro del objeto.
final class SupabaseFileStore implements FileTransfer {
  SupabaseFileStore({
    required SupabaseClient supabase,
    required CryptoProvider crypto,
    String bucket = kQbolaFilesBucket,
    CryptoWorker? worker,
  }) : _supabase = supabase,
       _crypto = crypto,
       _bucket = bucket,
       _worker = worker;

  final SupabaseClient _supabase;
  final CryptoProvider _crypto;
  final String _bucket;

  /// Worker opcional (PE3): el AEAD de subida/descarga (adjuntos de hasta ~50 MiB)
  /// se ejecuta fuera del hilo de UI. Si es `null`, se usa [_crypto] en línea.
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

    // Subida **por streaming**, para informar del avance real igual que la
    // descarga. Si el transporte propio falla, se reintenta una sola vez con el
    // SDK de Supabase (sin progreso): la corrección del envío manda.
    try {
      await _uploadStreamed(attachment, ciphertext, onProgress);
    } catch (_) {
      await _uploadWithSdk(attachment, ciphertext);
      onProgress?.call(ciphertext.length, ciphertext.length);
    }
    return attachment;
  }

  /// Ruta por la que el SDK de Supabase deposita el objeto.
  ///
  /// El SDK usa `POST <storageUrl>/object/<bucket>/<path>` con
  /// `multipart/form-data`; se replica aquí para poder **contar los bytes**
  /// enviados.
  Future<void> _uploadStreamed(
    FileAttachment attachment,
    Uint8List ciphertext,
    FileUploadProgress? onProgress,
  ) async {
    final StorageFileApi api = _supabase.storage.from(_bucket);
    final List<int> preamble = buildUploadPreamble(uploadMultipartBoundary);
    final List<int> epilogue = buildUploadEpilogue(uploadMultipartBoundary);

    final HttpClient client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final HttpClientRequest request = await client.postUrl(
        Uri.parse(_objectUrl(api, attachment.objectPath)),
      );
      // Cabeceras de autenticación del SDK (apikey + Authorization).
      api.headers.forEach(request.headers.set);
      request.headers.set(
        'content-type',
        'multipart/form-data; boundary=$uploadMultipartBoundary',
      );
      request.headers.set('x-upsert', 'false');
      request.headers.set('cache-control', '0');
      request.headers.contentLength =
          preamble.length + ciphertext.length + epilogue.length;

      // El avance se mide sobre el **ciphertext** (los ~200 B del multipart son
      // ruido): así el porcentaje es comparable entre la subida propia y el
      // respaldo del SDK.
      final int total = ciphertext.length;
      int sent = 0;
      onProgress?.call(0, total);
      request.add(preamble);
      const int chunkBytes = 64 * 1024;
      for (int offset = 0; offset < total; offset += chunkBytes) {
        final int end = offset + chunkBytes < total ? offset + chunkBytes : total;
        request.add(Uint8List.sublistView(ciphertext, offset, end));
        sent = end;
        onProgress?.call(sent, total);
      }
      request.add(epilogue);

      final HttpClientResponse response = await request.close();
      await response.drain<void>();
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw TransportUnavailable(
          'no se pudo depositar el archivo (${response.statusCode})',
        );
      }
    } on TransportUnavailable {
      rethrow;
    } catch (_) {
      throw const TransportUnavailable('no se pudo depositar el archivo');
    } finally {
      client.close(force: true);
    }
  }

  /// Respaldo con el SDK (sin progreso), por si el transporte propio es
  /// rechazado en alguna plataforma.
  Future<void> _uploadWithSdk(
    FileAttachment attachment,
    Uint8List ciphertext,
  ) async {
    try {
      await _supabase.storage
          .from(_bucket)
          .uploadBinary(
            attachment.objectPath,
            ciphertext,
            fileOptions: const FileOptions(
              upsert: false,
              cacheControl: '0',
              contentType: 'application/octet-stream',
            ),
          );
    } on StorageException catch (e) {
      throw TransportUnavailable(
        'no se pudo depositar el archivo (${e.statusCode ?? '-'})',
      );
    } catch (_) {
      throw const TransportUnavailable('no se pudo depositar el archivo');
    }
  }

  @override
  Future<Uint8List> download(
    FileAttachment attachment, {
    FileDownloadProgress? onProgress,
  }) async {
    final Uint8List ciphertext = await _downloadCiphertext(
      attachment,
      onProgress,
    );

    try {
      return _aeadDecrypt(
        ciphertext: ciphertext,
        key: attachment.fileKey,
        nonce: attachment.nonce,
        aad: _aad(attachment.objectIdHex),
      );
    } catch (_) {
      throw const DecryptionFailed('no se pudo descifrar el archivo');
    }
  }

  /// Trae el ciphertext del bucket **por streaming**, informando del avance.
  ///
  /// Se descarga desde una URL firmada con el cliente HTTP del sistema (no vía
  /// `storage.download`, que bufferiza todo el archivo y no expone progreso).
  /// El descifrado sigue siendo local; el servidor solo ve ciphertext.
  Future<Uint8List> _downloadCiphertext(
    FileAttachment attachment,
    FileDownloadProgress? onProgress,
  ) async {
    // Diagnóstico (solo debug) del 404 de descarga: Storage responde
    // `Object not found` con `statusCode=404` tanto si el objeto no existe como
    // si la RLS lo deniega; además lo devuelve cuando la petición va **sin
    // sesión** (el SDK cae a la `anon key`). Se registra la sesión del cliente
    // en el momento de firmar para distinguir el caso.
    final Session? session = _supabase.auth.currentSession;
    debugPrint(
      '[QBOLA-FILE] sign path=${attachment.objectPath} '
      'uid=${session?.user.id ?? 'SIN-SESION'} exp=${session?.expiresAt}',
    );

    final String signedUrl;
    try {
      signedUrl = await _supabase.storage
          .from(_bucket)
          .createSignedUrl(attachment.objectPath, _signedUrlTtlSeconds);
    } on StorageException catch (e) {
      debugPrint(
        '[QBOLA-FILE] sign falló path=${attachment.objectPath} '
        'status=${e.statusCode} uid=${session?.user.id ?? 'SIN-SESION'}',
      );
      throw TransportUnavailable(
        'no se pudo descargar el archivo (${e.statusCode ?? '-'})',
      );
    } catch (e) {
      debugPrint(
        '[QBOLA-FILE] sign falló path=${attachment.objectPath} err=$e',
      );
      throw const TransportUnavailable('no se pudo descargar el archivo');
    }

    final HttpClient client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    try {
      final HttpClientResponse response = await (await client.getUrl(
        Uri.parse(signedUrl),
      )).close();
      if (response.statusCode != HttpStatus.ok) {
        debugPrint(
          '[QBOLA-FILE] GET falló path=${attachment.objectPath} '
          'status=${response.statusCode}',
        );
        throw TransportUnavailable(
          'no se pudo descargar el archivo (${response.statusCode})',
        );
      }
      final int? total = response.contentLength > 0
          ? response.contentLength
          : null;
      final BytesBuilder builder = BytesBuilder(copy: false);
      int received = 0;
      onProgress?.call(0, total);
      await for (final List<int> chunk in response) {
        builder.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
      return builder.takeBytes();
    } on TransportUnavailable {
      rethrow;
    } catch (_) {
      throw const TransportUnavailable('no se pudo descargar el archivo');
    } finally {
      client.close(force: true);
    }
  }

  @override
  Future<void> delete(FileAttachment attachment) async {
    try {
      await _supabase.storage.from(_bucket).remove(<String>[
        attachment.objectPath,
      ]);
    } catch (_) {
      // Limpieza best-effort: un objeto huérfano es inocuo (ciphertext sin clave).
    }
  }

  /// URL de subida del objeto, con la misma forma que usa el SDK
  /// (`<storageUrl>/object/<bucket>/<path>`), codificando cada segmento.
  String _objectUrl(StorageFileApi api, String objectPath) {
    final String encoded = Uri(pathSegments: objectPath.split('/')).path;
    return '${api.url}/object/${api.bucketId ?? _bucket}/$encoded';
  }

  /// AAD del objeto: ata el ciphertext a su identificador.
  Uint8List _aad(String objectIdHex) =>
      Uint8List.fromList(utf8.encode('$kFileAttachmentAadPrefix$objectIdHex'));

  /// AEAD fuera del hilo de UI si hay worker (PE3); si no, en línea.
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
