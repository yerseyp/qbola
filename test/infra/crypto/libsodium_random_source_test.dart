import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/random/random_source.dart';
import 'package:qbola/infra/crypto/libsodium_random_source.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';

import '../../support/crypto_test_support.dart';

void main() {
  group('LibsodiumRandomSource', () {
    late RandomSource source;

    setUpAll(() async {
      final sodium = await loadSodiumSumo(libraryPath: resolveLibsodiumPath());
      source = LibsodiumRandomSource(sodium);
    });

    test('devuelve la longitud solicitada y nunca es null', () {
      expect(source.bytes(0), isNotNull);
      expect(source.bytes(0).length, 0);
      expect(source.bytes(16).length, 16);
      expect(source.bytes(32).length, 32);
    });

    test('llamadas distintas producen valores independientes', () {
      expect(source.bytes(32), isNot(equals(source.bytes(32))));
    });

    test('FakeRandomSource sigue siendo determinista para tests', () {
      expect(
        FakeRandomSource(seed: 1).bytes(8),
        equals(FakeRandomSource(seed: 1).bytes(8)),
      );
    });
  });
}
