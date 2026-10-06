import 'app_error.dart';

/// Errores de dominio del núcleo.
///
/// Vocabulario cerrado y compartido. No contienen implementación ni datos
/// sensibles: solo describen la causa.
sealed class DomainError extends AppError {
  const DomainError(super.message);
}

final class InvalidIdentity extends DomainError {
  const InvalidIdentity(super.message);

  @override
  ErrorSeverity get severity => ErrorSeverity.permanent;
}

final class InvalidContact extends DomainError {
  const InvalidContact(super.message);

  @override
  ErrorSeverity get severity => ErrorSeverity.permanent;
}

final class InvalidMessage extends DomainError {
  const InvalidMessage(super.message);

  @override
  ErrorSeverity get severity => ErrorSeverity.permanent;
}

final class InvalidEnvelope extends DomainError {
  const InvalidEnvelope(super.message);

  @override
  ErrorSeverity get severity => ErrorSeverity.permanent;
}

final class MessageExpired extends DomainError {
  const MessageExpired(super.message);

  @override
  ErrorSeverity get severity => ErrorSeverity.permanent;
}

final class DuplicateMessage extends DomainError {
  const DuplicateMessage(super.message);

  @override
  ErrorSeverity get severity => ErrorSeverity.permanent;
}

final class ContactBlocked extends DomainError {
  const ContactBlocked(super.message);

  @override
  ErrorSeverity get severity => ErrorSeverity.permanent;
}

final class TransportUnavailable extends DomainError {
  const TransportUnavailable(super.message);

  @override
  ErrorSeverity get severity => ErrorSeverity.recoverable;
}

final class PolicyBlocked extends DomainError {
  const PolicyBlocked(super.message);

  @override
  ErrorSeverity get severity => ErrorSeverity.recoverable;
}

final class StorageFailure extends DomainError {
  const StorageFailure(super.message);

  @override
  ErrorSeverity get severity => ErrorSeverity.recoverable;
}

/// El almacén de claves respaldado por hardware no está disponible.
///
/// P1.6 (DTO-K3): sin respaldo hardware no hay fallback silencioso a software;
/// custodiar la DMK exige el almacén protegido por el sistema.
final class KeyStoreUnavailable extends DomainError {
  const KeyStoreUnavailable(super.message);

  @override
  ErrorSeverity get severity => ErrorSeverity.permanent;
}

final class IntegrityFailure extends DomainError {
  const IntegrityFailure(super.message);

  @override
  ErrorSeverity get severity => ErrorSeverity.permanent;
}

/// No se pudo desbloquear el vault local (PIN incorrecto o registro alterado).
final class VaultUnlockFailed extends DomainError {
  const VaultUnlockFailed(super.message);

  @override
  ErrorSeverity get severity => ErrorSeverity.permanent;
}

/// El contenedor exige un PIN que no se ha proporcionado.
///
/// Ocurre cuando la protección por PIN está activada y `load` se llama sin PIN.
final class PinRequired extends DomainError {
  const PinRequired(super.message);

  @override
  ErrorSeverity get severity => ErrorSeverity.permanent;
}

// --- Errores de protocolo de Envelope (P1.2, ver docs/p1-1-envelope-v1.md §19) ---

final class UnsupportedVersion extends DomainError {
  const UnsupportedVersion(super.message);

  @override
  ErrorSeverity get severity => ErrorSeverity.permanent;
}

final class UnsupportedFlags extends DomainError {
  const UnsupportedFlags(super.message);

  @override
  ErrorSeverity get severity => ErrorSeverity.permanent;
}

final class EnvelopeTooLarge extends DomainError {
  const EnvelopeTooLarge(super.message);

  @override
  ErrorSeverity get severity => ErrorSeverity.permanent;
}

final class NotAddressedToMe extends DomainError {
  const NotAddressedToMe(super.message);

  @override
  ErrorSeverity get severity => ErrorSeverity.permanent;
}

final class EnvelopeExpired extends DomainError {
  const EnvelopeExpired(super.message);

  @override
  ErrorSeverity get severity => ErrorSeverity.permanent;
}

final class ClockSkewExceeded extends DomainError {
  const ClockSkewExceeded(super.message);

  @override
  ErrorSeverity get severity => ErrorSeverity.permanent;
}

final class HopLimitExceeded extends DomainError {
  const HopLimitExceeded(super.message);

  @override
  ErrorSeverity get severity => ErrorSeverity.permanent;
}

final class DuplicateEnvelope extends DomainError {
  const DuplicateEnvelope(super.message);

  @override
  ErrorSeverity get severity => ErrorSeverity.permanent;
}

final class UnknownSender extends DomainError {
  const UnknownSender(super.message);

  @override
  ErrorSeverity get severity => ErrorSeverity.permanent;
}

final class SignatureInvalid extends DomainError {
  const SignatureInvalid(super.message);

  @override
  ErrorSeverity get severity => ErrorSeverity.permanent;
}

final class LowOrderKey extends DomainError {
  const LowOrderKey(super.message);

  @override
  ErrorSeverity get severity => ErrorSeverity.permanent;
}

final class DecryptionFailed extends DomainError {
  const DecryptionFailed(super.message);

  @override
  ErrorSeverity get severity => ErrorSeverity.permanent;
}

final class InvalidPayload extends DomainError {
  const InvalidPayload(super.message);

  @override
  ErrorSeverity get severity => ErrorSeverity.permanent;
}
