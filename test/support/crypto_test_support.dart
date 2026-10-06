import 'dart:io';
import 'dart:typed_data';

/// Utilidades exclusivas de tests para el backend libsodium.
///
/// Resuelve la ruta del binario nativo:
///  - variable de entorno `QBOLA_LIBSODIUM_PATH` (útil en CI);
///  - binario vendorizado en Windows (PoC local).
/// Si no encuentra ninguna, devuelve `null` y deja que el loader use el nombre
/// estándar de la plataforma.
String? resolveLibsodiumPath() {
  final env = Platform.environment['QBOLA_LIBSODIUM_PATH'];
  if (env != null && env.isNotEmpty) {
    return env;
  }

  if (Platform.isWindows) {
    const candidates = <String>[
      'tool/libsodium/windows/Release/v143/libsodium.dll',
      'tool/libsodium/windows/Release/v142/libsodium.dll',
    ];
    for (final candidate in candidates) {
      final file = File(candidate);
      if (file.existsSync()) {
        return file.absolute.path;
      }
    }
  }

  return null;
}

/// Decodifica una cadena hexadecimal a bytes.
Uint8List hexToBytes(String hex) {
  final result = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < result.length; i++) {
    result[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return result;
}

/// Codifica bytes a una cadena hexadecimal en minúsculas.
String bytesToHex(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
