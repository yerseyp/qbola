import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/infra/storage/supabase_file_store.dart';

/// La subida se hace **por streaming** para reportar el avance, replicando el
/// `multipart/form-data` que envía el SDK de Supabase. Estos tests fijan el
/// formato del cuerpo (sin red).
void main() {
  group('subida por streaming · cuerpo multipart', () {
    test('el preámbulo trae cacheControl y la parte del archivo', () {
      final String preamble = utf8.decode(
        buildUploadPreamble(uploadMultipartBoundary),
      );

      expect(preamble, startsWith('--$uploadMultipartBoundary\r\n'));
      expect(preamble, contains('name="cacheControl"'));
      expect(preamble, contains('\r\n0\r\n'));
      // Parte del archivo: nombre y nombre de fichero vacíos (como el SDK).
      expect(preamble, contains('name=""; filename=""'));
      expect(preamble, contains('content-type: application/octet-stream'));
      expect(preamble, endsWith('\r\n\r\n'));
    });

    test('el cierre termina la frontera', () {
      expect(
        utf8.decode(buildUploadEpilogue(uploadMultipartBoundary)),
        '\r\n--$uploadMultipartBoundary--\r\n',
      );
    });
  });
}
