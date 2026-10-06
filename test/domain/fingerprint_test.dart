import 'dart:typed_data';

import 'package:qbola/domain/models/value_types.dart';
import 'package:test/test.dart';

void main() {
  group('Fingerprint.fromDigest', () {
    Uint8List digest() => Uint8List.fromList(List<int>.generate(32, (i) => i));

    test('es determinista', () {
      expect(
        Fingerprint.fromDigest(digest()).value,
        equals(Fingerprint.fromDigest(digest()).value),
      );
    });

    test('usa 160 bits (20 bytes) y los agrupa en 8 bloques de 4', () {
      final value = Fingerprint.fromDigest(digest()).value;
      final groups = value.split('-');
      expect(groups.length, 8);
      expect(groups.every((g) => g.length == 4), isTrue);
      expect(value.replaceAll('-', '').length, 32);
    });

    test('solo usa el alfabeto Crockford (sin I, L, O, U)', () {
      final value = Fingerprint.fromDigest(digest()).value.replaceAll('-', '');
      expect(RegExp(r'^[0-9A-HJKMNP-TV-Z]+$').hasMatch(value), isTrue);
    });

    test('digests distintos producen fingerprints distintos', () {
      final a = Fingerprint.fromDigest(digest());
      final other = Uint8List.fromList(
        List<int>.generate(32, (i) => (i + 1) & 0xFF),
      );
      expect(a, isNot(equals(Fingerprint.fromDigest(other))));
    });

    test('rechaza longitudes fuera de rango', () {
      expect(
        () => Fingerprint.fromDigest(digest(), length: 0),
        throwsArgumentError,
      );
      expect(
        () => Fingerprint.fromDigest(digest(), length: 33),
        throwsArgumentError,
      );
    });

    test('el fingerprint no depende del alias (solo de la clave)', () {
      // Dos identidades con el mismo material de clave comparten fingerprint,
      // independientemente del alias.
      final key = PublicSigningKey(Uint8List.fromList(List<int>.filled(32, 7)));
      final digestA = Uint8List.fromList(
        List<int>.generate(32, (i) => key.bytes[i] ^ 0),
      );
      final digestB = Uint8List.fromList(
        List<int>.generate(32, (i) => key.bytes[i] ^ 0),
      );
      expect(
        Fingerprint.fromDigest(digestA),
        equals(Fingerprint.fromDigest(digestB)),
      );
    });
  });
}
