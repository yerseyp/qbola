import 'dart:typed_data';

/// Alcance de un backup.
enum BackupScope {
  identityOnly,
  identityAndContacts,
  full,
}

/// Resultado de validar un backup.
enum BackupValidationStatus {
  valid,
  corrupted,
  unsupportedVersion,
  invalidSecret,
}

/// Paquete de backup cifrado (contenedor opaco para el dominio).
final class BackupBundle {
  BackupBundle({
    required this.formatVersion,
    required Uint8List bytes,
    required this.createdAt,
    required this.scope,
  }) : _bytes = Uint8List.fromList(bytes);

  final int formatVersion;
  final DateTime createdAt;
  final BackupScope scope;
  final Uint8List _bytes;

  /// Bytes del contenedor cifrado.
  Uint8List get bytes => Uint8List.fromList(_bytes);

  int get sizeBytes => _bytes.length;

  @override
  String toString() =>
      'BackupBundle(v$formatVersion, ${scope.name}, $sizeBytes bytes)';
}

/// Resultado de la validación de un backup.
final class BackupValidation {
  const BackupValidation(this.status, [this.detail]);

  final BackupValidationStatus status;
  final String? detail;

  bool get isValid => status == BackupValidationStatus.valid;

  @override
  String toString() => 'BackupValidation(${status.name})';
}
