import 'dart:typed_data';

import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/value_types.dart';

/// Material y decisiones que necesita el handshake LAN (C9.17).
///
/// El dominio no conoce sockets: el **transporte** LAN consume este puerto para
/// autenticar mutuamente a los peers antes de aceptar sobres E2E. La
/// implementación concreta resuelve la clave pública **esperada** a partir de
/// los contactos y las autorizaciones ya guardadas, nunca de lo que afirme la
/// conexión (un anuncio UDP no es una identidad).
abstract interface class PeerAuthProvider {
  /// Identidad local (`qbl1:…`).
  IdentityId get localIdentityId;

  /// Clave privada Ed25519 de la identidad local (para firmar el desafío del
  /// peer y probar la posesión de la propia identidad).
  Uint8List get localSigningSecretKey;

  /// Clave pública de firma **esperada** de [peerId], o `null` si la identidad
  /// no es conocida.
  ///
  /// Es la clave con la que se **verifican** las firmas del handshake: nunca se
  /// acepta una clave recibida por la conexión. Si devuelve `null`, la
  /// autenticación falla (no se autentica a desconocidos).
  PublicSigningKey? expectedSigningKey(IdentityId peerId);

  /// Autorización posterior a la autenticación: ¿la política permite operar con
  /// el peer cuya clave pública quedó **verificada** como [peerKey]?
  ///
  /// Separada de [expectedSigningKey] a propósito: se autentica primero y se
  /// autoriza después (p. ej. un contacto bloqueado se autentica pero se
  /// rechaza).
  bool isAuthorized(PublicSigningKey peerKey);
}
