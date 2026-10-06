// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:qbola/domain/contracts/envelope_codec.dart';
import 'package:qbola/domain/contracts/relay_client.dart';
import 'package:qbola/domain/contracts/transport.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/message.dart';
import 'package:qbola/domain/models/peer_ref.dart';
import 'package:qbola/domain/models/transport.dart';
import 'package:qbola/infra/messaging/local_messaging_service.dart';

/// Cablea el transporte relay con la mensajería local (P2.2, 3.4.1).
///
/// Es la pieza que unía `Transport` y `MessagingService` en el diseño §6:
/// - **Salida:** sella el [Message] (`LocalMessagingService.sealOutgoing`) y lo
///   deposita en el relay.
/// - **Entrada:** cada `Envelope` entrante se **persiste** (apertura + dedup) y
///   **solo entonces** se acusa en el relay (T7). Si la persistencia falla, no
///   se acusa: el sobre queda para reintento y el dedup por `messageId` evita
///   duplicados.
///
/// El relay es ciego: aquí solo se mueven bytes de `Envelope v1` ya cifrados.
final class RelayMessaging {
  RelayMessaging({
    required Transport transport,
    required RelayClient client,
    required LocalMessagingService messaging,
    EnvelopeCodec? codec,
    String? Function(Envelope envelope)? resolveContactId,
    void Function(int bytes, String? contactId, bool outgoing)? onTraffic,
  }) : _transport = transport,
       _client = client,
       _messaging = messaging,
       _codec = codec,
       _resolveContactId = resolveContactId,
       _onTraffic = onTraffic;

  final Transport _transport;
  final RelayClient _client;
  final LocalMessagingService _messaging;

  /// Codec para medir el tamaño real del sobre (tráfico de red). Opcional.
  final EnvelopeCodec? _codec;

  /// Resuelve a qué contacto pertenece un sobre entrante (por su `senderHint`).
  final String? Function(Envelope envelope)? _resolveContactId;

  /// Notifica el tráfico de red de un sobre: bytes, contacto y dirección.
  final void Function(int bytes, String? contactId, bool outgoing)? _onTraffic;

  final StreamController<Envelope> _received =
      StreamController<Envelope>.broadcast();

  StreamSubscription<Envelope>? _subscription;
  bool _running = false;

  /// Transporte subyacente (para diagnóstico/estado en la UI).
  Transport get transport => _transport;

  /// `true` si el relay está escuchando.
  bool get isRunning => _running;

  /// Envelopes entrantes ya persistidos y acusados, para refrescar la UI.
  Stream<Envelope> get received => _received.stream;

  /// Arranca el transporte y empieza a consumir entrantes.
  Future<void> start() async {
    if (_running) {
      return;
    }
    await _transport.start();
    _running = true;
    _subscription = _transport.incoming.listen(
      (Envelope envelope) => unawaited(_onEnvelope(envelope)),
      onError: (Object _) {
        // El transporte ya silencia errores transitorios; aquí no se propaga.
      },
    );
    // Catch-up inmediato de lo que quedara pendiente (T6, pull). Sin él, la
    // entrega dependería del primer ciclo de polling.
    try {
      await backfill();
    } catch (e) {
      _diag('backfill falló: $e');
    }
  }

  /// Trae y procesa lo pendiente del buzón propio (T6, *pull* / *backfill*).
  ///
  /// Útil tras una reconexión: recupera lo depositado mientras no había sesión.
  Future<void> backfill() async {
    final List<Envelope> pending = await _client.fetch();
    for (final Envelope envelope in pending) {
      await _onEnvelope(envelope);
    }
  }

  /// Detiene la escucha sin liberar recursos.
  Future<void> stop() async {
    if (!_running) {
      return;
    }
    _running = false;
    await _subscription?.cancel();
    _subscription = null;
    await _transport.stop();
  }

  /// Libera recursos (transporte, streams).
  Future<void> dispose() async {
    await stop();
    await _received.close();
  }

  /// Sella [message] y lo deposita en el relay del destinatario.
  Future<SendResult> send(Message message) async {
    final Envelope envelope = await _messaging.sealOutgoing(message);
    _recordTraffic(envelope, message.recipientId.value, outgoing: true);
    return _transport.send(
      envelope,
      PeerRef(
        transportAddress: envelope.recipientHint.value,
        kind: TransportKind.relay,
      ),
    );
  }

  /// Persiste y acusa un sobre entrante.
  Future<void> _onEnvelope(Envelope envelope) async {
    _recordTraffic(
      envelope,
      _resolveContactId?.call(envelope),
      outgoing: false,
    );
    try {
      await _messaging.handleIncoming(envelope);
    } catch (e) {
      // No se acusa un sobre que no se pudo persistir (se reintentará).
      _diag('handleIncoming falló (no se acusa): $e');
      return;
    }
    try {
      await _client.ack(envelope.id);
    } catch (_) {
      // Si el ack falla, el sobre se reentrega; el dedup lo descarta.
    }
    if (!_received.isClosed) {
      _received.add(envelope);
    }
  }

  /// Notifica el tamaño del sobre al monitor de red (si hay observador).
  ///
  /// Con codec, el tamaño es el del sobre serializado (lo que viaja de verdad);
  /// sin él, se aproxima sumando el material criptográfico.
  void _recordTraffic(
    Envelope envelope,
    String? contactId, {
    required bool outgoing,
  }) {
    final void Function(int, String?, bool)? record = _onTraffic;
    if (record == null) {
      return;
    }
    final int bytes =
        _codec?.encode(envelope).length ?? _estimateEnvelopeBytes(envelope);
    record(bytes, contactId, outgoing);
  }

  int _estimateEnvelopeBytes(Envelope envelope) =>
      envelope.ciphertext.length +
      envelope.signature.length +
      envelope.ephemeralPublicKey.length +
      envelope.nonce.length;
}

/// Diagnóstico del relay, **solo en debug** (los `assert` se eliminan en release).
void _diag(String message) {
  assert(() {
    debugPrint('[QBOLA-RELAY] $message');
    return true;
  }());
}
