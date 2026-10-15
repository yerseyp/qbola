/// **Política anti-spam de solicitudes de contacto** (FASE 7).
///
/// Las solicitudes viajan como mensajes E2E, así que el límite se aplica en el
/// cliente (el receptor siempre puede **bloquear**). Dos reglas, ambas locales:
///
///   1. **Cooldown por identidad**: no se repite una solicitud a la misma
///      identidad hasta que pase [kContactRequestCooldown]. Evita el acoso tras
///      eliminar o bloquear a alguien.
///   2. **Límite por ventana**: como mucho [kContactRequestMaxPerWindow]
///      solicitudes nuevas en [kContactRequestWindow], para no poder escribirle a
///      media agenda de golpe.
///
/// Es lógica **pura**: no conoce almacenamiento ni red.
/// Ver `docs/username-discovery.md` §25.
library;

import 'package:qbola/domain/models/contact.dart';

/// Tiempo mínimo entre dos solicitudes a la misma identidad.
const Duration kContactRequestCooldown = Duration(hours: 24);

/// Máximo de solicitudes nuevas dentro de [kContactRequestWindow].
const int kContactRequestMaxPerWindow = 20;

/// Ventana del límite global de solicitudes.
const Duration kContactRequestWindow = Duration(hours: 24);

/// Decisión sobre si se puede enviar una solicitud de contacto.
enum ContactRequestDecision {
  /// Se puede enviar.
  allowed,

  /// Todavía dentro del cooldown de esa identidad.
  cooldown,

  /// Se superó el máximo de solicitudes de la ventana.
  rateLimited,
}

/// Resultado de intentar enviar una solicitud de contacto.
enum ContactRequestStatus {
  /// Solicitud registrada y enviada.
  sent,

  /// La identidad ya estaba entre los contactos.
  alreadyContact,

  /// Todavía hay que esperar ([ContactRequestResult.retryIn]).
  cooldown,

  /// Demasiadas solicitudes seguidas.
  rateLimited,

  /// Error local (vault, almacenamiento…).
  failed,
}

/// Resultado de una solicitud de contacto, ya resuelto para la UI.
final class ContactRequestResult {
  const ContactRequestResult(this.status, {this.contact, this.retryIn});

  final ContactRequestStatus status;

  /// Contacto afectado (presente en [ContactRequestStatus.sent] y
  /// [ContactRequestStatus.alreadyContact]).
  final Contact? contact;

  /// Tiempo restante del cooldown (solo en [ContactRequestStatus.cooldown]).
  final Duration? retryIn;
}

/// Evalúa si corresponde enviar una solicitud **nueva** a una identidad.
///
/// [lastRequestToTarget] es la última solicitud enviada a esa identidad (o
/// `null`), y [recentRequests] todas las solicitudes recientes (para el límite
/// por ventana). `alreadyContact` se resuelve antes de llamar aquí.
ContactRequestDecision decideContactRequest({
  required DateTime? lastRequestToTarget,
  required Iterable<DateTime> recentRequests,
  required DateTime now,
}) {
  if (lastRequestToTarget != null &&
      now.difference(lastRequestToTarget) < kContactRequestCooldown) {
    return ContactRequestDecision.cooldown;
  }
  int inWindow = 0;
  for (final DateTime at in recentRequests) {
    if (now.difference(at) < kContactRequestWindow) {
      inWindow++;
    }
  }
  return inWindow >= kContactRequestMaxPerWindow
      ? ContactRequestDecision.rateLimited
      : ContactRequestDecision.allowed;
}

/// Tiempo que falta para poder repetir una solicitud a esa identidad.
Duration contactRequestCooldownRemaining({
  required DateTime lastRequestToTarget,
  required DateTime now,
}) {
  final Duration elapsed = now.difference(lastRequestToTarget);
  final Duration remaining = kContactRequestCooldown - elapsed;
  return remaining.isNegative ? Duration.zero : remaining;
}
