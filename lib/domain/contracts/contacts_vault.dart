import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/pin.dart';

/// Persistencia cifrada de contactos (P1.5a, DTO-8).
///
/// Contenedor con doble envoltura DMK + PIN **opcional**, análogo al vault de
/// identidad. Ver `docs/p1-5-qr-contacto.md` §§10–11.
abstract class ContactsVault {
  /// Indica si ya existe un contenedor de contactos.
  Future<bool> exists();

  /// Indica si el contenedor existente exige PIN para descifrar.
  ///
  /// Devuelve `false` si no hay contenedor.
  Future<bool> requiresPin();

  /// Guarda (o reemplaza) la lista completa de contactos.
  ///
  /// Si [pin] es `null`, el contenedor se protege solo con la DMK. Requiere que
  /// exista la DMK (la crea el vault de identidad).
  Future<void> save(List<Contact> contacts, {Pin? pin});

  /// Carga los contactos, o `null` si no existe contenedor.
  ///
  /// Lanza `PinRequired` si el contenedor exige PIN y [pin] es `null`,
  /// `VaultUnlockFailed` si el PIN es incorrecto (o el registro está alterado)
  /// e `IntegrityFailure`/`StorageFailure` ante corrupción.
  Future<List<Contact>?> load({Pin? pin});

  /// Borra **solo** el contenedor de contactos (no toca la DMK ni la identidad).
  Future<void> delete();
}
