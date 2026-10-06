import 'dart:typed_data';

import 'package:qbola/domain/models/backup.dart';
import 'package:qbola/domain/models/identity.dart';

/// Puerto de backup y migración de identidad.
///
/// El backup se cifra con un KDF resistente (Argon2id) derivado del Recovery
/// Secret de alta entropía. Nunca depende del PIN local (spec §38).
abstract class BackupService {
  /// Exporta un backup cifrado con el [recoverySecret].
  Future<BackupBundle> export({
    required Uint8List recoverySecret,
    required BackupScope scope,
  });

  /// Valida integridad/versión del contenedor sin descifrarlo del todo.
  Future<BackupValidation> validate(Uint8List bundleBytes);

  /// Restaura la identidad desde un backup. Devuelve `null` si el secreto es
  /// incorrecto o el contenedor está corrupto.
  Future<Identity?> import({
    required Uint8List bundleBytes,
    required Uint8List recoverySecret,
  });
}
