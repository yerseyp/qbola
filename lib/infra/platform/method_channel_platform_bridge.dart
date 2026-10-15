import 'package:flutter/services.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/contracts/platform_bridge.dart';

/// Nombre del canal nativo de P1.6.
const String kPlatformChannelName = 'com.qbola/platform';

/// [PlatformBridge] sobre el canal de plataforma propio (P1.6).
///
/// Android: `AndroidKeyStore` (clave AES-256-GCM no exportable que envuelve el
/// secreto). iOS: Keychain `GenericPassword`. Mapea `PlatformException` a
/// errores de dominio: `KEYSTORE_UNAVAILABLE` → [KeyStoreUnavailable], el resto
/// → [StorageFailure].
final class MethodChannelPlatformBridge implements PlatformBridge {
  MethodChannelPlatformBridge({MethodChannel? channel})
    : _channel = channel ?? const MethodChannel(kPlatformChannelName);

  final MethodChannel _channel;

  @override
  Future<bool> isHardwareBackedStorageAvailable() async =>
      await _invoke<bool>('isHardwareBackedStorageAvailable') ?? false;

  @override
  Future<String> wrapKey({
    required Uint8List key,
    required String alias,
  }) async {
    final handle = await _invoke<String>('wrapKey', <String, Object>{
      'key': key,
      'alias': alias,
    });
    if (handle == null) {
      throw const StorageFailure('wrapKey no devolvió un handle');
    }
    return handle;
  }

  @override
  Future<Uint8List?> unwrapKey({required String handle}) =>
      _invoke<Uint8List?>('unwrapKey', <String, Object>{'handle': handle});

  @override
  Future<void> deleteKey({required String handle}) async {
    await _invoke<void>('deleteKey', <String, Object>{'handle': handle});
  }

  @override
  Future<bool> hasAllFilesAccess() async =>
      await _invoke<bool>('hasAllFilesAccess') ?? false;

  @override
  Future<void> requestAllFilesAccess() async {
    await _invoke<void>('requestAllFilesAccess');
  }

  Future<T?> _invoke<T>(String method, [Map<String, Object>? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException catch (error) {
      if (error.code == 'KEYSTORE_UNAVAILABLE') {
        throw KeyStoreUnavailable(
          error.message ?? 'el almacén de claves hardware no está disponible',
        );
      }
      throw StorageFailure(
        error.message ?? 'fallo del almacén de claves (${error.code})',
      );
    }
  }
}
