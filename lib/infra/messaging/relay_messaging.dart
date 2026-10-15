// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:qbola/core/errors/envelope_ack_policy.dart';
import 'package:qbola/core/logging/startup_trace.dart';
import 'package:qbola/domain/contracts/envelope_codec.dart';
import 'package:qbola/domain/contracts/relay_client.dart';
import 'package:qbola/domain/contracts/transport.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/message.dart';
import 'package:qbola/domain/models/quarantined_envelope.dart';
import 'package:qbola/domain/models/received_envelope.dart';
import 'package:qbola/domain/models/transport.dart';
import 'package:qbola/domain/services/envelope_quarantine.dart';
import 'package:qbola/infra/messaging/local_messaging_service.dart';
import 'package:qbola/infra/transport/transport_manager.dart';

/// Cablea el transporte relay con la mensajería local (P2.2, 3.4.1).
///
/// Es la pieza que unía `Transport` y `MessagingService` en el diseño §6:
/// - **Salida:** sella el [Message] (`LocalMessagingService.sealOutgoing`) y lo
///   deposita en el relay.
/// - **Entrada:** cada `Envelope` entrante se **persiste** (apertura + dedup) y
///   **solo entonces** se acusa en el relay (T7). Si la persistencia falla, el
///   ACK es una decisión **explícita por lista blanca** (P0.1): se acusa solo lo
///   permanente y estructural; lo ambiguo o transitorio queda sin acusar para no
///   convertir un reintento en una pérdida de mensajes (ver
///   [envelopeAckDecisionFor]).
///
/// El relay es ciego: aquí solo se mueven bytes de `Envelope v1` ya cifrados.
final class RelayMessaging {
  RelayMessaging({
    required Transport transport,
    required RelayClient client,
    required LocalMessagingService messaging,
    TransportManager? manager,
    EnvelopeCodec? codec,
    EnvelopeQuarantine? quarantine,
    String? Function(Envelope envelope)? resolveContactId,
    void Function(int bytes, String? contactId, bool outgoing)? onTraffic,
  }) : _transport = transport,
       _manager =
           manager ??
           DefaultTransportManager(transports: <Transport>[transport]),
       _ownsManager = manager == null,
       _client = client,
       _messaging = messaging,
       _codec = codec,
       _quarantine = quarantine,
       _resolveContactId = resolveContactId,
       _onTraffic = onTraffic;

  /// Transporte relay (diagnóstico/estado en la UI). El envío real pasa por
  /// [_manager], que puede agregar más transportes (Nearby/BLE/LAN, futuro).
  final Transport _transport;

  /// Coordinador de transportes. Si no se inyecta, envuelve solo [_transport],
  /// de modo que el comportamiento con relay único es idéntico al anterior.
  final TransportManager _manager;

  /// `true` si el manager lo creó esta instancia (y por tanto debe liberarlo).
  final bool _ownsManager;

  final RelayClient _client;
  final LocalMessagingService _messaging;

  /// Codec para medir el tamaño real del sobre (tráfico de red) y para
  /// serializar un sobre antes de custodiarlo en cuarentena. Opcional.
  final EnvelopeCodec? _codec;

  /// Cuarentena local (P0.2). Si es `null`, los sobres de cuarentena quedan sin
  /// custodiar y por tanto **sin acusar** (se reintentarán desde el relay).
  final EnvelopeQuarantine? _quarantine;

  /// Resuelve a qué contacto pertenece un sobre entrante (por su `senderHint`).
  final String? Function(Envelope envelope)? _resolveContactId;

  /// Notifica el tráfico de red de un sobre: bytes, contacto y dirección.
  final void Function(int bytes, String? contactId, bool outgoing)? _onTraffic;

  final StreamController<Envelope> _received =
      StreamController<Envelope>.broadcast();

  StreamSubscription<ReceivedEnvelope>? _subscription;
  bool _running = false;

  /// Transporte subyacente (para diagnóstico/estado en la UI).
  Transport get transport => _transport;

  /// Coordinador de transportes. Permite consultar la disponibilidad de camino
  /// (p. ej. `hasOfflineTransport`) al decidir si el outbox debe drenar.
  TransportManager get manager => _manager;

  /// `true` si el relay está escuchando.
  bool get isRunning => _running;

  /// Envelopes entrantes ya persistidos y acusados, para refrescar la UI.
  Stream<Envelope> get received => _received.stream;

  /// Adelanta la **sesión** (JWT) del relay sin abrir el buzón.
  ///
  /// La usan los canales de **llamada** para no esperar al token. Ver
  /// [RelayClient.prepareSession].
  Future<void> prepareSession() => _client.prepareSession();

  /// Arranca el transporte y empieza a consumir entrantes.
  Future<void> start() async {
    if (_running) {
      return;
    }
    await StartupTrace.measure('  relay·transporte', _manager.start);
    _running = true;
    _subscription = _manager.incoming.listen(
      (ReceivedEnvelope received) => unawaited(_onEnvelope(received)),
      onError: (Object _) {
        // El transporte ya silencia errores transitorios; aquí no se propaga.
      },
    );
    // Catch-up inmediato de lo que quedara pendiente (T6, pull). Sin él, la
    // entrega dependería del primer ciclo de polling.
    try {
      await StartupTrace.measure('  relay·backfill', backfill);
    } catch (e) {
      _diag('backfill falló: $e');
    }
  }

  /// Trae y procesa lo pendiente del buzón propio (T6, *pull* / *backfill*).
  ///
  /// Útil tras una reconexión: recupera lo depositado mientras no había sesión.
  /// Todo lo recuperado del buzón es, por definición, de **origen relay**.
  Future<void> backfill() async {
    final List<Envelope> pending = await _client.fetch();
    for (final Envelope envelope in pending) {
      await _onEnvelope(
        ReceivedEnvelope(envelope: envelope, origin: TransportKind.relay),
      );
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
    await _manager.stop();
  }

  /// Libera recursos (transporte, streams).
  Future<void> dispose() async {
    await stop();
    if (_ownsManager && _manager is DefaultTransportManager) {
      await _manager.dispose();
    }
    await _received.close();
  }

  /// Registra (o da de baja, con `null`) el token de avisos push del dispositivo.
  Future<void> registerPushToken(String? token) =>
      _client.registerPushToken(token);

  /// Sella [message] y lo despacha por el mejor transporte disponible.
  ///
  /// Con un solo transporte (relay) el despacho es idéntico al envío directo
  /// anterior: el relay direcciona por `recipientHint` y no por [PeerRef].
  Future<SendResult> send(Message message) async {
    final Envelope envelope = await _messaging.sealOutgoing(message);
    _recordTraffic(envelope, message.recipientId.value, outgoing: true);
    return _manager.dispatch(envelope, recipient: message.recipientId);
  }

  /// Persiste y acusa un sobre entrante.
  ///
  /// El ACK es una **decisión explícita por lista blanca** ([envelopeAckDecisionFor]),
  /// nunca `catch (e) → ack`:
  /// - **ack**: el fallo es permanente y estructural → se acusa para que el relay
  ///   deje de redescargarlo durante todo el TTL (vector de consumo/DoS).
  /// - **quarantine** (P0.2): se custodia **cifrado** localmente; solo si la
  ///   custodia es durable se acusa (traslado de custodia, no destrucción).
  /// - **hold**: almacenamiento, claves, red o error desconocido → no se acusa,
  ///   porque destruir el sobre arriesgaría perder un mensaje legítimo.
  ///
  /// El [ReceivedEnvelope.origin] decide **si** hay que acusar al relay: un
  /// sobre recibido por LAN ya fue acusado en el framing TCP y **no** se acusa
  /// en el relay (C9.18).
  Future<void> _onEnvelope(ReceivedEnvelope received) async {
    final Envelope envelope = received.envelope;
    _recordTraffic(
      envelope,
      _resolveContactId?.call(envelope),
      outgoing: false,
    );
    try {
      await _messaging.handleIncoming(envelope);
    } catch (error) {
      switch (envelopeAckDecisionFor(error)) {
        case EnvelopeAckDecision.ack:
          _diag(
            'sobre no entregable (${error.runtimeType}): se acusa para no '
            'redescargarlo durante el TTL',
          );
          await _ack(received);
          return;
        case EnvelopeAckDecision.quarantine:
          // P0.2: se traslada la custodia al dispositivo y **solo entonces** se
          // acusa. Si no se puede custodiar, queda en el relay (sin acuse).
          await _quarantineOrHold(received, error);
          return;
        case EnvelopeAckDecision.hold:
          _diag('handleIncoming falló (no se acusa): ${error.runtimeType}');
          return;
      }
    }
    await _ack(received);
    if (!_received.isClosed) {
      _received.add(envelope);
    }
  }

  /// Acusa el sobre en su **transporte de origen**.
  ///
  /// Solo el relay necesita acuse explícito (borra el sobre del buzón, T7). Un
  /// sobre recibido por LAN ya fue confirmado en el framing TCP: no se acusa en
  /// el relay. Los fallos transitorios del acuse se **silencian**: el sobre se
  /// reentrega y el dedup por `messageId` lo descarta.
  Future<void> _ack(ReceivedEnvelope received) async {
    if (received.origin != TransportKind.relay) {
      return;
    }
    try {
      await _client.ack(received.envelope.id);
    } catch (_) {
      // Sin ack: el sobre se reentrega; el dedup lo descarta.
    }
  }

  /// Custodia [received] en la cuarentena local (P0.2) y, **solo si la custodia
  /// es durable**, acusa el relay (traslado de custodia, no destrucción).
  ///
  /// Si no hay motor de cuarentena, no hay codec, o la custodia falla por
  /// cualquier motivo (sin cupo, rate limit, almacenamiento), **no** se acusa:
  /// el sobre permanece en el relay y podrá reintentarse.
  Future<void> _quarantineOrHold(
    ReceivedEnvelope received,
    Object error,
  ) async {
    final Envelope envelope = received.envelope;
    final EnvelopeQuarantine? quarantine = _quarantine;
    final EnvelopeCodec? codec = _codec;
    final String reason = error.runtimeType.toString();
    if (quarantine == null || codec == null) {
      _diag('sobre en cuarentena ($reason): sin motor; queda en el relay');
      return;
    }
    final Uint8List payload;
    try {
      payload = codec.encode(envelope);
    } catch (e) {
      _diag('cuarentena: no se pudo serializar ($reason): ${e.runtimeType}');
      return;
    }
    final bool stored = await quarantine.put(
      id: envelope.id,
      payload: payload,
      reason: reason,
      senderHint: envelope.senderHint.value,
      envelopeExpiresAt: envelope.expiresAt,
    );
    if (!stored) {
      _diag('sobre en cuarentena ($reason): sin cupo/fallo; queda en el relay');
      return;
    }
    _diag('sobre en cuarentena ($reason): custodia local confirmada; se acusa');
    await _ack(received);
  }

  /// Revalida la cuarentena (P0.2). Es **explícito y acotado**: se invoca al
  /// arrancar tras una actualización de la app (o desde Ajustes, futuro). No hay
  /// reprocesamiento automático ni en bucle.
  ///
  /// Devuelve `null` si no hay cuarentena cableada.
  Future<QuarantineRevalidationReport?> revalidateQuarantine() async {
    final EnvelopeQuarantine? quarantine = _quarantine;
    final EnvelopeCodec? codec = _codec;
    if (quarantine == null || codec == null) {
      return null;
    }
    return quarantine.revalidate(
      (QuarantinedEnvelope item) => _reprocessQuarantined(item, codec),
    );
  }

  /// Intenta entregar un elemento en cuarentena reutilizando el mismo camino de
  /// recepción (`decode` + `handleIncoming`).
  Future<QuarantineRetryOutcome> _reprocessQuarantined(
    QuarantinedEnvelope item,
    EnvelopeCodec codec,
  ) async {
    final Envelope envelope;
    try {
      envelope = codec.decode(item.payload);
    } on Object catch (error) {
      return _retryOutcomeFor(error);
    }
    try {
      await _messaging.handleIncoming(envelope);
      return QuarantineRetryOutcome.recovered;
    } on Object catch (error) {
      return _retryOutcomeFor(error);
    }
  }

  QuarantineRetryOutcome _retryOutcomeFor(Object error) =>
      switch (envelopeAckDecisionFor(error)) {
        // Estructural y definitivo: ya no es entregable → se descarta.
        EnvelopeAckDecision.ack => QuarantineRetryOutcome.dead,
        // Sigue en cuarentena o es ambiguo → se conserva para otro momento.
        EnvelopeAckDecision.quarantine => QuarantineRetryOutcome.keep,
        EnvelopeAckDecision.hold => QuarantineRetryOutcome.keep,
      };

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
