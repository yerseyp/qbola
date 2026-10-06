import 'dart:typed_data';

import 'package:qbola/domain/models/identity.dart';

/// Material de identidad recién generado o derivado del RootSeed.
///
/// Contiene las claves **privadas**: es efímero en memoria y **nunca** debe
/// exponerse a la UI ni persistirse sin cifrar (la protección en reposo llega
/// en la fase de `KeyStore`/DMK).
final class IdentityMaterial {
  IdentityMaterial({
    required this.identity,
    required Uint8List signingSecretKey,
    required Uint8List exchangeSecretKey,
    required Uint8List rootSeed,
  }) : _signingSecretKey = Uint8List.fromList(signingSecretKey),
       _exchangeSecretKey = Uint8List.fromList(exchangeSecretKey),
       _rootSeed = Uint8List.fromList(rootSeed);

  /// Identidad pública derivada (claves públicas, ID, alias, versión).
  final Identity identity;

  final Uint8List _signingSecretKey;
  final Uint8List _exchangeSecretKey;
  final Uint8List _rootSeed;

  Uint8List get signingSecretKey => Uint8List.fromList(_signingSecretKey);

  Uint8List get exchangeSecretKey => Uint8List.fromList(_exchangeSecretKey);

  /// Raíz de la que se derivan ambas claves. Base del backup futuro.
  Uint8List get rootSeed => Uint8List.fromList(_rootSeed);

  @override
  String toString() => 'IdentityMaterial(${identity.id}, <secretos ocultos>)';
}
