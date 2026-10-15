/// Utilidades binarias sin dependencias externas.
///
/// Responsabilidad: operaciones de bajo nivel sobre bytes que usarán los
/// codecs de transporte. NO define protocolo ni formato: eso se implementa en
/// su fase correspondiente.
library;

/// Compara dos secuencias de bytes por contenido.
bool bytesEqual(List<int> a, List<int> b) {
  if (identical(a, b)) {
    return true;
  }
  if (a.length != b.length) {
    return false;
  }
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) {
      return false;
    }
  }
  return true;
}

/// Hash estable (dentro de una ejecución) para secuencias de bytes.
///
/// **Solo para `hashCode` en memoria.** `Object.hashAll` mezcla una semilla que
/// Dart **aleatoriza en cada proceso**: el mismo contenido da valores distintos
/// en arranques distintos. Para persistir una huella usa
/// [stableBytesFingerprint].
int bytesHash(List<int> value) => Object.hashAll(value);

/// Base y primo de FNV-1a de 64 bits (`byte_utils` no añade dependencias).
const int _fnvOffsetBasis64 = 0xcbf29ce484222325;

const int _fnvPrime64 = 0x100000001b3;

/// Huella **determinista** de una secuencia de bytes: el mismo contenido da
/// siempre el mismo valor, **en cualquier ejecución**.
///
/// Es lo que hay que persistir cuando la huella debe sobrevivir a un reinicio
/// (p. ej. «esta foto de perfil ya se envió a este contacto»). No es
/// criptográfica: no la uses para verificar integridad ni identidad.
String stableBytesFingerprint(List<int> value) {
  int hash = _fnvOffsetBasis64;
  for (final int byte in value) {
    hash ^= byte & 0xFF;
    hash *= _fnvPrime64;
  }
  return hash.toRadixString(16);
}
