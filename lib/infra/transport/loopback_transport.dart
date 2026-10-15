import 'dart:async';

import 'package:qbola/domain/contracts/transport.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/peer_ref.dart';
import 'package:qbola/domain/models/received_envelope.dart';
import 'package:qbola/domain/models/transport.dart';

/// Red loopback en memoria compartida entre varios [LoopbackTransport].
///
/// Permite pruebas A → LoopbackTransport → B sin sockets ni radios. Es la base
/// del E2E en CI. NO transporta nada fuera del proceso.
final class LoopbackNetwork {
  final Map<String, LoopbackTransport> _nodes = <String, LoopbackTransport>{};

  /// Registra un nodo. Devuelve `false` si la dirección ya está ocupada.
  bool register(LoopbackTransport transport) {
    if (_nodes.containsKey(transport.address.value)) {
      return false;
    }
    _nodes[transport.address.value] = transport;
    return true;
  }

  /// Quita un nodo de la red.
  void unregister(LoopbackTransport transport) {
    _nodes.remove(transport.address.value);
  }

  /// Entrega [envelope] al nodo indicado por su `recipientHint`.
  SendResult deliver(Envelope envelope) {
    final target = _nodes[envelope.recipientHint.value];
    if (target == null || !target.isRunning) {
      return const SendUnreachable();
    }
    target.deliverIncoming(envelope);
    return const SendAccepted();
  }
}

/// Transporte en memoria para tests.
///
/// Implementa el mismo contrato [Transport] que implementarán los transportes
/// reales (LocalNet, BLE, Internet, Relay). No aplica cifrado: en P0 solo
/// valida el pipeline de contrato.
final class LoopbackTransport implements Transport {
  LoopbackTransport({
    required this.address,
    required this.network,
    this.maxEnvelopeSizeBytes = 1024 * 1024,
  });

  /// Dirección lógica del nodo dentro de la red loopback.
  final IdentityId address;

  final LoopbackNetwork network;
  final int maxEnvelopeSizeBytes;

  final StreamController<ReceivedEnvelope> _incoming =
      StreamController<ReceivedEnvelope>.broadcast();
  final StreamController<TransportLink> _links =
      StreamController<TransportLink>.broadcast();

  bool _running = false;

  bool get isRunning => _running;

  @override
  String get id => 'loopback:${address.value}';

  @override
  TransportKind get kind => TransportKind.loopback;

  @override
  TransportCapabilities get capabilities => TransportCapabilities(
    maxEnvelopeSizeBytes: maxEnvelopeSizeBytes,
    supportsDiscovery: true,
    addressesByRecipientHint: true,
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
    if (!network.register(this)) {
      throw StateError('La dirección ${address.value} ya está en uso.');
    }
    _running = true;
  }

  @override
  Future<void> stop() async {
    if (!_running) {
      return;
    }
    _running = false;
    network.unregister(this);
  }

  @override
  Future<SendResult> send(Envelope envelope, PeerRef peer) async {
    if (!_running) {
      return const SendUnreachable();
    }
    if (envelope.ciphertext.length > maxEnvelopeSizeBytes) {
      return const SendRejected('El envelope excede el tamaño máximo.');
    }
    return network.deliver(envelope);
  }

  @override
  Future<void> dispose() async {
    await stop();
    await _incoming.close();
    await _links.close();
  }

  /// Entrega un envelope entrante a los suscriptores de [incoming].
  void deliverIncoming(Envelope envelope) {
    if (!_running) {
      return;
    }
    // El loopback no autentica identidad: el origen es el propio transporte.
    _incoming.add(
      ReceivedEnvelope(envelope: envelope, origin: TransportKind.loopback),
    );
  }
}
