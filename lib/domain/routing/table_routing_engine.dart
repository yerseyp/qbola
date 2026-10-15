// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals

import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/peer_ref.dart';
import 'package:qbola/domain/models/routing.dart';
import 'package:qbola/domain/models/transport.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/domain/routing/routing_engine.dart';

/// Implementación de tabla del [RoutingEngine] (C9.10).
///
/// Tabla **local, limitada y expirable**: mapea el `recipientHint` de un sobre a
/// un `nextHop` (el vecino al que hay que entregarlo para que siga avanzando).
/// No es una visión global de la red ni una DHT (matriz de viabilidad §8).
///
/// La tabla se puebla con [learn] (a partir de lo que anuncie el descubrimiento
/// o de rutas inferidas) y se refresca con [observeLink] cuando se vuelve a ver
/// el enlace por el que pasa una ruta. Las entradas caducan por su TTL.
final class TableRoutingEngine implements RoutingEngine {
  TableRoutingEngine({
    required Clock clock,
    Duration defaultTtl = const Duration(minutes: 5),
  }) : _clock = clock,
       _defaultTtl = defaultTtl;

  final Clock _clock;
  final Duration _defaultTtl;

  /// Clave: `EnvelopeHint.value` del destinatario.
  final Map<String, RoutingEntry> _byHint = <String, RoutingEntry>{};

  /// Número de rutas vigentes (poda antes de contar).
  int get length {
    prune();
    return _byHint.length;
  }

  /// Aprende o actualiza la ruta hacia [recipientHint] vía [nextHop].
  void learn({
    required EnvelopeHint recipientHint,
    required IdentityId peerId,
    required PeerRef nextHop,
    required TransportKind transport,
    Duration? ttl,
  }) {
    _byHint[recipientHint.value] = RoutingEntry(
      peerId: peerId,
      nextHop: nextHop,
      transport: transport,
      lastSeen: _clock.now(),
      ttl: ttl ?? _defaultTtl,
    );
  }

  @override
  Future<RouteDecision> route(Envelope envelope) async {
    final RoutingEntry? entry = _byHint[envelope.recipientHint.value];
    if (entry == null) {
      return const RouteUnreachable();
    }
    if (entry.isExpired(_clock.now())) {
      _byHint.remove(envelope.recipientHint.value);
      return const RouteUnreachable();
    }
    return RouteDirect(entry.nextHop);
  }

  @override
  Future<void> observeLink(TransportLink link) async {
    final String? key = _keyFor(link.peer);
    if (key == null) {
      return;
    }
    final RoutingEntry entry = _byHint[key]!;
    _byHint[key] = RoutingEntry(
      peerId: entry.peerId,
      nextHop: entry.nextHop,
      transport: entry.transport,
      lastSeen: _clock.now(),
      ttl: entry.ttl,
      pathQuality: entry.pathQuality,
      confidence: entry.confidence,
    );
  }

  /// Elimina las rutas caducadas.
  void prune() {
    final DateTime now = _clock.now();
    _byHint.removeWhere((_, RoutingEntry entry) => entry.isExpired(now));
  }

  /// Vacía la tabla.
  void clear() => _byHint.clear();

  String? _keyFor(PeerRef peer) {
    for (final MapEntry<String, RoutingEntry> entry in _byHint.entries) {
      if (entry.value.nextHop == peer) {
        return entry.key;
      }
    }
    return null;
  }
}
