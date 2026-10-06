import 'dart:convert';
import 'dart:typed_data';

/// PIN de desbloqueo local.
///
/// Es un secreto **local**: nunca viaja fuera del dispositivo ni sustituye a la
/// identidad. Su `toString` lo oculta.
final class Pin {
  Pin(String raw) : value = _validate(raw);

  /// Longitud mínima exigida.
  static const int minLength = 4;

  /// Longitud máxima admitida.
  static const int maxLength = 128;

  final String value;

  /// Bytes UTF-8 que se pasan al KDF (Argon2id).
  Uint8List get bytes => Uint8List.fromList(utf8.encode(value));

  static String _validate(String raw) {
    if (raw.length < minLength) {
      throw ArgumentError.value(raw, 'Pin', 'demasiado corto (mínimo $minLength)');
    }
    if (raw.length > maxLength) {
      throw ArgumentError.value(raw, 'Pin', 'demasiado largo (máximo $maxLength)');
    }
    return raw;
  }

  @override
  bool operator ==(Object other) => other is Pin && other.value == value;

  @override
  int get hashCode => value.hashCode;

  @override
  String toString() => 'Pin(<oculto>)';
}
