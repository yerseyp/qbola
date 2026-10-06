import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/routing.dart';
import 'package:qbola/domain/models/transport.dart';

/// Motor de routing.
///
/// P0 solo define el contrato. No implementa algoritmos de routing, ni DHT,
/// ni multi-hop.
abstract class RoutingEngine {
  /// Decide cómo entregar [envelope] con la información de rutas disponible.
  Future<RouteDecision> route(Envelope envelope);

  /// Registra/actualiza un enlace observado.
  Future<void> observeLink(TransportLink link);
}
