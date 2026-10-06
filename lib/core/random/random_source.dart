import 'dart:typed_data';

/// Fuente de bytes aleatorios.
///
/// En producción la implementación deberá usar el CSPRNG del sistema
/// (a través de libsodium / APIs de plataforma). P0 solo define la abstracción.
/// Nunca debe utilizarse `Random()` como fuente criptográfica.
abstract class RandomSource {
  /// Devuelve [length] bytes aleatorios.
  Uint8List bytes(int length);
}

/// Fuente determinista para tests. NO es criptográficamente segura.
///
/// Implementa un LCG sencillo y reproducible con semilla fija.
final class FakeRandomSource implements RandomSource {
  FakeRandomSource({int seed = 1}) : _state = seed & 0xFFFFFFFF;

  int _state;

  @override
  Uint8List bytes(int length) {
    final out = Uint8List(length);
    for (var i = 0; i < length; i++) {
      _state = (1664525 * _state + 1013904223) & 0xFFFFFFFF;
      out[i] = (_state >> 16) & 0xFF;
    }
    return out;
  }
}
