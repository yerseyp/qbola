import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/codec/base32.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/identity/identity_fingerprint.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/pin.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';
import 'package:qbola/infra/storage/contacts_vault.dart';
import 'package:qbola/infra/storage/in_memory_key_store.dart';

import '../../support/crypto_test_support.dart';

Uint8List _seed(int base) =>
    Uint8List.fromList(List.generate(32, (i) => (base + i) & 0xFF));

void main() {
  late LibsodiumCryptoProvider crypto;
  late Directory dir;
  late InMemoryKeyStore keyStore;
  late FileContactsVault vault;

  Pin pin() => Pin('1234');

  File vaultFile() => File('${dir.path}${Platform.pathSeparator}contacts.vault');

  Contact contact(
    int seed, {
    ContactStatus status = ContactStatus.pending,
    ContactSource source = ContactSource.qr,
    DateTime? verifiedAt,
  }) {
    final signingKey = PublicSigningKey(_seed(seed));
    return Contact(
      id: ContactId(crockfordBase32Encode(_seed(seed + 200))),
      alias: Alias('contacto-$seed'),
      signingKey: signingKey,
      exchangeKey: PublicExchangeKey(_seed(seed + 100)),
      fingerprint: computeIdentityFingerprint(
        signingKey: signingKey,
        crypto: crypto,
      ),
      status: status,
      source: source,
      addedAt: DateTime.utc(2026, 1, 2),
      verifiedAt: verifiedAt,
    );
  }

  setUpAll(() async {
    final sodium = await loadSodiumSumo(libraryPath: resolveLibsodiumPath());
    crypto = LibsodiumCryptoProvider(sodium);
  });

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('qbola_contacts_test');
    keyStore = InMemoryKeyStore();
    await keyStore.storeMasterKey(crypto.secureRandomBytes(32));
    vault = FileContactsVault(
      directory: dir,
      keyStore: keyStore,
      crypto: crypto,
    );
  });

  tearDown(() {
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
  });

  test('save → load round-trip preserva estado, verificación y claves', () async {
    final accepted = contact(
      2,
      status: ContactStatus.accepted,
      verifiedAt: DateTime.utc(2026, 1, 3),
    );
    final contacts = <Contact>[contact(1), accepted];
    await vault.save(contacts, pin: pin());

    final loaded = await vault.load(pin: pin());

    expect(loaded, isNotNull);
    expect(loaded, contacts);
    expect(loaded![1].status, ContactStatus.accepted);
    expect(loaded[1].isVerified, isTrue);
    expect(loaded[1].verifiedAt, DateTime.utc(2026, 1, 3));
  });

  test('lista vacía hace round-trip', () async {
    await vault.save(<Contact>[], pin: pin());
    expect(await vault.load(pin: pin()), isEmpty);
  });

  test('estado "identidad modificada" hace round-trip', () async {
    final changed = contact(3, status: ContactStatus.changed);
    await vault.save(<Contact>[changed], pin: pin());

    final loaded = await vault.load(pin: pin());

    expect(loaded, isNotNull);
    expect(loaded!.single.status, ContactStatus.changed);
    expect(loaded.single.isVerified, isFalse);
  });

  test('solicitud de contacto (requested, por @usuario) hace round-trip', () async {
    final request = contact(
      5,
      status: ContactStatus.requested,
      source: ContactSource.username,
    );
    await vault.save(<Contact>[request], pin: pin());

    final loaded = await vault.load(pin: pin());

    expect(loaded, isNotNull);
    expect(loaded!.single.status, ContactStatus.requested);
    expect(loaded.single.source, ContactSource.username);
    expect(loaded.single.isVerified, isFalse);
  });

  test('sin PIN: guarda y carga contactos sin PIN', () async {
    await vault.save(<Contact>[contact(4)]);

    expect(await vault.requiresPin(), isFalse);
    final List<Contact>? loaded = await vault.load();
    expect(loaded, isNotNull);
    expect(loaded!.single.id, contact(4).id);
  });

  test('sin fichero, load devuelve null y exists es false', () async {
    expect(await vault.exists(), isFalse);
    expect(await vault.load(pin: pin()), isNull);
  });

  test('sin DMK, save → StorageFailure', () async {
    await keyStore.deleteMasterKey();
    expect(
      () => vault.save(<Contact>[contact(1)], pin: pin()),
      throwsA(isA<StorageFailure>()),
    );
  });

  test('PIN incorrecto → VaultUnlockFailed', () async {
    await vault.save(<Contact>[contact(1)], pin: pin());
    expect(
      () => vault.load(pin: Pin('9999')),
      throwsA(isA<VaultUnlockFailed>()),
    );
  });

  test('corrupción de un byte → IntegrityFailure', () async {
    await vault.save(<Contact>[contact(1)], pin: pin());
    final bytes = await vaultFile().readAsBytes();
    bytes[bytes.length - 1] ^= 0x01;
    await vaultFile().writeAsBytes(bytes, flush: true);
    expect(() => vault.load(pin: pin()), throwsA(isA<IntegrityFailure>()));
  });

  test('contenedor truncado → StorageFailure', () async {
    await vault.save(<Contact>[contact(1)], pin: pin());
    final bytes = await vaultFile().readAsBytes();
    await vaultFile().writeAsBytes(Uint8List.sublistView(bytes, 0, 50));
    expect(() => vault.load(pin: pin()), throwsA(isA<StorageFailure>()));
  });

  test('los contactos persisten entre instancias del vault (mismo fichero)', () async {
    await vault.save(<Contact>[contact(1)], pin: pin());

    final reopened = FileContactsVault(
      directory: dir,
      keyStore: keyStore,
      crypto: crypto,
    );
    final loaded = await reopened.load(pin: pin());

    expect(loaded, isNotNull);
    expect(loaded!.length, 1);
    expect(loaded.first.alias, Alias('contacto-1'));
    expect(loaded.first.id, contact(1).id);
  });

  test('delete borra solo el contenedor de contactos, no la DMK', () async {
    await vault.save(<Contact>[contact(1)], pin: pin());
    expect(await vault.exists(), isTrue);

    await vault.delete();

    expect(await vault.exists(), isFalse);
    expect(await keyStore.loadMasterKey(), isNotNull);
  });
}
