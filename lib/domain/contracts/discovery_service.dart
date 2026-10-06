import 'package:qbola/domain/models/peer_ref.dart';

/// Puerto de descubrimiento de peers.
///
/// Separado deliberadamente de [Transport]. Puede aportar peers encontrados,
/// aparición/desaparición, metadata mínima y expiración. P0 no implementa
/// descubrimiento real.
abstract class DiscoveryService {
  /// Peers descubiertos (aparición); su expiración se evalúa con el Clock.
  Stream<DiscoveredPeer> get discovered;

  Future<void> start();

  Future<void> stop();
}
