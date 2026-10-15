// C9.3 · Persistencia cifrada (DMK + PIN opcional) de las autorizaciones.

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/nearby_authorization.dart';
import 'package:qbola/domain/models/pin.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';
import 'package:qbola/infra/storage/in_memory_key_store.dart';
import 'package:qbola/infra/storage/peer_authorization_vault.dart';

import '../../support/crypto_test_support.dart';

Uint8List _key(int seed) =>
    Uint8List.fromList(List<int>.generate(32, (int i) => (seed + i) & 0xFF));

NearbyPeerAuthorization _grant(
  String id,
  int seed, {
  bool allowConnect = true,
  bool allowRelay = false,
  DateTime? lastSeen,
}) => NearbyPeerAuthorization(
  peerId: IdentityId(id),
  signingKey: PublicSigningKey(_key(seed)),
  allowConnect: allowConnect,
  allowRelay: allowRelay,
  createdAt: DateTime.utc(2026, 1, 2),
  lastSeen: lastSeen,
);

void main() {
  late LibsodiumCryptoProvider crypto;
  late Directory dir;
  late InMemoryKeyStore keyStore;
  late FilePeerAuthorizationStore vault;

  Pin pin() => Pin('1234');

  File vaultFile() => File(
    '${dir.path}${Platform.pathSeparator}peer_authorizations.vault',
  );

  setUpAll(() async {
    final sodium = await loadSodiumSumo(libraryPath: resolveLibsodiumPath());
    crypto = LibsodiumCryptoProvider(sodium);
  });

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('qbola_peerauth_test');
    keyStore = InMemoryKeyStore();
    await keyStore.storeMasterKey(crypto.secureRandomBytes(32));
    vault = FilePeerAuthorizationStore(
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

  test('save → load round-trip preserva identidad, permisos y fechas', () async {
    final grants = <NearbyPeerAuthorization>[
      _grant('qbl1:peer-a', 1, allowRelay: true, lastSeen: DateTime.utc(2026, 1, 3)),
      _grant('qbl1:peer-b', 2, allowConnect: false),
    ];
    await vault.save(grants);

    final loaded = await vault.load();
    expect(loaded, isNotNull);
    expect(loaded, grants);
  });

  test('el fichero en disco no contiene el ID en claro', () async {
    const String marker = 'qbl1:MARCADOR_UNICO_12345';
    await vault.save(<NearbyPeerAuthorization>[
      _grant(marker, 1),
    ]);

    final Uint8List raw = await vaultFile().readAsBytes();
    final String asLatin1 = String.fromCharCodes(raw);
    expect(asLatin1.contains('MARCADOR_UNICO_12345'), isFalse);
    expect(asLatin1.contains('qbl1:'), isFalse);
  });

  test('sin contenedor, load es null y exists false', () async {
    expect(await vault.exists(), isFalse);
    expect(await vault.requiresPin(), isFalse);
    expect(await vault.load(), isNull);
  });

  test('con PIN: requiresPin true y load sin PIN lanza PinRequired', () async {
    await vault.save(
      <NearbyPeerAuthorization>[_grant('qbl1:peer-a', 1)],
      pin: pin(),
    );

    expect(await vault.requiresPin(), isTrue);
    await expectLater(vault.load(), throwsA(isA<PinRequired>()));
    expect(await vault.load(pin: pin()), hasLength(1));
  });

  test('PIN incorrecto → VaultUnlockFailed', () async {
    await vault.save(
      <NearbyPeerAuthorization>[_grant('qbl1:peer-a', 1)],
      pin: pin(),
    );
    await expectLater(
      vault.load(pin: Pin('9999')),
      throwsA(isA<VaultUnlockFailed>()),
    );
  });

  test('DMK distinta → IntegrityFailure', () async {
    await vault.save(<NearbyPeerAuthorization>[_grant('qbl1:peer-a', 1)]);

    final otherKeyStore = InMemoryKeyStore();
    await otherKeyStore.storeMasterKey(crypto.secureRandomBytes(32));
    final otherVault = FilePeerAuthorizationStore(
      directory: dir,
      keyStore: otherKeyStore,
      crypto: crypto,
    );
    await expectLater(
      otherVault.load(),
      throwsA(isA<IntegrityFailure>()),
    );
  });

  test('delete borra solo el fichero de autorizaciones', () async {
    await vault.save(<NearbyPeerAuthorization>[_grant('qbl1:peer-a', 1)]);
    await vault.delete();

    expect(await vaultFile().exists(), isFalse);
    expect(await vault.load(), isNull);
  });
}
