// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals
import 'dart:async';

import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/domain/contracts/relay_client.dart';
import 'package:qbola/domain/contracts/transport.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/envelope_constants.dart'
    show kMaxEnvelopeBytes;
import 'package:qbola/domain/models/peer_ref.dart';
import 'package:qbola/domain/models/received_envelope.dart';
import 'package:qbola/domain/models/transport.dart';
import 'package:qbola/domain/models/value_types.dart';

/// Transporte por **relay store-and-forward ciego** (P2.2).
///
/// Implementa el mismo contrato [Transport] que `LoopbackTransport` (P0) y
/// `LocalNetTransport` (futuro): el dominio nunca ve HTTP, WebSocket ni el
/// backend concreto. Delega todo en un [RelayClient], que solo transporta bytes
/// de `Envelope v1` ya cifrados.
///
/// Direccionamiento: el buzón es el `recipientHint` del propio sobre (T2); no
/// depende de [PeerRef]. Ver `docs/p2-2-transporte-relay.md` §7.
final class RelayTransport implements Transport {
  RelayTransport({
    required RelayClient client,
    required Clock clock,
    int maxEnvelopeSizeBytes = kMaxEnvelopeBytes,
  }) : _client = client,
       _clock = clock,
       _maxEnvelopeSizeBytes = maxEnvelopeSizeBytes;

  final RelayClient _client;
  final Clock _clock;
  final int _maxEnvelopeSizeBytes;

  bool _running = false;

  /// `true` si el transporte está arrancado.
  bool get isRunning => _running;

  @override
  String get id => 'relay';

  @override
  TransportKind get kind => TransportKind.relay;

  @override
  TransportCapabilities get capabilities => TransportCapabilities(
    maxEnvelopeSizeBytes: _maxEnvelopeSizeBytes,
    requiresInternet: true,
    supportsBackground: false,
    isReliable: true,
    supportsDiscovery: false,
    addressesByRecipientHint: true,
  );

  @override
  Stream<ReceivedEnvelope> get incoming => _client.incoming.map(
    (Envelope envelope) => ReceivedEnvelope(
      envelope: envelope,
      // El relay es ciego y no autentica identidad: el origen es el transporte,
      // y **no** hay identidad autenticada a nivel de transporte (C9.18).
      origin: TransportKind.relay,
    ),
  );

  @override
  Stream<TransportLink> get links => _client.peers.map(
    (EnvelopeHint hint) => TransportLink(
      peer: PeerRef(transportAddress: hint.value, kind: TransportKind.relay),
      transport: TransportKind.relay,
      lastSeen: _clock.now(),
    ),
  );

  @override
  Future<void> start() async {
    if (_running) {
      return;
    }
    await _client.start();
    _running = true;
  }

  @override
  Future<void> stop() async {
    if (!_running) {
      return;
    }
    _running = false;
    await _client.stop();
  }

  @override
  Future<SendResult> send(Envelope envelope, PeerRef peer) async {
    if (!_running) {
      return const SendUnreachable();
    }
    if (envelope.ciphertext.length > _maxEnvelopeSizeBytes) {
      return const SendRejected('el sobre excede el tamaño máximo');
    }
    final RelayDepositOutcome outcome = await _client.deposit(envelope);
    return switch (outcome) {
      RelayDepositOutcome.accepted => const SendAccepted(),
      RelayDepositOutcome.rejected => const SendRejected(
        'el relay rechazó el sobre',
      ),
      RelayDepositOutcome.unavailable => const SendUnreachable(),
    };
  }

  @override
  Future<void> dispose() async {
    await _client.dispose();
    _running = false;
  }
}
