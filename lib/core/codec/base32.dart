/// Codificación Base32 Crockford.
///
/// Es **codificación**, no criptografía: transforma bytes en una cadena legible
/// y viceversa. El alfabeto Crockford excluye `I`, `L`, `O` y `U` para reducir
/// confusiones al transcribir a mano.
///
/// Es la representación textual canónica de los identificadores de 16 bytes de
/// `Provisional E2EE Envelope v1` (ver `docs/p1-1-envelope-v1.md`, Anexo G.2).
library;

import 'dart:typed_data';

/// Alfabeto Crockford Base32 (32 símbolos, sin I, L, O, U).
const String _crockfordAlphabet = '0123456789ABCDEFGHJKMNPQRSTVWXYZ';

/// Codifica [bytes] en Base32 Crockford (bit packing big-endian, MSB primero).
String crockfordBase32Encode(List<int> bytes) {
  final buffer = StringBuffer();
  var bits = 0;
  var value = 0;

  for (final byte in bytes) {
    value = ((value << 8) | (byte & 0xFF)) & 0x1FFF;
    bits += 8;

    while (bits >= 5) {
      bits -= 5;
      buffer.write(_crockfordAlphabet[(value >> bits) & 0x1F]);
    }

    value &= (1 << bits) - 1;
  }

  // Relleno de los bits restantes alineados a la izquierda.
  if (bits > 0) {
    buffer.write(_crockfordAlphabet[(value << (5 - bits)) & 0x1F]);
  }

  return buffer.toString();
}

/// Decodifica una cadena Base32 Crockford **canónica** a bytes.
///
/// Enforce estricto: solo el alfabeto Crockford (sin alias `I/L/O/U`), y el
/// relleno debe ser cero. Si [expectedBytes] se indica, la longitud debe coincidir.
///
/// Lanza [FormatException] si la entrada no es canónica.
Uint8List crockfordBase32Decode(String input, {int? expectedBytes}) {
  final out = <int>[];
  var bits = 0;
  var value = 0;

  for (var i = 0; i < input.length; i++) {
    final index = _crockfordIndex(input.codeUnitAt(i));
    if (index < 0) {
      throw FormatException('Carácter Base32 no canónico en la posición $i');
    }
    value = (value << 5) | index;
    bits += 5;
    if (bits >= 8) {
      bits -= 8;
      out.add((value >> bits) & 0xFF);
      value &= (1 << bits) - 1;
    }
  }

  if (bits > 0 && value != 0) {
    throw const FormatException('Bits de relleno no canónicos');
  }

  final bytes = Uint8List.fromList(out);
  if (expectedBytes != null && bytes.length != expectedBytes) {
    throw FormatException(
      'Longitud Base32 inesperada: ${bytes.length} bytes (esperado $expectedBytes)',
    );
  }
  return bytes;
}

/// Agrupa [text] en bloques de [groupSize] caracteres unidos por [separator].
String groupText(String text, {int groupSize = 4, String separator = '-'}) {
  final parts = <String>[];
  for (var i = 0; i < text.length; i += groupSize) {
    final end = i + groupSize > text.length ? text.length : i + groupSize;
    parts.add(text.substring(i, end));
  }
  return parts.join(separator);
}

int _crockfordIndex(int codeUnit) {
  // Se acepta minúscula y mayúscula (se normaliza), pero no los alias I/L/O/U.
  final upper = (codeUnit >= 0x61 && codeUnit <= 0x7A)
      ? codeUnit - 0x20
      : codeUnit;
  for (var i = 0; i < _crockfordAlphabet.length; i++) {
    if (_crockfordAlphabet.codeUnitAt(i) == upper) {
      return i;
    }
  }
  return -1;
}
