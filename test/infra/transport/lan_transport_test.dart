// C9.4 · Transporte LAN (TCP) con el mismo envelope E2E.
//
// Se prueba por loopback real (127.0.0.1): entrega, acuse, tamaño máximo,
// dirección inválida, peer cerrado y enlaces observados.

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/core/codec/base32.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/envelope_constants.dart' show kEnvelopeVersionV1;
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/peer_ref.dart';
import 'package:qbola/domain/models/received_envelope.dart';
import 'package:qbola/domain/models/transport.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/codec/envelope_codec_v1.dart';
import 'package:qbola/infra/transport/lan_transport.dart';
import 'package:test/test.dart';

Uint8List _bytes(int length, int value) =>
    Uint8List.fromList(List<int>.filled(length, value));

String _crocknow(int value) => crockfordBase32Encode(_bytes(16, value));

Envelope _envelope({int cipherLen = 64}) => Envelope(
  version: kEnvelopeVersionV1,
  id: EnvelopeId(_crocknow(7)),
  recipientHint: EnvelopeHint(_crocknow(1)),
  senderHint: EnvelopeHint(_crocknow(2)),
  createdAt: DateTime.utc(2026, 1, 1, 12),
  ttl: const Duration(hours: 1),
  hopLimit: 8,
  ciphertext: _bytes(cipherLen, 3),
  signature: _bytes(64, 4),
  ephemeralPublicKey: _bytes(32, 5),
  nonce: _bytes(24, 6),
);

void main() {
  final EnvelopeCodecV1 codec = EnvelopeCodecV1();
  final FakeClock clock = FakeClock(DateTime.utc(2026, 1, 1, 12));
  final List<LanTransport> created = <LanTransport>[];

  LanTransport make({
    int maxEnvelopeSizeBytes = 65740,
    int maxPendingConnections = 64,
  }) {
    final LanTransport transport = LanTransport(
      codec: codec,
      clock: clock,
      bindAddress: InternetAddress.loopbackIPv4,
      listenPort: 0,
      maxEnvelopeSizeBytes: maxEnvelopeSizeBytes,
      connectTimeout: const Duration(seconds: 2),
      readTimeout: const Duration(seconds: 2),
      maxPendingConnections: maxPendingConnections,
    );
    created.add(transport);
    return transport;
  }

  tearDown(() async {
    for (final LanTransport transport in created) {
      await transport.dispose();
    }
    created.clear();
  });

  test('declara tipo localNet sin Internet', () {
    final t = make();
    expect(t.id, 'lan');
    expect(t.kind, TransportKind.localNet);
    expect(t.capabilities.requiresInternet, isFalse);
    expect(t.capabilities.isReliable, isTrue);
  });

  test('start publica el puerto y stop lo libera', () async {
    final t = make();
    expect(t.boundPort, isNull);
    await t.start();
    expect(t.isRunning, isTrue);
    expect(t.boundPort, isNotNull);
    await t.stop();
    expect(t.isRunning, isFalse);
    expect(t.boundPort, isNull);
  });

  test('enviar antes de start devuelve SendUnreachable', () async {
    final t = make();
    final result = await t.send(
      _envelope(),
      const PeerRef(transportAddress: '127.0.0.1:1234'),
    );
    expect(result, equals(const SendUnreachable()));
  });

  test('rechaza sobres que exceden el tamaño máximo', () async {
    final t = make(maxEnvelopeSizeBytes: 100);
    await t.start();
    final result = await t.send(
      _envelope(),
      PeerRef(transportAddress: '127.0.0.1:${t.boundPort}'),
    );
    expect(result, isA<SendRejected>());
  });

  test('dirección de peer inválida → SendUnreachable (fallo de ruta)', () async {
    final t = make();
    await t.start();
    final result = await t.send(
      _envelope(),
      const PeerRef(transportAddress: 'sin-puerto'),
    );
    // C9.21: es un fallo de ruta (el transporte no alcanza al peer), no un
    // rechazo definitivo del sobre: debe permitir el fallback al relay.
    expect(result, isA<SendUnreachable>());
  });

  test('puerto cerrado → SendUnreachable', () async {
    final tmp = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final int deadPort = tmp.port;
    await tmp.close();

    final t = make();
    await t.start();
    final result = await t.send(
      _envelope(),
      PeerRef(transportAddress: '127.0.0.1:$deadPort'),
    );
    expect(result, equals(const SendUnreachable()));
  });

  test('A → B por LAN: se entrega el mismo envelope y B lo emite', () async {
    final a = make();
    final b = make();
    await a.start();
    await b.start();

    final Completer<Envelope> received = Completer<Envelope>();
    final Completer<TransportLink> link = Completer<TransportLink>();
    final subReceived = b.incoming.listen(
      (ReceivedEnvelope r) => received.complete(r.envelope),
    );
    final subLink = b.links.listen(link.complete);

    final Envelope envelope = _envelope();
    final SendResult result = await a.send(
      envelope,
      PeerRef(transportAddress: '127.0.0.1:${b.boundPort}'),
    );

    expect(result, equals(const SendAccepted()));
    expect(await received.future, equals(envelope));
    final TransportLink seen = await link.future;
    expect(seen.transport, TransportKind.localNet);
    expect(seen.peer.transportAddress, startsWith('127.0.0.1:'));

    await subReceived.cancel();
    await subLink.cancel();
  });

  test('un frame malformado no emite nada', () async {
    final b = make();
    await b.start();

    final List<Envelope> got = <Envelope>[];
    final sub = b.incoming.listen((ReceivedEnvelope r) => got.add(r.envelope));

    final socket = await Socket.connect(
      InternetAddress.loopbackIPv4,
      b.boundPort!,
    );
    // Longitud declarada mayor que el máximo admitido: el servidor cierra.
    socket.add(Uint8List.fromList(<int>[0x00, 0x0F, 0x42, 0x40]));
    await socket.flush();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    socket.destroy();

    expect(got, isEmpty);
    await sub.cancel();
  });

  test('sin consumidor de la recepción no se acusa (no acepta y pierde)', () async {
    final b = make();
    await b.start();

    // Cliente crudo que envía un sobre válido; **nadie** escucha `b.incoming`.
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

    final List<int> data = <int>[];
    final sub = socket.listen(data.addAll);
    await Future<void>.delayed(const Duration(milliseconds: 150));
    // Sin acuse: el emisor reintentará por otra ruta (no se confirma en vano).
    expect(data, isEmpty);
    await sub.cancel();
    socket.destroy();
  });

  test('rechaza conexiones por encima del tope de pendientes', () async {
    final b = make(maxPendingConnections: 1);
    await b.start();
    final sub = b.incoming.listen((_) {});

    // s1 ocupa el único hueco y no envía nada (queda pendiente).
    final s1 = await Socket.connect(InternetAddress.loopbackIPv4, b.boundPort!);
    await Future<void>.delayed(const Duration(milliseconds: 50));

    // s2 excede el tope: el servidor la cierra de inmediato.
    final s2 = await Socket.connect(InternetAddress.loopbackIPv4, b.boundPort!);
    await s2.drain<void>().timeout(const Duration(seconds: 2));

    s1.destroy();
    await sub.cancel();
  });
}
