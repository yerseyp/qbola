import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/models/call_signal.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/call/call_signal_sealer.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';

import '../../support/crypto_test_support.dart';

/// SDP mínimo con (o sin) fingerprint DTLS.
String _sdp({String? fingerprint}) {
  final String fp = fingerprint == null ? '' : 'a=fingerprint:$fingerprint\r\n';
  return 'v=0\r\n'
      'o=- 1 1 IN IP4 127.0.0.1\r\n'
      's=-\r\n'
      't=0 0\r\n'
      '$fp'
      'm=audio 9 UDP/TLS/RTP/SAVPF 111\r\n';
}

Uint8List _concat(List<Uint8List> parts) {
  final BytesBuilder b = BytesBuilder(copy: false);
  for (final Uint8List p in parts) {
    b.add(p);
  }
  return b.takeBytes();
}

void main() {
  late LibsodiumCryptoProvider crypto;
  late CallSignalSealer sealer;

  late RawKeyPair aSign;
  late RawKeyPair bSign;
  late RawKeyPair aExch;
  late RawKeyPair bExch;
  late PublicSigningKey aSignPub;
  late PublicSigningKey bSignPub;
  late Uint8List sharedKey;

  const String conversationId = 'CONV-1';
  const String callId = 'c1';
  const String fingerprint = 'sha-256 AB:CD:EF:01:23';
  final DateTime now = DateTime.utc(2026, 10, 6, 12);
  final int nowMs = now.millisecondsSinceEpoch;

  setUpAll(() async {
    crypto = LibsodiumCryptoProvider(
      await loadSodiumSumo(libraryPath: resolveLibsodiumPath()),
    );
    sealer = CallSignalSealer(crypto: crypto);
    aSign = crypto.generateSigningKeyPair();
    bSign = crypto.generateSigningKeyPair();
    aExch = crypto.generateExchangeKeyPair();
    bExch = crypto.generateExchangeKeyPair();
    aSignPub = PublicSigningKey(aSign.publicKey);
    bSignPub = PublicSigningKey(bSign.publicKey);
    sharedKey = crypto.x25519SharedSecret(
      secretKey: aExch.secretKey,
      publicKey: PublicExchangeKey(bExch.publicKey),
    );
  });

  /// Sella una `offer` de A hacia B.
  Map<String, dynamic> sealOffer({
    required int seq,
    required int timestampMs,
    String? fp = fingerprint,
    String? sdp,
  }) => sealer.seal(
    signal: CallSignal(
      type: CallSignalType.offer,
      callId: callId,
      sdp: sdp ?? _sdp(fingerprint: fp),
    ),
    conversationId: conversationId,
    senderHint: 'HINT-A',
    seq: seq,
    timestampMs: timestampMs,
    sharedKey: sharedKey,
    senderIdentity: aSignPub,
    receiverIdentity: bSignPub,
    signingSecretKey: aSign.secretKey,
  );

  /// Abre un payload como lo haría B.
  OpenedCallSignal openAsB(Map<String, dynamic> payload) => sealer.open(
    payload: payload,
    conversationId: conversationId,
    sharedKey: sharedKey,
    senderIdentity: aSignPub,
    receiverIdentity: bSignPub,
  );

  group('AAD v2', () {
    test('es determinista y ata todos los campos', () {
      final Uint8List a = CallSignalSealer.buildAadV2(
        conversationId: conversationId,
        callId: callId,
        seq: 3,
        timestampMs: nowMs,
        senderIdentity: aSignPub,
        receiverIdentity: bSignPub,
      );
      final Uint8List b = CallSignalSealer.buildAadV2(
        conversationId: conversationId,
        callId: callId,
        seq: 3,
        timestampMs: nowMs,
        senderIdentity: aSignPub,
        receiverIdentity: bSignPub,
      );
      expect(a, equals(b));

      final Uint8List other = CallSignalSealer.buildAadV2(
        conversationId: conversationId,
        callId: 'c2', // cambia el callId
        seq: 3,
        timestampMs: nowMs,
        senderIdentity: aSignPub,
        receiverIdentity: bSignPub,
      );
      expect(a, isNot(equals(other)));

      final Uint8List swapped = CallSignalSealer.buildAadV2(
        conversationId: conversationId,
        callId: callId,
        seq: 3,
        timestampMs: nowMs,
        senderIdentity: bSignPub, // identidades invertidas
        receiverIdentity: aSignPub,
      );
      expect(a, isNot(equals(swapped)));
    });
  });

  group('Sellado y apertura (camino feliz)', () {
    test('offer: round-trip, seq/ts y fingerprint extraído', () {
      final Map<String, dynamic> payload =
          sealOffer(seq: 1, timestampMs: nowMs);

      final OpenedCallSignal opened = openAsB(payload);
      expect(opened.signal.type, CallSignalType.offer);
      expect(opened.signal.callId, callId);
      expect(opened.signal.sdp, _sdp(fingerprint: fingerprint));
      expect(opened.seq, 1);
      expect(opened.timestampMs, nowMs);
      expect(opened.fingerprint, fingerprint);
      expect(payload['v'], kCallSignalVersionV2);
    });

    test('extracción de fingerprint DTLS', () {
      expect(
        CallSignalSealer.extractDtlsFingerprint(_sdp(fingerprint: fingerprint)),
        fingerprint,
      );
      expect(CallSignalSealer.extractDtlsFingerprint(_sdp()), isNull);
    });
  });

  group('Binding criptográfico del fingerprint DTLS con la identidad', () {
    test(
      'NEGATIVO · SDP sin fingerprint DTLS → no se puede sellar',
      () {
        expect(
          () => sealOffer(seq: 1, timestampMs: nowMs, sdp: _sdp()),
          throwsA(isA<CallSignalRejected>()),
        );
      },
    );

    test(
      'NEGATIVO · fingerprint alterado dentro del SDP rompe la firma/AEAD',
      () {
        final Map<String, dynamic> payload =
            sealOffer(seq: 1, timestampMs: nowMs);
        // El atacante modifica el ciphertext (donde viaja el SDP firmado).
        final Uint8List ct = base64Decode(payload['c'] as String);
        ct[ct.length ~/ 2] = ct[ct.length ~/ 2] ^ 0x01;
        payload['c'] = base64Encode(ct);

        expect(
          () => openAsB(payload),
          throwsA(isA<CallSignalRejected>()),
        );
      },
    );

    test(
      'NEGATIVO · fingerprint declarado ≠ fingerprint del SDP → binding inválido',
      () {
        // Se construye un sobre firmado por A cuyo campo `fp` NO coincide con
        // el fingerprint real del SDP (simula un emisor defectuoso/malicioso).
        final CallSignal signal = CallSignal(
          type: CallSignalType.offer,
          callId: callId,
          sdp: _sdp(fingerprint: fingerprint),
        );
        final Uint8List aad = CallSignalSealer.buildAadV2(
          conversationId: conversationId,
          callId: callId,
          seq: 1,
          timestampMs: nowMs,
          senderIdentity: aSignPub,
          receiverIdentity: bSignPub,
        );
        final Map<String, dynamic> map = Map<String, dynamic>.of(signal.toJson())
          ..['fp'] = 'sha-256 DE:AD:BE:EF';
        final Uint8List nonce = crypto.secureRandomBytes(crypto.aeadNonceBytes);
        final Uint8List ct = crypto.aeadEncrypt(
          plaintext: Uint8List.fromList(utf8.encode(jsonEncode(map))),
          key: sharedKey,
          nonce: nonce,
          aad: aad,
        );
        final Uint8List sig = crypto.sign(
          message: _concat(<Uint8List>[aad, nonce, ct]),
          secretKey: aSign.secretKey,
        );
        final Map<String, dynamic> payload = <String, dynamic>{
          'v': kCallSignalVersionV2,
          'f': 'HINT-A',
          'id': callId,
          'q': 1,
          't': nowMs,
          'n': base64Encode(nonce),
          'c': base64Encode(ct),
          's': base64Encode(sig),
        };

        expect(() => openAsB(payload), throwsA(isA<CallSignalRejected>()));
      },
    );

    test('NEGATIVO · firma defectuosa → rechazada antes de descifrar', () {
      final Map<String, dynamic> payload = sealOffer(seq: 1, timestampMs: nowMs);
      final Uint8List sig = base64Decode(payload['s'] as String);
      sig[0] = sig[0] ^ 0xFF;
      payload['s'] = base64Encode(sig);

      expect(() => openAsB(payload), throwsA(isA<CallSignalRejected>()));
    });

    test('NEGATIVO · receptor equivocado en el AAD → rechazada', () {
      final Map<String, dynamic> payload = sealOffer(seq: 1, timestampMs: nowMs);
      // A abre con la identidad del receptor invertida: el AAD no coincide.
      expect(
        () => sealer.open(
          payload: payload,
          conversationId: conversationId,
          sharedKey: sharedKey,
          senderIdentity: aSignPub,
          receiverIdentity: aSignPub,
        ),
        throwsA(isA<CallSignalRejected>()),
      );
    });

    test('NEGATIVO · callId del sobre distinto al de la señal', () {
      final Map<String, dynamic> payload = sealOffer(seq: 1, timestampMs: nowMs);
      payload['id'] = 'otro-call'; // rompe el AAD y el binding
      expect(() => openAsB(payload), throwsA(isA<CallSignalRejected>()));
    });
  });

  group('Guard anti-replay', () {
    late CallReplayGuard guard;

    setUp(() => guard = CallReplayGuard(window: const Duration(seconds: 120)));

    CallReplayResult check({
      String call = callId,
      String sender = 'HINT-A',
      required int seq,
      int? ts,
    }) => guard.check(
      conversationId: conversationId,
      callId: call,
      senderHint: sender,
      seq: seq,
      timestampMs: ts ?? nowMs,
      now: now,
    );

    test('acepta seq creciente y rechaza repetido/menor', () {
      expect(check(seq: 1), CallReplayResult.accept);
      expect(check(seq: 2), CallReplayResult.accept);
      expect(check(seq: 2), CallReplayResult.repeatedSeq);
      expect(check(seq: 1), CallReplayResult.repeatedSeq);
    });

    test('rechaza timestamp fuera de la ventana', () {
      final int stale = nowMs - const Duration(seconds: 121).inMilliseconds;
      expect(check(seq: 1, ts: stale), CallReplayResult.staleTimestamp);

      final int future = nowMs + const Duration(seconds: 121).inMilliseconds;
      expect(check(seq: 1, ts: future), CallReplayResult.staleTimestamp);
    });

    test('una llamada terminada no acepta más señales (ni reactivación)', () {
      expect(check(seq: 1), CallReplayResult.accept);
      guard.terminate(conversationId: conversationId, callId: callId);
      expect(check(seq: 2), CallReplayResult.terminatedCall);
      // Una `ring`/`offer` vieja del mismo callId no puede reactivar la llamada.
      expect(check(seq: 3), CallReplayResult.terminatedCall);
    });

    test('el seq es independiente por emisor', () {
      expect(check(seq: 1, sender: 'HINT-A'), CallReplayResult.accept);
      expect(check(seq: 1, sender: 'HINT-B'), CallReplayResult.accept);
      expect(check(seq: 2, sender: 'HINT-B'), CallReplayResult.accept);
      expect(check(seq: 1, sender: 'HINT-A'), CallReplayResult.repeatedSeq);
    });

    test('callId distinto no hereda el estado de otro', () {
      expect(check(seq: 5), CallReplayResult.accept);
      expect(check(seq: 1, call: 'c2'), CallReplayResult.accept);
    });

    // --- Ventana deslizante (§4.4) -----------------------------------------

    test('offer → ICE → ICE en orden se aceptan', () {
      expect(check(seq: 1), CallReplayResult.accept); // offer
      expect(check(seq: 2), CallReplayResult.accept); // ice
      expect(check(seq: 3), CallReplayResult.accept); // ice
    });

    test('acepta ICE reordenados dentro de la ventana (5,3,4) una sola vez', () {
      expect(check(seq: 5), CallReplayResult.accept);
      expect(check(seq: 3), CallReplayResult.accept); // reordenado
      expect(check(seq: 4), CallReplayResult.accept); // reordenado
      expect(check(seq: 5), CallReplayResult.repeatedSeq); // duplicado
      expect(check(seq: 3), CallReplayResult.repeatedSeq); // duplicado
      expect(check(seq: 4), CallReplayResult.repeatedSeq); // duplicado
    });

    test('REGRESIÓN · offer(seq=1) tardía tras ICE → ACCEPT (no repeatedSeq)', () {
      // El transporte entrega ICE (seq 2, 3, …) antes que la offer (seq=1).
      expect(check(seq: 2), CallReplayResult.accept); // ice
      expect(check(seq: 3), CallReplayResult.accept); // ice
      expect(check(seq: 4), CallReplayResult.accept); // ice
      expect(check(seq: 1), CallReplayResult.accept); // offer reordenada
    });

    test('REGRESIÓN · offer(seq=1) duplicada → REPLAY', () {
      expect(check(seq: 1), CallReplayResult.accept); // offer
      expect(check(seq: 1), CallReplayResult.repeatedSeq); // offer repetida
    });

    test('límites: delta = W-1 acepta; delta = W → tooOldSeq (off-by-one)', () {
      // W = 64.
      expect(check(seq: 64), CallReplayResult.accept); // highest = 64
      // seq = 1 → delta = 63 = W-1 → dentro de la ventana.
      expect(check(seq: 1), CallReplayResult.accept);
      expect(check(seq: 65), CallReplayResult.accept); // highest = 65
      // seq = 1 → delta = 64 = W → fuera de la ventana.
      expect(check(seq: 1), CallReplayResult.tooOldSeq);
    });

    test('seq por debajo de la ventana → tooOldSeq (no repeatedSeq)', () {
      expect(check(seq: 100), CallReplayResult.accept);
      expect(check(seq: 100 - kCallReplayWindow), CallReplayResult.tooOldSeq);
    });

    test('un salto hacia delante ≥ W se acepta y reinicia la ventana', () {
      expect(check(seq: 1), CallReplayResult.accept);
      expect(check(seq: 1 + kCallReplayWindow + 10),
          CallReplayResult.accept); // salto grande
      expect(check(seq: 1), CallReplayResult.tooOldSeq); // quedó fuera
    });

    test('timestamp fuera de ventana se rechaza y no registra el seq', () {
      expect(check(seq: 1), CallReplayResult.accept);
      final int stale = nowMs - const Duration(seconds: 121).inMilliseconds;
      expect(check(seq: 2, ts: stale), CallReplayResult.staleTimestamp);
      // La señal stale no consumió `seq=2`: con `ts` válido se acepta.
      expect(check(seq: 2), CallReplayResult.accept);
    });

    test('evicción LRU: conserva las últimas $kCallReplayMaxCalls llamadas', () {
      for (int i = 1; i <= kCallReplayMaxCalls + 1; i++) {
        expect(check(seq: 1, call: 'e$i'), CallReplayResult.accept);
      }
      // La más antigua (e1) fue evacuada: su `seq=1` vuelve a aceptarse.
      expect(check(seq: 1, call: 'e1'), CallReplayResult.accept);
      // La más reciente sigue registrada: es un duplicado.
      expect(
        check(seq: 1, call: 'e${kCallReplayMaxCalls + 1}'),
        CallReplayResult.repeatedSeq,
      );
    });
  });
}
