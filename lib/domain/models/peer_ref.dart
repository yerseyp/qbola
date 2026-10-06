import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/identifiers.dart';

/// Referencia a un peer.
///
/// [transportAddress] es opaco: solo el transporte concreto sabe interpretarlo
/// (IP, MAC, handle BLE...). El dominio nunca lo inspecciona.
final class PeerRef {
  const PeerRef({
    required this.transportAddress,
    this.identityId,
    this.kind,
  });

  final String transportAddress;

  /// Identidad del peer si se conoce; `null` si aún no está verificada.
  final IdentityId? identityId;

  /// Transporte por el que se conoce esta referencia, si aplica.
  final TransportKind? kind;

  @override
  bool operator ==(Object other) =>
      other is PeerRef &&
      other.transportAddress == transportAddress &&
      other.identityId == identityId &&
      other.kind == kind;

  @override
  int get hashCode => Object.hash(transportAddress, identityId, kind);

  @override
  String toString() => 'PeerRef($transportAddress)';
}

/// Peer encontrado por descubrimiento, con vigencia limitada.
final class DiscoveredPeer {
  DiscoveredPeer({
    required this.peer,
    required this.transport,
    required this.seenAt,
    required this.expiresAt,
    Map<String, String> metadata = const {},
  }) : metadata = Map.unmodifiable(metadata);

  final PeerRef peer;
  final TransportKind transport;
  final DateTime seenAt;
  final DateTime expiresAt;

  /// Metadata mínima de descubrimiento. No debe contener datos sensibles.
  final Map<String, String> metadata;

  bool isExpired(DateTime now) => !now.isBefore(expiresAt);

  @override
  bool operator ==(Object other) =>
      other is DiscoveredPeer &&
      other.peer == peer &&
      other.transport == transport &&
      other.seenAt == seenAt &&
      other.expiresAt == expiresAt &&
      _mapsEqual(other.metadata, metadata);

  @override
  int get hashCode => Object.hash(
    peer,
    transport,
    seenAt,
    expiresAt,
    Object.hashAll(metadata.keys),
    Object.hashAll(metadata.values),
  );

  @override
  String toString() => 'DiscoveredPeer($peer, ${transport.name})';
}

bool _mapsEqual(Map<String, String> a, Map<String, String> b) {
  if (a.length != b.length) {
    return false;
  }
  for (final entry in a.entries) {
    if (b[entry.key] != entry.value) {
      return false;
    }
  }
  return true;
}
