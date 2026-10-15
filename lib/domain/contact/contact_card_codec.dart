import 'dart:convert';
import 'dart:typed_data';

import 'package:qbola/core/codec/base32.dart';
import 'package:qbola/domain/identity/identity_card_codec.dart';
import 'package:qbola/domain/models/value_types.dart';

/// Prefijo del código con el que se comparte **otro** contacto de Qbolá.
const String kContactCardPrefix = 'qbola:contact:';

/// Contacto recibido dentro de un chat: alias + claves públicas.
///
/// No trae `id` ni huella: se **derivan** de la clave de firma al añadirlo (igual
/// que hace la mensajería con un remitente desconocido).
final class SharedContact {
  const SharedContact({
    required this.alias,
    required this.signingKey,
    required this.exchangeKey,
  });

  final Alias alias;
  final PublicSigningKey signingKey;
  final PublicExchangeKey exchangeKey;
}

/// Códec del **contacto compartido** dentro de un chat.
///
/// Reutiliza el cuerpo canónico de la tarjeta de identidad (P1.5) **sin** la
/// `selfSignature`: nadie puede firmar por un tercero, así que el receptor
/// reconstruye el `id` y la huella desde la clave pública y lo añade como
/// contacto pendiente, para verificar la huella en persona.
final class ContactCardCodec {
  ContactCardCodec({IdentityCardCodec? cardCodec})
    : _cardCodec = cardCodec ?? const IdentityCardCodec();

  final IdentityCardCodec _cardCodec;

  /// Codifica el contacto como texto intercambiable (`qbola:contact:…`).
  String encode({
    required Alias alias,
    required PublicSigningKey signingKey,
    required PublicExchangeKey exchangeKey,
  }) => '$kContactCardPrefix${crockfordBase32Encode(
    _cardCodec.signingInput(
      signingKey: signingKey,
      exchangeKey: exchangeKey,
      alias: alias,
    ),
  )}';

  /// Decodifica el texto, o `null` si no es un contacto de Qbolá válido.
  SharedContact? decodeOrNull(String text) {
    final String trimmed = text.trim();
    if (!trimmed.startsWith(kContactCardPrefix)) {
      return null;
    }
    final String body = trimmed.substring(kContactCardPrefix.length);
    if (body.isEmpty) {
      return null;
    }
    try {
      final Uint8List bytes = crockfordBase32Decode(body);
      // version(1) + signingKey(32) + exchangeKey(32) + aliasLen(1) + alias
      if (bytes.length < 66) {
        return null;
      }
      if (bytes[0] != kIdentityCardSchemaVersionV1) {
        return null;
      }
      final int aliasLength = bytes[65];
      if (aliasLength == 0 || bytes.length != 66 + aliasLength) {
        return null;
      }
      final Alias alias = Alias(
        utf8.decode(Uint8List.sublistView(bytes, 66, 66 + aliasLength)),
      );
      return SharedContact(
        alias: alias,
        signingKey: PublicSigningKey(Uint8List.sublistView(bytes, 1, 33)),
        exchangeKey: PublicExchangeKey(Uint8List.sublistView(bytes, 33, 65)),
      );
    } on Object {
      return null;
    }
  }
}
