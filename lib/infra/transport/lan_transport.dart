// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/domain/contracts/envelope_codec.dart';
import 'package:qbola/domain/contracts/transport.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/envelope_constants.dart'
    show kMaxEnvelopeBytes, kMinEnvelopeBytes;
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/peer_ref.dart';
import 'package:qbola/domain/models/received_envelope.dart';
import 'package:qbola/domain/models/transport.dart';
import 'package:qbola/infra/transport/lan_handshake.dart';
import 'package:qbola/infra/transport/lan_handshake_codec.dart';

/// Byte con el que el receptor acusa la recepción de un sobre.
const int kLanAckByte = 0x01;

/// Tipo de frame: sobre E2E (`Envelope v1`).
const int kLanFrameEnvelope = 0x01;

/// Tipo de frame: mensaje de control del handshake de autenticación (C9.17).
const int kLanFrameHandshake = 0x02;

/// Fábrica de handshakes: devuelve una instancia fresca por conexión.
typedef LanHandshakeFactory = LanHandshake Function();

/// Transporte **LAN** (C9.4 / C9.17): entrega `Envelope v1` por TCP en la red
/// local, sin Internet.
///
/// Implementa el mismo contrato [Transport] que el relay y el loopback, así que
/// el `TransportManager` lo puede elegir sin tocar el mensaje ni el cifrado.
///
/// Framing: `[u32 big-endian longitud][tipo(1)][carga]`, donde el tipo distingue
/// el **control** del handshake ([kLanFrameHandshake]) del **dato**
/// ([kLanFrameEnvelope]). El receptor responde un único byte [kLanAckByte] tras
/// decodificar y emitir el sobre. El sobre ya va **cifrado y firmado E2E**: este
/// transporte no interpreta su contenido, solo mueve bytes.
///
/// **Autenticación (C9.17):** si se inyecta [handshakeFactory], toda conexión
/// debe completar primero un handshake mutuo de identidad; hasta entonces no se
/// acepta ningún frame de sobre (`kLanFrameEnvelope`). Sin fábrica, el
/// transporte se comporta como TCP simple (modo legado, solo para pruebas). La
/// fábrica **no** aporta confidencialidad al canal: el secreto lo garantiza el
/// sobre E2E.
///
/// Direccionamiento: [PeerRef.transportAddress] = `host:puerto`, tal como lo
/// produce el descubrimiento LAN (C9.2).
final class LanTransport implements Transport {
  LanTransport({
    required EnvelopeCodec codec,
    required Clock clock,
    InternetAddress? bindAddress,
    int listenPort = 0,
    int maxEnvelopeSizeBytes = kMaxEnvelopeBytes,
    Duration connectTimeout = const Duration(seconds: 5),
    Duration readTimeout = const Duration(seconds: 10),
    LanHandshakeFactory? handshakeFactory,
    Duration handshakeTimeout = const Duration(seconds: 5),
    int maxPendingConnections = 64,
  }) : _codec = codec,
       _clock = clock,
       _bindAddress = bindAddress ?? InternetAddress.anyIPv4,
       _listenPort = listenPort,
       _maxEnvelopeSizeBytes = maxEnvelopeSizeBytes,
       _connectTimeout = connectTimeout,
       _readTimeout = readTimeout,
       _handshakeFactory = handshakeFactory,
       _handshakeTimeout = handshakeTimeout,
       _maxPendingConnections = maxPendingConnections;

  final EnvelopeCodec _codec;
  final Clock _clock;
  final InternetAddress _bindAddress;
  final int _listenPort;
  final int _maxEnvelopeSizeBytes;
  final Duration _connectTimeout;
  final Duration _readTimeout;
  final LanHandshakeFactory? _handshakeFactory;
  final Duration _handshakeTimeout;
  final int _maxPendingConnections;

  final StreamController<ReceivedEnvelope> _incoming =
      StreamController<ReceivedEnvelope>.broadcast();
  final StreamController<TransportLink> _links =
      StreamController<TransportLink>.broadcast();
  final Set<Socket> _connections = <Socket>{};

  ServerSocket? _server;
  StreamSubscription<Socket>? _serverSubscription;
  int? _boundPort;
  bool _running = false;
  int _pendingConnections = 0;

  /// Puerto TCP en el que escucha (disponible tras [start]).
  int? get boundPort => _boundPort;

  /// `true` si el servidor está arrancado.
  bool get isRunning => _running;

  /// `true` si el transporte exige autenticación de peers (C9.17).
  bool get requiresAuthentication => _handshakeFactory != null;

  @override
  String get id => 'lan';

  @override
  TransportKind get kind => TransportKind.localNet;

  @override
  TransportCapabilities get capabilities => TransportCapabilities(
    maxEnvelopeSizeBytes: _maxEnvelopeSizeBytes,
    requiresInternet: false,
    supportsBackground: false,
    isReliable: true,
    supportsDiscovery: false,
  );

  @override
  Stream<ReceivedEnvelope> get incoming => _incoming.stream;

  @override
  Stream<TransportLink> get links => _links.stream;

  @override
  Future<void> start() async {
    if (_running) {
      return;
    }
    final ServerSocket server = await ServerSocket.bind(
      _bindAddress,
      _listenPort,
    );
    _server = server;
    _boundPort = server.port;
    _running = true;
    _serverSubscription = server.listen((Socket socket) {
      unawaited(_handle(socket));
    });
  }

  @override
  Future<void> stop() async {
    if (!_running) {
      return;
    }
    _running = false;
    await _serverSubscription?.cancel();
    _serverSubscription = null;
    await _server?.close();
    _server = null;
    _boundPort = null;
    for (final Socket socket in List<Socket>.of(_connections)) {
      socket.destroy();
    }
    _connections.clear();
  }

  @override
  Future<SendResult> send(Envelope envelope, PeerRef peer) async {
    if (!_running) {
      return const SendUnreachable();
    }
    final Uint8List payload;
    try {
      payload = _codec.encode(envelope);
    } on Object {
      return const SendRejected('no se pudo serializar el sobre');
    }
    if (payload.length > _maxEnvelopeSizeBytes) {
      return const SendRejected('el sobre excede el tamaño máximo');
    }
    final (String host, int port)? target = _parseAddress(
      peer.transportAddress,
    );
    if (target == null) {
      // Fallo de **ruta** del peer, no del sobre: el transporte no puede
      // alcanzarlo. Se clasifica como no alcanzable para permitir el fallback
      // al relay (C9.21); no debe marcar el mensaje como permanente.
      return const SendUnreachable();
    }

    final Socket socket;
    try {
      socket = await Socket.connect(
        target.$1,
        target.$2,
        timeout: _connectTimeout,
      );
    } on Object {
      return const SendUnreachable();
    }

    try {
      _setNoDelay(socket);
      final _SocketReader reader = _SocketReader(socket);
      final LanHandshakeFactory? factory = _handshakeFactory;
      if (factory != null) {
        final IdentityId? expectedPeerId = peer.identityId;
        if (expectedPeerId == null) {
          // Sin identidad esperada no hay nada que autenticar: se trata la ruta
          // LAN como no disponible y el manager cae al relay.
          await reader.cancel();
          return const SendUnreachable();
        }
        final LanHandshakeResult result = await factory().runInitiator(
          _handshakeIo(socket, reader),
          expectedPeerId: expectedPeerId,
        );
        if (!result.isAuthenticated) {
          _diag('handshake LAN rechazado (${result.status.name})');
          await reader.cancel();
          return const SendUnreachable();
        }
      }
      _writeFrame(socket, kLanFrameEnvelope, payload);
      await socket.flush();
      final Uint8List? ack = await reader.read(1).timeout(_readTimeout);
      await reader.cancel();
      if (ack != null && ack.isNotEmpty && ack[0] == kLanAckByte) {
        // El peer autenticó la conexión, recibió y decodificó el sobre a nivel
        // de transporte. **No** es entrega lógica al destinatario (eso lo
        // confirma el recibo E2E), así que se devuelve `SendAccepted`.
        _diag('sobre LAN aceptado por el peer');
        return const SendAccepted();
      }
      if (_handshakeFactory != null) {
        // Con autenticación activa, un peer que no acusa (p. ej. denegó la
        // operación tras autenticar) no debe bloquear el mensaje: se trata la
        // ruta LAN como no disponible y el manager cae al relay.
        return const SendUnreachable();
      }
      return const SendError('sin acuse del peer');
    } on Object {
      return const SendError('fallo al enviar por LAN');
    } finally {
      socket.destroy();
    }
  }

  @override
  Future<void> dispose() async {
    await stop();
    if (!_incoming.isClosed) {
      await _incoming.close();
    }
    if (!_links.isClosed) {
      await _links.close();
    }
  }

  // ---------------------------------------------------------------------------

  Future<void> _handle(Socket socket) async {
    // Límite de conexiones pendientes: se rechaza lo que exceda el tope.
    if (_pendingConnections >= _maxPendingConnections) {
      socket.destroy();
      return;
    }
    _pendingConnections++;
    _connections.add(socket);
    final _SocketReader reader = _SocketReader(socket);
    try {
      _setNoDelay(socket);
      final LanHandshakeFactory? factory = _handshakeFactory;
      IdentityId? authenticatedPeerId;
      if (factory != null) {
        final LanHandshakeResult result = await factory().runResponder(
          _handshakeIo(socket, reader),
        );
        if (!result.isAuthenticated) {
          // Conexión no autenticada/ no autorizada: se cierra sin acuse y sin
          // emitir nada. Nunca se acepta un sobre antes de autenticar.
          _diag('handshake LAN rechazado (${result.status.name})');
          return;
        }
        // La identidad autenticada proviene del **handshake**, no del sobre ni
        // de la dirección (C9.18).
        authenticatedPeerId = result.peerId;
        _diag('conexión LAN autenticada: ${authenticatedPeerId?.value}');
      }
      final (int, Uint8List)? frame = await _readFrame(
        reader,
      ).timeout(_readTimeout);
      if (frame == null || frame.$1 != kLanFrameEnvelope) {
        return;
      }
      final Uint8List payload = frame.$2;
      if (payload.length < kMinEnvelopeBytes ||
          payload.length > _maxEnvelopeSizeBytes) {
        return;
      }
      final Envelope envelope = _codec.decode(payload);
      // Sin consumidor de la recepción no hay aceptación válida: **no** se acusa
      // (el emisor reintentará por otra ruta) para no «aceptar y perder» el
      // sobre. Cierra la ventana entre arrancar el transporte y suscribirse.
      if (_incoming.isClosed || !_incoming.hasListener) {
        return;
      }
      _incoming.add(
        ReceivedEnvelope(
          envelope: envelope,
          origin: TransportKind.localNet,
          authenticatedPeerId: authenticatedPeerId,
        ),
      );
      if (!_links.isClosed) {
        _links.add(
          TransportLink(
            peer: PeerRef(
              transportAddress:
                  '${socket.remoteAddress.address}:${socket.remotePort}',
              kind: TransportKind.localNet,
            ),
            transport: TransportKind.localNet,
            lastSeen: _clock.now(),
          ),
        );
      }
      _diag('sobre LAN recibido y acusado');
      socket.add(<int>[kLanAckByte]);
      await socket.flush();
    } on Object {
      // Frame inválido, timeout, handshake fallido o desconexión: se cierra sin
      // acuse.
    } finally {
      await reader.cancel();
      socket.destroy();
      _connections.remove(socket);
      _pendingConnections--;
    }
  }

  /// E/S de frames de handshake sobre el mismo [reader] del socket.
  ///
  /// `readFrame` devuelve `null` si el siguiente frame **no** es de control
  /// (p. ej. un sobre enviado antes de autenticar) o si excede el tamaño de
  /// control: así el handshake falla y la conexión se rechaza.
  HandshakeIo _handshakeIo(Socket socket, _SocketReader reader) =>
      _ClosureHandshakeIo(
        read: () async {
          final (int, Uint8List)? frame = await _readFrame(
            reader,
          ).timeout(_handshakeTimeout);
          if (frame == null ||
              frame.$1 != kLanFrameHandshake ||
              frame.$2.length > kLanHandshakeMaxFrame) {
            return null;
          }
          return frame.$2;
        },
        write: (Uint8List payload) async {
          _writeFrame(socket, kLanFrameHandshake, payload);
          await socket.flush();
        },
      );

  void _setNoDelay(Socket socket) {
    try {
      socket.setOption(SocketOption.tcpNoDelay, true);
    } on Object {
      // Algunas plataformas no permiten la opción; no es crítico.
    }
  }

  void _writeFrame(Socket socket, int kind, Uint8List payload) {
    final ByteData header = ByteData(4)
      ..setUint32(0, payload.length + 1, Endian.big);
    socket
      ..add(header.buffer.asUint8List())
      ..add(<int>[kind])
      ..add(payload);
  }

  /// Lee `[u32 longitud][tipo(1)][carga]`. `null` si la longitud es inválida o
  /// la conexión se cerró.
  Future<(int, Uint8List)?> _readFrame(_SocketReader reader) async {
    final Uint8List? lengthBytes = await reader.read(4);
    if (lengthBytes == null) {
      return null;
    }
    final int length = ByteData.sublistView(
      lengthBytes,
    ).getUint32(0, Endian.big);
    if (length < 1 || length > _maxEnvelopeSizeBytes + 1) {
      return null;
    }
    final Uint8List? body = await reader.read(length);
    if (body == null) {
      return null;
    }
    return (body[0], Uint8List.sublistView(body, 1));
  }

  /// Interpreta `host:puerto`. Devuelve `null` si no es válido.
  (String, int)? _parseAddress(String address) {
    final int separator = address.lastIndexOf(':');
    if (separator <= 0 || separator == address.length - 1) {
      return null;
    }
    final String host = address.substring(0, separator);
    final int? port = int.tryParse(address.substring(separator + 1));
    if (host.isEmpty || port == null || port <= 0 || port > 65535) {
      return null;
    }
    return (host, port);
  }
}

/// Diagnóstico de Nearby, **solo en debug** (los `assert` se eliminan en release).
///
/// No registra claves, secretos ni contenido: solo etapa, transporte y la
/// identidad pública (`qbl1:…`, autocertificada y difundida en la LAN).
void _diag(String message) {
  assert(() {
    debugPrint('[QBOLA-NEARBY] $message');
    return true;
  }());
}

/// [HandshakeIo] sobre dos closures (lectura/escritura de frames de control).
final class _ClosureHandshakeIo implements HandshakeIo {
  _ClosureHandshakeIo({required this.read, required this.write});

  final Future<Uint8List?> Function() read;
  final Future<void> Function(Uint8List payload) write;

  @override
  Future<Uint8List?> readFrame() => read();

  @override
  Future<void> writeFrame(Uint8List payload) => write(payload);
}

/// Lector con buffer sobre un socket: permite leer exactamente N bytes aunque
/// los fragmentos TCP no coincidan con los límites del frame.
final class _SocketReader {
  _SocketReader(Stream<Uint8List> stream)
    : _iterator = StreamIterator<Uint8List>(stream);

  final StreamIterator<Uint8List> _iterator;
  Uint8List _buffer = Uint8List(0);
  int _offset = 0;

  /// Lee [count] bytes, o `null` si la conexión se cerró antes.
  Future<Uint8List?> read(int count) async {
    final BytesBuilder out = BytesBuilder(copy: false);
    while (out.length < count) {
      if (_offset < _buffer.length) {
        final int take = math.min(count - out.length, _buffer.length - _offset);
        out.add(Uint8List.sublistView(_buffer, _offset, _offset + take));
        _offset += take;
        continue;
      }
      if (!await _iterator.moveNext()) {
        return null;
      }
      _buffer = _iterator.current;
      _offset = 0;
    }
    return out.takeBytes();
  }

  Future<void> cancel() => _iterator.cancel();
}
