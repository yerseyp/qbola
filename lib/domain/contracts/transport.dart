import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/peer_ref.dart';
import 'package:qbola/domain/models/received_envelope.dart';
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

  /// Sobres entrantes por este transporte, **con el origen y la identidad
  /// autenticada** que fija el propio transporte (C9.18).
  Stream<ReceivedEnvelope> get incoming;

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

  /// Sobres entrantes agregados de todos los transportes, **conservando el
  /// origen** de cada uno (C9.18).
  Stream<ReceivedEnvelope> get incoming;

  /// `true` si algún transporte registrado **no depende de Internet**
  /// (Nearby/BLE/LAN). Cuando es `true`, la entrega no debe condicionarse a que
  /// haya Internet: el envío se intenta y, si no hay ningún peer cerca, el
  /// transporte devuelve `SendUnreachable` y el backoff del `OutboxDrainer` se
  /// encarga del reintento.
  ///
  /// Nota (C9.2): hoy refleja el **registro** del transporte, no la
  /// disponibilidad real de peers. El descubrimiento deberá refinarlo.
  bool get hasOfflineTransport;

  Future<void> start();

  Future<void> stop();

  /// Despacha [envelope] hacia [recipient] eligiendo el transporte disponible.
  Future<SendResult> dispatch(
    Envelope envelope, {
    required IdentityId recipient,
  });
}
