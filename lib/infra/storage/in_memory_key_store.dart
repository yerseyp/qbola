import 'dart:typed_data';

import 'package:qbola/domain/contracts/key_store.dart';

/// [KeyStore] en memoria.
///
/// Destinado a **tests y desarrollo en escritorio**. La DMK vive solo mientras
/// el proceso esté vivo y **nunca** se escribe en disco. No es apto para
/// producción: allí la DMK la protege el hardware (Android Keystore / iOS
/// Keychain), pendiente de PoC.
final class InMemoryKeyStore implements KeyStore {
  Uint8List? _masterKey;

  /// Permite simular disponibilidad de respaldo hardware en tests.
  bool hardwareBacked = false;

  @override
  Future<bool> isHardwareBackedAvailable() async => hardwareBacked;

  @override
  Future<void> storeMasterKey(Uint8List masterKey) async {
    _masterKey = Uint8List.fromList(masterKey);
  }

  @override
  Future<Uint8List?> loadMasterKey() async =>
      _masterKey == null ? null : Uint8List.fromList(_masterKey!);

  @override
  Future<void> deleteMasterKey() async {
    _masterKey = null;
  }
}
