import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

/// Datagrama recibido por un [DatagramChannel]: origen y bytes.
///
/// Se llama `DatagramPacket` (y no `Datagram`) para no colisionar con el
/// `Datagram` de `dart:io`.
final class DatagramPacket {
  const DatagramPacket({
    required this.address,
    required this.port,
    required this.data,
  });

  /// Dirección IP de origen (p. ej. `192.168.0.15`).
  final String address;

  /// Puerto UDP de origen.
  final int port;

  /// Contenido del datagrama.
  final Uint8List data;
}

/// Canal de datagramas, **abstraído para poder testear el descubrimiento sin
/// sockets reales** (C9.2).
///
/// La implementación real es [UdpDatagramChannel]; los tests inyectan un canal
/// en memoria. El descubrimiento nunca importa `dart:io` directamente.
abstract interface class DatagramChannel {
  /// Datagramas entrantes.
  Stream<DatagramPacket> get datagrams;

  /// Envía [data] a `host:port`.
  Future<void> send(Uint8List data, {required String host, required int port});

  /// Libera el socket y cierra el stream.
  Future<void> close();
}

/// Canal de datagramas sobre UDP (`dart:io`), con difusión habilitada.
///
/// Nota Android: recibir difusiones UDP suele funcionar sin permisos extra;
/// recibir **multicast** requeriría un `MulticastLock`. C9.2 usa difusión.
final class UdpDatagramChannel implements DatagramChannel {
  UdpDatagramChannel._(this._socket) {
    _subscription = _socket.listen(_onEvent);
  }

  /// Abre el socket UDP en [port] (0 = puerto efímero).
  static Future<UdpDatagramChannel> bind({
    required int port,
    bool broadcast = true,
    bool reuseAddress = true,
  }) async {
    final RawDatagramSocket socket = await RawDatagramSocket.bind(
      InternetAddress.anyIPv4,
      port,
      reuseAddress: reuseAddress,
    );
    socket.broadcastEnabled = broadcast;
    return UdpDatagramChannel._(socket);
  }

  final RawDatagramSocket _socket;
  final StreamController<DatagramPacket> _datagrams =
      StreamController<DatagramPacket>.broadcast();
  late final StreamSubscription<RawSocketEvent> _subscription;

  @override
  Stream<DatagramPacket> get datagrams => _datagrams.stream;

  void _onEvent(RawSocketEvent event) {
    if (event != RawSocketEvent.read) {
      return;
    }
    final Datagram? received = _socket.receive();
    if (received == null || _datagrams.isClosed) {
      return;
    }
    _datagrams.add(
      DatagramPacket(
        address: received.address.address,
        port: received.port,
        data: received.data,
      ),
    );
  }

  @override
  Future<void> send(
    Uint8List data, {
    required String host,
    required int port,
  }) async {
    _socket.send(data, InternetAddress(host), port);
  }

  @override
  Future<void> close() async {
    await _subscription.cancel();
    _socket.close();
    if (!_datagrams.isClosed) {
      await _datagrams.close();
    }
  }
}
