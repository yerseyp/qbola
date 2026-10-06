import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/identity.dart';
import 'package:qbola/domain/models/trust_event.dart';

/// Evaluador de confianza.
///
/// Esqueleto de contrato: la implementación llegará con la detección de
/// cambios de identidad. Nunca debe actualizar una identidad silenciosamente.
abstract class TrustEvaluator {
  /// Evalúa una tarjeta entrante contra el contacto conocido.
  ///
  /// Devuelve un [TrustEvent] si detecta algo relevante (por ejemplo, cambio de
  /// clave de identidad); `null` si no hay novedades.
  Future<TrustEvent?> evaluate(Contact contact, IdentityCard incomingCard);
}
