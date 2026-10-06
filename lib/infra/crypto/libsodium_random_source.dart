import 'dart:typed_data';

import 'package:qbola/core/random/random_source.dart';
import 'package:sodium/sodium_sumo.dart';

/// Fuente de aleatoriedad respaldada por el CSPRNG del sistema a través de
/// libsodium (`randombytes_buf`).
///
/// El dominio sigue dependiendo únicamente de [RandomSource]; esta clase es la
/// implementación de infraestructura.
final class LibsodiumRandomSource implements RandomSource {
  const LibsodiumRandomSource(this._sodium);

  final SodiumSumo _sodium;

  @override
  Uint8List bytes(int length) => _sodium.randombytes.buf(length);
}
