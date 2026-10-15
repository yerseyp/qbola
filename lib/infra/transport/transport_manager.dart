// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals
import 'dart:async';

import 'package:qbola/domain/contracts/transport.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/peer_ref.dart';
import 'package:qbola/domain/models/received_envelope.dart';
import 'package:qbola/domain/models/transport.dart';
import 'package:qbola/domain/routing/peer_directory.dart';

/// Implementación por defecto del contrato [TransportManager] (C9.1).
///
/// Coordina varios [Transport] como un único punto de entrada:
/// - agrega los `incoming` de todos los transportes en un solo stream;
/// - arranca/detiene todos a la vez;
/// - elige el camino en [dispatch], **priorizando el que no depende de
///   Internet** (ahorro de datos, requisito prioritario) y cayendo al
///   siguiente transporte cuando el preferido falla de forma **transitoria o de
///   ruta** ([SendUnreachable] o [SendError]). Un [SendRejected] es definitivo
///   (sobre/operación) y **no** cae al siguiente transporte.
///
/// El manager **no crea ni posee** los transportes: los recibe ya construidos.
/// [dispose] detiene la coordinación y cierra el stream agregado, pero **no**
/// libera los transportes subyacentes (su ciclo de vida pertenece al llamador).
///
/// Hoy solo se registra el transporte relay; la inclusión de un transporte
/// Nearby/BLE/LAN no requiere cambios en este contrato, solo registrarlo.
final class DefaultTransportManager implements TransportManager {
  DefaultTransportManager({
    required List<Transport> transports,
    PeerDirectory? directory,
  }) : _transports = List<Transport>.unmodifiable(transports),
       _directory = directory;

  final List<Transport> _transports;

  /// Directorio de peers descubiertos (C9.5). Si es `null`, los transportes que
  /// necesitan una dirección resuelta (p. ej. LAN) no se usan.
  final PeerDirectory? _directory;
  final StreamController<ReceivedEnvelope> _incoming =
      StreamController<ReceivedEnvelope>.broadcast();
  final List<StreamSubscription<ReceivedEnvelope>> _subscriptions =
      <StreamSubscription<ReceivedEnvelope>>[];

  bool _running = false;

  /// `true` si el manager está arrancado.
  bool get isRunning => _running;

  @override
  List<Transport> get transports => _transports;

  @override
  Stream<ReceivedEnvelope> get incoming => _incoming.stream;

  @override
  bool get hasOfflineTransport =>
      _transports.any((Transport t) => !t.capabilities.requiresInternet);

  @override
  Future<void> start() async {
    if (_running) {
      return;
    }
    _running = true;
    for (final Transport transport in _transports) {
      await transport.start();
      // Cada transporte se escucha por separado: un error en uno no cancela la
      // recepción del otro (C9.18). El origen lo fija el propio transporte.
      _subscriptions.add(
        transport.incoming.listen(
          (ReceivedEnvelope received) {
            if (!_incoming.isClosed) {
              _incoming.add(received);
            }
          },
          onError: (Object _) {
            // El transporte ya silencia errores transitorios; aquí no se propaga.
          },
        ),
      );
    }
  }

  @override
  Future<void> stop() async {
    if (!_running) {
      return;
    }
    _running = false;
    for (final StreamSubscription<ReceivedEnvelope> subscription
        in _subscriptions) {
      await subscription.cancel();
    }
    _subscriptions.clear();
    for (final Transport transport in _transports) {
      await transport.stop();
    }
  }

  @override
  Future<SendResult> dispatch(
    Envelope envelope, {
    required IdentityId recipient,
  }) async {
    for (final Transport transport in _ordered()) {
      final PeerRef? peer = _peerFor(transport, envelope, recipient);
      if (peer == null) {
        // El transporte necesita una dirección de peer y no la conocemos:
        // no aplica (p. ej. LAN sin haber visto al peer por descubrimiento).
        continue;
      }
      final SendResult result = await transport.send(envelope, peer);
      // Un fallo **transitorio o de ruta** de este transporte no agota la ruta:
      // se prueba el siguiente (p. ej. el peer LAN no está cerca o su conexión
      // se interrumpió, pero hay Internet). Un rechazo **definitivo**
      // (`SendRejected`) sí detiene el despacho: implica el sobre o la operación,
      // no la disponibilidad del transporte. C9.21.
      if (result is SendUnreachable || result is SendError) {
        continue;
      }
      return result;
    }
    return const SendUnreachable();
  }

  /// Dirección con la que [transport] debe intentar entregar a [recipient].
  ///
  /// - Si el directorio tiene una dirección del peer **para este transporte**
  ///   (mismo `TransportKind`), se usa.
  /// - Si el transporte se direcciona por el `recipientHint` del sobre (relay),
  ///   se usa el hint.
  /// - En otro caso devuelve `null` (transporte no aplicable todavía).
  PeerRef? _peerFor(
    Transport transport,
    Envelope envelope,
    IdentityId recipient,
  ) {
    final PeerRef? resolved = _directory?.resolve(recipient);
    if (resolved != null &&
        (resolved.kind == null || resolved.kind == transport.kind)) {
      return resolved;
    }
    if (transport.capabilities.addressesByRecipientHint) {
      return PeerRef(
        transportAddress: envelope.recipientHint.value,
        identityId: recipient,
        kind: transport.kind,
      );
    }
    return null;
  }

  /// Orden de intento: primero los transportes que no requieren Internet
  /// (ahorro de datos) y, dentro de cada grupo, el orden de registro.
  List<Transport> _ordered() {
    final List<Transport> withoutInternet = _transports
        .where((Transport t) => !t.capabilities.requiresInternet)
        .toList(growable: false);
    final List<Transport> withInternet = _transports
        .where((Transport t) => t.capabilities.requiresInternet)
        .toList(growable: false);
    return <Transport>[...withoutInternet, ...withInternet];
  }

  /// Detiene la coordinación y cierra el stream agregado.
  ///
  /// No libera los transportes subyacentes: su ciclo de vida pertenece a quien
  /// los construyó.
  Future<void> dispose() async {
    await stop();
    if (!_incoming.isClosed) {
      await _incoming.close();
    }
  }
}
