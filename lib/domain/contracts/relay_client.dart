import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/value_types.dart';

/// Resultado de depositar un sobre en el buzón del relay (P2.2, T11).
enum RelayDepositOutcome {
  /// El relay aceptó y custodió el sobre (no implica entrega al destinatario).
  accepted,

  /// El relay rechazó el sobre (tamaño, expirado o validación).
  rejected,

  /// El relay no está disponible (sin red/relay).
  unavailable,
}

/// Puerto cliente del **relay store-and-forward ciego** (P2.2).
///
/// El dominio no conoce HTTP, WebSocket, Supabase ni tokens: todo eso queda
/// detrás de este puerto. La implementación (Supabase, en memoria para tests…)
/// transporta **bytes de `Envelope v1` ya cifrados** y **nunca** los descifra
/// ni conoce claves (ver `docs/p2-2-transporte-relay.md` §2 y §5).
///
/// El buzón del propio dispositivo ([EnvelopeHint]) lo conoce la implementación,
/// no el dominio: por eso `fetch`/`ack` no reciben el hint.
abstract class RelayClient {
  /// Inicia la sesión: alta/autenticación del dispositivo (T4/T5) y suscripción.
  Future<void> start();

  /// Prepara la **sesión** (JWT del relay) **sin** abrir el buzón (polling ni
  /// Realtime).
  ///
  /// Los canales de **llamada** necesitan el JWT antes de que el relay arranque;
  /// adelantarlo evita que esperen al token. Idempotente y best-effort. La
  /// implementación por defecto no hace nada (no todas las implementaciones
  /// tienen sesión).
  Future<void> prepareSession() async {}

  /// Detiene la sesión sin liberar recursos.
  Future<void> stop();

  /// Libera recursos.
  Future<void> dispose();

  /// Deposita [envelope] en el buzón de su `recipientHint` (idempotente por
  /// `envelopeId`, T9). No descifra.
  Future<RelayDepositOutcome> deposit(Envelope envelope);

  /// Sobres nuevos dirigidos a este dispositivo (push, T6).
  Stream<Envelope> get incoming;

  /// Sobres pendientes en el propio buzón, excluyendo expirados (pull, T6).
  ///
  /// Sirve de *backfill* tras reconexión; el orden lógico lo fija `seq`, no el
  /// relay.
  Future<List<Envelope>> fetch();

  /// Confirma el consumo de un sobre: lo borra del buzón (T7).
  Future<void> ack(EnvelopeId envelopeId);

  /// Registra (o da de baja, con `null`) el **token de avisos push** de este
  /// dispositivo.
  ///
  /// El relay lo usa solo para avisar "tenés algo" cuando la app está cerrada:
  /// es la única forma de enterarse sin un proceso propio consultando el buzón.
  /// El token no revela contenido y el aviso es genérico.
  Future<void> registerPushToken(String? token);

  /// Hints de remitentes observados (para `TransportLink`). El hint **no**
  /// prueba identidad (Envelope v1 §4.1).
  Stream<EnvelopeHint> get peers;
}
