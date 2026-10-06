import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/identity/identity_factory.dart';
import 'package:qbola/domain/models/pin.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';
import 'package:qbola/infra/storage/identity_vault.dart';
import 'package:qbola/infra/storage/in_memory_key_store.dart';

import '../../support/crypto_test_support.dart';

void main() {
  late LibsodiumCryptoProvider crypto;
  late IdentityFactory factory;
  late Directory dir;
  late InMemoryKeyStore keyStore;
  late FileIdentityVault vault;

  Pin pin() => Pin('1234');

  File vaultFile() =>
      File('${dir.path}${Platform.pathSeparator}identity.vault');

  setUpAll(() async {
    final sodium = await loadSodiumSumo(libraryPath: resolveLibsodiumPath());
    crypto = LibsodiumCryptoProvider(sodium);
    factory = IdentityFactory(
      crypto: crypto,
      clock: FakeClock(DateTime.utc(2026, 1, 1, 12)),
    );
  });

  setUp(() {
    dir = Directory.systemTemp.createTempSync('qbola_vault_test');
    keyStore = InMemoryKeyStore();
    vault = FileIdentityVault(
      directory: dir,
      keyStore: keyStore,
      crypto: crypto,
      identityFactory: factory,
    );
  });

  tearDown(() {
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
  });

  test('save → load reconstruye la misma identidad', () async {
    final material = factory.generate(alias: Alias('ana'));
    await vault.save(material, pin: pin());

    final loaded = await vault.load(pin: pin());

    expect(loaded, isNotNull);
    expect(loaded!.identity.id, material.identity.id);
    expect(loaded.identity.alias, material.identity.alias);
    expect(loaded.identity.signingKey, material.identity.signingKey);
    expect(loaded.identity.exchangeKey, material.identity.exchangeKey);
    expect(loaded.identity.createdAt, material.identity.createdAt);
    expect(loaded.identity.version, material.identity.version);
    expect(loaded.rootSeed, material.rootSeed);
  });

  test('sin fichero, load devuelve null y exists es false', () async {
    expect(await vault.exists(), isFalse);
    expect(await vault.load(pin: pin()), isNull);
  });

  test('PIN incorrecto → VaultUnlockFailed', () async {
    await vault.save(factory.generate(alias: Alias('ana')), pin: pin());
    expect(
      () => vault.load(pin: Pin('9999')),
      throwsA(isA<VaultUnlockFailed>()),
    );
  });

  test('vault presente sin DMK → StorageFailure', () async {
    await vault.save(factory.generate(alias: Alias('ana')), pin: pin());
    await keyStore.deleteMasterKey();
    expect(() => vault.load(pin: pin()), throwsA(isA<StorageFailure>()));
  });

  test('corrupción de un byte del contenedor → IntegrityFailure', () async {
    await vault.save(factory.generate(alias: Alias('ana')), pin: pin());
    final bytes = await vaultFile().readAsBytes();
    bytes[bytes.length - 1] ^= 0x01;
    await vaultFile().writeAsBytes(bytes, flush: true);
    expect(() => vault.load(pin: pin()), throwsA(isA<IntegrityFailure>()));
  });

  test('contenedor truncado → StorageFailure', () async {
    await vault.save(factory.generate(alias: Alias('ana')), pin: pin());
    final bytes = await vaultFile().readAsBytes();
    await vaultFile().writeAsBytes(Uint8List.sublistView(bytes, 0, 50));
    expect(() => vault.load(pin: pin()), throwsA(isA<StorageFailure>()));
  });

  test('un .tmp sobrante no rompe la carga', () async {
    final material = factory.generate(alias: Alias('ana'));
    await vault.save(material, pin: pin());
    File('${vaultFile().path}.tmp').writeAsBytesSync(<int>[1, 2, 3]);

    final loaded = await vault.load(pin: pin());
    expect(loaded, isNotNull);
    expect(loaded!.identity.id, material.identity.id);
  });

  test('exists y delete', () async {
    await vault.save(factory.generate(alias: Alias('ana')), pin: pin());
    expect(await vault.exists(), isTrue);

    await vault.delete();
    expect(await vault.exists(), isFalse);
    expect(await keyStore.loadMasterKey(), isNull);
    expect(await vault.load(pin: pin()), isNull);
  });

  test('re-guardar con otro alias conserva claves e id', () async {
    final material = factory.generate(alias: Alias('ana'));
    await vault.save(material, pin: pin());

    final renamed = factory.fromRootSeed(
      rootSeed: material.rootSeed,
      alias: Alias('ana-renombrada'),
      version: material.identity.version,
      createdAt: material.identity.createdAt,
    );
    await vault.save(renamed, pin: pin());

    final loaded = await vault.load(pin: pin());
    expect(loaded, isNotNull);
    expect(loaded!.identity.alias.value, 'ana-renombrada');
    expect(loaded.identity.id, material.identity.id);
    expect(loaded.identity.signingKey, material.identity.signingKey);
    expect(loaded.identity.exchangeKey, material.identity.exchangeKey);
    expect(loaded.identity.createdAt, material.identity.createdAt);
  });

  test('sin PIN: guarda y carga sin PIN', () async {
    final material = factory.generate(alias: Alias('ana'));
    await vault.save(material);

    expect(await vault.requiresPin(), isFalse);
    final loaded = await vault.load();
    expect(loaded, isNotNull);
    expect(loaded!.identity.id, material.identity.id);
    expect(loaded.identity.alias, material.identity.alias);
  });

  test('con PIN: requiresPin es true y load sin PIN lanza PinRequired', () async {
    await vault.save(factory.generate(alias: Alias('ana')), pin: pin());

    expect(await vault.requiresPin(), isTrue);
    expect(() => vault.load(), throwsA(isA<PinRequired>()));
  });

  test('activar el PIN después exige PIN para cargar', () async {
    final material = factory.generate(alias: Alias('ana'));
    await vault.save(material);
    await vault.save(material, pin: pin());

    expect(await vault.requiresPin(), isTrue);
    final loaded = await vault.load(pin: pin());
    expect(loaded!.identity.id, material.identity.id);
  });

  test('desactivar el PIN después permite abrir sin PIN', () async {
    final material = factory.generate(alias: Alias('ana'));
    await vault.save(material, pin: pin());
    await vault.save(material);

    expect(await vault.requiresPin(), isFalse);
    final loaded = await vault.load();
    expect(loaded!.identity.id, material.identity.id);
  });

  test('requiresPin sin contenedor es false', () async {
    expect(await vault.requiresPin(), isFalse);
  });
}
