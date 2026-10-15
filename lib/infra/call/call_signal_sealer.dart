// Núcleo de seguridad de la señalización de llamadas (C1).
//
// Aísla la parte **testable sin Supabase ni WebRTC**: construcción del AAD v2,
// sellado/apertura del sobre de señal, extracción del fingerprint DTLS y el
// guard anti-replay. `CallSignaling` solo aporta el transporte (Broadcast).
//
// El parámetro de inyección es público (`crypto`) y el campo privado; el lint
// `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals

import 'dart:convert';
import 'dart:typed_data';

import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/models/call_signal.dart';
import 'package:qbola/domain/models/value_types.dart';

/// Versión del sobre de señal de llamada con **AAD v2** (C1).
const int kCallSignalVersionV2 = 2;

/// Prefijo de dominio del AAD v2 (incluye la versión).
const String kCallAadPrefixV2 = 'qbl1-call|v2|';

/// Ventana temporal por defecto: una señal con `timestamp` fuera de este margen
/// respecto al reloj local se rechaza (anti-replay).
const Duration kCallSignalMaxAge = Duration(seconds: 120);

/// Ancho de la **ventana anti-replay** (bits) por `(conversación, callId,
/// emisor)`: cuántas `seq` recientes se recuerdan para aceptar reordenaciones
/// del transporte sin aceptar duplicados ni señales antiguas (§4.4).
const int kCallReplayWindow = 64;

/// Máximo de llamadas cuyo estado anti-replay se conserva. Al superarlo se
/// evacúa la llamada usada más antiguamente (LRU), acotando la memoria (§4.4).
const int kCallReplayMaxCalls = 32;

/// Hook **solo para C4 (debug)**: si se compila con
/// `--dart-define=QBOLA_CALL_TAMPER_FP=true`, el `fp` **declarado** se corrompe
/// (sin tocar el SDP real) para demostrar **en dispositivo** que el receptor
/// rechaza el binding DTLS. En builds normales es `false` y no tiene efecto.
const bool kTamperCallFingerprint = bool.fromEnvironment('QBOLA_CALL_TAMPER_FP');

/// Señal de llamada ya **verificada, descifrada y validada**.
typedef OpenedCallSignal = ({
  CallSignal signal,
  int seq,
  int timestampMs,
  String? fingerprint,
});

/// Señal rechazada por el núcleo de seguridad (firma, binding, formato...).
///
/// El `reason` es para diagnóstico local; **no** se difunde.
final class CallSignalRejected implements Exception {
  const CallSignalRejected(this.reason);

  final String reason;

  @override
  String toString() => 'CallSignalRejected($reason)';
}

/// Sellado y apertura del sobre de señal de llamada con **AAD v2**.
///
/// El AAD ata la señal a la sesión concreta:
/// ```
/// AAD = "qbl1-call|v2|" ‖ conversationId ‖ callId ‖ seq ‖ timestamp
///       ‖ senderIdentity ‖ receiverIdentity
/// ```
/// con `senderIdentity`/`receiverIdentity` = claves **Ed25519** (32 B) del
/// emisor y del receptor. Además, el fingerprint DTLS del SDP queda **dentro
/// del ciphertext firmado** y se comprueba contra el SDP al abrir (binding).
final class CallSignalSealer {
  const CallSignalSealer({required CryptoProvider crypto}) : _crypto = crypto;

  final CryptoProvider _crypto;

  /// Extrae el fingerprint DTLS (`a=fingerprint:...`) del SDP; `null` si falta.
  static String? extractDtlsFingerprint(String sdp) {
    for (final String rawLine in sdp.split(RegExp(r'\r\n|\n|\r'))) {
      final String line = rawLine.trim();
      if (line.toLowerCase().startsWith('a=fingerprint:')) {
        final String value = line.substring('a=fingerprint:'.length).trim();
        if (value.isNotEmpty) {
          return value;
        }
      }
    }
    return null;
  }

  /// Construye el AAD v2 (bytes canónicos, con longitudes prefijadas).
  static Uint8List buildAadV2({
    required String conversationId,
    required String callId,
    required int seq,
    required int timestampMs,
    required PublicSigningKey senderIdentity,
    required PublicSigningKey receiverIdentity,
  }) {
    final BytesBuilder builder = BytesBuilder(copy: false);
    builder.add(utf8.encode(kCallAadPrefixV2));
    _addLengthPrefixedString(builder, conversationId);
    _addLengthPrefixedString(builder, callId);
    _addUint64(builder, seq);
    _addUint64(builder, timestampMs);
    _addLengthPrefixedBytes(builder, senderIdentity.bytes);
    _addLengthPrefixedBytes(builder, receiverIdentity.bytes);
    return builder.takeBytes();
  }

  /// Sella una [signal] y devuelve el payload del Broadcast (v2).
  ///
  /// Lanza [CallSignalRejected] si un SDP `offer`/`answer` no trae fingerprint
  /// DTLS (no habría nada que ligar a la identidad).
  Map<String, dynamic> seal({
    required CallSignal signal,
    required String conversationId,
    required String senderHint,
    required int seq,
    required int timestampMs,
    required Uint8List sharedKey,
    required PublicSigningKey senderIdentity,
    required PublicSigningKey receiverIdentity,
    required Uint8List signingSecretKey,
  }) {
    final Uint8List aad = buildAadV2(
      conversationId: conversationId,
      callId: signal.callId,
      seq: seq,
      timestampMs: timestampMs,
      senderIdentity: senderIdentity,
      receiverIdentity: receiverIdentity,
    );

    final Map<String, dynamic> plain = Map<String, dynamic>.of(signal.toJson());
    final String? sdp = signal.sdp;
    if (sdp != null) {
      final String? fingerprint = extractDtlsFingerprint(sdp);
      if (fingerprint == null) {
        throw const CallSignalRejected('SDP sin fingerprint DTLS');
      }
      // El fingerprint queda **dentro** del ciphertext firmado (binding).
      plain['fp'] = kTamperCallFingerprint
          ? 'sha-256 00:00:00:00:00:00:00:00'
          : fingerprint;
    }

    final Uint8List nonce = _crypto.secureRandomBytes(_crypto.aeadNonceBytes);
    final Uint8List ciphertext = _crypto.aeadEncrypt(
      plaintext: Uint8List.fromList(utf8.encode(jsonEncode(plain))),
      key: sharedKey,
      nonce: nonce,
      aad: aad,
    );
    final Uint8List signature = _crypto.sign(
      message: _concat(<Uint8List>[aad, nonce, ciphertext]),
      secretKey: signingSecretKey,
    );

    return <String, dynamic>{
      'v': kCallSignalVersionV2,
      'f': senderHint,
      'id': signal.callId,
      'q': seq,
      't': timestampMs,
      'n': base64Encode(nonce),
      'c': base64Encode(ciphertext),
      's': base64Encode(signature),
    };
  }

  /// Verifica, descifra y valida un payload v2 ya recibido.
  ///
  /// La **firma se verifica antes de descifrar**. Tras descifrar, comprueba que
  /// el `callId` del sobre coincide con el de la señal y que el fingerprint
  /// DTLS declarado coincide con el extraído del SDP (binding).
  ///
  /// Lanza [CallSignalRejected] en cualquier fallo.
  OpenedCallSignal open({
    required Map<String, dynamic> payload,
    required String conversationId,
    required Uint8List sharedKey,
    required PublicSigningKey senderIdentity,
    required PublicSigningKey receiverIdentity,
  }) {
    if (payload['v'] != kCallSignalVersionV2) {
      throw const CallSignalRejected('versión de sobre no soportada');
    }
    final Object? idRaw = payload['id'];
    final Object? seqRaw = payload['q'];
    final Object? tsRaw = payload['t'];
    final Object? nonceRaw = payload['n'];
    final Object? ctRaw = payload['c'];
    final Object? sigRaw = payload['s'];
    if (idRaw is! String ||
        seqRaw is! int ||
        tsRaw is! int ||
        nonceRaw is! String ||
        ctRaw is! String ||
        sigRaw is! String) {
      throw const CallSignalRejected('sobre de señal incompleto');
    }

    final Uint8List nonce = _decodeBase64(nonceRaw);
    final Uint8List ciphertext = _decodeBase64(ctRaw);
    final Uint8List signature = _decodeBase64(sigRaw);

    final Uint8List aad = buildAadV2(
      conversationId: conversationId,
      callId: idRaw,
      seq: seqRaw,
      timestampMs: tsRaw,
      senderIdentity: senderIdentity,
      receiverIdentity: receiverIdentity,
    );

    // Autenticidad ANTES de descifrar: solo el contacto puede firmar esto.
    final bool valid = _crypto.verify(
      message: _concat(<Uint8List>[aad, nonce, ciphertext]),
      signature: signature,
      publicKey: senderIdentity,
    );
    if (!valid) {
      throw const CallSignalRejected('firma Ed25519 inválida');
    }

    final Uint8List plain;
    try {
      plain = _crypto.aeadDecrypt(
        ciphertext: ciphertext,
        key: sharedKey,
        nonce: nonce,
        aad: aad,
      );
    } catch (_) {
      throw const CallSignalRejected('descifrado AEAD falló');
    }

    final Object? decoded = jsonDecode(utf8.decode(plain));
    if (decoded is! Map) {
      throw const CallSignalRejected('señal malformada');
    }
    final Map<String, dynamic> map = decoded.cast<String, dynamic>();
    final CallSignal signal = CallSignal.fromJson(map);
    if (signal.callId != idRaw) {
      throw const CallSignalRejected('el callId de la señal no ata al sobre');
    }

    String? fingerprint;
    final String? sdp = signal.sdp;
    if (sdp != null) {
      fingerprint = extractDtlsFingerprint(sdp);
      final Object? declared = map['fp'];
      if (fingerprint == null ||
          declared is! String ||
          fingerprint != declared) {
        throw const CallSignalRejected('binding DTLS inválido');
      }
    }

    return (
      signal: signal,
      seq: seqRaw,
      timestampMs: tsRaw,
      fingerprint: fingerprint,
    );
  }

  static Uint8List _decodeBase64(String value) {
    try {
      return base64Decode(value);
    } on FormatException catch (e) {
      throw CallSignalRejected('base64 inválido: ${e.message}');
    }
  }
}

/// Resultado del guard anti-replay.
enum CallReplayResult {
  /// Señal aceptada y registrada.
  accept,

  /// La llamada ya terminó: no se acepta ninguna señal más para ese `callId`.
  terminatedCall,

  /// `seq` ya visto dentro de la ventana (replay o duplicado exacto).
  repeatedSeq,

  /// `seq` por debajo de la ventana: demasiado antiguo para ser reordenación.
  tooOldSeq,

  /// `timestamp` fuera de la ventana permitida.
  staleTimestamp,
}

/// Guard anti-replay por **(conversación, callId, emisor)** con **ventana
/// deslizante** (§4.4).
///
/// - Cada emisor mantiene una ventana de [kCallReplayWindow] bits sobre sus
///   últimas `seq`: **acepta** reordenaciones dentro de la ventana (el
///   transporte puede desordenar señales legítimas), **rechaza duplicados**
///   (`repeatedSeq`) y `seq` más antiguos que la ventana (`tooOldSeq`).
/// - La llamada terminada deja de aceptar señales (una `ring` vieja no puede
///   reactivar una llamada nueva con el mismo `callId`).
/// - El estado es **en memoria** y acotado por evicción LRU a
///   [kCallReplayMaxCalls] llamadas, coherente con el canal efímero.
final class CallReplayGuard {
  CallReplayGuard({this.window = kCallSignalMaxAge});

  /// Margen temporal máximo respecto al reloj local.
  final Duration window;

  /// Estado por `conversación|callId`. El `Map` de Dart conserva el orden de
  /// inserción: el primero es el más antiguo (candidato a evicción) y el último
  /// el de uso más reciente (LRU).
  final Map<String, _CallReplayEntry> _byCall = <String, _CallReplayEntry>{};

  /// Evalúa y registra una señal. Devuelve [CallReplayResult.accept] solo si es
  /// aceptable.
  CallReplayResult check({
    required String conversationId,
    required String callId,
    required String senderHint,
    required int seq,
    required int timestampMs,
    required DateTime now,
  }) {
    final String key = '$conversationId|$callId';
    _CallReplayEntry? entry = _byCall[key];

    // Una llamada terminada es terminal: nada más se acepta para ese `callId`.
    if (entry != null) {
      _remember(key, entry); // uso reciente (LRU)
      if (entry.terminated) {
        return CallReplayResult.terminatedCall;
      }
    }

    if ((now.millisecondsSinceEpoch - timestampMs).abs() >
        window.inMilliseconds) {
      return CallReplayResult.staleTimestamp;
    }

    entry ??= _CallReplayEntry();
    final CallReplayResult result = entry.windowFor(senderHint).evaluate(seq);
    if (result == CallReplayResult.accept) {
      _remember(key, entry);
    }
    return result;
  }

  /// Marca una llamada como terminada: sus señales dejan de aceptarse.
  void terminate({required String conversationId, required String callId}) {
    final String key = '$conversationId|$callId';
    final _CallReplayEntry entry = _byCall[key] ?? _CallReplayEntry();
    entry.terminated = true;
    _remember(key, entry);
  }

  /// Limpia todo el estado.
  void reset() => _byCall.clear();

  /// Mueve [key] al final (uso más reciente) y evita que el estado crezca sin
  /// límite, evacuando la llamada más antigua al superar [kCallReplayMaxCalls].
  void _remember(String key, _CallReplayEntry entry) {
    _byCall.remove(key);
    _byCall[key] = entry;
    while (_byCall.length > kCallReplayMaxCalls) {
      _byCall.remove(_byCall.keys.first);
    }
  }
}

/// Estado anti-replay de una llamada: una ventana por emisor + cierre.
final class _CallReplayEntry {
  final Map<String, _SenderWindow> _windowsBySender =
      <String, _SenderWindow>{};
  bool terminated = false;

  _SenderWindow windowFor(String senderHint) =>
      _windowsBySender[senderHint] ??= _SenderWindow();
}

/// Ventana deslizante de las `seq` vistas de **un** emisor.
///
/// Se representa con [_SenderWindow._highest] y un bitmap de 64 bits: el bit `k`
/// (0…63) significa que `_highest - k` ya se aceptó. Asume enteros de 64 bits
/// (nativo); la app es móvil, no web.
final class _SenderWindow {
  /// Máxima `seq` aceptada; `0` = nada visto aún.
  int _highest = 0;

  /// Bitmap: bit `k` ⇔ `_highest - k` ya vista (`k` = 0…63).
  int _bitmap = 0;

  /// Evalúa [seq] y, si es aceptable, actualiza la ventana.
  CallReplayResult evaluate(int seq) {
    if (_highest == 0) {
      _highest = seq;
      _bitmap = 1; // bit 0 ⇔ `_highest`
      return CallReplayResult.accept;
    }
    if (seq > _highest) {
      // Avance (posible salto): desplaza la ventana y marca la nueva posición.
      final int shift = seq - _highest;
      _bitmap = shift >= kCallReplayWindow ? 0 : (_bitmap << shift);
      _bitmap |= 1;
      _highest = seq;
      return CallReplayResult.accept;
    }
    // `seq` dentro o por debajo de la ventana.
    final int delta = _highest - seq;
    if (delta >= kCallReplayWindow) {
      return CallReplayResult.tooOldSeq;
    }
    final int bit = 1 << delta;
    if ((_bitmap & bit) != 0) {
      return CallReplayResult.repeatedSeq;
    }
    _bitmap |= bit;
    return CallReplayResult.accept;
  }
}

void _addLengthPrefixedString(BytesBuilder builder, String value) =>
    _addLengthPrefixedBytes(builder, utf8.encode(value));

void _addLengthPrefixedBytes(BytesBuilder builder, List<int> bytes) {
  final Uint8List length = Uint8List(2);
  length.buffer.asByteData().setUint16(0, bytes.length);
  builder.add(length);
  builder.add(bytes);
}

void _addUint64(BytesBuilder builder, int value) {
  final Uint8List out = Uint8List(8);
  out.buffer.asByteData().setUint64(0, value);
  builder.add(out);
}

Uint8List _concat(List<Uint8List> parts) {
  final BytesBuilder builder = BytesBuilder(copy: false);
  for (final Uint8List part in parts) {
    builder.add(part);
  }
  return builder.takeBytes();
}
