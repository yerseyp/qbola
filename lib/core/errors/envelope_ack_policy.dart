import 'package:qbola/core/errors/domain_errors.dart';

/// Decisión de acuse (ACK) para un sobre entrante que **no** se pudo procesar.
///
/// El ACK borra el sobre del relay (T7): significa "dejá de custodiarlo".
enum EnvelopeAckDecision {
  /// Fallo **permanente y estructural**: el sobre nunca podrá entregarse.
  /// Se acusa para que el relay deje de redescargarlo durante todo el TTL.
  ack,

  /// Podría volverse entregable (p. ej. tras actualizar el protocolo o rotar
  /// claves). **No** se destruye: queda a la espera de la cuarentena (P0.2).
  quarantine,

  /// Estado ambiguo o transitorio (almacenamiento, claves, red, timeout o
  /// cualquier error desconocido). **No** se acusa: destruir el sobre
  /// arriesgaría perder un mensaje legítimo.
  hold,
}

/// Política congelada de acuse para errores de **recepción** de sobres (P0.1).
///
/// Regla de oro: el ACK es una decisión **explícita por lista blanca**; **nunca**
/// `catch (e) → ack`. Solo se acusa lo que es permanente y estructural. Todo lo
/// demás se conserva, porque el coste de guardar temporalmente un sobre
/// problemático es pequeño y el de eliminar irreversiblemente uno legítimo es
/// mucho mayor.
///
/// Lista blanca (ACK), cuarentena (aún sin implementar) y conservación (NO ACK):
///
/// | Resultado                          | Acción     |
/// |------------------------------------|------------|
/// | `NotAddressedToMe`                 | ACK        |
/// | `EnvelopeExpired`                  | ACK        |
/// | `DuplicateEnvelope`                | ACK        |
/// | `EnvelopeTooLarge`                 | ACK        |
/// | `ContactBlocked`                   | ACK        |
/// | `InvalidEnvelope` (estructural)    | ACK        |
/// | `InvalidPayload`  (estructural)    | ACK        |
/// | `SignatureInvalid`                 | Cuarentena |
/// | `DecryptionFailed`                 | Cuarentena |
/// | `UnsupportedVersion`               | Cuarentena |
/// | `UnsupportedFlags`                 | Cuarentena |
/// | `ClockSkewExceeded`                | Cuarentena |
/// | `SqliteException`/`StorageFailure` | NO ACK     |
/// | `KeyStoreUnavailable`              | NO ACK     |
/// | timeout / OOM / proceso muerto     | NO ACK     |
/// | cualquier error desconocido        | NO ACK     |
EnvelopeAckDecision envelopeAckDecisionFor(Object error) {
  switch (error) {
    // --- ACK: permanente y estructural. Reenviar no lo arregla y conservarlo
    //     solo provoca redescargas hasta expirar (vector de consumo/DoS). ---
    case NotAddressedToMe():
    case EnvelopeExpired():
    case DuplicateEnvelope():
    case EnvelopeTooLarge():
    case ContactBlocked():
    case InvalidEnvelope():
    case InvalidPayload():
      return EnvelopeAckDecision.ack;

    // --- CUARENTENA (P0.2): podría volverse válido tras una actualización o
    //     rotación de claves; todavía no se destruye. ---
    case SignatureInvalid():
    case DecryptionFailed():
    case UnsupportedVersion():
    case UnsupportedFlags():
    case ClockSkewExceeded():
      return EnvelopeAckDecision.quarantine;

    // --- NO ACK: almacenamiento, claves, cripto ambiguo, red/tiempo de espera
    //     o cualquier error desconocido. Podría ser transitorio. ---
    default:
      return EnvelopeAckDecision.hold;
  }
}
