import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/peer_ref.dart';

/// Entrada de la tabla de routing local.
///
/// Información limitada, expirable y minimizada. No pretende representar una
/// visión global de la red.
final class RoutingEntry {
  RoutingEntry({
    required this.peerId,
    required this.nextHop,
    required this.transport,
    required this.lastSeen,
    required this.ttl,
    this.pathQuality = 0.0,
    this.confidence = 0.0,
  });

  final IdentityId peerId;
  final PeerRef nextHop;
  final TransportKind transport;
  final DateTime lastSeen;
  final Duration ttl;

  /// Calidad relativa de la ruta (0.0–1.0).
  final double pathQuality;

  /// Confianza en la entrada (0.0–1.0).
  final double confidence;

  bool isExpired(DateTime now) => now.isAfter(lastSeen.add(ttl));

  @override
  bool operator ==(Object other) =>
      other is RoutingEntry &&
      other.peerId == peerId &&
      other.nextHop == nextHop &&
      other.transport == transport &&
      other.lastSeen == lastSeen &&
      other.ttl == ttl &&
      other.pathQuality == pathQuality &&
      other.confidence == confidence;

  @override
  int get hashCode => Object.hash(
    peerId,
    nextHop,
    transport,
    lastSeen,
    ttl,
    pathQuality,
    confidence,
  );

  @override
  String toString() => 'RoutingEntry($peerId via ${nextHop.transportAddress})';
}

/// Decisión de routing para un envelope.
sealed class RouteDecision {
  const RouteDecision();
}

/// Entregar directamente a un peer alcanzable.
final class RouteDirect extends RouteDecision {
  const RouteDirect(this.peer);

  final PeerRef peer;
}

/// Entregar a través de un relay intermedio.
final class RouteViaRelay extends RouteDecision {
  const RouteViaRelay({required this.relay, required this.target});

  final PeerRef relay;
  final IdentityId target;
}

/// No hay ruta disponible en este momento.
final class RouteUnreachable extends RouteDecision {
  const RouteUnreachable();
}
