/// Enumeraciones del dominio.
///
/// Representan estados y categorías cerradas conocidas por el núcleo, con
/// independencia de cualquier detalle de infraestructura.
library;

/// Estado de un contacto respecto a la relación con el usuario.
///
/// [changed] es un estado de **seguridad**: las claves públicas del contacto
/// dejaron de coincidir con las guardadas, así que exige re-verificación en
/// persona. La identidad nueva **no** se adopta en silencio.
enum ContactStatus { unknown, pending, accepted, blocked, changed }

/// Vía por la que se incorporó un contacto.
enum ContactSource { qr, code, direct }

/// Tipo de contenido de un mensaje.
enum MessageContentType { text, audio, image, video, document, contact }

/// Estado lógico de un mensaje (modelo interno; la UI solo muestra ✓/✓✓).
enum MessageState {
  local,
  queued,
  sending,
  waitingAck,
  delivered,
  read,
  expired,
  failed,
}

/// Estado de una entrada de la cola de salida (outbox).
enum OutboxState {
  pending,
  queued,
  sending,
  waitingAck,
  delivered,
  read,
  retryWait,
  expired,
  failed,
}

/// Categoría de transporte. El dominio solo razona sobre la categoría,
/// nunca sobre sockets, IP o puertos.
enum TransportKind { loopback, localNet, ble, internet, relay }

/// Tipo de conectividad disponible.
enum ConnectivityKind {
  none,
  wifi,
  mobile,
  ethernet,
  bluetooth,
  wifiDirect,
  localNetwork,
}

/// Nivel de batería relevante para la política de datos.
enum BatteryLevel { unknown, charging, discharging, low, critical }

/// Decisión de la política de datos para una transmisión.
enum PolicyDecision { send, wait, block }

/// Tipo de evento de confianza sobre un contacto.
enum TrustEventType { identityChange, verified, blocked, unblocked }
