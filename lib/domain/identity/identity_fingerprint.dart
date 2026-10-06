import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/models/value_types.dart';

/// Número de bytes del digest BLAKE2b usado para el fingerprint.
const int kIdentityFingerprintDigestBytes = 32;

/// Número de bytes del fingerprint tras el truncamiento (160 bits).
const int kIdentityFingerprintBytes = 20;

/// Calcula el fingerprint de una identidad a partir de su clave pública de
/// firma (Ed25519).
///
/// ## Definición exacta
///
/// 1. **input**: bytes crudos de la clave pública Ed25519 (32 bytes).
/// 2. **hash**: BLAKE2b no claveado, 32 bytes (256 bits).
/// 3. **truncamiento**: primeros 20 bytes (160 bits).
/// 4. **encoding**: Base32 Crockford, mayúsculas, agrupado en bloques de 4
///    separados por `-` (8 grupos).
///
/// Propiedades: determinista, estable, independiente del alias, del dispositivo
/// y del transporte. No usa el alias ni ninguna identidad secundaria.
///
/// 160 bits son suficientes para una comparación humana segura.
Fingerprint computeIdentityFingerprint({
  required PublicSigningKey signingKey,
  required CryptoProvider crypto,
}) {
  final digest = crypto.genericHash(
    message: signingKey.bytes,
    outputLength: kIdentityFingerprintDigestBytes,
  );
  return Fingerprint.fromDigest(digest, length: kIdentityFingerprintBytes);
}
