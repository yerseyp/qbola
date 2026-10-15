import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/value_types.dart';

/// Quién puede usar este dispositivo como **relay** hacia Internet (spec §7).
///
/// Por defecto [nobody]: no se implementa acceso abierto (spec §7).
enum RelayAudience {
  /// Nadie puede usar mi relay.
  nobody,

  /// Solo mis contactos aceptados.
  contacts,

  /// Solo dispositivos que aprobé manualmente.
  approved,

  /// Solo mis propios dispositivos.
  ownDevices,
}

/// Autorización explícita de un peer cercano (spec §6).
///
/// Asocia la **identidad criptográfica** del peer (su clave pública de firma y
/// su ID) con los permisos que el usuario le concedió. Nunca se apoya en el
/// nombre, el teléfono, el nombre Bluetooth, la IP ni la MAC (spec §6).
///
/// Es la relación que la spec §6 describe como
/// `peerId / identityPublicKey / permissions / createdAt / lastSeen / relayAllowed`.
final class NearbyPeerAuthorization {
  NearbyPeerAuthorization({
    required this.peerId,
    required this.signingKey,
    this.allowConnect = true,
    this.allowRelay = false,
    required this.createdAt,
    this.lastSeen,
  });

  /// ID público de la identidad del peer (`qbl1:…`).
  final IdentityId peerId;

  /// Clave pública de firma (Ed25519) del peer: su identidad criptográfica.
  final PublicSigningKey signingKey;

  /// El peer puede emparejarse/conectarse (autorización de acceso).
  final bool allowConnect;

  /// El peer puede usar este dispositivo como relay hacia Internet.
  final bool allowRelay;

  /// Cuándo se concedió la autorización.
  final DateTime createdAt;

  /// Última vez que se vio al peer. `null` si aún no se ha visto tras autorizar.
  final DateTime? lastSeen;

  NearbyPeerAuthorization copyWith({
    bool? allowConnect,
    bool? allowRelay,
    DateTime? lastSeen,
  }) => NearbyPeerAuthorization(
    peerId: peerId,
    signingKey: signingKey,
    allowConnect: allowConnect ?? this.allowConnect,
    allowRelay: allowRelay ?? this.allowRelay,
    createdAt: createdAt,
    lastSeen: lastSeen ?? this.lastSeen,
  );

  @override
  bool operator ==(Object other) =>
      other is NearbyPeerAuthorization &&
      other.peerId == peerId &&
      other.signingKey == signingKey &&
      other.allowConnect == allowConnect &&
      other.allowRelay == allowRelay &&
      other.createdAt == createdAt &&
      other.lastSeen == lastSeen;

  @override
  int get hashCode => Object.hash(
    peerId,
    signingKey,
    allowConnect,
    allowRelay,
    createdAt,
    lastSeen,
  );

  @override
  String toString() =>
      'NearbyPeerAuthorization(${peerId.value}, connect: $allowConnect, relay: $allowRelay)';
}
