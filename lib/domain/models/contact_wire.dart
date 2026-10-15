import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/models/enums.dart';

/// Tablas wire congeladas de `ContactStatus` y `ContactSource` (P1.5a, DTO-6).
///
/// El valor `0` está **reservado** (inválido): detecta entradas mal inicializadas.
/// **Prohibido** derivar estos valores de `.index` del enum.

int contactStatusToWire(ContactStatus status) => switch (status) {
  ContactStatus.unknown => 1,
  ContactStatus.pending => 2,
  ContactStatus.accepted => 3,
  ContactStatus.blocked => 4,
  ContactStatus.changed => 5,
  ContactStatus.requested => 6,
};

ContactStatus contactStatusFromWire(int value) => switch (value) {
  1 => ContactStatus.unknown,
  2 => ContactStatus.pending,
  3 => ContactStatus.accepted,
  4 => ContactStatus.blocked,
  5 => ContactStatus.changed,
  6 => ContactStatus.requested,
  _ => throw InvalidContact('ContactStatus no soportado: $value'),
};

int contactSourceToWire(ContactSource source) => switch (source) {
  ContactSource.qr => 1,
  ContactSource.code => 2,
  ContactSource.direct => 3,
  ContactSource.username => 4,
};

ContactSource contactSourceFromWire(int value) => switch (value) {
  1 => ContactSource.qr,
  2 => ContactSource.code,
  3 => ContactSource.direct,
  4 => ContactSource.username,
  _ => throw InvalidContact('ContactSource no soportado: $value'),
};
