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
///
/// `requested` (FASE 5): se agregó **pidiendo** que la otra persona acepte (p. ej.
/// al encontrarla por `@usuario`). Todavía no se verificó su identidad en
/// persona, pero ya se puede conversar (no es una solicitud **entrante**).
enum ContactStatus { unknown, pending, accepted, blocked, changed, requested }

/// Vía por la que se incorporó un contacto.
enum ContactSource { qr, code, direct, username }

/// Tipo de contenido de un mensaje.
///
/// Los valores 1..7 están **congelados** en el cableado
/// (`messageContentTypeToWire`). C8.2 añade `call` (7): un mensaje **de
/// control** para despertar una llamada con la app cerrada; **no** se muestra
/// en el chat y su cuerpo es el descriptor de despertar (ver `call_wake.dart`).
///
/// T8 añade `receipt` (8): acuse de **entrega/lectura** (ver `message_receipt.dart`).
/// Es también un mensaje de control: viaja cifrado como un sobre normal y **no**
/// se muestra en el chat.
///
/// `profilePhoto` (FASE B) es un tipo **solo local**: clasifica un mensaje que
/// transporta una foto de perfil (viaja marcada con `kProfilePhotoFileName`).
/// **Nunca viaja como tal en el sobre** —en el cableado se codifica como
/// `image` (3)— para no romper a versiones anteriores; el receptor lo reclasifica
/// al vuelo leyendo el nombre del descriptor. Tenerlo como tipo propio permite
/// que la lista de conversaciones lo **salte sin descifrar** su blob, como los
/// mensajes de control, y que no sumen como no leídos.
enum MessageContentType {
  text,
  audio,
  image,
  video,
  document,
  contact,
  call,
  receipt,
  profilePhoto,
}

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
