// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/mesh_hop.dart';
import 'package:qbola/domain/models/peer_ref.dart';
import 'package:qbola/domain/models/transport.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/domain/services/mesh_dedup.dart';

/// Resultado de intentar reenviar un sobre en un mesh (C9.9/C9.10).
enum MeshForwardOutcome {
  /// El sobre es para mí: lo entrega el camino normal, no se reenvía.
  addressedToMe,

  /// El sobre ya expiró: se descarta.
  droppedExpired,

  /// Ya se vio este sobre antes: se descarta (anti-bucle, spec §13).
  droppedDuplicate,

  /// Se alcanzó el límite de saltos: se descarta (anti-bucle).
  droppedHopLimit,

  /// No hay ruta conocida para el destinatario en este momento.
  noRoute,

  /// Reenviado al siguiente salto.
  forwarded,
}

/// Decisor de reenvío multi-salto (C9.9): decide si un nodo intermedio debe
/// reenviar un sobre y **a quién**, sin poder descifrarlo.
///
/// Lógica **pura** con dependencias inyectadas: la elección de ruta
/// ([resolveNextHop]) y el envío real ([forward]) los aporta la capa superior
/// (que conoce el directorio de peers y los transportes). Este componente solo
/// aplica las reglas de descarte y avanza el [MeshHop].
///
/// Reglas, en orden:
/// 1. si el sobre es para mí → [MeshForwardOutcome.addressedToMe];
/// 2. si expiró → [MeshForwardOutcome.droppedExpired];
/// 3. si se alcanzó el límite de saltos → [MeshForwardOutcome.droppedHopLimit];
/// 4. si no hay siguiente salto → [MeshForwardOutcome.noRoute];
/// 5. se reenvía con un salto más; el resultado del envío decide entre
///    [MeshForwardOutcome.forwarded] y [MeshForwardOutcome.noRoute].
final class MeshForwarder {
  MeshForwarder({
    required Clock clock,
    required EnvelopeHint ownHint,
    required PeerRef? Function(Envelope envelope) resolveNextHop,
    required Future<SendResult> Function(
      Envelope envelope,
      PeerRef peer,
      MeshHop hop,
    )
    forward,
    MeshDedup? dedup,
  }) : _clock = clock,
       _ownHint = ownHint,
       _resolveNextHop = resolveNextHop,
       _forward = forward,
       _dedup = dedup;

  final Clock _clock;
  final EnvelopeHint _ownHint;
  final PeerRef? Function(Envelope envelope) _resolveNextHop;
  final Future<SendResult> Function(Envelope, PeerRef, MeshHop) _forward;

  /// Registro de vistos (C9.10). Si se aporta, un sobre repetido se descarta
  /// ([MeshForwardOutcome.droppedDuplicate]) y cada sobre nuevo se marca.
  final MeshDedup? _dedup;

  /// Intenta reenviar [envelope], que llegó con el conteo [hop].
  Future<MeshForwardOutcome> handle(Envelope envelope, MeshHop hop) async {
    if (envelope.recipientHint.value == _ownHint.value) {
      return MeshForwardOutcome.addressedToMe;
    }
    if (envelope.isExpired(_clock.now())) {
      return MeshForwardOutcome.droppedExpired;
    }
    final MeshDedup? dedup = _dedup;
    if (dedup != null && !dedup.markSeen(envelope.id)) {
      return MeshForwardOutcome.droppedDuplicate;
    }
    if (!hop.canForward) {
      return MeshForwardOutcome.droppedHopLimit;
    }
    final PeerRef? next = _resolveNextHop(envelope);
    if (next == null) {
      return MeshForwardOutcome.noRoute;
    }
    final SendResult result = await _forward(envelope, next, hop.forwarded);
    return switch (result) {
      SendAccepted() || SendDelivered() => MeshForwardOutcome.forwarded,
      SendUnreachable() || SendRejected() || SendError() =>
        MeshForwardOutcome.noRoute,
    };
  }
}
