import 'dart:io';

import 'package:qbola/infra/storage/settings_store.dart';
import 'package:test/test.dart';

void main() {
  late Directory directory;
  late SettingsStore store;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('qbola_settings_test');
    store = SettingsStore(directory);
  });

  tearDown(() async {
    if (directory.existsSync()) {
      await directory.delete(recursive: true);
    }
  });

  test('devuelve null cuando no hay archivo de ajustes', () async {
    expect(await store.readValue('theme_mode'), isNull);
  });

  test('guarda y recupera un valor', () async {
    await store.writeValue('theme_mode', 'dark');
    expect(await store.readValue('theme_mode'), 'dark');
  });

  test('preserva otras claves al escribir', () async {
    await store.writeValue('a', '1');
    await store.writeValue('b', '2');
    expect(await store.readValue('a'), '1');
    expect(await store.readValue('b'), '2');
  });

  test('ignora un archivo corrupto sin lanzar', () async {
    final File file = File('${directory.path}/${SettingsStore.fileName}');
    await file.writeAsString('{ esto no es json');
    expect(await store.readValue('theme_mode'), isNull);
  });
}
