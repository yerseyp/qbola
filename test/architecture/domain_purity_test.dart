import 'dart:io';

import 'package:test/test.dart';

/// Verifica la regla de dependencias de P0: el núcleo (`lib/core` y
/// `lib/domain`) no puede importar Flutter, `dart:io`, `dart:ffi`, plugins ni
/// APIs de plataforma. Así el dominio puede compilarse y testearse con
/// `dart test`, sin Flutter ni emulador.
void main() {
  test('lib/core y lib/domain no tienen dependencias prohibidas', () {
    final forbidden = <RegExp>[
      RegExp("import\\s+'package:flutter/"),
      RegExp("import\\s+'package:flutter_test/"),
      RegExp("import\\s+'package:flutter_"),
      RegExp("import\\s+'dart:io'"),
      RegExp("import\\s+'dart:ffi'"),
      RegExp("import\\s+'dart:isolate'"),
    ];

    final offenders = <String>[];

    for (final root in <String>['lib/core', 'lib/domain']) {
      final directory = Directory(root);
      if (!directory.existsSync()) {
        offenders.add('$root no existe');
        continue;
      }

      for (final entity in directory.listSync(recursive: true)) {
        if (entity is! File || !entity.path.endsWith('.dart')) {
          continue;
        }

        final content = entity.readAsStringSync();
        for (final pattern in forbidden) {
          if (pattern.hasMatch(content)) {
            offenders.add('${entity.path} → ${pattern.pattern}');
          }
        }
      }
    }

    expect(
      offenders,
      isEmpty,
      reason: 'Dependencias prohibidas en el núcleo: $offenders',
    );
  });
}
