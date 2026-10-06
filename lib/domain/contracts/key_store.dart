import 'dart:typed_data';

/// Puerto de almacenamiento seguro de claves.
///
/// Implementación prevista: Android Keystore / iOS Keychain-Secure Enclave,
/// con fallback seguro cuando el hardware no esté disponible.
/// D9 permanece REQUIERE PoC: P0 no implementa ninguna integración.
abstract class KeyStore {
  /// Indica si hay un almacén respaldado por hardware disponible.
  Future<bool> isHardwareBackedAvailable();

  /// Guarda la clave maestra de dispositivo (DMK).
  Future<void> storeMasterKey(Uint8List masterKey);

  /// Recupera la DMK, o `null` si no existe.
  Future<Uint8List?> loadMasterKey();

  /// Elimina la DMK.
  Future<void> deleteMasterKey();
}
