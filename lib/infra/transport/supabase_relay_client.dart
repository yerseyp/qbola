// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/core/codec/base32.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/contracts/key_store.dart';
import 'package:qbola/domain/contracts/relay_client.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/envelope_constants.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/value_types.dart';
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
  }) : _supabase = supabase,
       _crypto = crypto,
       _codec = codec,
       _stateStore = stateStore,
       _signingKey = signingKey,
       _signingSecretKey = signingSecretKey,
       _clock = clock,
       _pollInterval = pollInterval,
       _maxEnvelopeSizeBytes = maxEnvelopeSizeBytes,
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

  /// Canal Realtime de `envelopes` (Paso 3.5). `null` mientras no está arrancado.
  RealtimeChannel? _channel;
  bool _running = false;
  bool _polling = false;

  /// `deviceId` de esta instalación (Crockford Base32, 16 B). Disponible tras
  /// [start].
  String? _deviceId;

  @override
  Stream<Envelope> get incoming => _incoming.stream;

  @override
  Stream<EnvelopeHint> get peers => _peers.stream;

  /// `deviceId` de esta instalación, o `null` antes de [start]. Útil para
  /// diagnóstico; no es una dirección de mensaje (§1).
  String? get deviceId => _deviceId;

  @override
  Future<void> start() async {
    if (_running) {
      return;
    }
    final _RelayState? state = await _loadState();

    // 1) Sesión anónima (auth.uid). Si la guardada no se puede recuperar, se
    //    descarta y se crea una nueva; el buzón es el mismo (deriva de la
    //    identidad), así que no se pierde la recepción.
    final ({String uid, String accessToken, String sessionJson}) session =
        await _ensureSession(state?.sessionJson);

    // 2) deviceId estable por instalación (per-device, nunca de la identidad).
    final String deviceId = state?.deviceId ??
        crockfordBase32Encode(_crypto.secureRandomBytes(kEnvelopeIdBytes));
    _deviceId = deviceId;

    // 3) Alta/autenticación del dispositivo (T4).
    await _enroll(deviceId: deviceId, uid: session.uid);

    // 4) Persistir estado.
    await _saveState(
      _RelayState(sessionJson: session.sessionJson, deviceId: deviceId),
    );

    _running = true;

    // 5) Polling de seguridad (red de eventos perdidos / reconexión). Arranca
    //    ANTES de Realtime: es la ruta probada y no depende del websocket.
    _pollTimer = Timer.periodic(_pollInterval, (Timer _) => unawaited(_poll()));

    // 6) Realtime (Paso 3.5): aviso inmediato. Es **aditivo**: si el websocket
    //    o el alta del token fallan, se sigue funcionando con el polling.
    if (_useRealtime) {
      try {
        // El JWT anónimo debe estar fijado en el cliente Realtime para que el
        // servidor aplique RLS al emitir los cambios.
        await _supabase.realtime.setAuth(session.accessToken);
        _subscribeRealtime();
      } catch (e) {
        _diag('realtime no disponible (se usa polling): $e');
      }
    }

    _diag('arrancado uid=${session.uid} deviceId=$deviceId');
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
          .select('payload')
          .gt('expires_at', nowIso)
          .order('created_at', ascending: true);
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
      final Object? payload = row['payload'];
      if (payload is! String) {
        continue;
      }
      try {
        envelopes.add(_codec.decode(_bytesFromPgBytea(payload)));
      } on DomainError {
        // Fila ilegible/corrupta: se descarta, no rompe el resto del buzón.
        continue;
      } on FormatException {
        continue;
      }
    }
    return List<Envelope>.unmodifiable(envelopes);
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

  // ---------------------------------------------------------------------------
  // Polling (red de seguridad; 3.4 sin Realtime)
  // ---------------------------------------------------------------------------

  /// Un ciclo de polling: trae lo pendiente y emite solo lo nuevo. Los errores
  /// transitorios se ignoran (el siguiente ciclo reintenta); no se propaga nada
  /// al stream para no tumbar al consumidor.
  Future<void> _poll() async {
    if (!_running || _polling) {
      return;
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

      for (final Envelope envelope in envelopes) {
        if (!_emitted.add(envelope.id.value)) {
          continue;
        }
        if (!_incoming.isClosed) {
          _incoming.add(envelope);
        }
        if (!_peers.isClosed) {
          _peers.add(envelope.senderHint);
        }
      }
    } catch (e) {
      _diag('poll error: $e');
      // Silencio deliberado: error de red/timeout transitorio.
    } finally {
      _polling = false;
    }
  }

  // ---------------------------------------------------------------------------
  // Realtime (Paso 3.5): aviso inmediato de nuevos sobres
  // ---------------------------------------------------------------------------

  /// Nombre del canal Realtime **compartido** por emisor y receptores. Es a la
  /// vez el tema de Broadcast, así que debe ser idéntico en todos los clientes.
  static const String kPokeChannelName = 'qbola-mail';

  /// Evento de Broadcast usado como "hay correo nuevo".
  static const String kPokeEvent = 'mail';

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
      callback: (Map<String, dynamic> _) {
        _diag('realtime poke → fetch');
        unawaited(_poll());
      },
    );
    channel.subscribe((RealtimeSubscribeStatus status, Object? error) {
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
        final AuthResponse recovered =
            await _supabase.auth.recoverSession(storedJson);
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
      return _RelayState(
        sessionJson: sessionJson is String ? sessionJson : null,
        deviceId: deviceId is String ? deviceId : null,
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
  const _RelayState({this.sessionJson, this.deviceId});

  final String? sessionJson;
  final String? deviceId;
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
}) => SupabaseClient(
  url,
  anonKey,
  postgrestOptions: PostgrestClientOptions(requestTimeout: requestTimeout),
  authOptions: AuthClientOptions(autoRefreshToken: autoRefreshToken),
);
