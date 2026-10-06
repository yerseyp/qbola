// PoC de plataforma del KeyStore hardware (P1.6).
//
// Objetivo: verificar en un dispositivo/emulador REAL que el canal
// `com.qbola/platform` funciona (store/load/delete) y qué reporta el sistema
// sobre el respaldo hardware.
//
// IMPORTANTE: un emulador NO es evidencia de respaldo hardware (su Keystore es
// software). La certificación TEE (DTO-K10) solo se obtiene en dispositivo
// físico.
//
// Ejecución:
//   flutter test integration_test/keystore_hardware_poc_test.dart -d <device>
//
// Persistencia entre procesos (criterio §7.3): usar fases.
//   1) flutter test integration_test/... -d <device> --dart-define=KEYSTORE_PHASE=store
//   2) flutter test integration_test/... -d <device> --dart-define=KEYSTORE_PHASE=verify
// (`store` deja la DMK guardada; `verify` —otro proceso— la recupera.)
//
// No forma parte del runtime de la aplicación.

// ignore_for_file: avoid_print

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/infra/platform/method_channel_platform_bridge.dart';
import 'package:qbola/infra/storage/platform_bridge_key_store.dart';

/// Fase del PoC: `roundtrip` (por defecto), `store` o `verify`.
const String _phase = String.fromEnvironment(
  'KEYSTORE_PHASE',
  defaultValue: 'roundtrip',
);

/// DMK de prueba determinista (no es un secreto real).
Uint8List _fixture() =>
    Uint8List.fromList(List<int>.generate(32, (i) => (i * 7 + 1) & 0xFF));

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  final bridge = MethodChannelPlatformBridge();

  test('PlatformBridge: capacidades y respaldo hardware', () async {
    final hardwareBacked = await bridge.isHardwareBackedStorageAvailable();
    print('QBOLA_POC keystore hardwareBacked=$hardwareBacked phase=$_phase');
    print(
      'QBOLA_POC nota=un emulador no es evidencia de respaldo hardware; '
      'la certificación TEE requiere dispositivo físico.',
    );
    // El canal debe responder siempre (true o false), no lanzar.
  });

  test('PlatformBridge: roundtrip store/load/delete', () async {
    final dmk = _fixture();
    await bridge.deleteKey(handle: kDmkAlias);
    expect(await bridge.unwrapKey(handle: kDmkAlias), isNull);

    final handle = await bridge.wrapKey(key: dmk, alias: kDmkAlias);
    expect(handle, kDmkAlias);

    final loaded = await bridge.unwrapKey(handle: kDmkAlias);
    expect(loaded, equals(dmk), reason: 'load debe devolver el secreto exacto');

    await bridge.deleteKey(handle: kDmkAlias);
    expect(await bridge.unwrapKey(handle: kDmkAlias), isNull);
  });

  test('PlatformBridge: persistencia entre procesos (fases)', () async {
    final dmk = _fixture();
    switch (_phase) {
      case 'store':
        await bridge.deleteKey(handle: kDmkAlias);
        await bridge.wrapKey(key: dmk, alias: kDmkAlias);
        expect(await bridge.unwrapKey(handle: kDmkAlias), equals(dmk));
      case 'verify':
        expect(
          await bridge.unwrapKey(handle: kDmkAlias),
          equals(dmk),
          reason: 'otro proceso debe recuperar la DMK guardada antes',
        );
      default:
        // roundtrip ya cubre el ciclo completo; nada que persistir aquí.
        expect(true, isTrue);
    }
  });

  test('política K3 coherente con el hardware reportado', () async {
    final store = PlatformBridgeKeyStore(bridge: bridge);
    final available = await store.isHardwareBackedAvailable();
    final dmk = _fixture();

    if (available) {
      await store.deleteMasterKey();
      await store.storeMasterKey(dmk);
      expect(await store.loadMasterKey(), equals(dmk));
      await store.deleteMasterKey();
      expect(await store.loadMasterKey(), isNull);
    } else {
      await expectLater(
        store.storeMasterKey(dmk),
        throwsA(isA<KeyStoreUnavailable>()),
        reason: 'sin hardware, store debe fallar de forma explícita',
      );
    }
  });
}
