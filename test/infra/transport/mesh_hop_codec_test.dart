// C9.9 · Códec de la cabecera de salto (metadata de transporte, fuera del sobre).

import 'dart:typed_data';

import 'package:qbola/domain/models/mesh_hop.dart';
import 'package:qbola/infra/transport/mesh_hop_codec.dart';
import 'package:test/test.dart';

void main() {
  const MeshHopCodec codec = MeshHopCodec();

  test('roundtrip preserva el sobre y el conteo de saltos', () {
    final Uint8List envelope = Uint8List.fromList(<int>[10, 20, 30, 40]);
    const MeshHop hop = MeshHop(hopCount: 2, maxHops: 8);

    final Uint8List framed = codec.encode(envelope: envelope, hop: hop);
    final result = codec.decode(framed);

    expect(result, isNotNull);
    expect(result!.envelope, envelope);
    expect(result.hop, hop);
  });

  test('rechaza frames demasiado cortos o sin sobre', () {
    expect(codec.decode(Uint8List(0)), isNull);
    expect(codec.decode(Uint8List.fromList(<int>[1, 0, 8])), isNull);
  });

  test('rechaza una versión desconocida', () {
    final Uint8List framed = codec.encode(
      envelope: Uint8List.fromList(<int>[1]),
      hop: MeshHop.origin,
    );
    framed[0] = 2;
    expect(codec.decode(framed), isNull);
  });

  test('rechaza un conteo de saltos incoherente', () {
    final Uint8List framed = codec.encode(
      envelope: Uint8List.fromList(<int>[1]),
      hop: const MeshHop(hopCount: 3, maxHops: 8),
    );
    framed[1] = 9; // hopCount > maxHops
    expect(codec.decode(framed), isNull);
  });
}
