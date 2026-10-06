import 'dart:typed_data';

import 'package:qbola/domain/models/value_types.dart';

/// Par de claves como bytes sin procesar (público + privado).
typedef RawKeyPair = ({Uint8List publicKey, Uint8List secretKey});

/// Puerto de primitivas criptográficas.
///
/// Implementación: libsodium (D3). El dominio **no** conoce libsodium, FFI ni
/// memoria nativa: solo este contrato.
///
/// ## Revisión P1.0 (justificada por hallazgos criptográficos)
///
/// El binding de libsodium disponible para Dart **no expone HKDF**, por lo que
/// la derivación se realiza con **`crypto_kdf` (BLAKE2b)**, la primitiva de
/// libsodium para derivar subclaves con separación de dominio. Esto **no** es
/// HKDF ni "compatible con HKDF": el KDF es `crypto_kdf`. Ver
/// `docs/p1-0-auditoria-cripto.md`.
///
/// Las operaciones de alto nivel del protocolo (construcción del
/// `Provisional E2EE Envelope v1`) **no** forman parte de este contrato en P1.0:
/// se construirán en su fase usando estas primitivas.
abstract class CryptoProvider {
  // ---------------------------------------------------------------------------
  // Aleatoriedad (CSPRNG del sistema, vía libsodium)
  // ---------------------------------------------------------------------------

  /// Devuelve [length] bytes de un generador criptográficamente seguro.
  Uint8List secureRandomBytes(int length);

  // ---------------------------------------------------------------------------
  // Firma Ed25519
  // ---------------------------------------------------------------------------

  /// Genera un par de claves de firma Ed25519.
  RawKeyPair generateSigningKeyPair();

  /// Deriva un par de claves Ed25519 a partir de una [seed] de 32 bytes.
  RawKeyPair signingKeyPairFromSeed(Uint8List seed);

  /// Firma [message] con la clave privada Ed25519 [secretKey] (modo detached).
  Uint8List sign({required Uint8List message, required Uint8List secretKey});

  /// Verifica una firma Ed25519.
  bool verify({
    required Uint8List message,
    required Uint8List signature,
    required PublicSigningKey publicKey,
  });

  // ---------------------------------------------------------------------------
  // Intercambio X25519
  // ---------------------------------------------------------------------------

  /// Genera un par de claves de intercambio X25519.
  RawKeyPair generateExchangeKeyPair();

  /// Deriva un par X25519 a partir de un escalar [seed] de 32 bytes.
  ///
  /// No realiza ninguna conversión desde Ed25519: el escalar es independiente.
  RawKeyPair exchangeKeyPairFromSeed(Uint8List seed);

  /// Calcula el secreto compartido X25519.
  Uint8List x25519SharedSecret({
    required Uint8List secretKey,
    required PublicExchangeKey publicKey,
  });

  // ---------------------------------------------------------------------------
  // KDF con separación de dominio (BLAKE2b, crypto_kdf)
  // ---------------------------------------------------------------------------

  /// Deriva una subclave de [masterKey] (32 bytes) para el dominio [context].
  ///
  /// [context] debe ser distinto por propósito y ocupar como máximo 8 bytes.
  /// Una clave derivada para un propósito **nunca** debe reutilizarse en otro.
  Uint8List deriveSubKey({
    required Uint8List masterKey,
    required String context,
    required int subKeyId,
    required int length,
  });

  // ---------------------------------------------------------------------------
  // Hash genérico (BLAKE2b)
  // ---------------------------------------------------------------------------

  /// Hash BLAKE2b no claveado de [message] con longitud [outputLength].
  Uint8List genericHash({required Uint8List message, required int outputLength});

  // ---------------------------------------------------------------------------
  // AEAD XChaCha20-Poly1305 (IETF)
  // ---------------------------------------------------------------------------

  /// Longitud de clave del AEAD (32 bytes).
  int get aeadKeyBytes;

  /// Longitud del nonce del AEAD (24 bytes).
  int get aeadNonceBytes;

  /// Cifra [plaintext] autenticando [aad] (no se cifra). Devuelve ciphertext||tag.
  Uint8List aeadEncrypt({
    required Uint8List plaintext,
    required Uint8List key,
    required Uint8List nonce,
    required Uint8List aad,
  });

  /// Descifra y **verifica** el tag y el [aad].
  ///
  /// Debe lanzar una excepción si la autenticación falla; nunca devolver
  /// datos en claro sin verificar.
  Uint8List aeadDecrypt({
    required Uint8List ciphertext,
    required Uint8List key,
    required Uint8List nonce,
    required Uint8List aad,
  });

  // ---------------------------------------------------------------------------
  // KDF de contraseña (Argon2id)
  // ---------------------------------------------------------------------------

  /// Longitud de la sal para el KDF de contraseña.
  int get passwordSaltBytes;

  /// Límite de operaciones por defecto (perfil "interactive" de libsodium).
  int get defaultPasswordOpsLimit;

  /// Límite de memoria por defecto (perfil "interactive" de libsodium).
  int get defaultPasswordMemLimit;

  /// Deriva una clave de [password] con Argon2id.
  ///
  /// Los parámetros ([opsLimit], [memLimit]) quedan explícitos y versionados en
  /// el contenedor que los use. Ver mediciones en la auditoría de P1.0.
  Uint8List passwordDeriveKey({
    required Uint8List password,
    required Uint8List salt,
    required int opsLimit,
    required int memLimit,
    required int outputLength,
  });
}
