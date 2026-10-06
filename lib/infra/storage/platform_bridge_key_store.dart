import 'dart:typed_data';

// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals

import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/contracts/key_store.dart';
import 'package:qbola/domain/contracts/platform_bridge.dart';

/// Alias estable bajo el que se custodia la DMK (el `handle` == alias).
const String kDmkAlias = 'qbola.dmk';

/// Alias bajo el que se custodia el PIN del **desbloqueo rápido con biometría**.
///
/// Separado de [kDmkAlias] para poder borrarlo (al desactivar la biometría o el
/// PIN) sin tocar la DMK.
const String kBiometricPinAlias = 'qbola.biometric_pin';

/// Alias bajo el que se custodia el **estado del relay** (P2.2, 3.4).
///
/// Guarda, como un único blob JSON, la sesión anónima de Supabase (incluido el
/// `refresh_token`) y el `deviceId` de esta instalación. Separado de la DMK: el
/// relay puede reiniciarse (nueva sesión/dispositivo) sin tocar la identidad.
const String kRelayStateAlias = 'qbola.relay_state';

/// [KeyStore] sobre un [PlatformBridge] respaldado por hardware (P1.6).
///
/// K3: sin respaldo hardware `store`/`load` fallan de forma **explícita**
/// ([KeyStoreUnavailable]); no hay fallback silencioso a software.
/// `delete` no exige hardware (si no hay nada guardado, es un no-op).
///
/// K11 (override de desarrollo): con `allowSoftwareKeyStore: true` se omite el
/// requisito de hardware. **Solo** se activa en builds de debug y con un
/// `--dart-define` explícito; nunca en release.
final class PlatformBridgeKeyStore implements KeyStore {
  PlatformBridgeKeyStore({
    required PlatformBridge bridge,
    String alias = kDmkAlias,
    bool allowSoftwareKeyStore = false,
  }) : _bridge = bridge,
       _alias = alias,
       _allowSoftwareKeyStore = allowSoftwareKeyStore;

  final PlatformBridge _bridge;
  final String _alias;
  final bool _allowSoftwareKeyStore;

  @override
  Future<bool> isHardwareBackedAvailable() =>
      _bridge.isHardwareBackedStorageAvailable();

  @override
  Future<void> storeMasterKey(Uint8List masterKey) async {
    await _requireHardware();
    await _bridge.wrapKey(key: masterKey, alias: _alias);
  }

  @override
  Future<Uint8List?> loadMasterKey() async {
    await _requireHardware();
    return _bridge.unwrapKey(handle: _alias);
  }

  @override
  Future<void> deleteMasterKey() => _bridge.deleteKey(handle: _alias);

  Future<void> _requireHardware() async {
    if (_allowSoftwareKeyStore) {
      return;
    }
    if (!await _bridge.isHardwareBackedStorageAvailable()) {
      throw const KeyStoreUnavailable(
        'no hay almacén de claves respaldado por hardware; '
        'se requiere para custodiar la DMK',
      );
    }
  }
}
