import 'package:qbola/domain/models/envelope_constants.dart'
    show kHopLimitMax;

/// Máximo de saltos por defecto para tráfico mesh (C9.9).
///
/// Se mantiene alineado con el `hopLimit` del envelope, pero el conteo real
/// viaja **fuera** del sobre (ver [MeshHop]).
const int kMeshDefaultMaxHops = kHopLimitMax;

/// Conteo de saltos de un envelope en un mesh (C9.9).
///
/// **Por qué fuera del sobre:** el `hopLimit` del `Envelope v1` forma parte del
/// header, que es AAD del AEAD y va firmado. Un nodo intermedio **no** puede
/// decrementarlo sin romper el tag y la firma. Por eso el conteo de saltos viaja
/// como **metadata de transporte/entrega**, no dentro del sobre.
final class MeshHop {
  const MeshHop({required this.hopCount, required this.maxHops})
    : assert(hopCount >= 0, 'hopCount no puede ser negativo'),
      assert(maxHops >= 0, 'maxHops no puede ser negativo');

  /// Saltos ya consumidos.
  final int hopCount;

  /// Límite de saltos permitido para este envelope.
  final int maxHops;

  /// Punto de partida: ningún salto consumido.
  static const MeshHop origin = MeshHop(
    hopCount: 0,
    maxHops: kMeshDefaultMaxHops,
  );

  /// `true` si aún se puede reenviar un salto más.
  bool get canForward => hopCount < maxHops;

  /// Este mismo conteo con un salto más consumido.
  ///
  /// Lanza [StateError] si ya se alcanzó el límite (uso incorrecto).
  MeshHop get forwarded {
    if (!canForward) {
      throw StateError('no se puede reenviar: límite de saltos alcanzado');
    }
    return MeshHop(hopCount: hopCount + 1, maxHops: maxHops);
  }

  @override
  bool operator ==(Object other) =>
      other is MeshHop &&
      other.hopCount == hopCount &&
      other.maxHops == maxHops;

  @override
  int get hashCode => Object.hash(hopCount, maxHops);

  @override
  String toString() => 'MeshHop($hopCount/$maxHops)';
}
