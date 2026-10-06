import 'dart:typed_data';

import 'package:qbola/domain/models/envelope.dart';

/// Puerto de serialización de envelopes.
///
/// Requisitos del formato definitivo (a implementar en su fase):
/// - versionado;
/// - determinista;
/// - validable;
/// - resistente a truncamiento;
/// - extensible.
///
/// JSON **no** queda establecido como protocolo de transporte; solo podría
/// usarse temporalmente en tests, nunca como decisión definitiva.
abstract class EnvelopeCodec {
  /// Versión del formato que implementa este codec.
  int get formatVersion;

  /// Serializa un [Envelope] a bytes.
  Uint8List encode(Envelope envelope);

  /// Deserializa bytes a [Envelope]. Debe rechazar entradas truncadas o de
  /// versión desconocida.
  Envelope decode(Uint8List bytes);
}
