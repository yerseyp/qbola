import 'dart:typed_data';

import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:sodium/sodium_sumo.dart';

/// Implementación de [CryptoProvider] sobre libsodium.
///
/// No implementa ninguna primitiva criptográfica propia: todas las operaciones
/// delegan en libsodium y usan memoria segura ([SecureKey]) para el material
/// secreto.
final class LibsodiumCryptoProvider implements CryptoProvider {
  LibsodiumCryptoProvider(this._sodium);

  final SodiumSumo _sodium;

  @override
  Uint8List secureRandomBytes(int length) => _sodium.randombytes.buf(length);

  // ---------------------------------------------------------------------------
  // Ed25519
  // ---------------------------------------------------------------------------

  @override
  RawKeyPair generateSigningKeyPair() {
    final pair = _sodium.crypto.sign.keyPair();
    try {
      return _exportPair(pair);
    } finally {
      pair.dispose();
    }
  }

  @override
  RawKeyPair signingKeyPairFromSeed(Uint8List seed) {
    final secureSeed = SecureKey.fromList(_sodium, seed);
    try {
      final pair = _sodium.crypto.sign.seedKeyPair(secureSeed);
      try {
        return _exportPair(pair);
      } finally {
        pair.dispose();
      }
    } finally {
      secureSeed.dispose();
    }
  }

  @override
  Uint8List sign({
    required Uint8List message,
    required Uint8List secretKey,
  }) {
    final secureKey = SecureKey.fromList(_sodium, secretKey);
    try {
      return _sodium.crypto.sign.detached(
        message: message,
        secretKey: secureKey,
      );
    } finally {
      secureKey.dispose();
    }
  }

  @override
  bool verify({
    required Uint8List message,
    required Uint8List signature,
    required PublicSigningKey publicKey,
  }) => _sodium.crypto.sign.verifyDetached(
    message: message,
    signature: signature,
    publicKey: publicKey.bytes,
  );

  // ---------------------------------------------------------------------------
  // X25519
  // ---------------------------------------------------------------------------

  @override
  RawKeyPair generateExchangeKeyPair() {
    final pair = _sodium.crypto.box.keyPair();
    try {
      return _exportPair(pair);
    } finally {
      pair.dispose();
    }
  }

  @override
  RawKeyPair exchangeKeyPairFromSeed(Uint8List seed) {
    final scalar = SecureKey.fromList(_sodium, seed);
    try {
      final publicKey = _sodium.crypto.scalarmult.base(n: scalar);
      return (publicKey: publicKey, secretKey: Uint8List.fromList(seed));
    } finally {
      scalar.dispose();
    }
  }

  @override
  Uint8List x25519SharedSecret({
    required Uint8List secretKey,
    required PublicExchangeKey publicKey,
  }) {
    final scalar = SecureKey.fromList(_sodium, secretKey);
    try {
      final shared = _sodium.crypto.scalarmult(n: scalar, p: publicKey.bytes);
      try {
        return shared.extractBytes();
      } finally {
        shared.dispose();
      }
    } finally {
      scalar.dispose();
    }
  }

  // ---------------------------------------------------------------------------
  // KDF (BLAKE2b) y hash
  // ---------------------------------------------------------------------------

  @override
  Uint8List deriveSubKey({
    required Uint8List masterKey,
    required String context,
    required int subKeyId,
    required int length,
  }) {
    final master = SecureKey.fromList(_sodium, masterKey);
    try {
      final subKey = _sodium.crypto.kdf.deriveFromKey(
        masterKey: master,
        context: context,
        subkeyId: BigInt.from(subKeyId),
        subkeyLen: length,
      );
      try {
        return subKey.extractBytes();
      } finally {
        subKey.dispose();
      }
    } finally {
      master.dispose();
    }
  }

  @override
  Uint8List genericHash({
    required Uint8List message,
    required int outputLength,
  }) => _sodium.crypto.genericHash(message: message, outLen: outputLength);

  // ---------------------------------------------------------------------------
  // AEAD XChaCha20-Poly1305
  // ---------------------------------------------------------------------------

  @override
  int get aeadKeyBytes => _sodium.crypto.aeadXChaCha20Poly1305IETF.keyBytes;

  @override
  int get aeadNonceBytes => _sodium.crypto.aeadXChaCha20Poly1305IETF.nonceBytes;

  @override
  Uint8List aeadEncrypt({
    required Uint8List plaintext,
    required Uint8List key,
    required Uint8List nonce,
    required Uint8List aad,
  }) {
    final secureKey = SecureKey.fromList(_sodium, key);
    try {
      return _sodium.crypto.aeadXChaCha20Poly1305IETF.encrypt(
        message: plaintext,
        nonce: nonce,
        key: secureKey,
        additionalData: aad,
      );
    } finally {
      secureKey.dispose();
    }
  }

  @override
  Uint8List aeadDecrypt({
    required Uint8List ciphertext,
    required Uint8List key,
    required Uint8List nonce,
    required Uint8List aad,
  }) {
    final secureKey = SecureKey.fromList(_sodium, key);
    try {
      return _sodium.crypto.aeadXChaCha20Poly1305IETF.decrypt(
        cipherText: ciphertext,
        nonce: nonce,
        key: secureKey,
        additionalData: aad,
      );
    } finally {
      secureKey.dispose();
    }
  }

  // ---------------------------------------------------------------------------
  // Argon2id
  // ---------------------------------------------------------------------------

  @override
  int get passwordSaltBytes => _sodium.crypto.pwhash.saltBytes;

  @override
  int get defaultPasswordOpsLimit => _sodium.crypto.pwhash.opsLimitInteractive;

  @override
  int get defaultPasswordMemLimit => _sodium.crypto.pwhash.memLimitInteractive;

  @override
  Uint8List passwordDeriveKey({
    required Uint8List password,
    required Uint8List salt,
    required int opsLimit,
    required int memLimit,
    required int outputLength,
  }) {
    final derived = _sodium.crypto.pwhash(
      outLen: outputLength,
      password: Int8List.sublistView(password),
      salt: salt,
      opsLimit: opsLimit,
      memLimit: memLimit,
      alg: CryptoPwhashAlgorithm.argon2id13,
    );
    try {
      return derived.extractBytes();
    } finally {
      derived.dispose();
    }
  }

  RawKeyPair _exportPair(KeyPair pair) => (
    publicKey: Uint8List.fromList(pair.publicKey),
    secretKey: pair.secretKey.extractBytes(),
  );
}
