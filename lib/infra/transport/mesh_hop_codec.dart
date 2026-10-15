import 'dart:typed_data';

import 'package:qbola/domain/models/mesh_hop.dart';

/// Códec de la **cabecera de salto** que acompaña a un sobre en un mesh (C9.9).
///
/// Formato: `[version(1)][hopCount(1)][maxHops(1)][Envelope v1 serializado]`.
///
/// El conteo de saltos **no** puede ir dentro del sobre (el header es AAD del
/// AEAD y va firmado), así que viaja como metadata de transporte: un nodo
/// intermedio avanza el contador sin tocar el sobre, y el destinatario final
/// recupera el sobre original intacto.
const int kMeshHopVersion = 1;

/// Bytes de la cabecera de salto.
const int kMeshHopHeaderBytes = 3;

/// Códec binario (formato, sin política).
final class MeshHopCodec {
  const MeshHopCodec();

  /// Antepone la cabecera de salto a [envelope].
  Uint8List encode({required Uint8List envelope, required MeshHop hop}) {
    final Uint8List out = Uint8List(kMeshHopHeaderBytes + envelope.length);
    out[0] = kMeshHopVersion;
    out[1] = hop.hopCount & 0xFF;
    out[2] = hop.maxHops & 0xFF;
    out.setRange(kMeshHopHeaderBytes, out.length, envelope);
    return out;
  }

  /// Separa la cabecera y el sobre, o `null` si el formato no es válido.
  ({Uint8List envelope, MeshHop hop})? decode(Uint8List bytes) {
    if (bytes.length <= kMeshHopHeaderBytes) {
      return null;
    }
    if (bytes[0] != kMeshHopVersion) {
      return null;
    }
    final int hopCount = bytes[1];
    final int maxHops = bytes[2];
    if (hopCount > maxHops) {
      return null;
    }
    return (
      envelope: Uint8List.sublistView(bytes, kMeshHopHeaderBytes),
      hop: MeshHop(hopCount: hopCount, maxHops: maxHops),
    );
  }
}
