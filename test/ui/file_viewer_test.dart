import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/ui/components/file_type_visual.dart';
import 'package:qbola/ui/viewer/file_viewer.dart';

/// Visor falso que registra su nombre al abrirse.
final class _FakeViewer implements FileViewer {
  _FakeViewer(this.id, this._supports, this._log);

  final String id;
  final bool Function(FileVisual) _supports;
  final List<String> _log;

  @override
  bool supports(FileVisual visual) => _supports(visual);

  @override
  Future<void> open(BuildContext context, FileViewerArgs args) async {
    _log.add(id);
  }
}

FileViewerArgs _args(String mime, String name) => FileViewerArgs(
  name: name,
  mimeType: mime,
  sizeBytes: 100,
  visual: resolveFileVisual(mimeType: mime, fileName: name),
  bytes: Uint8List(0),
);

void main() {
  testWidgets('enruta al visor interno que soporta el tipo', (tester) async {
    final List<String> log = <String>[];
    final FileViewerRouter router = FileViewerRouter(
      viewers: <FileViewer>[
        _FakeViewer(
          'imagen',
          (FileVisual v) => v.family == FileVisualFamily.image,
          log,
        ),
      ],
      fallback: _FakeViewer('sistema', (_) => true, log),
    );
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (BuildContext c) {
            ctx = c;
            return const SizedBox();
          },
        ),
      ),
    );

    await router.open(ctx, _args('image/png', 'foto.png'));
    expect(log, <String>['imagen']);
  });

  testWidgets('cae al visor de sistema si ninguno lo soporta', (tester) async {
    final List<String> log = <String>[];
    final FileViewerRouter router = FileViewerRouter(
      viewers: <FileViewer>[
        _FakeViewer(
          'imagen',
          (FileVisual v) => v.family == FileVisualFamily.image,
          log,
        ),
      ],
      fallback: _FakeViewer('sistema', (_) => true, log),
    );
    late BuildContext ctx;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (BuildContext c) {
            ctx = c;
            return const SizedBox();
          },
        ),
      ),
    );

    await router.open(ctx, _args('application/pdf', 'manual.pdf'));
    expect(log, <String>['sistema']);
  });

  test('hasInternalViewer refleja el registro', () {
    final FileViewerRouter router = FileViewerRouter(
      viewers: <FileViewer>[
        _FakeViewer(
          'imagen',
          (FileVisual v) => v.family == FileVisualFamily.image,
          <String>[],
        ),
      ],
      fallback: _FakeViewer('sistema', (_) => true, <String>[]),
    );
    expect(
      router.hasInternalViewer(
        resolveFileVisual(mimeType: 'image/png', fileName: 'a.png'),
      ),
      isTrue,
    );
    expect(
      router.hasInternalViewer(
        resolveFileVisual(mimeType: 'application/pdf', fileName: 'a.pdf'),
      ),
      isFalse,
    );
  });

  test('FileViewerScope.maybeOf es null fuera del scope', () {
    expect(FileViewerScope.maybeOf(_FakeContext()), isNull);
  });
}

/// `BuildContext` mínimo para probar `maybeOf` sin árbol.
final class _FakeContext implements BuildContext {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}
