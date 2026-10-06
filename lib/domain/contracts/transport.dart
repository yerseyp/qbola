import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/peer_ref.dart';
import 'package:qbola/domain/models/transport.dart';

/// Puerto de transporte.
///
/// El dominio no conoce TCP, BLE, Wi-Fi, sockets, IP, puertos, DNS ni relay:
/// todo eso queda detrás de este contrato. `LoopbackTransport` y
/// `LocalNetTransport` deben implementar exactamente el mismo contrato y pasar
/// la misma suite de pruebas de contrato.
abstract class Transport {
  /// Identificador del transporte.
  String get id;

  /// Categoría del transporte.
  TransportKind get kind;

  /// Capacidades declaradas.
  TransportCapabilities get capabilities;

  /// Envelopes entrantes por este transporte.
  Stream<Envelope> get incoming;

  /// Enlaces activos observados por este transporte.
  Stream<TransportLink> get links;

  /// Inicia el transporte.
  Future<void> start();

  /// Detiene el transporte.
  Future<void> stop();

  /// Intenta enviar [envelope] a [peer].
  Future<SendResult> send(Envelope envelope, PeerRef peer);

  /// Libera recursos.
  Future<void> dispose();
}

/// Coordina los transportes disponibles y elige el adecuado.
abstract class TransportManager {
  /// Transportes registrados.
  List<Transport> get transports;

  /// Envelopes entrantes agregados de todos los transportes.
  Stream<Envelope> get incoming;

  Future<void> start();

  Future<void> stop();

  /// Despacha [envelope] hacia [recipient] eligiendo el transporte disponible.
  Future<SendResult> dispatch(
    Envelope envelope, {
    required IdentityId recipient,
  });
}
