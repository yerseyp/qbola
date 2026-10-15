// C9.17 · Transporte LAN autenticado: handshake obligatorio antes de aceptar
// sobres, rechazo de sobres pre-autenticación, timeout, concurrencia y fallback
// al relay cuando la autenticación LAN no se completa.

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/core/codec/base32.dart';
import 'package:qbola/domain/contracts/peer_auth_provider.dart';
import 'package:qbola/domain/contracts/transport.dart';
import 'package:qbola/domain/identity/identity_factory.dart';
import 'package:qbola/domain/identity/identity_material.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/envelope_constants.dart'
    show kEnvelopeVersionV1;
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/peer_ref.dart';
import 'package:qbola/domain/models/received_envelope.dart';
import 'package:qbola/domain/models/transport.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/domain/routing/peer_directory.dart';
import 'package:qbola/infra/codec/envelope_codec_v1.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';
import 'package:qbola/infra/transport/lan_handshake.dart';
import 'package:qbola/infra/transport/lan_transport.dart';
import 'package:qbola/infra/transport/transport_manager.dart';

import '../../support/crypto_test_support.dart';

Uint8List _seed(int base) => Uint8List.fromList(
  List<int>.generate(kIdentityRootSeedBytes, (int i) => (base + i) & 0xFF),
);

Uint8List _bytes(int length, int value) =>
    Uint8List.fromList(List<int>.filled(length, value));

String _crocknow(int value) => crockfordBase32Encode(_bytes(16, value));

Envelope _envelope({int mark = 3}) => Envelope(
  version: kEnvelopeVersionV1,
  id: EnvelopeId(_crocknow(7)),
  recipientHint: EnvelopeHint(_crocknow(1)),
  senderHint: EnvelopeHint(_crocknow(2)),
  createdAt: DateTime.utc(2026, 1, 1, 12),
  ttl: const Duration(hours: 1),
  hopLimit: 8,
  ciphertext: _bytes(64, mark),
  signature: _bytes(64, 4),
  ephemeralPublicKey: _bytes(32, 5),
  nonce: _bytes(24, 6),
);

final class _Provider implements PeerAuthProvider {
  _Provider({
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
  PublicSigningKey? expectedSigningKey(IdentityId peerId) =>
      known[peerId.value];

  @override
  bool isAuthorized(PublicSigningKey peerKey) => authorized;
}

/// Relay mínimo: registra lo enviado y siempre acepta.
final class _FakeRelay implements Transport {
  final List<Envelope> sent = <Envelope>[];

  @override
  String get id => 'relay';

  @override
  TransportKind get kind => TransportKind.relay;

  @override
  TransportCapabilities get capabilities => TransportCapabilities(
    maxEnvelopeSizeBytes: 64 * 1024,
    requiresInternet: true,
    addressesByRecipientHint: true,
  );

  @override
  Stream<ReceivedEnvelope> get incoming => const Stream<ReceivedEnvelope>.empty();

  @override
  Stream<TransportLink> get links => const Stream<TransportLink>.empty();

  @override
  Future<void> start() async {}

  @override
  Future<void> stop() async {}

  @override
  Future<SendResult> send(Envelope envelope, PeerRef peer) async {
    sent.add(envelope);
    return const SendAccepted();
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  final EnvelopeCodecV1 codec = EnvelopeCodecV1();
  late FakeClock clock;
  late LibsodiumCryptoProvider crypto;
  late IdentityMaterial alice;
  late IdentityMaterial bob;

  final List<LanTransport> created = <LanTransport>[];

  setUpAll(() async {
    final sodium = await loadSodiumSumo(libraryPath: resolveLibsodiumPath());
    crypto = LibsodiumCryptoProvider(sodium);
  });

  setUp(() {
    clock = FakeClock(DateTime.utc(2026, 1, 1, 12));
    final IdentityFactory factory = IdentityFactory(crypto: crypto, clock: clock);
    alice = factory.fromRootSeed(rootSeed: _seed(1), alias: Alias('alice'));
    bob = factory.fromRootSeed(rootSeed: _seed(100), alias: Alias('bob'));
  });

  tearDown(() async {
    for (final LanTransport t in created) {
      await t.dispose();
    }
    created.clear();
  });

  _Provider aliceProvider({bool authorized = true}) => _Provider(
    localIdentityId: alice.identity.id,
    secret: () => alice.signingSecretKey,
    known: <String, PublicSigningKey>{
      bob.identity.id.value: bob.identity.signingKey,
    },
    authorized: authorized,
  );

  _Provider bobProvider({bool authorized = true}) => _Provider(
    localIdentityId: bob.identity.id,
    secret: () => bob.signingSecretKey,
    known: <String, PublicSigningKey>{
      alice.identity.id.value: alice.identity.signingKey,
    },
    authorized: authorized,
  );

  LanTransport make({
    required PeerAuthProvider provider,
    Duration handshakeTimeout = const Duration(seconds: 2),
    int maxPendingConnections = 64,
  }) {
    final t = LanTransport(
      codec: codec,
      clock: clock,
      bindAddress: InternetAddress.loopbackIPv4,
      listenPort: 0,
      connectTimeout: const Duration(seconds: 2),
      readTimeout: const Duration(seconds: 2),
      handshakeTimeout: handshakeTimeout,
      maxPendingConnections: maxPendingConnections,
      handshakeFactory: () =>
          LanHandshake(crypto: crypto, clock: clock, auth: provider),
    );
    created.add(t);
    return t;
  }

  PeerRef peerFor(LanTransport t) => PeerRef(
    transportAddress: '127.0.0.1:${t.boundPort}',
    identityId: bob.identity.id,
    kind: TransportKind.localNet,
  );

  test('A → B autenticado: se entrega el sobre', () async {
    final a = make(provider: aliceProvider());
    final b = make(provider: bobProvider());
    await a.start();
    await b.start();
    expect(a.requiresAuthentication, isTrue);

    final Completer<Envelope> received = Completer<Envelope>();
    final sub = b.incoming.listen(
      (ReceivedEnvelope r) => received.complete(r.envelope),
    );

    final Envelope envelope = _envelope();
    final SendResult result = await a.send(envelope, peerFor(b));

    expect(result, equals(const SendAccepted()));
    expect(await received.future, equals(envelope));
    await sub.cancel();
  });

  test('la recepción LAN lleva origen localNet y la identidad del handshake', () async {
    final a = make(provider: aliceProvider());
    final b = make(provider: bobProvider());
    await a.start();
    await b.start();

    final Completer<ReceivedEnvelope> received = Completer<ReceivedEnvelope>();
    final sub = b.incoming.listen(received.complete);

    // El sobre declara un `senderHint` ajeno: el origen autenticado NO debe
    // derivarse del sobre, sino del handshake (C9.18, criterio 1).
    final Envelope envelope = Envelope(
      version: kEnvelopeVersionV1,
      id: EnvelopeId(_crocknow(7)),
      recipientHint: EnvelopeHint(_crocknow(1)),
      senderHint: EnvelopeHint(_crocknow(0xEE)),
      createdAt: DateTime.utc(2026, 1, 1, 12),
      ttl: const Duration(hours: 1),
      hopLimit: 8,
      ciphertext: _bytes(64, 3),
      signature: _bytes(64, 4),
      ephemeralPublicKey: _bytes(32, 5),
      nonce: _bytes(24, 6),
    );
    await a.send(envelope, peerFor(b));

    final ReceivedEnvelope got = await received.future;
    expect(got.origin, TransportKind.localNet);
    expect(got.authenticatedPeerId, alice.identity.id);
    expect(got.hasAuthenticatedPeer, isTrue);
    await sub.cancel();
  });

  test('un sobre enviado antes de autenticar se rechaza', () async {
    final b = make(provider: bobProvider());
    await b.start();

    final List<ReceivedEnvelope> got = <ReceivedEnvelope>[];
    final sub = b.incoming.listen(got.add);

    // Cliente crudo: escribe un frame de SOBRE como primer frame (sin handshake).
    final socket = await Socket.connect(
      InternetAddress.loopbackIPv4,
      b.boundPort!,
    );
    final Uint8List body = codec.encode(_envelope());
    final ByteData header = ByteData(4)
      ..setUint32(0, body.length + 1, Endian.big);
    socket
      ..add(header.buffer.asUint8List())
      ..add(<int>[kLanFrameEnvelope])
      ..add(body);
    await socket.flush();
    await Future<void>.delayed(const Duration(milliseconds: 150));
    socket.destroy();

    expect(got, isEmpty);
    await sub.cancel();
  });

  test('handshake sin respuesta agota el tiempo y no emite nada', () async {
    final b = make(
      provider: bobProvider(),
      handshakeTimeout: const Duration(milliseconds: 150),
    );
    await b.start();

    final List<ReceivedEnvelope> got = <ReceivedEnvelope>[];
    final sub = b.incoming.listen(got.add);

    final socket = await Socket.connect(
      InternetAddress.loopbackIPv4,
      b.boundPort!,
    );
    // No envía nada: el handshake debe expirar.
    await Future<void>.delayed(const Duration(milliseconds: 400));
    socket.destroy();

    expect(got, isEmpty);
    await sub.cancel();
  });

  test('peer con identidad desconocida → SendUnreachable (no autentica)', () async {
    final a = make(
      provider: _Provider(
        localIdentityId: alice.identity.id,
        secret: () => alice.signingSecretKey,
        known: <String, PublicSigningKey>{},
      ),
    );
    final b = make(provider: bobProvider());
    await a.start();
    await b.start();

    final List<ReceivedEnvelope> got = <ReceivedEnvelope>[];
    final sub = b.incoming.listen(got.add);

    final result = await a.send(_envelope(), peerFor(b));
    expect(result, equals(const SendUnreachable()));
    expect(got, isEmpty);
    await sub.cancel();
  });

  test('conexiones concurrentes autenticadas se entregan todas', () async {
    final a = make(provider: aliceProvider());
    final b = make(provider: bobProvider());
    await a.start();
    await b.start();

    final List<ReceivedEnvelope> got = <ReceivedEnvelope>[];
    final sub = b.incoming.listen(got.add);

    final List<Future<SendResult>> sends = <Future<SendResult>>[
      for (int i = 0; i < 6; i++) a.send(_envelope(mark: i), peerFor(b)),
    ];
    final List<SendResult> results = await Future.wait(sends);
    expect(results.every((SendResult r) => r is SendAccepted), isTrue);

    // Espera a que lleguen todos.
    for (int i = 0; i < 20 && got.length < 6; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(got, hasLength(6));
    await sub.cancel();
  });

  test('si la autenticación LAN no se completa, el manager cae al relay', () async {
    // El transporte LAN no conoce la identidad del destinatario: el handshake
    // no arranca y el envío se marca no alcanzable.
    final lan = make(
      provider: _Provider(
        localIdentityId: alice.identity.id,
        secret: () => alice.signingSecretKey,
        known: <String, PublicSigningKey>{},
      ),
    );
    await lan.start();

    final _FakeRelay relay = _FakeRelay();
    final IdentityId recipient = IdentityId(bob.identity.id.value);
    final directory = PeerDirectory(clock: clock)
      ..observe(
        DiscoveredPeer(
          peer: PeerRef(
            transportAddress: '127.0.0.1:${lan.boundPort}',
            identityId: recipient,
            kind: TransportKind.localNet,
          ),
          transport: TransportKind.localNet,
          seenAt: clock.now(),
          expiresAt: clock.now().add(const Duration(minutes: 1)),
        ),
      );
    final manager = DefaultTransportManager(
      transports: <Transport>[lan, relay],
      directory: directory,
    );
    await manager.start();

    final Envelope envelope = _envelope();
    final SendResult result = await manager.dispatch(
      envelope,
      recipient: recipient,
    );
    expect(result, equals(const SendAccepted()));
    expect(relay.sent, hasLength(1));
    expect(relay.sent.single, same(envelope));

    await manager.dispose();
  });
}
