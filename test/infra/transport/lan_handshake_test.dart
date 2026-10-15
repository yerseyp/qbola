// C9.17 · Protocolo de handshake LAN autenticado (mutuo) y su códec.
//
// Prueba el protocolo **en memoria** (sin sockets): autenticación mutua válida,
// clave privada incorrecta, identidad falsificada, replay/reflexión, downgrade,
// autorización denegada y límites de frame.

import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/domain/contracts/peer_auth_provider.dart';
import 'package:qbola/domain/identity/identity_factory.dart';
import 'package:qbola/domain/identity/identity_material.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/peer_auth_challenge.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';
import 'package:qbola/infra/transport/lan_handshake.dart';
import 'package:qbola/infra/transport/lan_handshake_codec.dart';

import '../../support/crypto_test_support.dart';

Uint8List _seed(int base) => Uint8List.fromList(
  List<int>.generate(kIdentityRootSeedBytes, (int i) => (base + i) & 0xFF),
);

/// Canal en memoria con fin de transmisión (para no bloquear lecturas).
final class _MemChannel {
  final Queue<Uint8List> _queue = Queue<Uint8List>();
  Completer<void>? _waiter;
  bool _finished = false;

  void add(Uint8List frame) {
    if (_finished) {
      return;
    }
    _queue.add(Uint8List.fromList(frame));
    _waiter?.complete();
    _waiter = null;
  }

  /// Señala que el emisor no enviará más: las lecturas pendientes devuelven
  /// `null` (equivale al cierre de la conexión).
  void finish() {
    _finished = true;
    _waiter?.complete();
    _waiter = null;
  }

  Future<Uint8List?> take() async {
    while (_queue.isEmpty) {
      if (_finished) {
        return null;
      }
      _waiter = Completer<void>();
      await _waiter!.future;
    }
    return _queue.removeFirst();
  }
}

final class _MemIo implements HandshakeIo {
  _MemIo({required this.read, required this.write});

  final _MemChannel read;
  final _MemChannel write;
  final List<Uint8List> written = <Uint8List>[];

  @override
  Future<Uint8List?> readFrame() => read.take();

  @override
  Future<void> writeFrame(Uint8List payload) async {
    written.add(Uint8List.fromList(payload));
    write.add(payload);
  }
}

/// E/S con guion fijo: devuelve frames predefinidos (para probar ataques).
final class _ScriptedIo implements HandshakeIo {
  _ScriptedIo(this._frames);

  final List<Uint8List?> _frames;
  int _index = 0;
  final List<Uint8List> written = <Uint8List>[];

  @override
  Future<Uint8List?> readFrame() async =>
      _index < _frames.length ? _frames[_index++] : null;

  @override
  Future<void> writeFrame(Uint8List payload) async {
    written.add(Uint8List.fromList(payload));
  }
}

// Proveedor de prueba: identidad local + mapa de claves conocidas + autorización.
final class _FakeProvider implements PeerAuthProvider {
  _FakeProvider({
    required this.localIdentityId,
    required this.secret,
    required this.known,
    this.authorized = true,
  });

  @override
  final IdentityId localIdentityId;
  final Uint8List Function() secret;
  final Map<String, PublicSigningKey> known;
  final bool authorized;

  @override
  Uint8List get localSigningSecretKey => secret();

  @override
  PublicSigningKey? expectedSigningKey(IdentityId peerId) => known[peerId.value];

  @override
  bool isAuthorized(PublicSigningKey peerKey) => authorized;
}

void main() {
  late LibsodiumCryptoProvider crypto;
  late FakeClock clock;
  late IdentityFactory factory;
  late IdentityMaterial alice;
  late IdentityMaterial bob;
  late IdentityMaterial eve;
  const LanHandshakeCodec codec = LanHandshakeCodec();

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
  });

  _FakeProvider providerAlice({bool authorized = true}) => _FakeProvider(
    localIdentityId: alice.identity.id,
    secret: () => alice.signingSecretKey,
    known: <String, PublicSigningKey>{
      bob.identity.id.value: bob.identity.signingKey,
    },
    authorized: authorized,
  );

  _FakeProvider providerBob({bool authorized = true}) => _FakeProvider(
    localIdentityId: bob.identity.id,
    secret: () => bob.signingSecretKey,
    known: <String, PublicSigningKey>{
      alice.identity.id.value: alice.identity.signingKey,
    },
    authorized: authorized,
  );

  _FakeProvider providerEve() => _FakeProvider(
    localIdentityId: eve.identity.id,
    secret: () => eve.signingSecretKey,
    known: <String, PublicSigningKey>{
      alice.identity.id.value: alice.identity.signingKey,
    },
  );

  LanHandshake handshake(PeerAuthProvider auth) => LanHandshake(
    crypto: crypto,
    clock: clock,
    auth: auth,
    codec: codec,
  );

  /// Ejecuta un handshake completo entre un iniciador y un respondedor.
  Future<(LanHandshakeResult, LanHandshakeResult, _MemIo, _MemIo)> runMutual({
    _FakeProvider? initiator,
    _FakeProvider? responder,
  }) async {
    final _MemChannel a2b = _MemChannel();
    final _MemChannel b2a = _MemChannel();
    final _MemIo ioA = _MemIo(read: b2a, write: a2b);
    final _MemIo ioB = _MemIo(read: a2b, write: b2a);
    final LanHandshake hA = handshake(initiator ?? providerAlice());
    final LanHandshake hB = handshake(responder ?? providerBob());

    final Future<LanHandshakeResult> fa = () async {
      try {
        return await hA.runInitiator(
          ioA,
          expectedPeerId: bob.identity.id,
        );
      } finally {
        a2b.finish();
      }
    }();
    final Future<LanHandshakeResult> fb = () async {
      try {
        return await hB.runResponder(ioB);
      } finally {
        b2a.finish();
      }
    }();
    final List<LanHandshakeResult> results = await Future.wait(
      <Future<LanHandshakeResult>>[fa, fb],
    );
    return (results[0], results[1], ioA, ioB);
  }

  test('1. handshake mutuo válido autentica ambas identidades', () async {
    final (ra, rb, _, _) = await runMutual();
    expect(ra.status, LanHandshakeStatus.authenticated);
    expect(rb.status, LanHandshakeStatus.authenticated);
    expect(ra.peerId, bob.identity.id);
    expect(rb.peerId, alice.identity.id);
    expect(ra.peerKey, bob.identity.signingKey);
    expect(rb.peerKey, alice.identity.signingKey);
  });

  test('2. clave privada incorrecta: el iniciador rechaza la prueba', () async {
    final badBob = _FakeProvider(
      localIdentityId: bob.identity.id,
      secret: () => eve.signingSecretKey,
      known: <String, PublicSigningKey>{
        alice.identity.id.value: alice.identity.signingKey,
      },
    );
    final (ra, _, _, _) = await runMutual(responder: badBob);
    expect(ra.status, LanHandshakeStatus.invalidProof);
  });

  test('3. identidad falsificada: no responde un desafío ajeno', () async {
    // El iniciador espera a bob, pero el respondedor es en realidad eve.
    final (_, rb, _, _) = await runMutual(responder: providerEve());
    expect(rb.status, LanHandshakeStatus.invalidChallenge);
  });

  test('4. replay de la firma del iniciador se rechaza', () async {
    final (_, _, ioA, _) = await runMutual();
    // Reutiliza los frames capturados de un handshake anterior.
    final captured = ioA.written;
    expect(captured, hasLength(2));
    final _ScriptedIo scripted = _ScriptedIo(<Uint8List?>[
      captured[0],
      captured[1],
    ]);
    final result = await handshake(providerBob()).runResponder(scripted);
    expect(result.status, LanHandshakeStatus.invalidProof);
  });

  test('5. reflexión y mensajes fuera de orden se rechazan', () async {
    final (_, _, _, ioB) = await runMutual();
    // El frame del respondedor (`reply`) reenviado como si fuese un challenge.
    final reflected = _ScriptedIo(<Uint8List?>[ioB.written.single]);
    final r1 = await handshake(providerBob()).runResponder(reflected);
    expect(r1.status, LanHandshakeStatus.invalidChallenge);

    // Un frame de respuesta donde se espera un `reply` (fuera de orden).
    final outOfOrder = _ScriptedIo(<Uint8List?>[codec.encodeResponse(Uint8List(64))]);
    final r2 = await handshake(providerAlice()).runInitiator(
      outOfOrder,
      expectedPeerId: bob.identity.id,
    );
    expect(r2.status, LanHandshakeStatus.invalidChallenge);
  });

  test('6. nonces repetidos (challenge reutilizado) se rechazan', () async {
    final (_, _, ioA, ioB) = await runMutual();
    // Reenvía el `challengeI` ya usado junto con la `reply` del respondedor.
    final replayedReply = _ScriptedIo(<Uint8List?>[ioB.written.single]);
    final r = await handshake(providerAlice()).runInitiator(
      replayedReply,
      expectedPeerId: bob.identity.id,
    );
    // El `challengeBack` no coincide con el desafío nuevo del iniciador.
    expect(r.status, LanHandshakeStatus.invalidChallenge);
    expect(ioA.written, hasLength(2));
  });

  test('7. versión incompatible (downgrade) se rechaza', () async {
    final PeerAuthChallenge v2 = PeerAuthChallenge(
      id: crypto.secureRandomBytes(kPeerAuthChallengeIdBytes),
      nonce: crypto.secureRandomBytes(kPeerAuthNonceBytes),
      challengerId: alice.identity.id,
      responderId: bob.identity.id,
      createdAt: clock.now(),
      expiresAt: clock.now().add(const Duration(seconds: 30)),
      protocolVersion: 2,
    );
    final _ScriptedIo scripted = _ScriptedIo(<Uint8List?>[
      codec.encodeChallenge(v2),
    ]);
    final r = await handshake(providerBob()).runResponder(scripted);
    expect(r.status, LanHandshakeStatus.unsupportedVersion);
  });

  test('8. identidad desconocida no se autentica', () async {
    final stranger = _FakeProvider(
      localIdentityId: alice.identity.id,
      secret: () => alice.signingSecretKey,
      known: <String, PublicSigningKey>{},
    );
    final (ra, _, ioA, _) = await runMutual(initiator: stranger);
    expect(ra.status, LanHandshakeStatus.peerUnknown);
    expect(ioA.written, isEmpty);
  });

  test('9. autorización denegada en el iniciador (sin tráfico)', () async {
    final (ra, _, ioA, _) = await runMutual(
      initiator: providerAlice(authorized: false),
    );
    expect(ra.status, LanHandshakeStatus.notAuthorized);
    expect(ioA.written, isEmpty);
  });

  test('10. autorización denegada en el respondedor (contacto revocado)', () async {
    final (ra, rb, _, _) = await runMutual(
      responder: providerBob(authorized: false),
    );
    // El iniciador autentica al respondedor; el respondedor niega la operación.
    expect(ra.status, LanHandshakeStatus.authenticated);
    expect(rb.status, LanHandshakeStatus.notAuthorized);
  });

  test('11. códec: frames sobredimensionados y round-trip', () {
    expect(codec.decodeChallenge(Uint8List(kLanHandshakeMaxFrame + 1)), isNull);
    expect(codec.decodeReply(Uint8List(kLanHandshakeMaxFrame + 1)), isNull);
    expect(codec.decodeResponse(Uint8List(63)), isNull);
    expect(codec.decodeResponse(Uint8List(64)), isNotNull);

    final PeerAuthChallenge c = PeerAuthChallenge(
      id: crypto.secureRandomBytes(kPeerAuthChallengeIdBytes),
      nonce: crypto.secureRandomBytes(kPeerAuthNonceBytes),
      challengerId: alice.identity.id,
      responderId: bob.identity.id,
      createdAt: clock.now(),
      expiresAt: clock.now().add(const Duration(seconds: 30)),
    );
    final PeerAuthChallenge? back = codec.decodeChallenge(
      codec.encodeChallenge(c),
    );
    expect(back, isNotNull);
    expect(back!.idHex, c.idHex);
    expect(back.nonce, c.nonce);
    expect(back.challengerId, c.challengerId);
    expect(back.responderId, c.responderId);
    // Los bytes firmados deben ser idénticos tras el round-trip.
    expect(back.signingBytes(), c.signingBytes());

    // Un challenge con bytes sobrantes se rechaza (evita reflexión de `reply`).
    expect(
      codec.decodeChallenge(
        Uint8List.fromList(<int>[...codec.encodeChallenge(c), 0x00]),
      ),
      isNull,
    );
  });
}
