import 'dart:typed_data';

import 'package:qbola/core/codec/base32.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/identity/identity_card_codec.dart';
import 'package:qbola/domain/models/identity.dart';

/// Prefijo del payload de QR/código de tarjeta (P1.5, DTO-1).
const String kQrCardPrefix = 'qbola:card:';

/// Códec del texto escaneable de una [IdentityCard].
///
/// Formato congelado: `qbola:card:` + **Crockford Base32** de los bytes de la
/// tarjeta. Ver `docs/p1-5-qr-contacto.md` §2.
///
/// Es un códec puro (salvo el `CryptoProvider`, necesario para verificar la
/// `selfSignature` al decodificar): no depende de cámara ni de UI.
final class QrPayloadCodec {
  QrPayloadCodec({IdentityCardCodec? cardCodec})
    : _cardCodec = cardCodec ?? const IdentityCardCodec();

  final IdentityCardCodec _cardCodec;

  /// Codifica una tarjeta en el texto que se dibuja como QR o se comparte.
  String encode(IdentityCard card) =>
      '$kQrCardPrefix${crockfordBase32Encode(_cardCodec.encode(card))}';

  /// Decodifica y **valida** el texto del QR/código.
  ///
  /// Lanza `InvalidContact` si el prefijo, la codificación o la tarjeta no son
  /// válidos (incluida una `selfSignature` que no verifica).
  IdentityCard decode({
    required String text,
    required CryptoProvider crypto,
  }) {
    final trimmed = text.trim();
    if (!trimmed.startsWith(kQrCardPrefix)) {
      throw const InvalidContact('el código no es una tarjeta Qbolá');
    }
    final body = trimmed.substring(kQrCardPrefix.length);
    if (body.isEmpty) {
      throw const InvalidContact('código QR vacío');
    }
    final Uint8List cardBytes;
    try {
      cardBytes = crockfordBase32Decode(body);
    } on FormatException catch (e) {
      throw InvalidContact('código no canónico: ${e.message}');
    }
    try {
      return _cardCodec.decode(bytes: cardBytes, crypto: crypto);
    } on InvalidIdentity catch (e) {
      throw InvalidContact('tarjeta inválida: ${e.message}');
    }
  }
}
