import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/contact/contact_registrar.dart';
import 'package:qbola/domain/contact/qr_payload_codec.dart';
import 'package:qbola/domain/identity/identity_card_codec.dart';
import 'package:qbola/domain/identity/identity_factory.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/identity.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';

import '../../support/crypto_test_support.dart';

Uint8List _seed(int base) =>
    Uint8List.fromList(List.generate(32, (i) => (base + i) & 0xFF));

void main() {
  late LibsodiumCryptoProvider crypto;
  late IdentityFactory factory;
  const cardCodec = IdentityCardCodec();
  final qrCodec = QrPayloadCodec();
  const registrar = ContactRegistrar();

  setUpAll(() async {
    final sodium = await loadSodiumSumo(libraryPath: resolveLibsodiumPath());
    crypto = LibsodiumCryptoProvider(sodium);
    factory = IdentityFactory(
      crypto: crypto,
      clock: FakeClock(DateTime.utc(2026, 1, 1, 12)),
    );
  });

  IdentityCard cardFor(int seed, String alias) {
    final material = factory.fromRootSeed(
      rootSeed: _seed(seed),
      alias: Alias(alias),
    );
    return cardCodec.buildCard(
      signingKey: material.identity.signingKey,
      exchangeKey: material.identity.exchangeKey,
      alias: Alias(alias),
      signingSecretKey: material.signingSecretKey,
      crypto: crypto,
    );
  }

  group('QrPayloadCodec', () {
    test('encode/decode round-trip devuelve la misma tarjeta', () {
      final card = cardFor(1, 'ana');
      final text = qrCodec.encode(card);
      expect(text.startsWith(kQrCardPrefix), isTrue);
      expect(qrCodec.decode(text: text, crypto: crypto), card);
    });

    test('prefijo incorrecto → InvalidContact', () {
      expect(
        () => qrCodec.decode(text: 'qbola:contact:ABC', crypto: crypto),
        throwsA(isA<InvalidContact>()),
      );
    });

    test('cuerpo vacío o no canónico → InvalidContact', () {
      expect(
        () => qrCodec.decode(text: kQrCardPrefix, crypto: crypto),
        throwsA(isA<InvalidContact>()),
      );
      expect(
        () => qrCodec.decode(text: '${kQrCardPrefix}III', crypto: crypto),
        throwsA(isA<InvalidContact>()),
      );
    });

    test('un carácter alterado invalida la firma → InvalidContact', () {
      final text = qrCodec.encode(cardFor(1, 'ana'));
      final tampered =
          '${text.substring(0, text.length - 1)}${text.endsWith('0') ? '1' : '0'}';
      expect(
        () => qrCodec.decode(text: tampered, crypto: crypto),
        throwsA(isA<InvalidContact>()),
      );
    });
  });

  group('ContactRegistrar', () {
    test('alta nueva queda pending y conserva las claves de la tarjeta', () {
      final card = cardFor(1, 'ana');
      final registration = registrar.register(
        card: card,
        existing: null,
        source: ContactSource.qr,
        addedAt: DateTime.utc(2026, 1, 2),
      );
      expect(registration.identityChanged, isFalse);
      expect(registration.contact.status, ContactStatus.pending);
      expect(registration.contact.signingKey, card.signingKey);
      expect(registration.contact.exchangeKey, card.exchangeKey);
      expect(registration.contact.id.value, card.id.value);
    });

    test('misma clave → sin cambio de identidad', () {
      final card = cardFor(1, 'ana');
      final existing = registrar.buildFromCard(
        card: card,
        source: ContactSource.qr,
        addedAt: DateTime.utc(2026, 1, 2),
      );
      final registration = registrar.register(
        card: card,
        existing: existing,
        source: ContactSource.qr,
        addedAt: DateTime.utc(2026, 1, 3),
      );
      expect(registration.identityChanged, isFalse);
      expect(registration.contact, existing);
    });

    test('mismo id con otra clave → identityChanged', () {
      final cardA = cardFor(1, 'ana');
      final existing = registrar.buildFromCard(
        card: cardA,
        source: ContactSource.qr,
        addedAt: DateTime.utc(2026, 1, 2),
      );
      final cardB = cardFor(2, 'ana');
      final conflicting = Contact(
        id: existing.id,
        alias: existing.alias,
        signingKey: cardB.signingKey,
        exchangeKey: cardB.exchangeKey,
        fingerprint: existing.fingerprint,
        status: existing.status,
        source: existing.source,
        addedAt: existing.addedAt,
      );
      final detected = registrar.register(
        card: cardA,
        existing: conflicting,
        source: ContactSource.qr,
        addedAt: DateTime.utc(2026, 1, 4),
      );
      expect(detected.identityChanged, isTrue);
    });

    test('markVerified marca accepted y verifiedAt', () {
      final pending = registrar.buildFromCard(
        card: cardFor(1, 'ana'),
        source: ContactSource.qr,
        addedAt: DateTime.utc(2026, 1, 2),
      );
      final verified = registrar.markVerified(
        pending,
        DateTime.utc(2026, 1, 2, 1),
      );
      expect(verified.status, ContactStatus.accepted);
      expect(verified.isVerified, isTrue);
    });
  });
}
