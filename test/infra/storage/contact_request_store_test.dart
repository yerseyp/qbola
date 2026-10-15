import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/infra/storage/contact_request_store.dart';

void main() {
  late Directory dir;
  late ContactRequestStore store;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('qbola-creq-');
    store = ContactRequestStore(dir);
  });

  tearDown(() {
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
  });

  test('sin archivo, no hay registros', () async {
    expect(await store.readAll(), isEmpty);
    expect(await store.lastRequestTo('c1'), isNull);
  });

  test('record → readAll round-trip', () async {
    final DateTime at = DateTime.utc(2026, 5, 1, 10);
    await store.record('c1', at);
    await store.record('c2', at.add(const Duration(hours: 1)));

    final Map<String, DateTime> all = await store.readAll();

    expect(all.keys, containsAll(<String>['c1', 'c2']));
    expect(await store.lastRequestTo('c1'), at);
    expect(
      await store.lastRequestTo('c2'),
      at.add(const Duration(hours: 1)),
    );
  });

  test('record sobre un id existente lo reemplaza', () async {
    final DateTime first = DateTime.utc(2026, 5, 1, 10);
    final DateTime second = first.add(const Duration(days: 2));
    await store.record('c1', first);
    await store.record('c1', second);

    expect(await store.lastRequestTo('c1'), second);
    expect((await store.readAll()).length, 1);
  });

  test('un archivo corrupto se trata como vacío', () async {
    await File(
      '${dir.path}${Platform.pathSeparator}${ContactRequestStore.fileName}',
    ).writeAsString('{ no es json');

    expect(await store.readAll(), isEmpty);
  });

  test('clear() olvida los registros', () async {
    await store.record('c1', DateTime.utc(2026, 5, 1));
    await store.clear();

    expect(await store.readAll(), isEmpty);
  });
}
