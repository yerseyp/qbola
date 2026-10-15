// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/core/logging/startup_trace.dart';
import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/models/call_signal.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/identity.dart';
import 'package:qbola/infra/call/call_signal_sealer.dart';
import 'package:qbola/infra/call/keyed_task_queue.dart';
import 'package:qbola/infra/codec/envelope_service.dart';
import 'package:supabase/supabase.dart';

/// Contexto KDF de la clave de señalización de llamada (8 bytes exactos).
const String kCallKdfContext = 'qbl-cal1';

/// Evento de Broadcast que transporta una señal de llamada.
const String kCallSignalEvent = 'sig';

/// Señal entrante ya **verificada y descifrada**.
typedef IncomingCallSignal = ({Contact from, CallSignal signal});

/// Señalización de llamadas cifrada por **Broadcast dedicado** (Fase 7.1 · C1).
///
/// Se abre un canal Realtime por conversación
/// (`qbola-call-<conversationId>`), de modo que ambos pares calculan el mismo
/// nombre sin coordinación previa. El payload del Broadcast va **sellado**
/// (X25519 → XChaCha20-Poly1305) y **firmado** (Ed25519) con la identidad, con
/// **AAD v2** (ata la señal a la conversación, al `callId`, a `seq`, al
/// `timestamp` y a las identidades del emisor y del receptor).
///
/// El servidor no ve el SDP/ICE ni sus IPs; un tercero no puede suplantar al
/// emisor. Un **guard anti-replay** descarta `seq` repetidos, señales fuera de
/// la ventana temporal y señales de llamadas ya terminadas.
///
/// Es efímero por diseño: si un par se reconecta a mitad de negociación, la
/// señal se pierde y la llamada falla (reintentar es volver a llamar).
final class CallSignaling {
  CallSignaling({
    required SupabaseClient supabase,
    required CryptoProvider crypto,
    required EnvelopeService envelopes,
    required Identity localIdentity,
    required List<Contact> Function() contacts,
    required Uint8List Function() signingSecretKey,
    required Uint8List Function() exchangeSecretKey,
    Clock clock = const SystemClock(),
  }) : _supabase = supabase,
       _crypto = crypto,
       _envelopes = envelopes,
       _localIdentity = localIdentity,
       _contacts = contacts,
       _signingSecretKey = signingSecretKey,
       _exchangeSecretKey = exchangeSecretKey,
       _clock = clock,
       _sealer = CallSignalSealer(crypto: crypto);

  final SupabaseClient _supabase;
  final CryptoProvider _crypto;
  final EnvelopeService _envelopes;
  final Identity _localIdentity;
  final List<Contact> Function() _contacts;
  final Uint8List Function() _signingSecretKey;
  final Uint8List Function() _exchangeSecretKey;
  final Clock _clock;
  final CallSignalSealer _sealer;

  /// Clave pública de firma **local** (bytes), para el desempate de llamadas
  /// cruzadas (*glare*, C17). Es material público de la propia identidad.
  Uint8List get localSigningKeyBytes => _localIdentity.signingKey.bytes;

  /// Guard anti-replay (C1): `seq`/`timestamp`/llamada terminada.
  final CallReplayGuard _guard = CallReplayGuard();

  /// Contador `seq` saliente por `callId` (monótono, empieza en 1).
  final Map<String, int> _outgoingSeq = <String, int>{};

  /// Cola de envío **por `callId`** (C4): serializa las señales de una llamada
  /// para que el orden de envío coincida con el de `seq`, aunque los ICE se
  /// generen en callbacks concurrentes.
  final KeyedTaskQueue _sendQueue = KeyedTaskQueue(
    onError: (Object error) => _diag('señal no enviada: $error'),
  );

  final StreamController<IncomingCallSignal> _incoming =
      StreamController<IncomingCallSignal>.broadcast();

  /// Canales abiertos, por `conversationId` de la cadena (Crockford).
  final Map<String, RealtimeChannel> _channels = <String, RealtimeChannel>{};

  /// Conversaciones cuya suscripción está en curso (evita duplicar el canal si
  /// `refreshContacts` se invoca en paralelo). Bug C18.
  final Set<String> _subscribing = <String>{};

  bool _running = false;

  /// Señales entrantes verificadas y descifradas.
  Stream<IncomingCallSignal> get incoming => _incoming.stream;

  /// Abre los canales de llamada de todos los contactos.
  Future<void> start() async {
    if (_running) {
      return;
    }
    _running = true;
    // PE1: en **paralelo** (antes era secuencial: N × espera de suscripción).
    // Así la señalización queda lista antes y las llamadas no esperan.
    await StartupTrace.measure(
      'llamadas: canales listos',
      () => Future.wait(_contacts().map(_subscribe)),
    );
  }

  /// Re-suscribe a los contactos que falten (p. ej. tras agregar uno nuevo).
  Future<void> refreshContacts() async {
    if (!_running) {
      return;
    }
    for (final Contact contact in _contacts()) {
      final String key = _conversationId(contact).value;
      if (!_channels.containsKey(key)) {
        await _subscribe(contact);
      }
    }
  }

  /// Publica [signal] al canal del [contact] (sobre v2 con AAD v2).
  ///
  /// El `seq` se asigna **de forma síncrona** al invocar y el envío se
  /// **serializa por `callId`** (C4): así el orden de las señales en el canal
  /// coincide con el de `seq`, aunque los ICE se generen en callbacks
  /// concurrentes (la oferta, con `seq` menor, no puede adelantarse ni quedar
  /// atrás respecto a ICEs con `seq` mayor).
  Future<void> send(Contact contact, CallSignal signal) async {
    final ConversationId conversation = _conversationId(contact);
    RealtimeChannel? channel = _channels[conversation.value];
    if (channel == null) {
      // PE1: asegurar el canal **bajo demanda**. Antes, una llamada justo tras
      // arrancar (o al volver del segundo plano) podía caer porque el canal
      // todavía no estaba abierto.
      await _subscribe(contact);
      channel = _channels[conversation.value];
    }
    if (channel == null) {
      _diag(
        'sin canal de llamada para tipo=${signal.type.name} '
        'call=${_shortId(signal.callId)}: señal NO enviada '
        '(no se pudo suscribir)',
      );
      return;
    }
    final RealtimeChannel ready = channel;
    final int seq = (_outgoingSeq[signal.callId] ?? 0) + 1;
    _outgoingSeq[signal.callId] = seq;
    final int timestampMs = _clock.now().toUtc().millisecondsSinceEpoch;
    return _sendQueue.add(
      signal.callId,
      () => _transmit(contact, signal, conversation, ready, seq, timestampMs),
    );
  }

  /// Sella y publica una señal ya numerada. Los errores los reporta la cola.
  Future<void> _transmit(
    Contact contact,
    CallSignal signal,
    ConversationId conversation,
    RealtimeChannel channel,
    int seq,
    int timestampMs,
  ) async {
    final Map<String, dynamic> payload = _sealer.seal(
      signal: signal,
      conversationId: conversation.value,
      senderHint: _envelopes.hintFor(_localIdentity.signingKey).value,
      seq: seq,
      timestampMs: timestampMs,
      sharedKey: _sharedKey(contact),
      senderIdentity: _localIdentity.signingKey,
      receiverIdentity: contact.signingKey,
      signingSecretKey: _signingSecretKey(),
    );
    if (signal.type != CallSignalType.ice) {
      _diag(
        'enviando tipo=${signal.type.name} seq=$seq '
        'call=${_shortId(signal.callId)}',
      );
    }
    await channel.sendBroadcastMessage(
      event: kCallSignalEvent,
      payload: payload,
    );
    if (signal.type != CallSignalType.ice) {
      _diag(
        'señal enviada tipo=${signal.type.name} seq=$seq '
        'call=${_shortId(signal.callId)}',
      );
    }
    _markTerminatedIfClosing(signal, conversation);
  }

  /// Cierra los canales y libera recursos.
  Future<void> dispose() async {
    _running = false;
    _guard.reset();
    _outgoingSeq.clear();
    _sendQueue.clear();
    for (final RealtimeChannel channel in _channels.values) {
      try {
        await _supabase.removeChannel(channel);
      } catch (_) {
        // Best-effort: un canal que no se puede cerrar no debe romper nada.
      }
    }
    _channels.clear();
    await _incoming.close();
  }

  // ---------------------------------------------------------------------------

  /// Token de la sesión de relay, esperando (con tope) a que exista.
  ///
  /// El relay crea la sesión anónima al arrancar; `CallSignaling` puede llegar
  /// antes. Un canal unido sin token no recibe Broadcasts, así que se espera un
  /// poco (hasta ~5 s) en lugar de unir sin autorizar. Si no hay sesión
  /// (offline), devuelve `null` y se une igualmente (se reintentará al enviar).
  ///
  /// Sondeo fino (50 ms): solo se mira un valor **en memoria**, y así el canal
  /// se une en cuanto la sesión existe (con 250 ms se perdían hasta 200 ms).
  Future<String?> _authToken() async {
    String? token = _supabase.auth.currentSession?.accessToken;
    if (token != null) {
      return token;
    }
    final Stopwatch wait = Stopwatch()..start();
    for (int i = 0; i < 100 && token == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      token = _supabase.auth.currentSession?.accessToken;
    }
    StartupTrace.mark(
      'llamadas·token: ${wait.elapsedMilliseconds} ms'
      '${token == null ? ' (SIN sesión)' : ''}',
    );
    return token;
  }

  Future<void> _subscribe(Contact contact) async {
    final ConversationId conversation = _conversationId(contact);
    final String key = conversation.value;
    if (_channels.containsKey(key) || _subscribing.contains(key)) {
      return;
    }
    _subscribing.add(key);
    try {
      // El canal debe unirse **autenticado**: `CallSignaling` puede arrancar
      // antes que el relay (que es quien fija el token de Realtime). Un canal
      // unido sin token queda sin autorizar y **no entrega los Broadcasts** de
      // señalización (el otro teléfono suena, pero nada vuelve). Se espera a la
      // sesión y se fija el token antes de unir.
      final String? token = await _authToken();
      if (token != null) {
        try {
          await _supabase.realtime.setAuth(token);
        } catch (error) {
          _diag('realtime setAuth falló: $error');
        }
      }
      final RealtimeChannel channel = _supabase.channel('qbola-call-$key');
      channel.onBroadcast(
        event: kCallSignalEvent,
        callback: (Map<String, dynamic> data) =>
            _onBroadcast(contact, conversation, data),
      );
      _channels[key] = channel;
      // `subscribe` no devuelve un Future: se espera al estado `subscribed`
      // para no perder la primera señal (offer/ring) si se envía justo al abrir.
      final Completer<void> ready = Completer<void>();
      channel.subscribe((RealtimeSubscribeStatus status, Object? error) {
        // Diagnóstico: un fallo aquí explica que las llamadas "no conecten".
        _diag('canal de llamada $status${error == null ? '' : ' ($error)'}');
        if (!ready.isCompleted) {
          ready.complete();
        }
      });
      await ready.future.timeout(
        const Duration(seconds: 5),
        onTimeout: () {},
      );
      _diag('canal de llamada abierto ($key)');
    } finally {
      _subscribing.remove(key);
    }
  }

  /// Verifica, descifra y valida la señal (AAD v2 + binding + anti-replay).
  void _onBroadcast(
    Contact peer,
    ConversationId conversation,
    Map<String, dynamic> data,
  ) {
    try {
      final OpenedCallSignal opened = _sealer.open(
        payload: data,
        conversationId: conversation.value,
        sharedKey: _sharedKey(peer),
        senderIdentity: peer.signingKey,
        receiverIdentity: _localIdentity.signingKey,
      );

      // El hint declarado debe corresponder a la identidad del contacto.
      final Object? hint = data['f'];
      if (hint is! String ||
          hint != _envelopes.hintFor(peer.signingKey).value) {
        _diag('hint de emisor no coincide: descartada');
        return;
      }

      final CallReplayResult replay = _guard.check(
        conversationId: conversation.value,
        callId: opened.signal.callId,
        senderHint: hint,
        seq: opened.seq,
        timestampMs: opened.timestampMs,
        now: _clock.now(),
      );
      if (replay != CallReplayResult.accept) {
        _diag(
          'señal rechazada por anti-replay (${replay.name}) '
          'tipo=${opened.signal.type.name} seq=${opened.seq} '
          'call=${_shortId(opened.signal.callId)}',
        );
        return;
      }

      _markTerminatedIfClosing(opened.signal, conversation);

      if (opened.signal.type != CallSignalType.ice) {
        _diag(
          'señal aceptada tipo=${opened.signal.type.name} seq=${opened.seq} '
          'call=${_shortId(opened.signal.callId)}',
        );
      }

      if (!_incoming.isClosed) {
        _incoming.add((from: peer, signal: opened.signal));
      }
    } catch (error) {
      // Señal malformada, de un tercero o con binding inválido: se ignora.
      _diag('señal descartada: $error');
    }
  }

  /// Marca la llamada como terminada cuando la señal cierra la sesión.
  void _markTerminatedIfClosing(CallSignal signal, ConversationId conversation) {
    if (signal.type == CallSignalType.hangup ||
        signal.type == CallSignalType.busy) {
      _guard.terminate(conversationId: conversation.value, callId: signal.callId);
      // La llamada cerró: su cola de envío ya no hace falta.
      _sendQueue.remove(signal.callId);
    }
  }

  /// Clave de cifrado de la conversación con [peer] (la misma en ambos lados).
  Uint8List _sharedKey(Contact peer) {
    final Uint8List shared = _crypto.x25519SharedSecret(
      secretKey: _exchangeSecretKey(),
      publicKey: peer.exchangeKey,
    );
    return _crypto.deriveSubKey(
      masterKey: shared,
      context: kCallKdfContext,
      subKeyId: 1,
      length: 32,
    );
  }

  ConversationId _conversationId(Contact contact) =>
      _envelopes.deriveConversationId(_localIdentity.signingKey, contact.signingKey);
}

/// Diagnóstico de llamadas, **solo en debug**.
void _diag(String message) {
  assert(() {
    debugPrint('[QBOLA-CALL] $message');
    return true;
  }());
}

/// Identificador corto para logs (no hace falta el valor completo).
String _shortId(String id) => id.length <= 8 ? id : id.substring(0, 8);
