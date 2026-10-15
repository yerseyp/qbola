import 'package:qbola/domain/models/nearby_authorization.dart';
import 'package:qbola/domain/models/pin.dart';

/// Persistencia **cifrada** de las autorizaciones de peers cercanos (C9.3).
///
/// Misma doble envoltura DMK + PIN **opcional** que los vaults de identidad y
/// contactos (ver [VaultContainer]). Guarda la relación segura de la spec §6:
/// identidad criptográfica del peer + permisos + fechas.
abstract class PeerAuthorizationStore {
  /// Indica si ya existe un contenedor de autorizaciones.
  Future<bool> exists();

  /// Indica si el contenedor existente exige PIN para descifrar.
  ///
  /// Devuelve `false` si no hay contenedor.
  Future<bool> requiresPin();

  /// Guarda (o reemplaza) la lista completa de autorizaciones.
  ///
  /// Si [pin] es `null`, el contenedor se protege solo con la DMK.
  Future<void> save(
    List<NearbyPeerAuthorization> authorizations, {
    Pin? pin,
  });

  /// Carga las autorizaciones, o `null` si no existe contenedor.
  ///
  /// Lanza `PinRequired` si el contenedor exige PIN y [pin] es `null`,
  /// `VaultUnlockFailed` si el PIN es incorrecto (o el registro está alterado)
  /// e `IntegrityFailure`/`StorageFailure` ante corrupción.
  Future<List<NearbyPeerAuthorization>?> load({Pin? pin});

  /// Borra **solo** el contenedor de autorizaciones.
  Future<void> delete();
}
