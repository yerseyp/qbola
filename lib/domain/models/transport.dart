import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/peer_ref.dart';

/// Capacidades declaradas por un transporte.
final class TransportCapabilities {
  const TransportCapabilities({
    required this.maxEnvelopeSizeBytes,
    this.requiresInternet = false,
    this.supportsBackground = false,
    this.isReliable = true,
    this.supportsDiscovery = false,
    this.addressesByRecipientHint = false,
  });

  /// Tamaño máximo de envelope admitido, en bytes.
  final int maxEnvelopeSizeBytes;

  /// Requiere Internet para funcionar.
  final bool requiresInternet;

  /// Puede operar con la aplicación en segundo plano (depende de la plataforma).
  final bool supportsBackground;

  /// Entrega fiable o best-effort.
  final bool isReliable;

  /// Ofrece descubrimiento de peers.
  final bool supportsDiscovery;

  /// El transporte se direcciona por el `recipientHint` del propio sobre y **no**
  /// necesita una dirección de peer resuelta (p. ej. el relay store-and-forward).
  ///
  /// Cuando es `false` (p. ej. LAN/Nearby), el `TransportManager` solo lo usará
  /// si conoce una dirección para el destinatario (ver `PeerDirectory`).
  final bool addressesByRecipientHint;

  @override
  bool operator ==(Object other) =>
      other is TransportCapabilities &&
      other.maxEnvelopeSizeBytes == maxEnvelopeSizeBytes &&
      other.requiresInternet == requiresInternet &&
      other.supportsBackground == supportsBackground &&
      other.isReliable == isReliable &&
      other.supportsDiscovery == supportsDiscovery &&
      other.addressesByRecipientHint == addressesByRecipientHint;

  @override
  int get hashCode => Object.hash(
    maxEnvelopeSizeBytes,
    requiresInternet,
    supportsBackground,
    isReliable,
    supportsDiscovery,
    addressesByRecipientHint,
  );

  @override
  String toString() =>
      'TransportCapabilities(max: $maxEnvelopeSizeBytes bytes, internet: $requiresInternet)';
}

/// Enlace activo con un peer por un transporte concreto.
final class TransportLink {
  TransportLink({
    required this.peer,
    required this.transport,
    required this.lastSeen,
  });

  final PeerRef peer;
  final TransportKind transport;
  final DateTime lastSeen;

  @override
  bool operator ==(Object other) =>
      other is TransportLink &&
      other.peer == peer &&
      other.transport == transport &&
      other.lastSeen == lastSeen;

  @override
  int get hashCode => Object.hash(peer, transport, lastSeen);

  @override
  String toString() => 'TransportLink($peer, ${transport.name})';
}

/// Resultado de un intento de envío por un transporte.
sealed class SendResult {
  const SendResult();
}

/// El transporte aceptó el envelope (no implica entrega al destinatario).
final class SendAccepted extends SendResult {
  const SendAccepted();

  @override
  bool operator ==(Object other) => other is SendAccepted;

  @override
  int get hashCode => runtimeType.hashCode;
}

/// El envelope fue entregado al destinatario.
final class SendDelivered extends SendResult {
  const SendDelivered();

  @override
  bool operator ==(Object other) => other is SendDelivered;

  @override
  int get hashCode => runtimeType.hashCode;
}

/// El peer no está alcanzable por este transporte.
final class SendUnreachable extends SendResult {
  const SendUnreachable();

  @override
  bool operator ==(Object other) => other is SendUnreachable;

  @override
  int get hashCode => runtimeType.hashCode;
}

/// El transporte rechazó el envelope (por ejemplo, tamaño excesivo).
final class SendRejected extends SendResult {
  const SendRejected(this.reason);

  final String reason;

  @override
  bool operator ==(Object other) =>
      other is SendRejected && other.reason == reason;

  @override
  int get hashCode => reason.hashCode;

  @override
  String toString() => 'SendRejected($reason)';
}

/// Error transitorio durante el envío.
final class SendError extends SendResult {
  const SendError(this.reason);

  final String reason;

  @override
  bool operator ==(Object other) => other is SendError && other.reason == reason;

  @override
  int get hashCode => reason.hashCode;

  @override
  String toString() => 'SendError($reason)';
}
