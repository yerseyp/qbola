import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/infra/username/username_cache.dart';

Uint8List _bytes(int seed, int length) =>
    Uint8List.fromList(List<int>.generate(length, (int i) => (seed + i) & 0xFF));

void main() {
  late Directory dir;
  late FakeClock clock;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('qbola-ucache-');
    clock = FakeClock(DateTime.utc(2026, 1, 1, 12));
  });

  tearDown(() {
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
  });

  UsernameCache build({Duration ttl = kUsernameCacheTtl}) =>
      UsernameCache(directory: dir, ttl: ttl, clock: clock);

  test('guarda y recupera una tarjeta', () async {
    final UsernameCache cache = build();
    await cache.ensureLoaded();
    await cache.put('yersey', _bytes(1, 40));

    final UsernameCacheEntry? entry = cache.get('yersey');
    expect(entry, isNotNull);
    expect(entry!.cardBytes, equals(_bytes(1, 40)));
  });

  test('expira al pasar el TTL', () async {
    final UsernameCache cache = build(ttl: const Duration(hours: 24));
    await cache.ensureLoaded();
    await cache.put('yersey', _bytes(1, 40));

    clock.advance(const Duration(hours: 23));
    expect(cache.get('yersey'), isNotNull);

    clock.advance(const Duration(hours: 2));
    expect(cache.get('yersey'), isNull);
  });

  test('persiste en disco y se recarga', () async {
    final UsernameCache first = build();
    await first.ensureLoaded();
    await first.put('yersey', _bytes(7, 48));

    final UsernameCache second = build();
    await second.ensureLoaded();
    expect(second.get('yersey')?.cardBytes, equals(_bytes(7, 48)));
  });

  test('al recargar descarta lo expirado', () async {
    final UsernameCache first = build();
    await first.ensureLoaded();
    await first.put('yersey', _bytes(7, 48));

    clock.advance(const Duration(hours: 30));
    final UsernameCache second = build();
    await second.ensureLoaded();
    expect(second.get('yersey'), isNull);
    expect(second.length, 0);
  });

  test('un archivo corrupto se trata como caché vacía', () async {
    File(
      '${dir.path}/${UsernameCache.fileName}',
    ).writeAsStringSync('{no es json');
    final UsernameCache cache = build();
    await cache.ensureLoaded();
    expect(cache.length, 0);
  });

  test('ignora entradas con formato inválido', () async {
    File('${dir.path}/${UsernameCache.fileName}').writeAsStringSync(
      jsonEncode(<String, Object?>{
        'ok': <String, Object?>{'card': 'abcd', 'at': clock.now().millisecondsSinceEpoch},
        'sinCard': <String, Object?>{'at': clock.now().millisecondsSinceEpoch},
        'cardRara': <String, Object?>{'card': 'zz', 'at': clock.now().millisecondsSinceEpoch},
      }),
    );
    final UsernameCache cache = build();
    await cache.ensureLoaded();
    expect(cache.length, 1);
    expect(cache.get('ok'), isNotNull);
  });

  test('remove y clear', () async {
    final UsernameCache cache = build();
    await cache.ensureLoaded();
    await cache.put('a', _bytes(1, 40));
    await cache.put('b', _bytes(2, 40));

    await cache.remove('a');
    expect(cache.get('a'), isNull);
    expect(cache.get('b'), isNotNull);

    await cache.clear();
    expect(cache.length, 0);
  });
}
