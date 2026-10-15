import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/identifiers.dart';

/// Sobre entrante junto con metadatos **confiables** del transporte que lo
/// entregó (C9.18).
///
/// El [origin] y la [authenticatedPeerId] los fija el **transporte**, nunca el
/// contenido del sobre: no se derivan de `recipientHint`, `senderHint`, de la
/// dirección IP ni de ningún campo controlado por el remitente.
///
/// La identidad autenticada solo existe cuando el transporte prueba posesión de
/// clave (hoy, el handshake LAN de C9.17). Su **ausencia no es una autenticación
/// satisfactoria**: en el relay nadie prueba identidad a nivel de transporte (la
/// identidad la establece la firma E2E del sobre, no este metadato).
final class ReceivedEnvelope {
  const ReceivedEnvelope({
    required this.envelope,
    required this.origin,
    this.authenticatedPeerId,
  });

  /// Sobre E2E recibido (formato intacto).
  final Envelope envelope;

  /// Transporte por el que llegó realmente el sobre.
  final TransportKind origin;

  /// Identidad del peer **autenticada por el transporte**, si la hay.
  ///
  /// `null` cuando el transporte no autentica identidad (relay) o cuando no se
  /// completó un handshake. No debe tratarse como autenticación conseguida.
  final IdentityId? authenticatedPeerId;

  /// `true` solo si el transporte demostró la identidad del peer.
  bool get hasAuthenticatedPeer => authenticatedPeerId != null;

  @override
  bool operator ==(Object other) =>
      other is ReceivedEnvelope &&
      other.envelope == envelope &&
      other.origin == origin &&
      other.authenticatedPeerId == authenticatedPeerId;

  @override
  int get hashCode => Object.hash(envelope, origin, authenticatedPeerId);

  @override
  String toString() =>
      'ReceivedEnvelope(${origin.name}, peer: ${authenticatedPeerId?.value ?? '∅'})';
}
