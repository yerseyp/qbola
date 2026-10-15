// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals
import 'dart:async';

import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/domain/contracts/relay_client.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/value_types.dart';

/// Relay **store-and-forward ciego** en memoria (P2.2).
///
/// Es la implementación de referencia del buzón (§5 del diseño) para tests y
/// E2E en proceso: indexa por `recipientHint`, deduplica por `envelopeId`,
/// descarta expirados y **nunca** interpreta el contenido (solo guarda bytes).
///
/// No es apto para producción: la materialización real es gestionada (Supabase).
final class InMemoryRelay {
  InMemoryRelay({required Clock clock}) : _clock = clock;

  final Clock _clock;

  // hint → (envelopeId → sobre)
  final Map<String, Map<String, Envelope>> _mailboxes =
      <String, Map<String, Envelope>>{};
  final StreamController<Envelope> _inserts =
      StreamController<Envelope>.broadcast();

  /// Deposita [envelope]. Idempotente por `envelopeId` (T9) y respeta el TTL (T10).
  RelayDepositOutcome deposit(Envelope envelope) {
    if (envelope.isExpired(_clock.now())) {
      return RelayDepositOutcome.rejected;
    }
    final Map<String, Envelope> inbox = _mailboxes.putIfAbsent(
      envelope.recipientHint.value,
      () => <String, Envelope>{},
    );
    if (inbox.containsKey(envelope.id.value)) {
      return RelayDepositOutcome.accepted;
    }
    inbox[envelope.id.value] = envelope;
    _inserts.add(envelope);
    return RelayDepositOutcome.accepted;
  }

  /// Sobres no expirados del buzón [hint] (purga los caducados al vuelo).
  List<Envelope> fetch(EnvelopeHint hint) {
    final Map<String, Envelope>? inbox = _mailboxes[hint.value];
    if (inbox == null) {
      return const <Envelope>[];
    }
    final DateTime now = _clock.now();
    inbox.removeWhere((_, Envelope e) => e.isExpired(now));
    return inbox.values.toList(growable: false);
  }

  /// Borra el sobre [envelopeId] del buzón [hint] (ack de transporte, T7).
  void ack(EnvelopeHint hint, EnvelopeId envelopeId) {
    _mailboxes[hint.value]?.remove(envelopeId.value);
  }

  /// Push de nuevos sobres para [hint].
  Stream<Envelope> watch(EnvelopeHint hint) =>
      _inserts.stream.where((Envelope e) => e.recipientHint == hint);

  /// Elimina todos los sobres caducados de todos los buzones.
  void prune() {
    final DateTime now = _clock.now();
    for (final Map<String, Envelope> inbox in _mailboxes.values) {
      inbox.removeWhere((_, Envelope e) => e.isExpired(now));
    }
  }

  /// Sobres actualmente custodiados (para inspección en tests).
  List<Envelope> get stored => _mailboxes.values
      .expand((Map<String, Envelope> inbox) => inbox.values)
      .toList(growable: false);

  Future<void> dispose() => _inserts.close();
}

/// [RelayClient] en proceso contra un [InMemoryRelay].
///
/// Simula la comunicación A → relay → B sin sockets, igual que
/// `LoopbackNetwork` en P0. El relay es ciego: solo ve bytes.
final class InMemoryRelayClient implements RelayClient {
  @override
  Future<void> prepareSession() async {}
  InMemoryRelayClient({
    required InMemoryRelay relay,
    required EnvelopeHint ownHint,
  }) : _relay = relay,
       _ownHint = ownHint;

  final InMemoryRelay _relay;
  final EnvelopeHint _ownHint;

  final StreamController<Envelope> _incoming =
      StreamController<Envelope>.broadcast();
  final StreamController<EnvelopeHint> _peers =
      StreamController<EnvelopeHint>.broadcast();

  StreamSubscription<Envelope>? _watch;
  bool _running = false;

  /// Buzón propio.
  EnvelopeHint get ownHint => _ownHint;

  @override
  Stream<Envelope> get incoming => _incoming.stream;

  @override
  Stream<EnvelopeHint> get peers => _peers.stream;

  @override
  Future<void> start() async {
    if (_running) {
      return;
    }
    _running = true;
    _watch = _relay.watch(_ownHint).listen((Envelope envelope) {
      _incoming.add(envelope);
      _peers.add(envelope.senderHint);
    });
  }

  @override
  Future<void> stop() async {
    if (!_running) {
      return;
    }
    _running = false;
    await _watch?.cancel();
    _watch = null;
  }

  @override
  Future<void> dispose() async {
    await stop();
    await _incoming.close();
    await _peers.close();
  }

  @override
  Future<RelayDepositOutcome> deposit(Envelope envelope) async {
    if (!_running) {
      return RelayDepositOutcome.unavailable;
    }
    return _relay.deposit(envelope);
  }

  @override
  Future<List<Envelope>> fetch() async {
    if (!_running) {
      return const <Envelope>[];
    }
    return _relay.fetch(_ownHint);
  }

  @override
  Future<void> ack(EnvelopeId envelopeId) async {
    _relay.ack(_ownHint, envelopeId);
  }

  @override
  Future<void> registerPushToken(String? token) async {
    // El relay en memoria no tiene avisos push: no hay nada que registrar.
  }
}
