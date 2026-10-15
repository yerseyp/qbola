// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/core/codec/base32.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/core/errors/envelope_ack_policy.dart';
import 'package:qbola/core/logging/startup_trace.dart';
import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/contracts/key_store.dart';
import 'package:qbola/domain/contracts/relay_client.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/envelope_constants.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/domain/services/envelope_quarantine.dart';
import 'package:qbola/infra/codec/envelope_codec_v1.dart';
import 'package:supabase/supabase.dart';

/// P2.2 · Paso 3.4 — Implementación **real** del puerto [RelayClient] sobre el
/// relay gestionado en Supabase.
///
/// Materializa el buzón store-and-forward **ciego**: solo transporta bytes de
/// `Envelope v1` ya cifrados (Header‖Ciphertext‖Signature). Nunca descifra, no
/// conoce claves de contenido y no interpreta el payload. Ver
/// `docs/p2-2-transporte-relay.md` §5/§7 y `docs/p2-2-paso3-supabase.md` §12.
///
/// Mapeo con la implementación de referencia ([`InMemoryRelayClient`]) y el
/// esquema aplicado (§2):
///  - `deposit` → `INSERT` en `envelopes` (idempotente por `envelope_id`, T9);
///  - `fetch`   → `SELECT` no expirados de mi buzón (RLS filtra por mi hint);
///  - `ack`     → `DELETE` por `envelope_id` (RLS restringe a mi buzón, T7);
///  - `incoming`/`peers` → **Realtime** (Paso 3.5): un **poke por Broadcast** al
///    depositar dispara un `fetch()` inmediato; el **polling** periódico queda
///    como red de seguridad (eventos perdidos, reconexión). La fuente de verdad
///    de lo que se entrega sigue siendo `fetch()`: Realtime solo acelera el aviso.
///
///    Nota (ver `docs/p2-2-paso3-supabase.md` §15): en este proyecto el Postgres
///    Changes **no entrega** eventos al cliente (el CDC consume el WAL pero no
///    los emite), así que el disparador es el Broadcast del emisor, verificado en
///    dispositivo. El poke es idempotente: `fetch()` deduplica.
///
/// La sesión (auth anónima) y el `deviceId` **sobreviven reinicios**: se
/// custodian en un [KeyStore] con alias propio ([kRelayStateAlias]) como un
/// blob JSON. El alta del dispositivo sigue T4 (challenge + firma Ed25519) con
/// la clave de identidad; la clave privada nunca sale del dispositivo.
///
/// Errores: `deposit` los clasifica en [RelayDepositOutcome]; `fetch`/`ack`
/// lanzan [TransportUnavailable] ante fallo de red/timeout (reintentables). Las
/// excepciones **nunca** incluyen el contenido del sobre ni el mensaje canónico.
final class SupabaseRelayClient implements RelayClient {
  SupabaseRelayClient({
    required SupabaseClient supabase,
    required CryptoProvider crypto,
    required EnvelopeCodecV1 codec,
    required KeyStore stateStore,
    required PublicSigningKey signingKey,
    required Uint8List Function() signingSecretKey,
    required Clock clock,
    Duration pollInterval = const Duration(seconds: 3),
    int maxEnvelopeSizeBytes = kMaxEnvelopeBytes,
    bool useRealtime = true,
    EnvelopeQuarantine? quarantine,
  }) : _supabase = supabase,
       _crypto = crypto,
       _codec = codec,
       _stateStore = stateStore,
       _signingKey = signingKey,
       _signingSecretKey = signingSecretKey,
       _clock = clock,
       _pollInterval = pollInterval,
       _maxEnvelopeSizeBytes = maxEnvelopeSizeBytes,
       _quarantine = quarantine,
       _useRealtime = useRealtime;

  final SupabaseClient _supabase;
  final CryptoProvider _crypto;
  final EnvelopeCodecV1 _codec;
  final KeyStore _stateStore;
  final PublicSigningKey _signingKey;
  final Uint8List Function() _signingSecretKey;
  final Clock _clock;
  final Duration _pollInterval;
  final int _maxEnvelopeSizeBytes;

  /// Cuarentena local (P0.2): sink para filas ilegibles de clase cuarentena
  /// (`UnsupportedVersion`). Si es `null`, esas filas quedan en el relay.
  final EnvelopeQuarantine? _quarantine;

  /// Si es `false`, no se abre el canal Realtime (solo polling). Útil en tests
  /// y entornos sin websocket.
  final bool _useRealtime;

  final StreamController<Envelope> _incoming =
      StreamController<Envelope>.broadcast();
  final StreamController<EnvelopeHint> _peers =
      StreamController<EnvelopeHint>.broadcast();

  /// `envelopeId`s ya emitidos por [incoming], para no re-emitir en cada ciclo
  /// de polling. Se poda con lo que siga pendiente en el buzón.
  final Set<String> _emitted = <String>{};

  Timer? _pollTimer;

  /// Diagnóstico (solo debug) de los cambios de sesión de Auth. Una sesión
  /// perdida (p. ej. un refresco fallido que da de baja la sesión) deja las
  /// peticiones sin JWT: `fetch` devuelve 0 filas en silencio y Storage responde
  /// `Object not found` (404) al firmar la URL de un adjunto.
  StreamSubscription<AuthState>? _authSub;

  /// Canal Realtime de `envelopes` (Paso 3.5). `null` mientras no está arrancado.
  RealtimeChannel? _channel;
  bool _running = false;
  bool _polling = false;

  /// Delay hasta el próximo ciclo de polling (PE1). Se ajusta con backoff ante
  /// errores y con pausa adaptativa cuando el poke de Realtime cubre el camino
  /// rápido.
  Duration _nextDelay = const Duration(seconds: 3);

  /// Ciclos de polling consecutivos sin novedades (para espaciar en reposo).
  int _idleStreak = 0;

  /// `true` cuando el canal Realtime está suscrito: el poke es el camino rápido
  /// y el polling puede espaciarse sin subir la latencia.
  bool _realtimeReady = false;

  /// `deviceId` de esta instalación (Crockford Base32, 16 B). Disponible tras
  /// [start].
  String? _deviceId;

  /// Sesión anónima **adelantada** por [prepareSession] (para que los canales de
  /// llamada tengan el JWT antes y para que [start] no la repita).
  ({String uid, String accessToken, String sessionJson})? _preparedSession;

  /// Preparación de sesión **en curso** (evita dos `recoverSession` a la vez).
  Future<void>? _preparing;

  @override
  Stream<Envelope> get incoming => _incoming.stream;

  @override
  Stream<EnvelopeHint> get peers => _peers.stream;

  /// `deviceId` de esta instalación, o `null` antes de [start]. Útil para
  /// diagnóstico; no es una dirección de mensaje (§1).
  String? get deviceId => _deviceId;

  /// Prepara la **sesión anónima** (JWT) sin abrir el buzón.
  ///
  /// Los canales de **llamada** necesitan el JWT de Realtime antes de que el
  /// relay arranque (que va tras cargar la lista de chats): adelantarla evita
  /// que esperen al token. Idempotente y best-effort: si falla, [start] lo
  /// vuelve a intentar y decide el error.
  @override
  Future<void> prepareSession() {
    if (_preparedSession != null || _running) {
      return Future<void>.value();
    }
    return _preparing ??= _prepareSession();
  }

  Future<void> _prepareSession() async {
    try {
      final _RelayState? state = await _loadState();
      _preparedSession = await _ensureSession(state?.sessionJson);
      StartupTrace.mark('relay·sesión adelantada');
    } catch (_) {
      // Best-effort: se olvida para que [start] lo intente de nuevo.
      _preparing = null;
    }
  }

  @override
  Future<void> start() async {
    if (_running) {
      return;
    }
    final _RelayState? state = await StartupTrace.measure(
      '  relay·estado',
      _loadState,
    );

    // 1) Sesión anónima (auth.uid). Si la guardada no se puede recuperar, se
    //    descarta y se crea una nueva; el buzón es el mismo (deriva de la
    //    identidad), así que no se pierde la recepción.
    //    Si un canal de llamada ya la adelantó ([prepareSession]), se reutiliza.
    if (_preparing != null) {
      await _preparing;
    }
    final ({String uid, String accessToken, String sessionJson}) session =
        _preparedSession ??
        await StartupTrace.measure(
          '  relay·sesión',
          () => _ensureSession(state?.sessionJson),
        );

    // 2) deviceId estable por instalación (per-device, nunca de la identidad).
    final String deviceId =
        state?.deviceId ??
        crockfordBase32Encode(_crypto.secureRandomBytes(kEnvelopeIdBytes));
    _deviceId = deviceId;

    // 3) Alta/autenticación del dispositivo (T4).
    //
    // El alta **no** se repite en cada arranque: las políticas RLS del buzón
    // (insert/select/delete de `envelopes`) dependen de la fila de `devices` por
    // `auth.uid()`, y esa fila **persiste** en el servidor. Si un arranque
    // anterior ya la confirmó para el **mismo** dispositivo, pubkey y sesión,
    // basta con **verificar** que sigue ahí (~1 petición) en vez de repetir
    // challenge+commit (medido en dispositivo: ~2,3 s por arranque).
    final String enrollmentKey =
        'v1|$deviceId|${_hex(_signingKey.bytes)}|${session.uid}';
    bool enrolled = false;
    if (state?.enrolledKey == enrollmentKey) {
      enrolled = await StartupTrace.measure(
        '  relay·verificar alta',
        () => _deviceRegistered(deviceId),
      );
    }
    if (!enrolled) {
      await StartupTrace.measure(
        '  relay·enroll (T4)',
        () => _enroll(deviceId: deviceId, uid: session.uid),
      );
    }

    // 4) Persistir estado (incluida la clave de alta ya confirmada).
    await StartupTrace.measure(
      '  relay·guardar estado',
      () => _saveState(
        _RelayState(
          sessionJson: session.sessionJson,
          deviceId: deviceId,
          enrolledKey: enrollmentKey,
        ),
      ),
    );

    _running = true;

    // 5) Polling de seguridad (red de eventos perdidos / reconexión). Arranca
    //    ANTES de Realtime: es la ruta probada y no depende del websocket.
    //    PE1: autocontenido (no `Timer.periodic`) para aplicar backoff ante
    //    errores y espaciar en reposo cuando el poke de Realtime está activo.
    _nextDelay = _pollInterval;
    _idleStreak = 0;
    unawaited(_tick());

    // 6) Realtime (Paso 3.5): aviso inmediato. Es **aditivo**: si el websocket
    //    o el alta del token fallan, se sigue funcionando con el polling.
    if (_useRealtime) {
      try {
        // El JWT anónimo debe estar fijado en el cliente Realtime para que el
        // servidor aplique RLS al emitir los cambios.
        await StartupTrace.measure(
          '  relay·realtime setAuth',
          () => _supabase.realtime.setAuth(session.accessToken),
        );
        _subscribeRealtime();
      } catch (e) {
        _diag('realtime no disponible (se usa polling): $e');
      }
    }

    _diag('arrancado uid=${session.uid} deviceId=$deviceId');

    // Diagnóstico (solo debug): sigue los cambios de sesión para detectar una
    // baja de sesión (dejaría el relay sin JWT sin avisar al usuario).
    _authSub ??= _supabase.auth.onAuthStateChange.listen((AuthState state) {
      _diag('auth ${state.event.name} uid=${state.session?.user.id}');
    });
  }

  @override
  Future<void> stop() async {
    if (!_running) {
      return;
    }
    _running = false;
    _pollTimer?.cancel();
    _pollTimer = null;
    await _unsubscribeRealtime();
  }

  @override
  Future<void> dispose() async {
    await stop();
    await _authSub?.cancel();
    _authSub = null;
    await _incoming.close();
    await _peers.close();
  }

  @override
  Future<RelayDepositOutcome> deposit(Envelope envelope) async {
    if (!_running) {
      return RelayDepositOutcome.unavailable;
    }

    final Uint8List payload;
    final Map<String, dynamic> row;
    try {
      payload = _codec.encode(envelope);
      row = <String, dynamic>{
        'envelope_id': _pgBytea(_idBytes(envelope.id.value)),
        'recipient_hint': _pgBytea(_idBytes(envelope.recipientHint.value)),
        'sender_hint': _pgBytea(_idBytes(envelope.senderHint.value)),
        'payload': _pgBytea(payload),
        'size_bytes': payload.length,
        'created_at': envelope.createdAt.toUtc().toIso8601String(),
        'expires_at': envelope.expiresAt.toUtc().toIso8601String(),
        // Metadata de enrutamiento (C8.1/C8.2): el trigger la reenvía a
        // `relay-push` para elegir el push. El relay sigue ciego al contenido.
        'kind': envelope.kind,
      };
    } on DomainError {
      // Sobre malformado (p. ej. tamaño fuera de protocolo): rechazo local.
      return RelayDepositOutcome.rejected;
    } on FormatException {
      // Identificador no canónico: rechazo local (nunca se envía nada).
      return RelayDepositOutcome.rejected;
    }

    if (payload.length > _maxEnvelopeSizeBytes) {
      return RelayDepositOutcome.rejected;
    }
    if (envelope.isExpired(_clock.now())) {
      return RelayDepositOutcome.rejected;
    }

    try {
      await _supabase.from('envelopes').insert(row);
      // Aviso inmediato al resto de clientes (Realtime = solo un poke; el
      // contenido lo trae el `fetch` del receptor).
      unawaited(_publishPoke());
      return RelayDepositOutcome.accepted;
    } on PostgrestException catch (e) {
      // 23505 = unique_violation del PK: depósito idempotente (T9).
      if (e.code == '23505') {
        return RelayDepositOutcome.accepted;
      }
      _diag('deposit rechazado por PostgREST code=${e.code} ${e.message}');
      // RLS (42501) o check (23514: tamaño/TTL) → rechazo del relay.
      return RelayDepositOutcome.rejected;
    } catch (e) {
      _diag('deposit error de red: $e');
      // Red, timeout o error transitorio del servidor: reintentable.
      return RelayDepositOutcome.unavailable;
    }
  }

  @override
  Future<List<Envelope>> fetch() async {
    if (!_running) {
      return const <Envelope>[];
    }

    final String nowIso = _clock.now().toUtc().toIso8601String();
    final List<Map<String, dynamic>> rows;
    try {
      rows = await _supabase
          .from('envelopes')
          // `envelope_id` es el identificador **seguro** de la fila (su PK):
          // permite borrar de forma inequívoca un sobre ilegible sin acusar a
          // ciegas (P0.1).
          .select('envelope_id, payload')
          .gt('expires_at', nowIso)
          .order('created_at', ascending: true)
          .limit(kFetchLimit);
    } on PostgrestException catch (e) {
      _diag('fetch PostgREST code=${e.code} ${e.message}');
      throw TransportUnavailable(
        'relay no disponible (fetch: ${e.code ?? '-'})',
      );
    } catch (e) {
      _diag('fetch error de red: $e');
      throw const TransportUnavailable('relay no disponible (fetch)');
    }

    final List<Envelope> envelopes = <Envelope>[];
    for (final Map<String, dynamic> row in rows) {
      final Object? rawId = row['envelope_id'];
      final Object? payload = row['payload'];

      // Sin identificador seguro no se puede borrar de forma inequívoca: la
      // fila se conserva (nunca se acusa a ciegas) y se sigue con el resto.
      if (rawId is! String) {
        _diag('fetch: fila sin envelope_id legible; se conserva (sin acuse)');
        continue;
      }
      // Payload no legible como bytea: no hay nada que decodificar y podría ser
      // un problema del cliente (no del sobre). Se conserva.
      if (payload is! String) {
        _diag('fetch: fila sin payload legible; se conserva (sin acuse)');
        continue;
      }

      final Uint8List bytes;
      try {
        bytes = _bytesFromPgBytea(payload);
      } on FormatException {
        _diag('fetch: payload no canónico; se conserva (sin acuse)');
        continue;
      }

      try {
        envelopes.add(_codec.decode(bytes));
      } on DomainError catch (error) {
        // Sobre ilegible. La decisión es explícita por lista blanca (P0.1/P0.2):
        //  - estructural y permanente → se acusa por el `envelope_id` de la fila
        //    (borrado inequívoco por PK);
        //  - cuarentena → se traslada la custodia al motor local y **solo si** la
        //    custodia es durable se acusa (opción B: sink inyectado);
        //  - el resto (ambiguo) se conserva: no se cambia un bucle por una
        //    pérdida de sobres.
        switch (envelopeAckDecisionFor(error)) {
          case EnvelopeAckDecision.ack:
            await _ackStructuralBadRow(rawId);
          case EnvelopeAckDecision.quarantine:
            final bool stored = await _quarantineRow(rawId, bytes, error);
            if (stored) {
              await _ackStructuralBadRow(rawId);
            } else {
              _diag(
                'fetch: sobre en cuarentena no custodiado '
                '(${error.runtimeType}); queda en el relay',
              );
            }
          case EnvelopeAckDecision.hold:
            _diag('fetch: sobre ilegible conservado (${error.runtimeType})');
        }
      } catch (error) {
        // Error inesperado al decodificar: nunca se acusa a ciegas.
        _diag(
          'fetch: error inesperado al decodificar (${error.runtimeType}); '
          'se conserva (sin acuse)',
        );
      }
    }
    return List<Envelope>.unmodifiable(envelopes);
  }

  /// Acusa una fila **estructuralmente inválida** usando su propio
  /// `envelope_id` (PK de la fila): el borrado es inequívoco, no puede alcanzar
  /// a ninguna otra fila. *Best-effort*: si falla, se reintenta en el próximo
  /// `fetch` (el sobre permanece custodiado hasta entonces).
  Future<void> _ackStructuralBadRow(String rawEnvelopeId) async {
    final Uint8List idBytes;
    try {
      idBytes = _bytesFromPgBytea(rawEnvelopeId);
    } on FormatException {
      _diag('fetch: envelope_id no canónico; no se puede acusar');
      return;
    }
    try {
      await ack(EnvelopeId(crockfordBase32Encode(idBytes)));
    } catch (e) {
      _diag('fetch: no se pudo acusar la fila ilegible (${e.runtimeType})');
    }
  }

  /// Sink de cuarentena (P0.2) para una fila ilegible de clase cuarentena.
  ///
  /// Devuelve `true` solo si el motor local confirmó la custodia durable; en ese
  /// caso el llamador puede acusar el relay. Ante cualquier duda (sin motor, id
  /// no canónico o fallo del motor) devuelve `false` → la fila se conserva.
  Future<bool> _quarantineRow(
    String rawEnvelopeId,
    Uint8List payload,
    Object error,
  ) async {
    final EnvelopeQuarantine? quarantine = _quarantine;
    if (quarantine == null) {
      return false;
    }
    final Uint8List idBytes;
    try {
      idBytes = _bytesFromPgBytea(rawEnvelopeId);
    } on FormatException {
      return false;
    }
    return quarantine.put(
      id: EnvelopeId(crockfordBase32Encode(idBytes)),
      payload: payload,
      reason: error.runtimeType.toString(),
    );
  }

  @override
  Future<void> ack(EnvelopeId envelopeId) async {
    if (!_running) {
      return;
    }
    final String bytea = _pgBytea(_idBytes(envelopeId.value));
    try {
      await _supabase.from('envelopes').delete().eq('envelope_id', bytea);
    } on PostgrestException catch (e) {
      throw TransportUnavailable('relay no disponible (ack: ${e.code ?? '-'})');
    } catch (_) {
      throw const TransportUnavailable('relay no disponible (ack)');
    }
    _emitted.remove(envelopeId.value);
  }

  @override
  Future<void> registerPushToken(String? token) async {
    if (!_running) {
      return;
    }
    try {
      if (token == null || token.isEmpty) {
        await _supabase.rpc<void>('relay_forget_push_token');
      } else {
        await _supabase.rpc<void>(
          'relay_register_push_token',
          params: <String, dynamic>{'p_token': token},
        );
      }
    } catch (e) {
      // Los avisos push son un extra: si el relay no los acepta, la mensajería
      // sigue funcionando igual (se recibirá al abrir la app).
      _diag('registro de token push falló: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // Polling (red de seguridad; 3.4 sin Realtime)
  // ---------------------------------------------------------------------------

  /// Un ciclo de polling: trae lo pendiente y emite solo lo nuevo. Los errores
  /// transitorios se ignoran (el siguiente ciclo reintenta); no se propaga nada
  /// al stream para no tumbar al consumidor.
  ///
  /// Devuelve el resultado para que [_tick] ajuste la cadencia (PE1).
  Future<_PollOutcome> _poll() async {
    if (!_running || _polling) {
      return _PollOutcome.skipped;
    }
    _polling = true;
    try {
      final List<Envelope> envelopes = await fetch();
      final Set<String> pendingIds = envelopes
          .map((Envelope e) => e.id.value)
          .toSet();
      // Poda: lo que ya no está pendiente (p. ej. acked) puede re-emitirse si
      // volviera a depositarse el mismo envelopeId.
      _emitted.removeWhere((String id) => !pendingIds.contains(id));

      bool hadNew = false;
      for (final Envelope envelope in envelopes) {
        if (!_emitted.add(envelope.id.value)) {
          continue;
        }
        hadNew = true;
        if (!_incoming.isClosed) {
          _incoming.add(envelope);
        }
        if (!_peers.isClosed) {
          _peers.add(envelope.senderHint);
        }
      }
      return hadNew ? _PollOutcome.newMail : _PollOutcome.none;
    } catch (e) {
      _diag('poll error: $e');
      // Silencio deliberado: error de red/timeout transitorio.
      return _PollOutcome.error;
    } finally {
      _polling = false;
    }
  }

  /// Un ciclo de polling seguido de la reprogramación del siguiente (PE1).
  ///
  /// Cadencia adaptativa:
  ///   * novedades → vuelve al intervalo base (ráfaga);
  ///   * sin novedades → se espacia hasta [kMaxIdlePollDelay] **solo** si el
  ///     poke de Realtime está activo (si no, se queda en el base para no subir
  ///     la latencia);
  ///   * error → backoff exponencial hasta [kMaxErrorBackoff].
  Future<void> _tick() async {
    final _PollOutcome outcome = await _poll();
    if (!_running) {
      return;
    }
    switch (outcome) {
      case _PollOutcome.skipped:
        break;
      case _PollOutcome.newMail:
        _nextDelay = _pollInterval;
        _idleStreak = 0;
      case _PollOutcome.none:
        _idleStreak = (_idleStreak + 1).clamp(0, 5);
        final Duration candidate = _pollInterval * (1 << _idleStreak);
        final Duration cap = _realtimeReady ? kMaxIdlePollDelay : _pollInterval;
        _nextDelay = candidate > cap ? cap : candidate;
      case _PollOutcome.error:
        _idleStreak = 0;
        final Duration candidate = _nextDelay * 2;
        _nextDelay =
            candidate > kMaxErrorBackoff ? kMaxErrorBackoff : candidate;
    }
    _scheduleNext();
  }

  void _scheduleNext() {
    _pollTimer?.cancel();
    if (!_running) {
      return;
    }
    _pollTimer = Timer(_nextDelay, () => unawaited(_tick()));
  }

  /// Camino rápido: un poke de Realtime dispara un ciclo inmediato y devuelve la
  /// cadencia al intervalo base (para que los siguientes mensajes no esperen).
  void _onPoke() {
    _diag('realtime poke → fetch');
    _nextDelay = _pollInterval;
    _idleStreak = 0;
    unawaited(_tick());
  }

  // ---------------------------------------------------------------------------
  // Realtime (Paso 3.5): aviso inmediato de nuevos sobres
  // ---------------------------------------------------------------------------

  /// Nombre del canal Realtime **compartido** por emisor y receptores. Es a la
  /// vez el tema de Broadcast, así que debe ser idéntico en todos los clientes.
  static const String kPokeChannelName = 'qbola-mail';

  /// Evento de Broadcast usado como "hay correo nuevo".
  static const String kPokeEvent = 'mail';

  /// Tope de sobres por `fetch` (PE1). Con `order by created_at asc` y el ACK
  /// que borra lo entregado, los ciclos siguientes traen el resto (converge).
  static const int kFetchLimit = 200;

  /// Intervalo máximo de polling cuando el poke de Realtime cubre el camino
  /// rápido (PE1): espacia los ciclos en reposo para ahorrar datos/batería.
  ///
  /// Con el canal Realtime sano la entrega es inmediata (poke) y este ciclo es
  /// solo la **red de seguridad** (eventos perdidos/reconexión), así que puede
  /// ser lento sin afectar la latencia de mensajes.
  static const Duration kMaxIdlePollDelay = Duration(seconds: 60);

  /// Backoff máximo ante errores transitorios del relay (PE1).
  static const Duration kMaxErrorBackoff = Duration(seconds: 60);

  /// Abre el canal Realtime y registra el disparador de [_poll].
  ///
  /// Usa **Broadcast** (mecanismo efectivo hoy): cualquier cliente que deposite
  /// publica [kPokeEvent]; los demás (y él mismo) hacen `fetch()`. El payload va
  /// vacío: no transporta contenido ni identidad, y `fetch()` + RLS deciden qué
  /// se entrega de verdad.
  ///
  /// No se usa `postgres_changes`: en este proyecto el CDC consume el WAL pero
  /// **no entrega** los eventos al cliente (evidencia y reproductor en
  /// `docs/p2-2-paso3-supabase.md` §15), y su binding añadía inestabilidad al
  /// canal.
  void _subscribeRealtime() {
    final RealtimeChannel channel = _supabase.channel(kPokeChannelName);
    channel.onBroadcast(
      event: kPokeEvent,
      callback: (Map<String, dynamic> _) => _onPoke(),
    );
    channel.subscribe((RealtimeSubscribeStatus status, Object? error) {
      _realtimeReady = status == RealtimeSubscribeStatus.subscribed;
      _diag('realtime $status${error == null ? '' : ' ($error)'}');
    });
    _channel = channel;
  }

  /// Publica el poke de "correo nuevo" tras un depósito aceptado.
  ///
  /// Es **best-effort**: si el canal no está listo o el envío falla, no pasa
  /// nada (el polling de seguridad cubre la recepción). Nunca lleva datos.
  Future<void> _publishPoke() async {
    final RealtimeChannel? channel = _channel;
    if (channel == null) {
      return;
    }
    try {
      await channel.sendBroadcastMessage(
        event: kPokeEvent,
        payload: <String, dynamic>{},
      );
    } catch (e) {
      _diag('poke no enviado: $e');
    }
  }

  /// Cierra el canal Realtime si estaba abierto. Silencioso ante fallos: el
  /// polling sigue cubriendo la recepción.
  Future<void> _unsubscribeRealtime() async {
    final RealtimeChannel? channel = _channel;
    _channel = null;
    _realtimeReady = false;
    if (channel == null) {
      return;
    }
    try {
      await _supabase.removeChannel(channel);
    } catch (e) {
      _diag('realtime unsubscribe error: $e');
    }
  }

  // ---------------------------------------------------------------------------
  // Sesión anónima (T4/T5) y alta de dispositivo
  // ---------------------------------------------------------------------------

  Future<({String uid, String accessToken, String sessionJson})> _ensureSession(
    String? storedJson,
  ) async {
    if (storedJson != null) {
      try {
        final AuthResponse recovered = await _supabase.auth.recoverSession(
          storedJson,
        );
        final Session? session = recovered.session;
        if (session != null) {
          return (
            uid: session.user.id,
            accessToken: session.accessToken,
            sessionJson: jsonEncode(session.toJson()),
          );
        }
      } on AuthException {
        // Sesión inválida/expirada: se descarta y se crea una nueva.
        await _stateStore.deleteMasterKey();
      } catch (_) {
        throw const TransportUnavailable(
          'relay no disponible al recuperar la sesión',
        );
      }
    }

    final AuthResponse res = await _supabase.auth.signInAnonymously();
    final Session? session = res.session;
    if (session == null) {
      throw const TransportUnavailable(
        'no se pudo iniciar sesión anónima en el relay',
      );
    }
    return (
      uid: session.user.id,
      accessToken: session.accessToken,
      sessionJson: jsonEncode(session.toJson()),
    );
  }

  /// ¿El servidor conserva el alta de [deviceId] para la sesión actual?
  ///
  /// Es la comprobación **barata** que evita repetir challenge+commit en cada
  /// arranque. La RLS `devices_select_own` deja leer solo la fila propia
  /// (`auth_user_id = auth.uid()`), así que una respuesta vacía significa «hay
  /// que volver a enrolar» (p. ej. si se reinició la base del relay). Ante
  /// cualquier error devuelve `false`: se enrola de nuevo (camino seguro).
  Future<bool> _deviceRegistered(String deviceId) async {
    try {
      final List<Map<String, dynamic>> rows = await _supabase
          .from('devices')
          .select('device_id')
          .eq('device_id', deviceId)
          .limit(1);
      return rows.isNotEmpty;
    } catch (e) {
      _diag('verificación de alta falló (se re-enrolará): $e');
      return false;
    }
  }

  /// Alta/autenticación del dispositivo (T4): challenge en la Edge Function →
  /// firma Ed25519 del mensaje canónico → `relay_register_commit`.
  Future<void> _enroll({required String deviceId, required String uid}) async {
    final FunctionResponse challenge;
    try {
      challenge = await _supabase.functions.invoke(
        'relay-register-challenge',
        body: <String, dynamic>{
          'deviceId': deviceId,
          'signingPubkey': _hex(_signingKey.bytes),
        },
      );
    } on FunctionsFetchException {
      throw const TransportUnavailable('relay no disponible (challenge)');
    } on FunctionsHttpException catch (e) {
      throw IntegrityFailure('challenge rechazado (${e.status})');
    }

    final Object? data = challenge.data;
    if (data is! Map) {
      throw const IntegrityFailure('respuesta de challenge inválida');
    }
    final Object? challengeId = data['challengeId'];
    final Object? nonceHex = data['nonce'];
    if (challengeId is! String || nonceHex is! String) {
      throw const IntegrityFailure('respuesta de challenge incompleta');
    }

    final Uint8List message = _enrollmentMessage(
      nonce: _bytesFromHex(nonceHex),
      deviceId: deviceId,
      uid: uid,
    );
    final Uint8List signature = _crypto.sign(
      message: message,
      secretKey: _signingSecretKey(),
    );

    final dynamic result;
    try {
      result = await _supabase.rpc<dynamic>(
        'relay_register_commit',
        params: <String, dynamic>{
          'p_challenge_id': challengeId,
          'p_signature': _pgBytea(signature),
        },
      );
    } on PostgrestException catch (e) {
      throw TransportUnavailable(
        'relay no disponible (commit: ${e.code ?? '-'})',
      );
    }

    final Object? status = (result is Map) ? result['status'] : null;
    _diag('commit status=$status');
    switch (status) {
      case 'registered':
      case 'already_registered':
      case 'session_already_registered':
        return;
      case 'signature_invalid':
      case 'session_mismatch':
      case 'device_key_conflict':
        throw IntegrityFailure('enrolamiento rechazado: $status');
      default:
        throw TransportUnavailable('enrolamiento rechazado: $status');
    }
  }

  /// Mensaje canónico de T4 (idéntico al de la RPC `relay_register_commit`):
  /// `"qbl1-relay-reg|v1|" ‖ nonce ‖ "|" ‖ deviceId ‖ "|" ‖ auth.uid()`.
  Uint8List _enrollmentMessage({
    required Uint8List nonce,
    required String deviceId,
    required String uid,
  }) => Uint8List.fromList(<int>[
    ...utf8.encode('qbl1-relay-reg|v1|'),
    ...nonce,
    ...utf8.encode('|'),
    ...utf8.encode(deviceId),
    ...utf8.encode('|'),
    ...utf8.encode(uid),
  ]);

  // ---------------------------------------------------------------------------
  // Estado persistente (KeyStore con alias propio)
  // ---------------------------------------------------------------------------

  Future<_RelayState?> _loadState() async {
    final Uint8List? bytes = await _stateStore.loadMasterKey();
    if (bytes == null || bytes.isEmpty) {
      return null;
    }
    try {
      final Object? decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is! Map) {
        return null;
      }
      final Object? sessionJson = decoded['session'];
      final Object? deviceId = decoded['deviceId'];
      final Object? enrolledKey = decoded['enrolledKey'];
      return _RelayState(
        sessionJson: sessionJson is String ? sessionJson : null,
        deviceId: deviceId is String ? deviceId : null,
        enrolledKey: enrolledKey is String ? enrolledKey : null,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> _saveState(_RelayState state) async {
    final Uint8List bytes = Uint8List.fromList(
      utf8.encode(
        jsonEncode(<String, dynamic>{
          'session': state.sessionJson,
          'deviceId': state.deviceId,
          'enrolledKey': state.enrolledKey,
        }),
      ),
    );
    await _stateStore.storeMasterKey(bytes);
  }

  // ---------------------------------------------------------------------------
  // Utilidades binarias (sin criptografía: solo formato)
  // ---------------------------------------------------------------------------

  static Uint8List _idBytes(String crockford) =>
      crockfordBase32Decode(crockford, expectedBytes: kEnvelopeIdBytes);

  static String _hex(List<int> bytes) =>
      bytes.map((int b) => b.toRadixString(16).padLeft(2, '0')).join();

  static Uint8List _bytesFromHex(String hex) {
    if (hex.length.isOdd) {
      throw const FormatException('hex de longitud impar');
    }
    final Uint8List out = Uint8List(hex.length ~/ 2);
    for (int i = 0; i < out.length; i++) {
      out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }

  /// PostgREST representa `bytea` como `\x` + hex.
  static String _pgBytea(List<int> bytes) => '\\x${_hex(bytes)}';

  static Uint8List _bytesFromPgBytea(String value) {
    final String hex = value.startsWith(r'\x') ? value.substring(2) : value;
    return _bytesFromHex(hex);
  }
}

/// Estado persistente del relay: sesión anónima + `deviceId`.
final class _RelayState {
  const _RelayState({this.sessionJson, this.deviceId, this.enrolledKey});

  final String? sessionJson;
  final String? deviceId;

  /// Clave del último alta (T4) **confirmada** por el servidor:
  /// `v1|deviceId|signingPubkeyHex|uid`.
  ///
  /// Si coincide con la actual, el arranque no repite challenge+commit (medido:
  /// ~2,3 s) sino que solo **verifica** que la fila sigue en `devices`.
  final String? enrolledKey;
}

/// Resultado de un ciclo de polling (PE1), usado para ajustar la cadencia.
enum _PollOutcome {
  /// Ya había un ciclo en curso; no se toca la cadencia.
  skipped,

  /// Ciclo correcto sin novedades.
  none,

  /// Llegaron sobres nuevos (ráfaga: volver al intervalo base).
  newMail,

  /// Fallo transitorio del relay (backoff exponencial).
  error,
}

/// Diagnóstico del relay, **solo en debug**: los `assert` se eliminan en
/// release, así que no hay trazas ni datos en producción.
void _diag(String message) {
  assert(() {
    debugPrint('[QBOLA-RELAY] $message');
    return true;
  }());
}

// -----------------------------------------------------------------------------
// Configuración y construcción del cliente Supabase
// -----------------------------------------------------------------------------

/// Proyecto Supabase del relay de Qbolá (dev). La `anon key` es **pública por
/// diseño** (ya figura en `tool/relay_t4_smoke_test.mjs`); permite apuntar a
/// otro proyecto con `--dart-define=QBOLA_SUPABASE_URL=...` /
/// `--dart-define=QBOLA_SUPABASE_ANON_KEY=...`.
const String kQbolaSupabaseUrl = String.fromEnvironment(
  'QBOLA_SUPABASE_URL',
  defaultValue: 'https://fuwxnprnfwhwkewbffov.supabase.co',
);

/// `anon key` del proyecto anterior.
const String kQbolaSupabaseAnonKey = String.fromEnvironment(
  'QBOLA_SUPABASE_ANON_KEY',
  defaultValue:
      'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImZ1d3hucHJuZndod2tld2JmZm92Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3OTEyMzU4OTEsImV4cCI6MjEwNjgxMTg5MX0.bntoLDsG6xlpdBk99Azg43E4c1M-eteQBrIdd9UGs0w',
);

/// Timeout por petición PostgREST (evita cuelgues de red indefinidos).
const Duration kRelayRequestTimeout = Duration(seconds: 20);

/// Tiempo que se mantiene **viva** una conexión ociosa con el relay.
///
/// `dart:io` cierra por defecto una conexión ociosa a los **15 s**. Como los
/// ciclos del relay (sondeo de seguridad, presencia en reposo) van cada 30-60 s,
/// con el valor por defecto **cada petición** abría una conexión nueva y pagaba
/// un **handshake TLS completo** (varios KB de certificados): el mayor gasto de
/// datos en reposo. Mantenerla unos minutos la reutiliza y elimina ese coste.
const Duration kRelayKeepAlive = Duration(minutes: 3);

/// Cliente HTTP con **keep-alive largo** para el relay y el sondeo de latencia.
///
/// Se comparte con [NetworkMonitor] para que la petición de latencia reutilice
/// la misma conexión TLS a Supabase (mismo origen) en lugar de abrir otra.
http.Client buildKeepAliveClient({Duration idleTimeout = kRelayKeepAlive}) =>
    IOClient(HttpClient()..idleTimeout = idleTimeout);

/// Construye el [SupabaseClient] del relay con las opciones correctas.
///
/// Nota: `supabase` (Dart puro) **no** persiste la sesión; el
/// [SupabaseRelayClient] la custodia en el [KeyStore]. `autoRefreshToken` deja
/// el JWT fresco mientras la app vive.
SupabaseClient buildSupabaseRelayClient({
  String url = kQbolaSupabaseUrl,
  String anonKey = kQbolaSupabaseAnonKey,
  Duration requestTimeout = kRelayRequestTimeout,
  bool autoRefreshToken = true,
  http.Client? httpClient,
}) => SupabaseClient(
  url,
  anonKey,
  postgrestOptions: PostgrestClientOptions(requestTimeout: requestTimeout),
  authOptions: AuthClientOptions(autoRefreshToken: autoRefreshToken),
  // Keep-alive largo: reutiliza la conexión TLS entre peticiones espaciadas
  // (sondeo de seguridad, presencia) en lugar de renegociar cada vez.
  httpClient: httpClient ?? buildKeepAliveClient(),
);
