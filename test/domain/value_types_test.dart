import 'dart:typed_data';

import 'package:qbola/domain/models/value_types.dart';
import 'package:test/test.dart';

void main() {
  group('Alias', () {
    test('recorta espacios', () {
      expect(Alias('  Ana ').value, 'Ana');
    });

    test('rechaza alias vacío', () {
      expect(() => Alias('   '), throwsArgumentError);
    });

    test('rechaza alias que excede la longitud máxima', () {
      expect(() => Alias('a' * (Alias.maxLength + 1)), throwsArgumentError);
    });
  });

  group('IdentityVersion', () {
    test('rechaza valores menores que 1', () {
      expect(() => IdentityVersion(0), throwsArgumentError);
    });

    test('acepta versiones válidas', () {
      expect(IdentityVersion(1).value, 1);
    });
  });

  group('Claves públicas', () {
    test('igualdad por contenido, no por identidad de referencia', () {
      final a = PublicSigningKey(Uint8List.fromList(<int>[1, 2, 3]));
      final b = PublicSigningKey(Uint8List.fromList(<int>[1, 2, 3]));

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
    });

    test('defensa contra mutación externa del buffer', () {
      final source = Uint8List.fromList(<int>[1, 2, 3]);
      final key = PublicSigningKey(source);

      source[0] = 99;

      expect(key.bytes, equals(Uint8List.fromList(<int>[1, 2, 3])));
    });

    test('Ed25519 y X25519 no son equivalentes aunque compartan bytes', () {
      final bytes = Uint8List.fromList(<int>[9, 9]);

      final Object signing = PublicSigningKey(bytes);
      final Object exchange = PublicExchangeKey(bytes);

      expect(signing == exchange, isFalse);
    });
  });

  group('EnvelopeHint', () {
    test('rechaza valor vacío', () {
      expect(() => EnvelopeHint('  '), throwsArgumentError);
    });
  });
}
