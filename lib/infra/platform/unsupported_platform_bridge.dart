import 'dart:typed_data';

import 'package:qbola/domain/contracts/platform_bridge.dart';

/// Implementación de plataforma no soportada.
///
/// P0 no integra ningún almacén de claves ni API nativa (D9 REQUIERE PoC).
/// Este stub falla explícitamente en lugar de simular seguridad inexistente.
final class UnsupportedPlatformBridge implements PlatformBridge {
  const UnsupportedPlatformBridge();

  @override
  Future<bool> isHardwareBackedStorageAvailable() async => false;

  @override
  Future<String> wrapKey({required Uint8List key, required String alias}) async {
    throw UnsupportedError(
      'PlatformBridge no está implementado en P0 (D9 REQUIERE PoC).',
    );
  }

  @override
  Future<Uint8List?> unwrapKey({required String handle}) async {
    throw UnsupportedError(
      'PlatformBridge no está implementado en P0 (D9 REQUIERE PoC).',
    );
  }

  @override
  Future<void> deleteKey({required String handle}) async {
    throw UnsupportedError(
      'PlatformBridge no está implementado en P0 (D9 REQUIERE PoC).',
    );
  }

  @override
  Future<bool> hasAllFilesAccess() async => true;

  @override
  Future<void> requestAllFilesAccess() async {}
}
