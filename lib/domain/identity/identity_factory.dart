// Los parámetros de inyección usan nombres públicos (`crypto`, `clock`) y los
// campos se mantienen privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals
import 'dart:typed_data';

import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/identity/identity_material.dart';
import 'package:qbola/domain/identity/public_identity_id.dart';
import 'package:qbola/domain/models/envelope_constants.dart' show kKdfContextIdentity;
import 'package:qbola/domain/models/identity.dart';
import 'package:qbola/domain/models/value_types.dart';

/// Bytes de la raíz de identidad.
const int kIdentityRootSeedBytes = 32;

/// `subKeyId` de la semilla Ed25519 dentro del contexto `qbl-idn1`.
const int kIdentitySigningSubKeyId = 1;

/// `subKeyId` del escalar X25519 dentro del contexto `qbl-idn1`.
const int kIdentityExchangeSubKeyId = 2;

/// Genera y deriva la identidad a partir del RootSeed (P1.0, opción B; ver
/// `docs/p1-3-identidad.md` §1).
///
/// El dominio solo usa el puerto [CryptoProvider]; no conoce libsodium.
final class IdentityFactory {
  IdentityFactory({required CryptoProvider crypto, required Clock clock})
    : _crypto = crypto,
      _clock = clock;

  final CryptoProvider _crypto;
  final Clock _clock;

  /// Genera una identidad nueva con un RootSeed fresco del CSPRNG.
  IdentityMaterial generate({
    required Alias alias,
    IdentityVersion? version,
  }) => fromRootSeed(
    rootSeed: _crypto.secureRandomBytes(kIdentityRootSeedBytes),
    alias: alias,
    version: version,
  );

  /// Deriva la identidad (claves, ID y fingerprint) de un RootSeed conocido.
  ///
  /// Determinista respecto a [rootSeed]: la misma raíz produce siempre las
  /// mismas claves e ID.
  IdentityMaterial fromRootSeed({
    required Uint8List rootSeed,
    required Alias alias,
    IdentityVersion? version,
    DateTime? createdAt,
  }) {
    if (rootSeed.length != kIdentityRootSeedBytes) {
      throw InvalidIdentity(
        'el RootSeed debe tener $kIdentityRootSeedBytes bytes',
      );
    }

    // Ed25519: semilla derivada por KDF (crypto_kdf, NO HKDF).
    final signingSeed = _crypto.deriveSubKey(
      masterKey: rootSeed,
      context: kKdfContextIdentity,
      subKeyId: kIdentitySigningSubKeyId,
      length: 32,
    );
    final signing = _crypto.signingKeyPairFromSeed(signingSeed);

    // X25519: escalar independiente en otro subKeyId (sin conversión desde Ed25519).
    final exchangeScalar = _crypto.deriveSubKey(
      masterKey: rootSeed,
      context: kKdfContextIdentity,
      subKeyId: kIdentityExchangeSubKeyId,
      length: 32,
    );
    final exchange = _crypto.exchangeKeyPairFromSeed(exchangeScalar);

    final signingKey = PublicSigningKey(signing.publicKey);
    final exchangeKey = PublicExchangeKey(exchange.publicKey);

    final identity = Identity(
      id: buildPublicIdentityId(signingKey: signingKey, crypto: _crypto),
      alias: alias,
      signingKey: signingKey,
      exchangeKey: exchangeKey,
      createdAt: (createdAt ?? _clock.now()).toUtc(),
      version: version ?? IdentityVersion(1),
    );

    return IdentityMaterial(
      identity: identity,
      signingSecretKey: signing.secretKey,
      exchangeSecretKey: exchange.secretKey,
      rootSeed: rootSeed,
    );
  }
}
