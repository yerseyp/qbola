import 'package:qbola/core/errors/app_error.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/core/result/result.dart';
import 'package:test/test.dart';

void main() {
  group('Result', () {
    test('Ok expone el valor y ningún error', () {
      const result = Ok<int>(42);

      expect(result.isOk, isTrue);
      expect(result.isErr, isFalse);
      expect(result.valueOrNull, 42);
      expect(result.errorOrNull, isNull);
    });

    test('Err expone el error y ningún valor', () {
      const result = Err<int>(InvalidMessage('mensaje inválido'));

      expect(result.isErr, isTrue);
      expect(result.isOk, isFalse);
      expect(result.valueOrNull, isNull);
      expect(result.errorOrNull, isA<InvalidMessage>());
    });
  });

  group('Severidad de errores de dominio', () {
    test('los errores de transporte/política son recuperables', () {
      expect(
        const TransportUnavailable('sin red').severity,
        ErrorSeverity.recoverable,
      );
      expect(
        const PolicyBlocked('presupuesto agotado').severity,
        ErrorSeverity.recoverable,
      );
    });

    test('los errores de identidad/formato son permanentes', () {
      expect(
        const InvalidIdentity('clave inválida').severity,
        ErrorSeverity.permanent,
      );
      expect(
        const IntegrityFailure('tag no coincide').severity,
        ErrorSeverity.permanent,
      );
    });

    test('toString identifica el tipo de error', () {
      expect(
        const InvalidMessage('detalle').toString(),
        contains('InvalidMessage'),
      );
    });
  });
}
