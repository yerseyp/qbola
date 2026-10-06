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
int bytesHash(List<int> value) => Object.hashAll(value);
