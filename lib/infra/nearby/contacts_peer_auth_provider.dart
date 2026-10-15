// El parámetro de inyección usa nombre público y el campo privado; el lint
// `prefer_initializing_formals` no aplica (Dart no admite parámetros nombrados
// privados).
// ignore_for_file: prefer_initializing_formals

import 'dart:typed_data';

import 'package:qbola/domain/contracts/peer_auth_provider.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/nearby_authorization.dart';
import 'package:qbola/domain/models/value_types.dart';

/// [PeerAuthProvider] respaldado por los **contactos** y las **autorizaciones**
/// guardadas (C9.17).
///
/// Resuelve la clave pública esperada de un peer por su ID y decide la
/// autorización por clave pública verificada. Nunca usa el nombre, la IP ni la
/// MAC: solo la identidad criptográfica.
///
/// - [expectedSigningKey]: devuelve la clave de cualquier contacto o
///   autorización conocida (permite **autenticar**, aunque luego se deniegue).
/// - [isAuthorized]: solo un contacto **aceptado** o una autorización con
///   `allowConnect` queda autorizado; un contacto bloqueado o pendiente se
///   autentica pero se rechaza.
final class ContactsPeerAuthProvider implements PeerAuthProvider {
  ContactsPeerAuthProvider({
    required this.localIdentityId,
    required Uint8List Function() localSigningSecretKey,
    required this.contacts,
    required this.authorizations,
  }) : _localSigningSecretKey = localSigningSecretKey;

  @override
  final IdentityId localIdentityId;

  final Uint8List Function() _localSigningSecretKey;
  final List<Contact> Function() contacts;
  final List<NearbyPeerAuthorization> Function() authorizations;

  @override
  Uint8List get localSigningSecretKey => _localSigningSecretKey();

  @override
  PublicSigningKey? expectedSigningKey(IdentityId peerId) {
    for (final Contact contact in contacts()) {
      if (contact.id.value == peerId.value) {
        return contact.signingKey;
      }
    }
    for (final NearbyPeerAuthorization grant in authorizations()) {
      if (grant.peerId.value == peerId.value) {
        return grant.signingKey;
      }
    }
    return null;
  }

  @override
  bool isAuthorized(PublicSigningKey peerKey) {
    for (final Contact contact in contacts()) {
      if (contact.signingKey == peerKey) {
        return contact.status == ContactStatus.accepted;
      }
    }
    for (final NearbyPeerAuthorization grant in authorizations()) {
      if (grant.signingKey == peerKey) {
        return grant.allowConnect;
      }
    }
    return false;
  }
}
