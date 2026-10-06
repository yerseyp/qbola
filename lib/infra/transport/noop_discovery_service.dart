import 'package:qbola/domain/contracts/discovery_service.dart';
import 'package:qbola/domain/models/peer_ref.dart';

/// Descubrimiento nulo: no descubre nada.
///
/// Implementación por defecto mientras no exista un descubrimiento real.
/// Mantiene el desacoplamiento entre [DiscoveryService] y `Transport`.
final class NoopDiscoveryService implements DiscoveryService {
  const NoopDiscoveryService();

  @override
  Stream<DiscoveredPeer> get discovered => Stream<DiscoveredPeer>.empty();

  @override
  Future<void> start() async {}

  @override
  Future<void> stop() async {}
}
