// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:qbola/core/clock/clock.dart';
import 'package:supabase/supabase.dart';

/// Nombre de la Edge Function que emite credenciales TURN temporales.
const String kTurnCredentialsFunction = 'turn-credentials';

/// Tiempo máximo que se espera a `turn-credentials` (C8.5i).
///
/// Se pide **antes** de crear el `RTCPeerConnection`, así que si el endpoint
/// tarda más (o falla) la llamada continúa **de inmediato** con **STUN**: TURN
/// es un extra, nunca un punto único de fallo ni una espera para el usuario.
const Duration kTurnCredentialsTimeout = Duration(seconds: 2);

/// Vigencia de la **caché negativa** cuando el fallo es definitivo.
///
/// Si la Edge Function no existe (HTTP 404, típicamente porque no está
/// desplegada), no tiene sentido volver a pedirla en cada llamada: se recuerda
/// el fallo durante este tiempo. Es un fallo **permanente**, así que no bloquea
/// para siempre (si se despliega, se recupera al vencer el plazo).
const Duration kTurnNegativeCacheTtl = Duration(minutes: 10);

/// Vigencia de la caché negativa ante una respuesta **inválida** (ni credenciales
/// utilizables ni un 404 claro): se reintenta antes que un fallo definitivo.
const Duration kTurnMalformedCacheTtl = Duration(minutes: 2);

/// Por qué no hay credenciales TURN disponibles (diagnóstico).
enum TurnUnavailableReason {
  /// La Edge Function no existe o no está desplegada (HTTP 404).
  notDeployed,

  /// Fallo **temporal** (red, timeout, 5xx). No se cachea: se reintenta.
  temporary,

  /// Respuesta inválida del endpoint (no trae credenciales utilizables).
  malformed,
}

/// Credenciales TURN de vida corta, emitidas por el relay para una llamada.
///
/// Sustituyen a las credenciales estáticas dentro del APK (Fase 7.1): el
/// usuario y la contraseña caducan, y solo se piden al iniciar la llamada.
final class TurnCredentials {
  const TurnCredentials({
    required this.urls,
    required this.username,
    required this.credential,
    required this.expiresAt,
  });

  /// URLs del TURN (`turn:`/`turns:`, con `?transport=`).
  final List<String> urls;
  final String username;
  final String credential;

  /// Instante (UTC) en que coturn dejará de aceptarlas.
  final DateTime expiresAt;

  /// Margen para descartar credenciales que expiran durante la negociación.
  static const Duration _skew = Duration(seconds: 60);

  /// `true` si a [now] siguen sirviendo con margen suficiente.
  bool isFreshAt(DateTime now) =>
      now.add(_skew).isBefore(expiresAt.toUtc());

  /// Parsea la respuesta de la Edge Function; `null` si viene incompleta.
  static TurnCredentials? fromJson(Object? raw) {
    if (raw is! Map) {
      return null;
    }
    final List<String> urls = switch (raw['urls']) {
      final List<Object?> list => list.whereType<String>().toList(),
      final String single => <String>[single],
      _ => <String>[],
    };
    final Object? username = raw['username'];
    final Object? credential = raw['credential'];
    final Object? expiresAtRaw = raw['expiresAt'];
    if (urls.isEmpty ||
        username is! String ||
        username.isEmpty ||
        credential is! String ||
        credential.isEmpty ||
        expiresAtRaw is! String) {
      return null;
    }
    final DateTime? expiresAt = DateTime.tryParse(expiresAtRaw)?.toUtc();
    if (expiresAt == null) {
      return null;
    }
    return TurnCredentials(
      urls: urls,
      username: username,
      credential: credential,
      expiresAt: expiresAt,
    );
  }
}

/// Fuente de credenciales TURN. `null` significa **sin TURN** (solo STUN).
abstract interface class TurnCredentialsSource {
  /// Devuelve credenciales vigentes, o `null` si no se pueden obtener.
  Future<TurnCredentials?> get();
}

/// Pide credenciales a la Edge Function y las cachea hasta poco antes de
/// expirar.
///
/// Es *best-effort*: si el relay no responde, la llamada continúa por STUN
/// (funcionará en redes favorables y fallará en NAT estricto, como antes).
final class RelayTurnCredentials implements TurnCredentialsSource {
  RelayTurnCredentials({
    required SupabaseClient supabase,
    Clock clock = const SystemClock(),
    String functionName = kTurnCredentialsFunction,
    Duration timeout = kTurnCredentialsTimeout,
  }) : _supabase = supabase,
       _clock = clock,
       _functionName = functionName,
       _timeout = timeout;

  final SupabaseClient _supabase;
  final Clock _clock;
  final String _functionName;

  /// Tope de espera al endpoint (C8.5i). Inyectable para poder probarlo.
  final Duration _timeout;

  TurnCredentials? _cached;
  Future<TurnCredentials?>? _inFlight;

  /// Hasta cuándo **no** volver a pedir credenciales tras un fallo definitivo
  /// (caché negativa). `null` = se puede volver a intentar.
  DateTime? _blockedUntil;

  /// Motivo del último fallo (diagnóstico); `null` si la última petición fue OK.
  TurnUnavailableReason? _lastFailure;

  /// Motivo por el que no hay credenciales TURN, si el último intento falló.
  TurnUnavailableReason? get lastFailure => _lastFailure;

  @override
  Future<TurnCredentials?> get() async {
    final TurnCredentials? cached = _cached;
    if (cached != null && cached.isFreshAt(_clock.now())) {
      return cached;
    }
    // Caché **negativa**: un fallo definitivo (función no desplegada) no se
    // repite en cada llamada; se reintenta al vencer el plazo. Un fallo
    // temporal **no** se cachea (se reintenta en la siguiente llamada).
    final DateTime? blockedUntil = _blockedUntil;
    if (blockedUntil != null && _clock.now().isBefore(blockedUntil)) {
      return null;
    }
    // Varias señales seguidas (offer/ice) comparten una sola petición.
    final Future<TurnCredentials?> pending = _inFlight ??= _fetch();
    try {
      return await pending;
    } finally {
      if (identical(_inFlight, pending)) {
        _inFlight = null;
      }
    }
  }

  Future<TurnCredentials?> _fetch() async {
    try {
      // C8.5i: tope de espera. Si el endpoint tarda más, se sigue con STUN sin
      // retrasar el inicio de la llamada.
      final FunctionResponse response = await _supabase.functions
          .invoke(_functionName)
          .timeout(_timeout);
      final TurnCredentials? credentials =
          TurnCredentials.fromJson(response.data);
      if (credentials == null) {
        _block(kTurnMalformedCacheTtl, TurnUnavailableReason.malformed);
        _diag('respuesta sin credenciales TURN válidas');
      } else {
        _clearFailure();
      }
      _cached = credentials;
      return credentials;
    } on TimeoutException {
      // Fallo **temporal**: no se cachea.
      _lastFailure = TurnUnavailableReason.temporary;
      _diag(
        'turn-credentials no respondió en ${_timeout.inMilliseconds} ms; '
        'se sigue con STUN',
      );
      return null;
    } on FunctionsHttpException catch (error) {
      // 404 ⇒ la Edge Function no existe/no está desplegada: es **definitivo**,
      // así que se cachea para no repetir la petición en cada llamada.
      final bool notFound = error.status == 404;
      _lastFailure = notFound
          ? TurnUnavailableReason.notDeployed
          : TurnUnavailableReason.temporary;
      if (notFound) {
        _blockedUntil = _clock.now().add(kTurnNegativeCacheTtl);
      }
      _diag(
        'turn-credentials falló (${error.status}): ${_lastFailure!.name}; '
        'se sigue con STUN',
      );
      return null;
    } catch (error) {
      _lastFailure = TurnUnavailableReason.temporary;
      _diag('no se pudieron obtener credenciales TURN: $error');
      return null;
    }
  }

  /// Marca un fallo definitivo durante [ttl].
  void _block(Duration ttl, TurnUnavailableReason reason) {
    _lastFailure = reason;
    _blockedUntil = _clock.now().add(ttl);
  }

  /// Limpia el estado de fallo tras una respuesta válida.
  void _clearFailure() {
    _lastFailure = null;
    _blockedUntil = null;
  }
}

/// Diagnóstico de TURN, **solo en debug**.
void _diag(String message) {
  assert(() {
    debugPrint('[QBOLA-CALL] $message');
    return true;
  }());
}
