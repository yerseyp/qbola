import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/app/username_controller.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/domain/contracts/username_service.dart';
import 'package:qbola/domain/identity/identity_card_codec.dart';
import 'package:qbola/domain/identity/identity_factory.dart';
import 'package:qbola/domain/identity/identity_material.dart';
import 'package:qbola/domain/models/identity.dart';
import 'package:qbola/domain/models/username.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';
import 'package:qbola/infra/username/username_cache.dart';

import '../support/crypto_test_support.dart';

/// [UsernameService] falso: cuenta llamadas y devuelve lo que se le indique.
final class _FakeUsernameService implements UsernameService {
  OwnUsername? own;
  UsernameLookup lookup = const UsernameLookup.notFound();
  UsernameActionStatus publishStatus = UsernameActionStatus.ok;
  UsernameActionStatus releaseStatus = UsernameActionStatus.ok;

  int mineCalls = 0;
  int publishCalls = 0;
  int releaseCalls = 0;
  int resolveCalls = 0;
  String? lastPublished;
  String? lastReleased;
  bool? lastDiscoverable;

  @override
  Future<OwnUsername?> mine() async {
    mineCalls++;
    return own;
  }

  @override
  Future<UsernameActionStatus> publish({
    required String username,
    required IdentityCard card,
    required bool discoverable,
    required Uint8List signingSecretKey,
  }) async {
    publishCalls++;
    lastPublished = username;
    lastDiscoverable = discoverable;
    if (publishStatus == UsernameActionStatus.ok) {
      own = OwnUsername(username: username, discoverable: discoverable);
    }
    return publishStatus;
  }

  @override
  Future<UsernameActionStatus> release({
    required String username,
    required IdentityCard card,
    required Uint8List signingSecretKey,
  }) async {
    releaseCalls++;
    lastReleased = username;
    if (releaseStatus == UsernameActionStatus.ok) {
      own = null;
    }
    return releaseStatus;
  }

  @override
  Future<UsernameLookup> resolve(String username) async {
    resolveCalls++;
    return lookup;
  }
}

Uint8List _seed(int base) => Uint8List.fromList(
  List<int>.generate(kIdentityRootSeedBytes, (int i) => (base + i) & 0xFF),
);

void main() {
  late LibsodiumCryptoProvider crypto;
  late IdentityCard card;
  late Uint8List signingSecretKey;
  late Directory dir;
  late FakeClock clock;
  late UsernameCache cache;
  late _FakeUsernameService service;

  setUpAll(() async {
    crypto = LibsodiumCryptoProvider(
      await loadSodiumSumo(libraryPath: resolveLibsodiumPath()),
    );
    final IdentityMaterial material = IdentityFactory(
      crypto: crypto,
      clock: FakeClock(DateTime.utc(2026)),
    ).fromRootSeed(rootSeed: _seed(1), alias: Alias('alice'));
    signingSecretKey = material.signingSecretKey;
    card = const IdentityCardCodec().buildCard(
      signingKey: material.identity.signingKey,
      exchangeKey: material.identity.exchangeKey,
      alias: material.identity.alias,
      signingSecretKey: material.signingSecretKey,
      crypto: crypto,
    );
  });

  setUp(() {
    dir = Directory.systemTemp.createTempSync('qbola-uctrl-');
    clock = FakeClock(DateTime.utc(2026, 1, 1, 12));
    cache = UsernameCache(directory: dir, clock: clock);
    service = _FakeUsernameService();
  });

  tearDown(() {
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
  });

  UsernameController build() => UsernameController(
    service: service,
    cache: cache,
    card: () => card,
    signingSecretKey: () => signingSecretKey,
    crypto: crypto,
  );

  test('refresh() refleja lo que devuelve el servidor', () async {
    final UsernameController controller = build();
    service.own = const OwnUsername(username: 'yersey', discoverable: true);

    await controller.refresh();

    expect(controller.username, 'yersey');
    expect(controller.discoverable, isTrue);
    expect(controller.hasUsername, isTrue);
    expect(service.mineCalls, 1);
  });

  test('publish normaliza y publica con la descubribilidad pedida', () async {
    final UsernameController controller = build();

    final UsernameActionStatus status = await controller.publish(
      '  @YerSey ',
      discoverable: true,
    );

    expect(status, UsernameActionStatus.ok);
    expect(service.lastPublished, 'yersey');
    expect(service.lastDiscoverable, isTrue);
    expect(controller.username, 'yersey');
  });

  test('publish rechaza por política local SIN llamar al servidor', () async {
    final UsernameController controller = build();

    expect(
      await controller.publish('admin', discoverable: true),
      UsernameActionStatus.usernameInvalid,
    );
    expect(service.publishCalls, 0);
    expect(controller.error, isNotNull);
  });

  test('publish con nombre tomado deja el estado intacto', () async {
    final UsernameController controller = build();
    service.publishStatus = UsernameActionStatus.usernameTaken;

    final UsernameActionStatus status = await controller.publish(
      'yersey',
      discoverable: true,
    );

    expect(status, UsernameActionStatus.usernameTaken);
    expect(controller.hasUsername, isFalse);
    expect(controller.error, isNotNull);
  });

  test('resolve remoto cachea: la segunda vez no llama al servicio', () async {
    final UsernameController controller = build();
    service.lookup = UsernameLookup.found(
      UsernameResolution(username: 'yersey', card: card),
    );

    final UsernameLookup first = await controller.resolve('@YERSEY');
    expect(first.status, UsernameLookupStatus.found);
    expect(service.resolveCalls, 1);

    final UsernameLookup second = await controller.resolve('yersey');
    expect(second.status, UsernameLookupStatus.found);
    expect(service.resolveCalls, 1, reason: 'debe salir de la caché');
    expect(
      second.resolution!.card.signingKey.bytes,
      equals(card.signingKey.bytes),
    );
  });

  test('una caché manipulada se descarta y se vuelve a resolver', () async {
    final UsernameController controller = build();
    await cache.ensureLoaded();
    await cache.put('yersey', Uint8List.fromList(<int>[1, 2, 3]));
    service.lookup = UsernameLookup.found(
      UsernameResolution(username: 'yersey', card: card),
    );

    final UsernameLookup lookup = await controller.resolve('yersey');

    expect(lookup.status, UsernameLookupStatus.found);
    expect(service.resolveCalls, 1, reason: 'no puede fiarse de la caché');
    expect(lookup.resolution!.card.signingKey.bytes, equals(card.signingKey.bytes));
  });

  test('un "no encontrado" NO se cachea', () async {
    final UsernameController controller = build();
    service.lookup = const UsernameLookup.notFound();

    await controller.resolve('yersey');
    await controller.resolve('yersey');

    expect(service.resolveCalls, 2, reason: 'puede activarla más tarde');
  });

  test('un username con formato imposible no consulta al servidor', () async {
    final UsernameController controller = build();

    final UsernameLookup lookup = await controller.resolve('ab');

    expect(lookup.status, UsernameLookupStatus.notFound);
    expect(service.resolveCalls, 0);
  });

  test('release limpia el estado y la caché', () async {
    final UsernameController controller = build();
    await controller.publish('yersey', discoverable: true);
    expect(controller.hasUsername, isTrue);

    final UsernameActionStatus status = await controller.release();

    expect(status, UsernameActionStatus.ok);
    expect(controller.hasUsername, isFalse);
    expect(service.lastReleased, 'yersey');
    await cache.ensureLoaded();
    expect(cache.get('yersey'), isNull);
  });

  test('invalidate borra la resolución cacheada (p. ej. al bloquear)', () async {
    final UsernameController controller = build();
    service.lookup = UsernameLookup.found(
      UsernameResolution(username: 'yersey', card: card),
    );
    await controller.resolve('yersey');
    await cache.ensureLoaded();
    expect(cache.get('yersey'), isNotNull);

    await controller.invalidate('@YERSEY');

    expect(cache.get('yersey'), isNull);
  });

  test('adopt fija el estado ya aplicado y cachea la tarjeta propia', () async {
    final UsernameController controller = build();

    await controller.adopt('yersey', discoverable: true);

    expect(controller.username, 'yersey');
    expect(controller.discoverable, isTrue);
    expect(controller.hasUsername, isTrue);
    expect(service.publishCalls, 0, reason: 'no debe volver a publicar');
    await cache.ensureLoaded();
    expect(cache.get('yersey'), isNotNull);
  });

  test('adopt reemplaza el nombre anterior y limpia su caché', () async {
    final UsernameController controller = build();
    await controller.publish('viejo', discoverable: true);

    await controller.adopt('nuevo', discoverable: false);

    expect(controller.username, 'nuevo');
    expect(controller.discoverable, isFalse);
    await cache.ensureLoaded();
    expect(cache.get('nuevo'), isNotNull);
    expect(cache.get('viejo'), isNull);
  });

  test('messageForStatus da un texto por rechazo y vacío en "ok"', () {
    expect(UsernameController.messageForStatus(UsernameActionStatus.ok), isEmpty);
    expect(
      UsernameController.messageForStatus(UsernameActionStatus.usernameTaken),
      isNotEmpty,
    );
    expect(
      UsernameController.messageForStatus(UsernameActionStatus.unavailable),
      isNotEmpty,
    );
  });
}
