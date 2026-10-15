import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/infra/crypto/crypto_worker.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';

import '../../support/crypto_test_support.dart';

/// PE3: el worker en isolate debe producir resultados **idénticos** al proveedor
/// síncrono (mismas primitivas, mismos parámetros). No cambia el cifrado.
void main() {
  late LibsodiumCryptoProvider provider;
  late CryptoWorker worker;

  setUpAll(() async {
    final sodium = await loadSodiumSumo(libraryPath: resolveLibsodiumPath());
    provider = LibsodiumCryptoProvider(sodium);
  });

  setUp(() {
    worker = CryptoWorker(libraryPath: resolveLibsodiumPath());
  });

  tearDown(() {
    worker.dispose();
  });

  test('AEAD: mismo ciphertext que el proveedor y descifrado correcto', () async {
    final Uint8List key = provider.secureRandomBytes(provider.aeadKeyBytes);
    final Uint8List nonce = provider.secureRandomBytes(provider.aeadNonceBytes);
    final Uint8List aad = Uint8List.fromList('qbl-atc1:file.bin'.codeUnits);
    final Uint8List plaintext = Uint8List.fromList(
      List<int>.generate(100 * 1024, (int i) => i % 256),
    );

    final Uint8List expected = provider.aeadEncrypt(
      plaintext: plaintext,
      key: key,
      nonce: nonce,
      aad: aad,
    );
    final Uint8List actual = await worker.aeadEncrypt(
      plaintext: plaintext,
      key: key,
      nonce: nonce,
      aad: aad,
    );
    expect(actual, expected);

    final Uint8List roundTrip = await worker.aeadDecrypt(
      ciphertext: actual,
      key: key,
      nonce: nonce,
      aad: aad,
    );
    expect(roundTrip, plaintext);
  });

  test('BLAKE2b: mismo digest que el proveedor', () async {
    final Uint8List message = Uint8List.fromList(
      List<int>.generate(4096, (int i) => (i * 7) % 256),
    );
    final Uint8List expected = provider.genericHash(
      message: message,
      outputLength: 32,
    );
    final Uint8List actual = await worker.genericHash(
      message: message,
      outputLength: 32,
    );
    expect(actual, expected);
  });

  test('peticiones concurrentes se resuelven por id sin mezclarse', () async {
    final Uint8List key = provider.secureRandomBytes(provider.aeadKeyBytes);
    final Uint8List aad = Uint8List.fromList(<int>[1, 2, 3]);

    final List<Uint8List> nonces = <Uint8List>[];
    final List<Uint8List> plains = <Uint8List>[];
    final List<Future<Uint8List>> futures = <Future<Uint8List>>[];
    for (int i = 0; i < 5; i++) {
      final Uint8List nonce = provider.secureRandomBytes(provider.aeadNonceBytes);
      final Uint8List plain = Uint8List.fromList(
        List<int>.filled(1000 + i, i),
      );
      nonces.add(nonce);
      plains.add(plain);
      futures.add(
        worker.aeadEncrypt(plaintext: plain, key: key, nonce: nonce, aad: aad),
      );
    }

    final List<Uint8List> results = await Future.wait(futures);
    for (int i = 0; i < 5; i++) {
      final Uint8List expected = provider.aeadEncrypt(
        plaintext: plains[i],
        key: key,
        nonce: nonces[i],
        aad: aad,
      );
      expect(results[i], expected);
    }
  });

  test('fallo de autenticación se propaga como error (no devuelve basura)', () async {
    final Uint8List key = provider.secureRandomBytes(provider.aeadKeyBytes);
    final Uint8List nonce = provider.secureRandomBytes(provider.aeadNonceBytes);
    final Uint8List aad = Uint8List.fromList(<int>[9]);
    final Uint8List bad = Uint8List.fromList(
      List<int>.generate(40, (int i) => i),
    );

    await expectLater(
      worker.aeadDecrypt(ciphertext: bad, key: key, nonce: nonce, aad: aad),
      throwsA(anything),
    );
  });
}
