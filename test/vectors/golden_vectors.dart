// Golden vectors de regresión criptográfica.
//
// Objetivo: detectar si una actualización de dependencia cambia un resultado.
// Combinan:
//  - vectores conocidos de RFC 8032 (Ed25519) y RFC 7748 (X25519);
//  - un valor conocido e independiente de BLAKE2b-256("abc");
//  - vectores de regresión generados por libsodium 1.0.20 vía package:sodium.
//
// Regenerar los vectores de regresión con: dart run tool/generate_golden_vectors.dart
library;

// --- Ed25519: RFC 8032, TEST 1 (mensaje vacío) ---
const String rfc8032Ed25519SeedHex =
    '9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60';
const String rfc8032Ed25519PublicHex =
    'd75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a';
const String rfc8032Ed25519SignatureHex =
    'e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e06522490155'
    '5fb8821590a33bacc61e39701cf9b46bd25bf5f0595bbe24655141438e7a100b';

// --- X25519: RFC 7748, sección 6.1 ---
const String rfc7748AliceSecretHex =
    '77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a';
const String rfc7748AlicePublicHex =
    '8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a';
const String rfc7748BobSecretHex =
    '5dab087e624a8a4b79e17f8b83800ee66f3bb1292618b6fd1c2f8b27ff88e0eb';
const String rfc7748BobPublicHex =
    'de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f';
const String rfc7748SharedSecretHex =
    '4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742';

// --- BLAKE2b-256("abc") (valor conocido e independiente) ---
const String blake2b256AbcHex =
    'bddd813c634239723171ef3fee98579b94964e3bb1cb3e427262c8c068d52319';

// --- Vectores de regresión (generados por libsodium 1.0.20) ---
const String ed25519SeedHex =
    '000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f';
const String ed25519PublicHex =
    '03a107bff3ce10be1d70dd18e74bc09967e4d6309ba50d5f1ddc8664125531b8';

const String x25519AliceSecretHex =
    '000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f';
const String x25519AlicePublicHex =
    '8f40c5adb68f25624ae5b214ea767a6ec94d829d3d7b5e1ad1ba6f3e2138285f';
const String x25519BobSecretHex =
    '202122232425262728292a2b2c2d2e2f303132333435363738393a3b3c3d3e3f';
const String x25519BobPublicHex =
    '358072d6365880d1aeea329adf9121383851ed21a28e3b75e965d0d2cd166254';
const String x25519SharedHex =
    '9663aa1da97e848a914a436d04163dfbb89178f107f1b5b77ed3854203382854';

const String kdfMasterHex =
    '000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f';
const String kdfContext = 'qbl-msg1';
const int kdfSubKeyId = 1;
const String kdfDerivedHex =
    '0e361145938a2bf772e68e6dc1022c847e3128051cde65c1437a64559012e8e1';

const String aeadKeyHex =
    '6465666768696a6b6c6d6e6f707172737475767778797a7b7c7d7e7f80818283';
const String aeadNonceHex =
    '000102030405060708090a0b0c0d0e0f1011121314151617';
const String aeadAadAscii = 'qbola-aad';
const String aeadPlaintextAscii = 'hola qbola';
const String aeadCiphertextHex =
    'b1bbad08881673eb71b56062c8d44f4a90e846ed3a9c2b53fd80';

// --- Fingerprint (Ed25519 pub = ed25519PublicHex) ---
const String fingerprintPublicHex = ed25519PublicHex;
const String fingerprintExpected = 'KMJE-5VNF-4Z1A-1255-CJHJ-ZG1T-H0PW-V604';
