import 'dart:io';

import 'package:qbola/infra/storage/data_usage.dart';
import 'package:test/test.dart';

void main() {
  late Directory directory;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('qbola_usage_test');
  });

  tearDown(() async {
    if (directory.existsSync()) {
      await directory.delete(recursive: true);
    }
  });

  test('suma los archivos y etiqueta los conocidos', () async {
    File('${directory.path}/identity.vault').writeAsBytesSync(
      List<int>.filled(100, 0),
    );
    File('${directory.path}/settings.json').writeAsBytesSync(
      List<int>.filled(50, 0),
    );

    final DataUsage usage = await measureDataUsage(directory);

    expect(usage.totalBytes, 150);
    expect(usage.entries.length, 2);
    expect(usage.entries.first.label, 'Identidad');
    expect(usage.entries.first.bytes, 100);
    expect(usage.entries.last.label, 'Ajustes');
  });

  test('cuenta archivos en subcarpetas', () async {
    final Directory sub = Directory('${directory.path}/blobs')
      ..createSync(recursive: true);
    File('${sub.path}/x.bin').writeAsBytesSync(List<int>.filled(10, 0));

    final DataUsage usage = await measureDataUsage(directory);

    expect(usage.totalBytes, 10);
    expect(usage.entries.single.label, 'blobs/x.bin');
  });

  test('directorio inexistente devuelve vacío', () async {
    final DataUsage usage = await measureDataUsage(
      Directory('${directory.path}/no-existe'),
    );

    expect(usage.totalBytes, 0);
    expect(usage.entries, isEmpty);
  });

  test('formatByteSize', () {
    expect(formatByteSize(512), '512 B');
    expect(formatByteSize(1024), '1,0 KB');
    expect(formatByteSize(1536), '1,5 KB');
    expect(formatByteSize(1024 * 1024), '1,0 MB');
  });
}
