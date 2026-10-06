// ignore_for_file: avoid_print

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';
import 'package:sodium/sodium_sumo.dart';

import '../../support/crypto_test_support.dart';

/// PoC de Argon2id: **mide** tiempos de derivación para los perfiles de
/// libsodium. No fija parámetros definitivos; solo valida que son utilizables y
/// documenta los números medidos.
void main() {
  group('Argon2id PoC (medición de parámetros)', () {
    late SodiumSumo sodium;
    late LibsodiumCryptoProvider crypto;

    setUpAll(() async {
      sodium = await loadSodiumSumo(libraryPath: resolveLibsodiumPath());
      crypto = LibsodiumCryptoProvider(sodium);
    });

    test('mide interactive / moderate / sensitive', () {
      final password = Uint8List.fromList(utf8.encode('contrasena-de-prueba'));
      final salt = crypto.secureRandomBytes(crypto.passwordSaltBytes);

      final profiles = <String, ({int ops, int mem})>{
        'interactive': (
          ops: sodium.crypto.pwhash.opsLimitInteractive,
          mem: sodium.crypto.pwhash.memLimitInteractive,
        ),
        'moderate': (
          ops: sodium.crypto.pwhash.opsLimitModerate,
          mem: sodium.crypto.pwhash.memLimitModerate,
        ),
        'sensitive': (
          ops: sodium.crypto.pwhash.opsLimitSensitive,
          mem: sodium.crypto.pwhash.memLimitSensitive,
        ),
      };

      profiles.forEach((name, params) {
        final stopwatch = Stopwatch()..start();
        final derived = crypto.passwordDeriveKey(
          password: password,
          salt: salt,
          opsLimit: params.ops,
          memLimit: params.mem,
          outputLength: 32,
        );
        stopwatch.stop();

        print(
          'Argon2id[$name] ops=${params.ops} mem=${params.mem ~/ (1024 * 1024)}MiB '
          '→ ${stopwatch.elapsedMilliseconds} ms',
        );

        expect(derived.length, 32);
      });
    });
  });
}
