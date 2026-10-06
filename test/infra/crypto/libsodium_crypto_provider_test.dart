import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/domain/identity/identity_fingerprint.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';

import '../../support/crypto_test_support.dart';
import '../../vectors/golden_vectors.dart';
import 'crypto_provider_contract.dart';

void main() {
  Future<LibsodiumCryptoProvider> createProvider() async {
    final sodium = await loadSodiumSumo(libraryPath: resolveLibsodiumPath());
    return LibsodiumCryptoProvider(sodium);
  }

  // Suite de contrato reutilizable por cualquier backend.
  runCryptoProviderContractTests(
    backendName: 'libsodium',
    createProvider: createProvider,
  );

  group('Golden vectors (libsodium)', () {
    late LibsodiumCryptoProvider crypto;

    setUpAll(() async {
      crypto = await createProvider();
    });

    test('Ed25519 RFC 8032 TEST 1: seed → clave pública', () {
      final pair = crypto.signingKeyPairFromSeed(
        hexToBytes(rfc8032Ed25519SeedHex),
      );
      expect(bytesToHex(pair.publicKey), rfc8032Ed25519PublicHex);
    });

    test('Ed25519 RFC 8032 TEST 1: firma de mensaje vacío', () {
      final pair = crypto.signingKeyPairFromSeed(
        hexToBytes(rfc8032Ed25519SeedHex),
      );
      final signature = crypto.sign(
        message: Uint8List(0),
        secretKey: pair.secretKey,
      );
      expect(bytesToHex(signature), rfc8032Ed25519SignatureHex);
    });

    test('X25519 RFC 7748: claves públicas y secreto compartido', () {
      final alice = crypto.exchangeKeyPairFromSeed(
        hexToBytes(rfc7748AliceSecretHex),
      );
      final bob = crypto.exchangeKeyPairFromSeed(
        hexToBytes(rfc7748BobSecretHex),
      );

      expect(bytesToHex(alice.publicKey), rfc7748AlicePublicHex);
      expect(bytesToHex(bob.publicKey), rfc7748BobPublicHex);

      final shared = crypto.x25519SharedSecret(
        secretKey: alice.secretKey,
        publicKey: PublicExchangeKey(bob.publicKey),
      );
      expect(bytesToHex(shared), rfc7748SharedSecretHex);
    });

    test('Ed25519 seed → clave pública (regresión)', () {
      final pair = crypto.signingKeyPairFromSeed(hexToBytes(ed25519SeedHex));
      expect(bytesToHex(pair.publicKey), ed25519PublicHex);
    });

    test('X25519 (regresión)', () {
      final alice = crypto.exchangeKeyPairFromSeed(
        hexToBytes(x25519AliceSecretHex),
      );
      final bob = crypto.exchangeKeyPairFromSeed(
        hexToBytes(x25519BobSecretHex),
      );
      expect(bytesToHex(alice.publicKey), x25519AlicePublicHex);
      expect(bytesToHex(bob.publicKey), x25519BobPublicHex);
      final shared = crypto.x25519SharedSecret(
        secretKey: alice.secretKey,
        publicKey: PublicExchangeKey(bob.publicKey),
      );
      expect(bytesToHex(shared), x25519SharedHex);
    });

    test('KDF (regresión)', () {
      final derived = crypto.deriveSubKey(
        masterKey: hexToBytes(kdfMasterHex),
        context: kdfContext,
        subKeyId: kdfSubKeyId,
        length: 32,
      );
      expect(bytesToHex(derived), kdfDerivedHex);
    });

    test('AEAD XChaCha20-Poly1305 (regresión)', () {
      final ciphertext = crypto.aeadEncrypt(
        plaintext: Uint8List.fromList(utf8.encode(aeadPlaintextAscii)),
        key: hexToBytes(aeadKeyHex),
        nonce: hexToBytes(aeadNonceHex),
        aad: Uint8List.fromList(utf8.encode(aeadAadAscii)),
      );
      expect(bytesToHex(ciphertext), aeadCiphertextHex);
    });

    test('BLAKE2b-256("abc") (valor conocido)', () {
      final hash = crypto.genericHash(
        message: Uint8List.fromList(utf8.encode('abc')),
        outputLength: 32,
      );
      expect(bytesToHex(hash), blake2b256AbcHex);
    });

    test('fingerprint de identidad (golden)', () {
      final fingerprint = computeIdentityFingerprint(
        signingKey: PublicSigningKey(hexToBytes(fingerprintPublicHex)),
        crypto: crypto,
      );
      expect(fingerprint.value, fingerprintExpected);
    });
  });
}
