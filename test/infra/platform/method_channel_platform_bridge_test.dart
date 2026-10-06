import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/infra/platform/method_channel_platform_bridge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('test/qbola/platform');
  final bridge = MethodChannelPlatformBridge(channel: channel);
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('isHardwareBackedStorageAvailable refleja el canal', () async {
    messenger.setMockMethodCallHandler(channel, (call) async => true);
    expect(await bridge.isHardwareBackedStorageAvailable(), isTrue);

    messenger.setMockMethodCallHandler(channel, (call) async => null);
    expect(await bridge.isHardwareBackedStorageAvailable(), isFalse);
  });

  test('wrapKey envía key y alias y devuelve el handle', () async {
    Uint8List? receivedKey;
    String? receivedAlias;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'wrapKey');
      final args = call.arguments as Map<Object?, Object?>;
      receivedKey = args['key'] as Uint8List;
      receivedAlias = args['alias'] as String;
      return receivedAlias;
    });

    final dmk = Uint8List.fromList(List<int>.generate(32, (i) => i));
    final handle = await bridge.wrapKey(key: dmk, alias: 'qbola.dmk');

    expect(handle, 'qbola.dmk');
    expect(receivedKey, equals(dmk));
    expect(receivedAlias, 'qbola.dmk');
  });

  test('unwrapKey devuelve bytes o null', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => Uint8List.fromList(<int>[1, 2, 3]),
    );
    expect(
      await bridge.unwrapKey(handle: 'qbola.dmk'),
      equals(Uint8List.fromList(<int>[1, 2, 3])),
    );

    messenger.setMockMethodCallHandler(channel, (call) async => null);
    expect(await bridge.unwrapKey(handle: 'qbola.dmk'), isNull);
  });

  test('KEYSTORE_UNAVAILABLE se mapea a KeyStoreUnavailable', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(
        code: 'KEYSTORE_UNAVAILABLE',
        message: 'sin hardware',
      );
    });
    await expectLater(
      bridge.isHardwareBackedStorageAvailable(),
      throwsA(isA<KeyStoreUnavailable>()),
    );
  });

  test('otros errores se mapean a StorageFailure', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      throw PlatformException(code: 'KEYSTORE_ERROR', message: 'boom');
    });
    await expectLater(
      bridge.deleteKey(handle: 'qbola.dmk'),
      throwsA(isA<StorageFailure>()),
    );
  });
}
