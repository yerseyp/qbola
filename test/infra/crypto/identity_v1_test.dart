import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/identity/identity_card_codec.dart';
import 'package:qbola/domain/identity/identity_factory.dart';
import 'package:qbola/domain/identity/identity_fingerprint.dart';
import 'package:qbola/domain/identity/public_identity_id.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';

import '../../support/crypto_test_support.dart';

Uint8List _rootSeed(int base) =>
    Uint8List.fromList(List.generate(kIdentityRootSeedBytes, (i) => (base + i) & 0xFF));

void main() {
  late LibsodiumCryptoProvider crypto;
  late IdentityFactory factory;
  late FakeClock clock;
  const cardCodec = IdentityCardCodec();

  setUpAll(() async {
    final sodium = await loadSodiumSumo(libraryPath: resolveLibsodiumPath());
    crypto = LibsodiumCryptoProvider(sodium);
    clock = FakeClock(DateTime.utc(2026, 1, 1, 12));
    factory = IdentityFactory(crypto: crypto, clock: clock);
  });

  group('ID público', () {
    test('formato qbl1:<52 payload><4 checksum> y longitud 61', () {
      final material = factory.fromRootSeed(rootSeed: _rootSeed(1), alias: Alias('ana'));
      final id = material.identity.id.value;
      expect(id.startsWith('qbl1:'), isTrue);
      expect(id.length, 5 + kPublicIdPayloadChars + kPublicIdChecksumChars);
    });

    test('round-trip ID ↔ clave Ed25519', () {
      final material = factory.fromRootSeed(rootSeed: _rootSeed(1), alias: Alias('ana'));
      final recovered = publicIdToSigningKey(id: material.identity.id, crypto: crypto);
      expect(recovered, material.identity.signingKey);
    });

    test('checksum alterado, prefijo y longitud inválidos son rechazados', () {
      final material = factory.fromRootSeed(rootSeed: _rootSeed(1), alias: Alias('ana'));
      final raw = material.identity.id.value;

      // Cambia el último carácter (checksum).
      final badChecksum = '${raw.substring(0, raw.length - 1)}${raw.endsWith('0') ? '1' : '0'}';
      expect(
        () => publicIdToSigningKey(id: IdentityId(badChecksum), crypto: crypto),
        throwsA(isA<InvalidIdentity>()),
      );
      expect(
        () => publicIdToSigningKey(id: IdentityId(raw.replaceFirst('qbl1:', 'qbl2:')), crypto: crypto),
        throwsA(isA<InvalidIdentity>()),
      );
      expect(
        () => publicIdToSigningKey(id: IdentityId('${raw}x'), crypto: crypto),
        throwsA(isA<InvalidIdentity>()),
      );
    });
  });

  group('IdentityFactory', () {
    test('generate produce clave de 32 B y fingerprint de 20 B agrupado', () {
      final material = factory.generate(alias: Alias('ana'));
      expect(material.identity.signingKey.length, 32);
      expect(material.identity.exchangeKey.length, 32);
      expect(material.rootSeed.length, kIdentityRootSeedBytes);
      final fingerprint = computeIdentityFingerprint(
        signingKey: material.identity.signingKey,
        crypto: crypto,
      );
      expect(fingerprint.value.split('-').length, 8);
    });

    test('fromRootSeed es determinista (misma raíz → mismas claves e ID)', () {
      final a = factory.fromRootSeed(rootSeed: _rootSeed(1), alias: Alias('ana'));
      final b = factory.fromRootSeed(rootSeed: _rootSeed(1), alias: Alias('ana'));
      expect(a.identity.id, b.identity.id);
      expect(a.identity.signingKey, b.identity.signingKey);
      expect(a.identity.exchangeKey, b.identity.exchangeKey);
      expect(a.signingSecretKey, b.signingSecretKey);
    });

    test('raíces distintas → identidades distintas', () {
      final a = factory.fromRootSeed(rootSeed: _rootSeed(1), alias: Alias('ana'));
      final b = factory.fromRootSeed(rootSeed: _rootSeed(2), alias: Alias('ana'));
      expect(a.identity.id, isNot(b.identity.id));
    });

    test('RootSeed de longitud incorrecta es rechazado', () {
      expect(
        () => factory.fromRootSeed(rootSeed: Uint8List(16), alias: Alias('ana')),
        throwsA(isA<InvalidIdentity>()),
      );
    });
  });

  group('IdentityCard', () {
    test('build → encode → decode es idempotente', () {
      final material = factory.fromRootSeed(rootSeed: _rootSeed(1), alias: Alias('ana'));
      final card = cardCodec.buildCard(
        signingKey: material.identity.signingKey,
        exchangeKey: material.identity.exchangeKey,
        alias: Alias('ana'),
        signingSecretKey: material.signingSecretKey,
        crypto: crypto,
      );
      final bytes = cardCodec.encode(card);
      final decoded = cardCodec.decode(bytes: bytes, crypto: crypto);
      expect(decoded, card);
      expect(decoded.id, material.identity.id);
      expect(
        decoded.fingerprint,
        computeIdentityFingerprint(signingKey: material.identity.signingKey, crypto: crypto),
      );
    });

    test('tampering de version, claves, alias y firma es rechazado', () {
      final material = factory.fromRootSeed(rootSeed: _rootSeed(1), alias: Alias('ana'));
      final card = cardCodec.buildCard(
        signingKey: material.identity.signingKey,
        exchangeKey: material.identity.exchangeKey,
        alias: Alias('ana'),
        signingSecretKey: material.signingSecretKey,
        crypto: crypto,
      );
      final bytes = cardCodec.encode(card);
      for (final offset in <int>[0, 1, 33, 66, bytes.length - 1]) {
        final tampered = Uint8List.fromList(bytes)..[offset] ^= 0x01;
        expect(
          () => cardCodec.decode(bytes: tampered, crypto: crypto),
          throwsA(isA<InvalidIdentity>()),
          reason: 'no falló al tamperar el offset $offset',
        );
      }
    });

    test('tarjeta truncada es rechazada', () {
      final material = factory.fromRootSeed(rootSeed: _rootSeed(1), alias: Alias('ana'));
      final card = cardCodec.buildCard(
        signingKey: material.identity.signingKey,
        exchangeKey: material.identity.exchangeKey,
        alias: Alias('ana'),
        signingSecretKey: material.signingSecretKey,
        crypto: crypto,
      );
      final bytes = cardCodec.encode(card);
      expect(
        () => cardCodec.decode(bytes: Uint8List.sublistView(bytes, 0, bytes.length - 1), crypto: crypto),
        throwsA(isA<InvalidIdentity>()),
      );
    });
  });
}
