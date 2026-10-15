import 'dart:typed_data';

/// Puerto hacia capacidades nativas de plataforma.
///
/// Android Keystore / iOS Keychain-Secure Enclave, BLE, Wi-Fi Direct y
/// ejecución en background se expondrán por aquí. P0 no implementa ninguna
/// integración (D9 REQUIERE PoC).
abstract class PlatformBridge {
  /// Indica si hay almacén de claves respaldado por hardware.
  Future<bool> isHardwareBackedStorageAvailable();

  /// Envuelve [key] y devuelve un handle opaco gestionado por la plataforma.
  Future<String> wrapKey({required Uint8List key, required String alias});

  /// Recupera la clave asociada a [handle], o `null` si no existe.
  Future<Uint8List?> unwrapKey({required String handle});

  /// Elimina la clave asociada a [handle].
  Future<void> deleteKey({required String handle});

  /// `true` si la app puede escribir en el **almacenamiento público** (Android:
  /// permiso «Acceso a todos los archivos»). En el resto de plataformas, `true`.
  Future<bool> hasAllFilesAccess();

  /// Abre los ajustes del sistema para conceder el acceso al almacenamiento
  /// público. No espera al resultado: el llamador vuelve a comprobar
  /// [hasAllFilesAccess] cuando el usuario regresa.
  Future<void> requestAllFilesAccess();
}
