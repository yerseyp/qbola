import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/domain/contracts/platform_bridge.dart';
import 'package:qbola/domain/models/media_category.dart';
import 'package:qbola/infra/storage/qbola_downloads.dart';

/// [PlatformBridge] mínimo: el guardado en host no usa el puente.
final class _FakeBridge implements PlatformBridge {
  @override
  Future<bool> isHardwareBackedStorageAvailable() async => false;

  @override
  Future<String> wrapKey({
    required Uint8List key,
    required String alias,
  }) async => alias;

  @override
  Future<Uint8List?> unwrapKey({required String handle}) async => null;

  @override
  Future<void> deleteKey({required String handle}) async {}

  @override
  Future<bool> hasAllFilesAccess() async => true;

  @override
  Future<void> requestAllFilesAccess() async {}
}

Uint8List _bytes(int length) =>
    Uint8List.fromList(List<int>.generate(length, (int i) => (i + 1) & 0xFF));

void main() {
  late Directory root;
  late QbolaDownloads downloads;

  setUp(() {
    root = Directory.systemTemp.createTempSync('qbola-descargas-');
    downloads = QbolaDownloads(
      bridge: _FakeBridge(),
      rootOverride: () async => root,
    );
  });

  tearDown(() {
    if (root.existsSync()) {
      root.deleteSync(recursive: true);
    }
  });

  test('root() usa el override', () async {
    expect((await downloads.root())?.path, root.path);
  });

  test('save() crea la subcarpeta del tipo y escribe el archivo', () async {
    final File file = await downloads.save(
      _bytes(10),
      name: 'informe.pdf',
      category: MediaCategory.documentos,
    );

    expect(file.path, '${root.path}/documentos/informe.pdf');
    expect(await file.exists(), isTrue);
    expect(await file.length(), 10);
    // La estructura de subcarpetas por tipo es la misma que en el teléfono.
    expect(Directory('${root.path}/documentos').existsSync(), isTrue);
  });

  test('save() no sobrescribe: añade « (n)» al nombre', () async {
    await downloads.save(
      _bytes(3),
      name: 'foto.jpg',
      category: MediaCategory.fotos,
    );
    final File second = await downloads.save(
      _bytes(3),
      name: 'foto.jpg',
      category: MediaCategory.fotos,
    );

    expect(second.path, '${root.path}/fotos/foto (1).jpg');
  });

  test('save() sanea separadores de ruta en el nombre', () async {
    final File file = await downloads.save(
      _bytes(1),
      name: '../malo/pa\\th.jpg',
      category: MediaCategory.fotos,
    );

    expect(file.path, '${root.path}/fotos/.._malo_pa_th.jpg');
    expect(await file.exists(), isTrue);
  });

  test('cada categoría escribe en su propia carpeta', () async {
    for (final MediaCategory category in MediaCategory.values) {
      final File file = await downloads.save(
        _bytes(1),
        name: 'x.bin',
        category: category,
      );
      expect(file.path, '${root.path}/${category.folder}/x.bin');
    }
  });
}
