import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/domain/username/username_policy.dart';

/// La política local debe coincidir con la del servidor
/// (`public.qbola_username_normalize` / `qbola_username_valid`, migración 0031).
void main() {
  group('normalizeUsername', () {
    test('quita @, recorta y baja a minúsculas', () {
      expect(normalizeUsername('  @YerSey  '), 'yersey');
      expect(normalizeUsername('@YERSEY'), 'yersey');
      expect(normalizeUsername('yersey'), 'yersey');
      expect(normalizeUsername('@@yersey'), 'yersey');
    });

    test('los espacios interiores NO se colapsan (igual que el servidor)', () {
      expect(normalizeUsername('yer sey'), 'yer sey');
    });
  });

  group('usernamePolicyError', () {
    test('acepta valores válidos', () {
      expect(usernamePolicyError('yersey'), isNull);
      expect(usernamePolicyError('yer_sey'), isNull);
      expect(usernamePolicyError('abc'), isNull);
      expect(usernamePolicyError('a1b2c3'), isNull);
    });

    test('rechaza vacío, corto y largo', () {
      expect(usernamePolicyError(''), UsernamePolicyError.empty);
      expect(usernamePolicyError('ab'), UsernamePolicyError.tooShort);
      expect(
        usernamePolicyError('a' * 33),
        UsernamePolicyError.tooLong,
      );
      expect(usernamePolicyError('a' * 32), isNull);
    });

    test('rechaza formato inválido (bordes, doble guion, no ASCII)', () {
      expect(
        usernamePolicyError('_yersey'),
        UsernamePolicyError.invalidCharacters,
      );
      expect(
        usernamePolicyError('yersey_'),
        UsernamePolicyError.invalidCharacters,
      );
      expect(
        usernamePolicyError('yer__sey'),
        UsernamePolicyError.invalidCharacters,
      );
      expect(
        usernamePolicyError('yer-sey'),
        UsernamePolicyError.invalidCharacters,
      );
      expect(
        usernamePolicyError('yer.sey'),
        UsernamePolicyError.invalidCharacters,
      );
      // Mayúsculas: la normalización ya las quitó, pero si llega crudo es inválido.
      expect(
        usernamePolicyError('Yersey'),
        UsernamePolicyError.invalidCharacters,
      );
    });

    test('rechaza solo dígitos', () {
      expect(usernamePolicyError('12345'), UsernamePolicyError.digitsOnly);
      expect(usernamePolicyError('12_34'), isNull); // el guion cuenta como letra
    });

    test('rechaza reservados', () {
      expect(usernamePolicyError('admin'), UsernamePolicyError.reserved);
      expect(usernamePolicyError('qbola'), UsernamePolicyError.reserved);
      expect(usernamePolicyError('soporte'), UsernamePolicyError.reserved);
    });
  });

  test('isValidUsername refleja el error', () {
    expect(isValidUsername('yersey'), isTrue);
    expect(isValidUsername('admin'), isFalse);
  });
}
