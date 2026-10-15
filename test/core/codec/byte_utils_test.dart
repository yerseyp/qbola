import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/codec/byte_utils.dart';

void main() {
  group('stableBytesFingerprint', () {
    // Estos valores son la huella FNV-1a de 64 bits del contenido indicado.
    // Están escritos a mano (no calculados aquí) para que el test falle si la
    // implementación vuelve a depender de algo aleatorizado por proceso, como
    // `Object.hashAll`. Es el guardián del bug «la foto de perfil se reenvía en
    // cada arranque»: la huella persistida no coincidía tras reiniciar.
    test('coincide con el valor de referencia para la lista vacía', () {
      expect(stableBytesFingerprint(const <int>[]), '-340d631b7bdddcdb');
    });

    test('coincide con el valor de referencia para bytes conocidos', () {
      expect(stableBytesFingerprint(const <int>[1, 2, 3]), '-2f559de798d30a55');
      expect(
        stableBytesFingerprint(const <int>[0x61, 0x62]),
        '89c4407b545986a',
      );
      expect(stableBytesFingerprint(const <int>[0xFF]), '-509b8db379fd1492');
    });

    test('es determinista: mismo contenido, misma huella, otra instancia', () {
      final List<int> a = List<int>.generate(64, (int i) => (i * 7) & 0xFF);
      final List<int> b = List<int>.from(a);

      expect(stableBytesFingerprint(a), stableBytesFingerprint(b));
      expect(stableBytesFingerprint(a), stableBytesFingerprint(a));
    });

    test('contenidos distintos dan huellas distintas', () {
      expect(
        stableBytesFingerprint(<int>[1, 2, 3]),
        isNot(stableBytesFingerprint(<int>[1, 2, 4])),
      );
      expect(
        stableBytesFingerprint(<int>[1, 2]),
        isNot(stableBytesFingerprint(<int>[1, 2, 3])),
      );
    });
  });
}
