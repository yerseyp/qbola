import 'package:qbola/domain/identity/identity_material.dart';
import 'package:qbola/domain/models/pin.dart';

/// Persistencia cifrada de la identidad local (RootSeed + datos públicos).
///
/// Guarda todo el material en **un único contenedor atómico** (ver
/// `docs/p1-4-persistencia.md`): capa externa con la DMK del [KeyStore] y, de
/// forma **opcional**, capa interna con el PIN (Argon2id). El PIN es opcional
/// (contenedor v2): sin él solo protege la DMK del almacén hardware.
abstract class IdentityVault {
  /// Indica si ya existe un contenedor de identidad.
  Future<bool> exists();

  /// Indica si el contenedor existente exige PIN para descifrar.
  ///
  /// Devuelve `false` si no hay contenedor.
  Future<bool> requiresPin();

  /// Guarda (o reemplaza) la identidad.
  ///
  /// Si [pin] es `null`, el contenedor se protege solo con la DMK. Genera la DMK
  /// si aún no existe en el [KeyStore].
  Future<void> save(IdentityMaterial material, {Pin? pin});

  /// Carga la identidad, o `null` si no existe contenedor.
  ///
  /// Lanza `PinRequired` si el contenedor exige PIN y [pin] es `null`,
  /// `VaultUnlockFailed` si el PIN es incorrecto (o el registro está alterado)
  /// e `IntegrityFailure`/`StorageFailure` ante corrupción.
  Future<IdentityMaterial?> load({Pin? pin});

  /// Elimina el contenedor y la DMK asociada.
  Future<void> delete();
}
