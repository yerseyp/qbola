import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/contracts/platform_bridge.dart';
import 'package:qbola/infra/storage/platform_bridge_key_store.dart';

/// [PlatformBridge] falso en memoria, controlable, para tests de host.
final class _FakeBridge implements PlatformBridge {
  bool hardwareAvailable = true;

  final Map<String, Uint8List> items = <String, Uint8List>{};
  final List<String> calls = <String>[];

  @override
  Future<bool> isHardwareBackedStorageAvailable() async {
    calls.add('isHardwareBackedStorageAvailable');
    return hardwareAvailable;
  }

  @override
  Future<String> wrapKey({
    required Uint8List key,
    required String alias,
  }) async {
    calls.add('wrapKey:$alias');
    items[alias] = Uint8List.fromList(key);
    return alias;
  }

  @override
  Future<Uint8List?> unwrapKey({required String handle}) async {
    calls.add('unwrapKey:$handle');
    final value = items[handle];
    return value == null ? null : Uint8List.fromList(value);
  }

  @override
  Future<void> deleteKey({required String handle}) async {
    calls.add('deleteKey:$handle');
    items.remove(handle);
  }

  @override
  Future<bool> hasAllFilesAccess() async => true;

  @override
  Future<void> requestAllFilesAccess() async {}
}

Uint8List _dmk(int base) =>
    Uint8List.fromList(List<int>.generate(32, (i) => (base + i) & 0xFF));

void main() {
  late _FakeBridge bridge;
  late PlatformBridgeKeyStore keyStore;

  setUp(() {
    bridge = _FakeBridge();
    keyStore = PlatformBridgeKeyStore(bridge: bridge);
  });

  test('isHardwareBackedAvailable delega en el bridge', () async {
    expect(await keyStore.isHardwareBackedAvailable(), isTrue);
    bridge.hardwareAvailable = false;
    expect(await keyStore.isHardwareBackedAvailable(), isFalse);
  });

  test('store/load conservan exactamente el secreto', () async {
    final dmk = _dmk(10);
    await keyStore.storeMasterKey(dmk);

    final loaded = await keyStore.loadMasterKey();
    expect(loaded, isNotNull);
    expect(loaded, equals(dmk));
    expect(bridge.calls, contains('wrapKey:$kDmkAlias'));
    expect(bridge.calls, contains('unwrapKey:$kDmkAlias'));
  });

  test('load devuelve null si no hay nada guardado', () async {
    expect(await keyStore.loadMasterKey(), isNull);
  });

  test('delete deja load en null', () async {
    await keyStore.storeMasterKey(_dmk(1));
    expect(await keyStore.loadMasterKey(), isNotNull);

    await keyStore.deleteMasterKey();
    expect(await keyStore.loadMasterKey(), isNull);
    expect(bridge.calls, contains('deleteKey:$kDmkAlias'));
  });

  test('sin hardware: store falla explícito (KeyStoreUnavailable)', () async {
    bridge.hardwareAvailable = false;
    await expectLater(
      keyStore.storeMasterKey(_dmk(1)),
      throwsA(isA<KeyStoreUnavailable>()),
    );
    expect(bridge.items, isEmpty);
  });

  test('sin hardware: load falla explícito (KeyStoreUnavailable)', () async {
    bridge.hardwareAvailable = false;
    await expectLater(
      keyStore.loadMasterKey(),
      throwsA(isA<KeyStoreUnavailable>()),
    );
  });

  test('sin hardware: delete no falla (no-op)', () async {
    bridge.hardwareAvailable = false;
    await expectLater(keyStore.deleteMasterKey(), completes);
  });

  test('override K11: permite store/load sin hardware', () async {
    bridge.hardwareAvailable = false;
    final devStore = PlatformBridgeKeyStore(
      bridge: bridge,
      allowSoftwareKeyStore: true,
    );
    final dmk = _dmk(5);
    await devStore.storeMasterKey(dmk);
    expect(await devStore.loadMasterKey(), equals(dmk));

    await devStore.deleteMasterKey();
    expect(await devStore.loadMasterKey(), isNull);
  });
}
