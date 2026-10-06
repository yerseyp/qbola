import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/models/value_types.dart';

/// Suite de contrato para cualquier implementación de [CryptoProvider].
///
/// Cualquier backend futuro (por ejemplo uno alternativo) debe poder pasar
/// exactamente esta suite, evitando que la infraestructura quede acoplada a una
/// implementación concreta.
void runCryptoProviderContractTests({
  required String backendName,
  required Future<CryptoProvider> Function() createProvider,
}) {
  group('CryptoProviderContract [$backendName]', () {
    late CryptoProvider crypto;

    setUpAll(() async {
      crypto = await createProvider();
    });

    // -------------------------------------------------------------------------
    // Aleatoriedad
    // -------------------------------------------------------------------------
    group('CSPRNG', () {
      test('devuelve la longitud solicitada', () {
        expect(crypto.secureRandomBytes(32).length, 32);
        expect(crypto.secureRandomBytes(1).length, 1);
      });

      test('llamadas distintas producen valores distintos', () {
        final a = crypto.secureRandomBytes(32);
        final b = crypto.secureRandomBytes(32);
        expect(a, isNot(equals(b)));
      });
    });

    // -------------------------------------------------------------------------
    // Ed25519
    // -------------------------------------------------------------------------
    group('Ed25519', () {
      test('firma válida se verifica', () {
        final pair = crypto.generateSigningKeyPair();
        final message = Uint8List.fromList(utf8.encode('hola'));
        final signature = crypto.sign(
          message: message,
          secretKey: pair.secretKey,
        );
        expect(
          crypto.verify(
            message: message,
            signature: signature,
            publicKey: PublicSigningKey(pair.publicKey),
          ),
          isTrue,
        );
      });

      test('mensaje alterado invalida la firma', () {
        final pair = crypto.generateSigningKeyPair();
        final message = Uint8List.fromList(utf8.encode('hola'));
        final signature = crypto.sign(
          message: message,
          secretKey: pair.secretKey,
        );
        final tampered = Uint8List.fromList(message)..[0] ^= 0xFF;
        expect(
          crypto.verify(
            message: tampered,
            signature: signature,
            publicKey: PublicSigningKey(pair.publicKey),
          ),
          isFalse,
        );
      });

      test('firma alterada es inválida', () {
        final pair = crypto.generateSigningKeyPair();
        final message = Uint8List.fromList(utf8.encode('hola'));
        final signature = Uint8List.fromList(
          crypto.sign(message: message, secretKey: pair.secretKey),
        );
        signature[0] ^= 0x01;
        expect(
          crypto.verify(
            message: message,
            signature: signature,
            publicKey: PublicSigningKey(pair.publicKey),
          ),
          isFalse,
        );
      });

      test('clave pública incorrecta es inválida', () {
        final pair = crypto.generateSigningKeyPair();
        final other = crypto.generateSigningKeyPair();
        final message = Uint8List.fromList(utf8.encode('hola'));
        final signature = crypto.sign(
          message: message,
          secretKey: pair.secretKey,
        );
        expect(
          crypto.verify(
            message: message,
            signature: signature,
            publicKey: PublicSigningKey(other.publicKey),
          ),
          isFalse,
        );
      });

      test('firma vacía produce error', () {
        final pair = crypto.generateSigningKeyPair();
        expect(
          () => crypto.verify(
            message: Uint8List.fromList(utf8.encode('hola')),
            signature: Uint8List(0),
            publicKey: PublicSigningKey(pair.publicKey),
          ),
          throwsArgumentError,
        );
      });

      test('mensaje vacío: se firma y verifica correctamente', () {
        final pair = crypto.generateSigningKeyPair();
        final empty = Uint8List(0);
        final signature = crypto.sign(message: empty, secretKey: pair.secretKey);
        expect(
          crypto.verify(
            message: empty,
            signature: signature,
            publicKey: PublicSigningKey(pair.publicKey),
          ),
          isTrue,
        );
      });

      test('keyPairFromSeed es determinista', () {
        final seed = Uint8List.fromList(List<int>.generate(32, (i) => i));
        final a = crypto.signingKeyPairFromSeed(seed);
        final b = crypto.signingKeyPairFromSeed(seed);
        expect(a.publicKey, equals(b.publicKey));
        expect(a.secretKey, equals(b.secretKey));
      });
    });

    // -------------------------------------------------------------------------
    // X25519
    // -------------------------------------------------------------------------
    group('X25519', () {
      test('el secreto compartido coincide en ambos sentidos', () {
        final alice = crypto.generateExchangeKeyPair();
        final bob = crypto.generateExchangeKeyPair();

        final sharedAlice = crypto.x25519SharedSecret(
          secretKey: alice.secretKey,
          publicKey: PublicExchangeKey(bob.publicKey),
        );
        final sharedBob = crypto.x25519SharedSecret(
          secretKey: bob.secretKey,
          publicKey: PublicExchangeKey(alice.publicKey),
        );

        expect(sharedAlice, equals(sharedBob));
      });

      test('keyPairFromSeed es determinista y no usa Ed25519', () {
        final seed = Uint8List.fromList(List<int>.generate(32, (i) => i));
        final a = crypto.exchangeKeyPairFromSeed(seed);
        final b = crypto.exchangeKeyPairFromSeed(seed);
        expect(a.publicKey, equals(b.publicKey));
        expect(a.secretKey, equals(seed));
      });
    });

    // -------------------------------------------------------------------------
    // KDF con separación de dominio
    // -------------------------------------------------------------------------
    group('KDF (separación de dominio)', () {
      final master = Uint8List.fromList(List<int>.generate(32, (i) => i));

      test('es determinista', () {
        final a = crypto.deriveSubKey(
          masterKey: master,
          context: 'qbl-msg1',
          subKeyId: 1,
          length: 32,
        );
        final b = crypto.deriveSubKey(
          masterKey: master,
          context: 'qbl-msg1',
          subKeyId: 1,
          length: 32,
        );
        expect(a, equals(b));
        expect(a.length, 32);
      });

      test('contexto distinto produce clave distinta', () {
        final a = crypto.deriveSubKey(
          masterKey: master,
          context: 'qbl-msg1',
          subKeyId: 1,
          length: 32,
        );
        final b = crypto.deriveSubKey(
          masterKey: master,
          context: 'qbl-bkp1',
          subKeyId: 1,
          length: 32,
        );
        expect(a, isNot(equals(b)));
      });

      test('subKeyId distinto produce clave distinta', () {
        final a = crypto.deriveSubKey(
          masterKey: master,
          context: 'qbl-msg1',
          subKeyId: 1,
          length: 32,
        );
        final b = crypto.deriveSubKey(
          masterKey: master,
          context: 'qbl-msg1',
          subKeyId: 2,
          length: 32,
        );
        expect(a, isNot(equals(b)));
      });

      test('contexto de más de 8 bytes produce error', () {
        expect(
          () => crypto.deriveSubKey(
            masterKey: master,
            context: 'contexto-demasiado-largo',
            subKeyId: 1,
            length: 32,
          ),
          throwsArgumentError,
        );
      });
    });

    // -------------------------------------------------------------------------
    // Hash genérico
    // -------------------------------------------------------------------------
    group('BLAKE2b', () {
      test('devuelve la longitud solicitada y es determinista', () {
        final message = Uint8List.fromList(utf8.encode('abc'));
        final a = crypto.genericHash(message: message, outputLength: 32);
        final b = crypto.genericHash(message: message, outputLength: 32);
        expect(a.length, 32);
        expect(a, equals(b));
      });
    });

    // -------------------------------------------------------------------------
    // AEAD XChaCha20-Poly1305
    // -------------------------------------------------------------------------
    group('AEAD XChaCha20-Poly1305', () {
      final key = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
      final nonce = Uint8List.fromList(List<int>.generate(24, (i) => i));
      final aad = Uint8List.fromList(utf8.encode('aad'));
      final plaintext = Uint8List.fromList(utf8.encode('contenido'));

      Uint8List encrypt() => crypto.aeadEncrypt(
        plaintext: plaintext,
        key: key,
        nonce: nonce,
        aad: aad,
      );

      test('cifrado y descifrado roundtrip', () {
        final ciphertext = encrypt();
        final decrypted = crypto.aeadDecrypt(
          ciphertext: ciphertext,
          key: key,
          nonce: nonce,
          aad: aad,
        );
        expect(decrypted, equals(plaintext));
        expect(ciphertext.length, plaintext.length + 16);
      });

      test('ciphertext alterado falla la autenticación', () {
        final ciphertext = Uint8List.fromList(encrypt())..[0] ^= 0x01;
        expect(
          () => crypto.aeadDecrypt(
            ciphertext: ciphertext,
            key: key,
            nonce: nonce,
            aad: aad,
          ),
          throwsException,
        );
      });

      test('AAD alterado falla la autenticación', () {
        final ciphertext = encrypt();
        expect(
          () => crypto.aeadDecrypt(
            ciphertext: ciphertext,
            key: key,
            nonce: nonce,
            aad: Uint8List.fromList(utf8.encode('otro-aad')),
          ),
          throwsException,
        );
      });

      test('nonce incorrecto falla la autenticación', () {
        final ciphertext = encrypt();
        final wrongNonce = Uint8List.fromList(List<int>.generate(24, (i) => i + 1));
        expect(
          () => crypto.aeadDecrypt(
            ciphertext: ciphertext,
            key: key,
            nonce: wrongNonce,
            aad: aad,
          ),
          throwsException,
        );
      });

      test('clave incorrecta falla la autenticación', () {
        final ciphertext = encrypt();
        final wrongKey = Uint8List.fromList(List<int>.generate(32, (i) => i + 9));
        expect(
          () => crypto.aeadDecrypt(
            ciphertext: ciphertext,
            key: wrongKey,
            nonce: nonce,
            aad: aad,
          ),
          throwsException,
        );
      });

      test('ciphertext truncado produce error', () {
        final ciphertext = Uint8List.fromList(encrypt()).sublist(0, 8);
        expect(
          () => crypto.aeadDecrypt(
            ciphertext: ciphertext,
            key: key,
            nonce: nonce,
            aad: aad,
          ),
          throwsArgumentError,
        );
      });

      test('nonce de longitud incorrecta produce error', () {
        expect(
          () => crypto.aeadEncrypt(
            plaintext: plaintext,
            key: key,
            nonce: Uint8List(4),
            aad: aad,
          ),
          throwsArgumentError,
        );
      });
    });

    // -------------------------------------------------------------------------
    // Argon2id
    // -------------------------------------------------------------------------
    group('Argon2id', () {
      test('es determinista y sensible a la sal', () {
        final password = Uint8List.fromList(utf8.encode('clave'));
        final salt = crypto.secureRandomBytes(crypto.passwordSaltBytes);
        final otherSalt = crypto.secureRandomBytes(crypto.passwordSaltBytes);

        final a = crypto.passwordDeriveKey(
          password: password,
          salt: salt,
          opsLimit: crypto.defaultPasswordOpsLimit,
          memLimit: crypto.defaultPasswordMemLimit,
          outputLength: 32,
        );
        final b = crypto.passwordDeriveKey(
          password: password,
          salt: salt,
          opsLimit: crypto.defaultPasswordOpsLimit,
          memLimit: crypto.defaultPasswordMemLimit,
          outputLength: 32,
        );
        final c = crypto.passwordDeriveKey(
          password: password,
          salt: otherSalt,
          opsLimit: crypto.defaultPasswordOpsLimit,
          memLimit: crypto.defaultPasswordMemLimit,
          outputLength: 32,
        );

        expect(a.length, 32);
        expect(a, equals(b));
        expect(a, isNot(equals(c)));
      });
    });
  });
}
