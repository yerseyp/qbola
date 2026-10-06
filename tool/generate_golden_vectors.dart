// Herramienta de desarrollo: genera los golden vectors de regresión a partir de
// libsodium (para detectar cambios de comportamiento al actualizar la
// dependencia). No forma parte del runtime de la aplicación.
//
// Ejecutar en Windows (con el binario vendorizado):
//   dart run tool/generate_golden_vectors.dart
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:qbola/domain/identity/identity_fingerprint.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';

String _hex(Uint8List bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

Future<void> main() async {
  final libraryPath = File(
    'tool/libsodium/windows/Release/v143/libsodium.dll',
  ).absolute.path;

  final sodium = await loadSodiumSumo(libraryPath: libraryPath);
  final crypto = LibsodiumCryptoProvider(sodium);

  // --- Ed25519 (RFC 8032 TEST 1) ---
  final edSeed = Uint8List.fromList(List<int>.generate(32, (i) => i));
  final edPair = crypto.signingKeyPairFromSeed(edSeed);

  // --- X25519 (determinista) ---
  final aliceSeed = Uint8List.fromList(List<int>.generate(32, (i) => i));
  final bobSeed = Uint8List.fromList(List<int>.generate(32, (i) => i + 32));
  final alice = crypto.exchangeKeyPairFromSeed(aliceSeed);
  final bob = crypto.exchangeKeyPairFromSeed(bobSeed);
  final shared = crypto.x25519SharedSecret(
    secretKey: alice.secretKey,
    publicKey: PublicExchangeKey(bob.publicKey),
  );

  // --- KDF (BLAKE2b, crypto_kdf) ---
  final master = Uint8List.fromList(List<int>.generate(32, (i) => i));
  final derived = crypto.deriveSubKey(
    masterKey: master,
    context: 'qbl-msg1',
    subKeyId: 1,
    length: 32,
  );

  // --- AEAD XChaCha20-Poly1305 ---
  final aeadKey = Uint8List.fromList(List<int>.generate(32, (i) => i + 100));
  final nonce = Uint8List.fromList(List<int>.generate(24, (i) => i));
  final aad = Uint8List.fromList(utf8.encode('qbola-aad'));
  final ciphertext = crypto.aeadEncrypt(
    plaintext: Uint8List.fromList(utf8.encode('hola qbola')),
    key: aeadKey,
    nonce: nonce,
    aad: aad,
  );

  // --- BLAKE2b ---
  final hash = crypto.genericHash(
    message: Uint8List.fromList(utf8.encode('abc')),
    outputLength: 32,
  );

  // --- Fingerprint ---
  final fingerprint = computeIdentityFingerprint(
    signingKey: PublicSigningKey(edPair.publicKey),
    crypto: crypto,
  );

  // ignore: avoid_print
  print('''
// Generado por tool/generate_golden_vectors.dart — NO editar a mano.
// libsodium 1.0.20, vía package:sodium 3.4.6.
const String ed25519SeedHex = '${_hex(edSeed)}';
const String ed25519PublicHex = '${_hex(edPair.publicKey)}';

const String x25519AliceSecretHex = '${_hex(alice.secretKey)}';
const String x25519AlicePublicHex = '${_hex(alice.publicKey)}';
const String x25519BobSecretHex = '${_hex(bob.secretKey)}';
const String x25519BobPublicHex = '${_hex(bob.publicKey)}';
const String x25519SharedHex = '${_hex(shared)}';

const String kdfMasterHex = '${_hex(master)}';
const String kdfContext = 'qbl-msg1';
const int kdfSubKeyId = 1;
const String kdfDerivedHex = '${_hex(derived)}';

const String aeadKeyHex = '${_hex(aeadKey)}';
const String aeadNonceHex = '${_hex(nonce)}';
const String aeadAadAscii = 'qbola-aad';
const String aeadPlaintextAscii = 'hola qbola';
const String aeadCiphertextHex = '${_hex(ciphertext)}';

const String blake2bAbcHex = '${_hex(hash)}';

const String fingerprintPublicHex = '${_hex(edPair.publicKey)}';
const String fingerprintExpected = '${fingerprint.value}';
''');
}
