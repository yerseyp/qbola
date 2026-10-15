// C9.16-B · Autenticación de peers por desafío-respuesta.

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/domain/identity/identity_factory.dart';
import 'package:qbola/domain/identity/identity_material.dart';
import 'package:qbola/domain/models/peer_auth_challenge.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/domain/services/peer_authenticator.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';

import '../support/crypto_test_support.dart';

Uint8List _seed(int base) => Uint8List.fromList(
  List<int>.generate(kIdentityRootSeedBytes, (int i) => (base + i) & 0xFF),
);

void main() {
  late LibsodiumCryptoProvider crypto;
  late FakeClock clock;
  late IdentityFactory factory;
  late IdentityMaterial alice;
  late IdentityMaterial bob;
  late IdentityMaterial eve;
  late PeerAuthenticator auth;

  setUpAll(() async {
    final sodium = await loadSodiumSumo(libraryPath: resolveLibsodiumPath());
    crypto = LibsodiumCryptoProvider(sodium);
  });

  setUp(() {
    clock = FakeClock(DateTime.utc(2026, 1, 1, 12));
    factory = IdentityFactory(crypto: crypto, clock: clock);
    alice = factory.fromRootSeed(rootSeed: _seed(1), alias: Alias('alice'));
    bob = factory.fromRootSeed(rootSeed: _seed(100), alias: Alias('bob'));
    eve = factory.fromRootSeed(rootSeed: _seed(200), alias: Alias('eve'));
    auth = PeerAuthenticator(crypto: crypto, clock: clock);
  });

  PeerAuthChallenge challenge() => auth.createChallenge(
    challengerId: alice.identity.id,
    responderId: bob.identity.id,
  );

  Uint8List signBob(PeerAuthChallenge c) => auth.signResponse(
    challenge: c,
    responderSecretKey: bob.signingSecretKey,
  );

  PeerAuthStatus verify(PeerAuthChallenge c, Uint8List signature) => auth.verify(
    challenge: c,
    responderKey: bob.identity.signingKey,
    signature: signature,
  );

  test('el retado que posee la clave responde y se valida', () {
    final c = challenge();
    expect(verify(c, signBob(c)), PeerAuthStatus.valid);
  });

  test('identidad anunciada desde dirección falsa: firma de otra clave', () {
    // Eve dice ser bob (anuncia su ID), pero solo puede firmar con SU clave.
    final c = challenge();
    final signature = auth.signResponse(
      challenge: c,
      responderSecretKey: eve.signingSecretKey,
    );
    expect(verify(c, signature), PeerAuthStatus.invalidSignature);
  });

  test('una firma manipulada no valida', () {
    final c = challenge();
    final signature = signBob(c);
    signature[0] = signature[0] ^ 0xFF;
    expect(verify(c, signature), PeerAuthStatus.invalidSignature);
  });

  test('una respuesta reutilizada se rechaza (replay)', () {
    final c = challenge();
    final signature = signBob(c);
    expect(verify(c, signature), PeerAuthStatus.valid);
    expect(verify(c, signature), PeerAuthStatus.replayed);
  });

  test('un desafío caducado se rechaza', () {
    final c = challenge();
    clock.advance(const Duration(minutes: 5));
    expect(verify(c, signBob(c)), PeerAuthStatus.expired);
  });

  test('un desafío que no emitimos se rechaza', () {
    final c = challenge();
    final signature = signBob(c);
    final PeerAuthChallenge neverIssued = PeerAuthChallenge(
      id: Uint8List(16),
      nonce: Uint8List(32),
      challengerId: alice.identity.id,
      responderId: bob.identity.id,
      createdAt: clock.now(),
      expiresAt: clock.now().add(const Duration(seconds: 30)),
    );
    expect(verify(neverIssued, signature), PeerAuthStatus.unknownChallenge);
  });

  test('desafíos concurrentes son independientes', () {
    final first = challenge();
    final second = challenge();
    expect(verify(first, signBob(first)), PeerAuthStatus.valid);
    expect(verify(second, signBob(second)), PeerAuthStatus.valid);
  });

  test('el número de desafíos pendientes está acotado', () {
    final bounded = PeerAuthenticator(
      crypto: crypto,
      clock: clock,
      maxPending: 3,
    );
    for (int i = 0; i < 10; i++) {
      bounded.createChallenge(
        challengerId: alice.identity.id,
        responderId: bob.identity.id,
      );
    }
    expect(bounded.pendingCount, lessThanOrEqualTo(3));
  });
}
