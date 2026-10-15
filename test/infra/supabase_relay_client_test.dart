// P2.2 Paso 3.4 · Tests de contrato de SupabaseRelayClient.
//
// Se ejercita el cliente REAL (SupabaseClient con su pipeline PostgREST/GoTrue)
// contra un relay falso inyectado como `httpClient` (MockClient). Así se prueba
// la construcción real de peticiones y el parseo real de respuestas, además de:
// payload opaco byte-a-byte, límites de tamaño, dedup, buzón correcto, ack,
// aislamiento A/B, errores de red/timeout, persistencia y no-fuga de contenido.
//
// ignore_for_file: avoid_print

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/core/codec/base32.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/contracts/quarantine_repository.dart';
import 'package:qbola/domain/contracts/relay_client.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/envelope_constants.dart' show kMinEnvelopeBytes;
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/quarantined_envelope.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/domain/services/envelope_quarantine.dart';
import 'package:qbola/infra/codec/envelope_codec_v1.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';
import 'package:qbola/infra/storage/in_memory_key_store.dart';
import 'package:qbola/infra/transport/supabase_relay_client.dart';
import 'package:supabase/supabase.dart';
import 'package:test/test.dart';

import '../support/crypto_test_support.dart';

const String _kUrl = 'https://relay.test';
const String _kAnonKey = 'anon-key';

// -----------------------------------------------------------------------------
// Relay falso: emula lo justo de GoTrue + PostgREST + Edge Function + RLS.
// -----------------------------------------------------------------------------

class _FakeRelay {
  _FakeRelay(this._crypto);

  final CryptoProvider _crypto;

  /// Token de acceso → uid (auth anónima).
  final Map<String, String> _tokenToUid = <String, String>{};

  /// deviceId → { uid, pub, hintHex }.
  final Map<String, Map<String, Object>> devices = <String, Map<String, Object>>{};

  /// Filas de `envelopes` (payload en bytes, opaco).
  final List<Map<String, Object>> envelopes = <Map<String, Object>>[];

  final Map<String, Map<String, Object>> _challenges =
      <String, Map<String, Object>>{};

  int _seq = 0;

  /// Si es `true`, toda petición REST falla como error de red (persistente:
  /// también las que dispare el polling de fondo).
  bool failRest = false;

  /// Si es `true`, toda invocación de Edge Function falla como error de red.
  bool failFunctions = false;

  /// Cliente HTTP falso. Se adjunta `request` a la respuesta porque el
  /// pipeline de PostgREST lo necesita (`response.request!`).
  late final MockClient client = MockClient(_withRequest);

  Future<http.Response> _withRequest(http.Request request) async {
    final http.Response r = await handle(request);
    return http.Response.bytes(
      r.bodyBytes,
      r.statusCode,
      request: request,
      headers: r.headers,
      reasonPhrase: r.reasonPhrase,
    );
  }

  /// Hint (buzón) derivado de la clave pública, igual que la Edge Function:
  /// `BLAKE2b256("qbl1-hint" ‖ pub)[0..16]` en Crockford Base32.
  String hintOf(Uint8List pub) =>
      crockfordBase32Encode(_hintBytes(pub));

  /// El mismo hint en hex (formato de columna `bytea` en el relay falso).
  String hintHexOf(Uint8List pub) => bytesToHex(_hintBytes(pub));

  Uint8List _hintBytes(Uint8List pub) {
    final Uint8List digest = _crypto.genericHash(
      message: Uint8List.fromList(<int>[
        ...utf8.encode('qbl1-hint'),
        ...pub,
      ]),
      outputLength: 32,
    );
    return Uint8List.sublistView(digest, 0, 16);
  }

  Future<http.Response> handle(http.Request request) async {
    final String path = request.url.path;

    if (path == '/auth/v1/signup') {
      final String uid = _newUid();
      final String access = 'access-$uid';
      _tokenToUid[access] = uid;
      return _json(<String, Object>{
        'access_token': access,
        'token_type': 'bearer',
        'expires_in': 3600,
        'refresh_token': 'refresh-$uid',
        'user': <String, Object>{'id': uid},
      });
    }

    final String? uid = _uidOf(request);

    if (path == '/functions/v1/relay-register-challenge') {
      if (uid == null) {
        return _json(<String, Object>{'error': 'NO_SESSION'}, status: 401);
      }
      if (failFunctions) {
        throw http.ClientException('network down (functions)');
      }
      final Map<String, dynamic> body =
          jsonDecode(request.body) as Map<String, dynamic>;
      final Uint8List pub = _bytesFromHex(body['signingPubkey'] as String);
      final String challengeId = 'ch-${++_seq}';
      _challenges[challengeId] = <String, Object>{
        'uid': uid,
        'deviceId': body['deviceId'] as String,
        'pub': pub,
        'hintHex': bytesToHex(_hintBytes(pub)),
        'nonce': _crypto.secureRandomBytes(32),
        'used': false,
      };
      return _json(<String, Object>{
        'challengeId': challengeId,
        'nonce': bytesToHex(_challenges[challengeId]!['nonce'] as Uint8List),
        'expiresAt': DateTime.now()
            .add(const Duration(minutes: 2))
            .toIso8601String(),
      });
    }

    if (path.startsWith('/rest/v1')) {
      if (uid == null) {
        return _json(<String, Object>{'message': 'NO_SESSION'}, status: 401);
      }
      if (failRest) {
        throw http.ClientException('network down (rest)');
      }
      if (path == '/rest/v1/rpc/relay_register_commit') {
        return _commit(uid, request);
      }
      if (path == '/rest/v1/envelopes') {
        return _envelopes(uid, request);
      }
    }

    return _json(<String, Object>{'message': 'not found'}, status: 404);
  }

  // --- RPC relay_register_commit ------------------------------------------

  http.Response _commit(String uid, http.Request request) {
    final Map<String, dynamic> body =
        jsonDecode(request.body) as Map<String, dynamic>;
    final Map<String, Object>? ch =
        _challenges[body['p_challenge_id'] as String];
    if (ch == null) {
      return _json(<String, Object>{'status': 'challenge_invalid'});
    }
    if (ch['used'] == true) {
      return _json(<String, Object>{'status': 'challenge_reused'});
    }
    if (ch['uid'] != uid) {
      return _json(<String, Object>{'status': 'session_mismatch'});
    }

    final Uint8List signature =
        _fromPgBytea(body['p_signature'] as String);
    final Uint8List message = _enrollmentMessage(
      ch['nonce'] as Uint8List,
      ch['deviceId'] as String,
      uid,
    );
    final bool ok = _crypto.verify(
      message: message,
      signature: signature,
      publicKey: PublicSigningKey(ch['pub'] as Uint8List),
    );
    if (!ok) {
      return _json(<String, Object>{'status': 'signature_invalid'});
    }

    final String deviceId = ch['deviceId'] as String;
    final Map<String, Object>? existing = devices[deviceId];
    if (existing != null) {
      final bool sameKey =
          bytesToHex(existing['pub'] as Uint8List) ==
          bytesToHex(ch['pub'] as Uint8List);
      if (sameKey) {
        ch['used'] = true;
        return _json(<String, Object>{'status': 'already_registered'});
      }
      return _json(<String, Object>{'status': 'device_key_conflict'});
    }
    if (devices.values.any((Map<String, Object> d) => d['uid'] == uid)) {
      return _json(<String, Object>{'status': 'session_already_registered'});
    }

    devices[deviceId] = <String, Object>{
      'uid': uid,
      'pub': ch['pub'] as Uint8List,
      'hintHex': ch['hintHex'] as String,
    };
    ch['used'] = true;
    return _json(<String, Object>{'status': 'registered'});
  }

  // --- Tabla envelopes (con RLS) ------------------------------------------

  http.Response _envelopes(String uid, http.Request request) {
    final Set<String> myHints = devices.values
        .where((Map<String, Object> d) => d['uid'] == uid)
        .map((Map<String, Object> d) => d['hintHex'] as String)
        .toSet();

    switch (request.method) {
      case 'POST':
        final Map<String, dynamic> row =
            jsonDecode(request.body) as Map<String, dynamic>;
        final String idHex = _pgToHex(row['envelope_id'] as String);
        final String senderHex = _pgToHex(row['sender_hint'] as String);
        final String recipientHex = _pgToHex(row['recipient_hint'] as String);
        final Uint8List payload = _fromPgBytea(row['payload'] as String);
        final int size = row['size_bytes'] as int;

        if (!myHints.contains(senderHex)) {
          return _json(<String, Object>{
            'message': 'new row violates row-level security policy',
            'code': '42501',
          }, status: 403);
        }
        if (envelopes.any((Map<String, Object> e) => e['idHex'] == idHex)) {
          return _json(<String, Object>{
            'message': 'duplicate key value violates unique constraint',
            'code': '23505',
          }, status: 409);
        }
        if (size != payload.length || size < 204 || size > 65740) {
          return _json(<String, Object>{
            'message': 'check constraint violated',
            'code': '23514',
          }, status: 400);
        }
        envelopes.add(<String, Object>{
          'idHex': idHex,
          'recipientHex': recipientHex,
          'senderHex': senderHex,
          'payload': payload,
          'createdAt': row['created_at'] as String,
          'expiresAt': row['expires_at'] as String,
        });
        return http.Response('', 201);

      case 'GET':
        final String? gt = request.url.queryParameters['expires_at'];
        final DateTime now = (gt != null && gt.startsWith('gt.'))
            ? DateTime.parse(gt.substring(3))
            : DateTime.now().toUtc();
        final List<Map<String, Object>> visible = envelopes
            .where(
              (Map<String, Object> e) =>
                  myHints.contains(e['recipientHex']) &&
                  DateTime.parse(e['expiresAt'] as String).isAfter(now),
            )
            .toList()
          ..sort(
            (Map<String, Object> a, Map<String, Object> b) =>
                (a['createdAt'] as String).compareTo(b['createdAt'] as String),
          );
        return _json(
          visible
              .map(
                // `envelope_id` viaja siempre (PK de la fila) para que `fetch`
                // pueda acusar —de forma inequívoca— una fila ilegible.
                // `payloadOverride`/`envelopeIdOverride` permiten simular filas
                // anómalas (p. ej. payload no-String) en los tests.
                (Map<String, Object> e) => <String, Object?>{
                  'envelope_id':
                      e['envelopeIdOverride'] ??
                      _pgBytea(_bytesFromHex(e['idHex'] as String)),
                  'payload':
                      e['payloadOverride'] ??
                      _pgBytea(e['payload'] as Uint8List),
                },
              )
              .toList(),
        );

      case 'DELETE':
        final String? eq = request.url.queryParameters['envelope_id'];
        if (eq == null || !eq.startsWith('eq.')) {
          return _json(<String, Object>{'message': 'bad filter'}, status: 400);
        }
        final String idHex = _pgToHex(eq.substring(3));
        envelopes.removeWhere(
          (Map<String, Object> e) =>
              e['idHex'] == idHex && myHints.contains(e['recipientHex']),
        );
        return http.Response('', 204);
    }
    return _json(<String, Object>{'message': 'method'}, status: 405);
  }

  // --- utilidades ----------------------------------------------------------

  String _newUid() =>
      '00000000-0000-4000-8000-${(++_seq).toString().padLeft(12, '0')}';

  String? _uidOf(http.Request request) {
    final String? auth = request.headers['authorization'];
    if (auth == null || !auth.startsWith('Bearer ')) {
      return null;
    }
    return _tokenToUid[auth.substring(7)];
  }

  Uint8List _enrollmentMessage(Uint8List nonce, String deviceId, String uid) =>
      Uint8List.fromList(<int>[
        ...utf8.encode('qbl1-relay-reg|v1|'),
        ...nonce,
        ...utf8.encode('|'),
        ...utf8.encode(deviceId),
        ...utf8.encode('|'),
        ...utf8.encode(uid),
      ]);

  static http.Response _json(Object body, {int status = 200}) =>
      http.Response(
        jsonEncode(body),
        status,
        headers: <String, String>{'content-type': 'application/json'},
      );

  static String _pgBytea(Uint8List bytes) => '\\x${bytesToHex(bytes)}';

  static String _pgToHex(String value) =>
      (value.startsWith(r'\x') ? value.substring(2) : value).toLowerCase();

  static Uint8List _fromPgBytea(String value) {
    final String hex = value.startsWith(r'\x') ? value.substring(2) : value;
    return _bytesFromHex(hex);
  }

  static Uint8List _bytesFromHex(String hex) {
    final Uint8List out = Uint8List(hex.length ~/ 2);
    for (int i = 0; i < out.length; i++) {
      out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return out;
  }
}

/// Repositorio de cuarentena en memoria, con fallo inyectable (P0.2).
final class _FakeQuarantineRepo implements QuarantineRepository {
  final Map<String, QuarantinedEnvelope> items = <String, QuarantinedEnvelope>{};
  bool failAll = false;

  void _guard() {
    if (failAll) {
      throw const StorageFailure('cuarentena no disponible');
    }
  }

  @override
  Future<void> save(QuarantinedEnvelope item) async {
    _guard();
    items[item.id.value] = item;
  }

  @override
  Future<void> update(QuarantinedEnvelope item) async {
    _guard();
    items[item.id.value] = item;
  }

  @override
  Future<List<QuarantinedEnvelope>> all() async {
    _guard();
    return items.values.toList(growable: false);
  }

  @override
  Future<void> delete(EnvelopeId id) async => items.remove(id.value);

  @override
  Future<void> deleteExpired(DateTime now) async {
    items.removeWhere(
      (_, QuarantinedEnvelope i) => !i.quarantineExpiresAt.isAfter(now),
    );
  }

  @override
  Future<void> clear() async => items.clear();
}

// -----------------------------------------------------------------------------
// Utilidades de test
// -----------------------------------------------------------------------------
/// Identificador Crockford canónico de 16 bytes, distinto por [seed].
String _id(int seed) => crockfordBase32Encode(
  List<int>.generate(16, (int i) => (seed * 37 + i * 7 + 1) & 0xff),
);

Envelope _envelope({
  required String id,
  required String to,
  required String from,
  required DateTime createdAt,
  Duration ttl = const Duration(hours: 1),
  int ciphertextBytes = 32,
}) => Envelope(
  version: 1,
  id: EnvelopeId(id),
  recipientHint: EnvelopeHint(to),
  senderHint: EnvelopeHint(from),
  createdAt: createdAt,
  ttl: ttl,
  hopLimit: 8,
  ciphertext: Uint8List.fromList(
    List<int>.generate(ciphertextBytes, (int i) => (i * 3 + 1) & 0xff),
  ),
  signature: Uint8List.fromList(List<int>.filled(64, 9)),
  ephemeralPublicKey: Uint8List.fromList(List<int>.filled(32, 3)),
  nonce: Uint8List.fromList(List<int>.filled(24, 5)),
);

/// Hex (32 chars) de los 16 bytes del identificador [seed].
String _idHex(int seed) => bytesToHex(
  Uint8List.fromList(
    List<int>.generate(16, (int i) => (seed * 37 + i * 7 + 1) & 0xff),
  ),
);

/// Fila cruda del relay, para simular sobres ilegibles/anómalos en `fetch`.
///
/// `payloadOverride`/`envelopeIdOverride` permiten que el GET devuelva algo que
/// **no** es un String (p. ej. un `int`), como haría un backend inesperado.
Map<String, Object> _rawRow({
  required int idSeed,
  required String recipientHex,
  required Uint8List payload,
  String senderHex = 'aa',
  Object? payloadOverride,
  Object? envelopeIdOverride,
}) => <String, Object>{
  'idHex': _idHex(idSeed),
  'recipientHex': recipientHex,
  'senderHex': senderHex,
  'payload': payload,
  'createdAt': '2026-01-01T11:00:00.000Z',
  'expiresAt': '2026-01-01T13:00:00.000Z',
  'payloadOverride': ?payloadOverride,
  'envelopeIdOverride': ?envelopeIdOverride,
};

void main() {
  late LibsodiumCryptoProvider crypto;
  late _FakeRelay relay;
  late FakeClock clock;
  final List<SupabaseClient> toDispose = <SupabaseClient>[];

  setUp(() async {
    final sodium = await loadSodiumSumo(libraryPath: resolveLibsodiumPath());
    crypto = LibsodiumCryptoProvider(sodium);
    relay = _FakeRelay(crypto);
    clock = FakeClock(DateTime.utc(2026, 1, 1, 12));
  });

  tearDown(() async {
    for (final SupabaseClient s in toDispose) {
      await s.dispose();
    }
    toDispose.clear();
  });

  /// Nodo A o B: cliente + estado persistente + claves de identidad.
  ({
    SupabaseRelayClient client,
    InMemoryKeyStore store,
    RawKeyPair keys,
  })
  node({
    InMemoryKeyStore? store,
    RawKeyPair? keys,
    Duration pollInterval = const Duration(milliseconds: 10),
    int maxEnvelopeSizeBytes = 65740,
    EnvelopeQuarantine? quarantine,
  }) {
    final RawKeyPair kp =
        keys ?? crypto.signingKeyPairFromSeed(crypto.secureRandomBytes(32));
    final InMemoryKeyStore st = store ?? InMemoryKeyStore();
    final SupabaseClient supabase = SupabaseClient(
      _kUrl,
      _kAnonKey,
      httpClient: relay.client,
      postgrestOptions: const PostgrestClientOptions(
        retryEnabled: false,
        requestTimeout: Duration(seconds: 2),
      ),
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    toDispose.add(supabase);
    final SupabaseRelayClient client = SupabaseRelayClient(
      supabase: supabase,
      crypto: crypto,
      codec: EnvelopeCodecV1(),
      stateStore: st,
      signingKey: PublicSigningKey(kp.publicKey),
      signingSecretKey: () => kp.secretKey,
      clock: clock,
      pollInterval: pollInterval,
      maxEnvelopeSizeBytes: maxEnvelopeSizeBytes,
      useRealtime: false,
      quarantine: quarantine,
    );
    return (client: client, store: st, keys: kp);
  }

  test('start enrola el dispositivo (T4) y es idempotente', () async {
    final a = node();
    await a.client.start();
    expect(a.client.deviceId, isNotNull);
    expect(a.client.deviceId!.length, 26);
    expect(relay.devices, hasLength(1));
    expect(relay.devices.values.single['hintHex'], isNotNull);

    await a.client.start(); // no-op
    expect(relay.devices, hasLength(1));

    await a.client.dispose();
  });

  test('error de red en el alta T4 → start lanza TransportUnavailable', () async {
    final a = node();
    relay.failFunctions = true;
    await expectLater(a.client.start(), throwsA(isA<TransportUnavailable>()));
    expect(relay.devices, isEmpty);
    await a.client.dispose();
  });

  test('deposit → fetch conserva el payload byte-a-byte (relay ciego)', () async {
    final a = node();
    final b = node();
    await a.client.start();
    await b.client.start();

    final env = _envelope(
      id: _id(1),
      to: relay.hintOf(b.keys.publicKey),
      from: relay.hintOf(a.keys.publicKey),
      createdAt: clock.now(),
    );
    expect(await a.client.deposit(env), RelayDepositOutcome.accepted);

    // El relay custodia exactamente los bytes del Envelope v1 (Header‖Ct‖Sig).
    final EnvelopeCodecV1 codec = EnvelopeCodecV1();
    expect(relay.envelopes, hasLength(1));
    expect(
      bytesToHex(relay.envelopes.single['payload']! as Uint8List),
      bytesToHex(codec.encode(env)),
    );

    final List<Envelope> got = await b.client.fetch();
    expect(got, hasLength(1));
    expect(got.single.id, env.id);
    expect(got.single.recipientHint, env.recipientHint);
    expect(got.single.senderHint, env.senderHint);
    expect(got.single.ciphertext, equals(env.ciphertext));
    expect(bytesToHex(codec.encode(got.single)), bytesToHex(codec.encode(env)));

    await a.client.dispose();
    await b.client.dispose();
  });

  test('aislamiento A/B: A no ve el buzón de B', () async {
    final a = node();
    final b = node();
    await a.client.start();
    await b.client.start();

    await a.client.deposit(
      _envelope(
        id: _id(2),
        to: relay.hintOf(b.keys.publicKey),
        from: relay.hintOf(a.keys.publicKey),
        createdAt: clock.now(),
      ),
    );

    expect(await b.client.fetch(), hasLength(1));
    expect(await a.client.fetch(), isEmpty); // A no lee el buzón de B

    await a.client.dispose();
    await b.client.dispose();
  });

  test('ack borra el sobre del buzón (T7)', () async {
    final a = node();
    final b = node();
    await a.client.start();
    await b.client.start();

    final env = _envelope(
      id: _id(3),
      to: relay.hintOf(b.keys.publicKey),
      from: relay.hintOf(a.keys.publicKey),
      createdAt: clock.now(),
    );
    await a.client.deposit(env);
    expect(await b.client.fetch(), hasLength(1));

    await b.client.ack(env.id);
    expect(await b.client.fetch(), isEmpty);
    expect(relay.envelopes, isEmpty);

    await a.client.dispose();
    await b.client.dispose();
  });

  test('dedup: depositar dos veces el mismo envelopeId no duplica (T9)', () async {
    final a = node();
    final b = node();
    await a.client.start();
    await b.client.start();

    final env = _envelope(
      id: _id(4),
      to: relay.hintOf(b.keys.publicKey),
      from: relay.hintOf(a.keys.publicKey),
      createdAt: clock.now(),
    );
    expect(await a.client.deposit(env), RelayDepositOutcome.accepted);
    expect(await a.client.deposit(env), RelayDepositOutcome.accepted);
    expect(relay.envelopes, hasLength(1));
    expect(await b.client.fetch(), hasLength(1));

    await a.client.dispose();
    await b.client.dispose();
  });

  test('rechaza localmente sobres que exceden el tamaño máximo', () async {
    final a = node(maxEnvelopeSizeBytes: 200);
    await a.client.start();

    final env = _envelope(
      id: _id(5),
      to: relay.hintOf(a.keys.publicKey),
      from: relay.hintOf(a.keys.publicKey),
      createdAt: clock.now(),
    );
    expect(await a.client.deposit(env), RelayDepositOutcome.rejected);
    expect(relay.envelopes, isEmpty);

    await a.client.dispose();
  });

  test('rechaza localmente un sobre ya expirado (T10)', () async {
    final a = node();
    await a.client.start();

    final env = _envelope(
      id: _id(6),
      to: relay.hintOf(a.keys.publicKey),
      from: relay.hintOf(a.keys.publicKey),
      createdAt: clock.now().subtract(const Duration(hours: 2)),
    );
    expect(await a.client.deposit(env), RelayDepositOutcome.rejected);
    expect(relay.envelopes, isEmpty);

    await a.client.dispose();
  });

  test('error de red en deposit → unavailable (reintentable)', () async {
    final a = node();
    await a.client.start();

    relay.failRest = true;
    final env = _envelope(
      id: _id(7),
      to: relay.hintOf(a.keys.publicKey),
      from: relay.hintOf(a.keys.publicKey),
      createdAt: clock.now(),
    );
    expect(await a.client.deposit(env), RelayDepositOutcome.unavailable);

    await a.client.dispose();
  });

  test('error de red en fetch/ack → TransportUnavailable', () async {
    final a = node();
    await a.client.start();

    relay.failRest = true;
    await expectLater(a.client.fetch(), throwsA(isA<TransportUnavailable>()));

    relay.failRest = true;
    await expectLater(
      a.client.ack(EnvelopeId(_id(8))),
      throwsA(isA<TransportUnavailable>()),
    );

    await a.client.dispose();
  });

  test('las excepciones no filtran el contenido del sobre', () async {
    final a = node();
    await a.client.start();

    final env = _envelope(
      id: _id(9),
      to: relay.hintOf(a.keys.publicKey),
      from: relay.hintOf(a.keys.publicKey),
      createdAt: clock.now(),
    );
    final String ctHex = bytesToHex(env.ciphertext);

    relay.failRest = true;
    try {
      await a.client.fetch();
      fail('fetch debía lanzar');
    } on TransportUnavailable catch (e) {
      expect(e.toString(), isNot(contains(ctHex)));
      expect(e.toString(), isNot(contains(bytesToHex(env.signature))));
    }

    await a.client.dispose();
  });

  test('incoming y peers emiten por polling sin duplicar', () async {
    final a = node();
    final b = node(pollInterval: const Duration(milliseconds: 10));
    await a.client.start();
    await b.client.start();

    final List<Envelope> received = <Envelope>[];
    final List<EnvelopeHint> peers = <EnvelopeHint>[];
    final StreamSubscription<Envelope> subIn = b.client.incoming.listen(
      received.add,
    );
    final StreamSubscription<EnvelopeHint> subPeers = b.client.peers.listen(
      peers.add,
    );

    final env = _envelope(
      id: _id(10),
      to: relay.hintOf(b.keys.publicKey),
      from: relay.hintOf(a.keys.publicKey),
      createdAt: clock.now(),
    );
    await a.client.deposit(env);

    // Deja correr varios ciclos de polling.
    await Future<void>.delayed(const Duration(milliseconds: 120));

    expect(received, hasLength(1));
    expect(received.single.id, env.id);
    expect(peers, hasLength(1));
    expect(peers.single.value, relay.hintOf(a.keys.publicKey));

    await subIn.cancel();
    await subPeers.cancel();
    await a.client.dispose();
    await b.client.dispose();
  });

  test('la sesión y el deviceId sobreviven un reinicio', () async {
    final InMemoryKeyStore store = InMemoryKeyStore();
    final RawKeyPair keys = crypto.signingKeyPairFromSeed(
      crypto.secureRandomBytes(32),
    );

    final first = node(store: store, keys: keys);
    await first.client.start();
    final String? deviceId = first.client.deviceId;
    expect(deviceId, isNotNull);
    expect(relay.devices, hasLength(1));
    await first.client.stop();

    final second = node(store: store, keys: keys);
    await second.client.start();
    expect(second.client.deviceId, deviceId);
    expect(relay.devices, hasLength(1)); // mismo dispositivo, no se duplica

    await second.client.dispose();
  });

  group('P0.1 · fetch acusa solo lo estructural (rompe el bucle)', () {
    test('fila estructuralmente inválida: se acusa y deja de redescargarse', () async {
      final b = node(pollInterval: const Duration(hours: 1));
      await b.client.start();

      relay.envelopes.add(
        _rawRow(
          idSeed: 11,
          recipientHex: relay.hintHexOf(b.keys.publicKey),
          payload: Uint8List.fromList(List<int>.filled(10, 7)), // < mínimo
        ),
      );

      expect(await b.client.fetch(), isEmpty);
      expect(relay.envelopes, isEmpty); // acusada: borrada del buzón

      // Segundo ciclo: ya no se redescarga (no hay bucle durante el TTL).
      expect(await b.client.fetch(), isEmpty);
      expect(relay.envelopes, isEmpty);

      await b.client.dispose();
    });

    test('versión no soportada: NO se acusa (cuarentena)', () async {
      final b = node(pollInterval: const Duration(hours: 1));
      await b.client.start();

      final Uint8List payload = Uint8List(kMinEnvelopeBytes);
      payload[0] = 2; // versión desconocida
      relay.envelopes.add(
        _rawRow(
          idSeed: 12,
          recipientHex: relay.hintHexOf(b.keys.publicKey),
          payload: payload,
        ),
      );

      expect(await b.client.fetch(), isEmpty);
      expect(relay.envelopes, hasLength(1)); // conservada (no se destruye)

      await b.client.dispose();
    });

    test('payload no-String: NO se acusa (no se identifica con seguridad)', () async {
      final b = node(pollInterval: const Duration(hours: 1));
      await b.client.start();

      relay.envelopes.add(
        _rawRow(
          idSeed: 13,
          recipientHex: relay.hintHexOf(b.keys.publicKey),
          payload: Uint8List(4),
          payloadOverride: 12345, // el backend devolvió algo que no es bytea
        ),
      );

      expect(await b.client.fetch(), isEmpty);
      expect(relay.envelopes, hasLength(1)); // conservada

      await b.client.dispose();
    });

    test('sin envelope_id legible: NO se acusa a ciegas', () async {
      final b = node(pollInterval: const Duration(hours: 1));
      await b.client.start();

      relay.envelopes.add(
        _rawRow(
          idSeed: 14,
          recipientHex: relay.hintHexOf(b.keys.publicKey),
          payload: Uint8List.fromList(List<int>.filled(10, 7)),
          envelopeIdOverride: 999,
        ),
      );

      expect(await b.client.fetch(), isEmpty);
      expect(relay.envelopes, hasLength(1)); // conservada

      await b.client.dispose();
    });
  });

  group('P0.2 · fetch traslada custodia (cuarentena)', () {
    EnvelopeQuarantine engine(_FakeQuarantineRepo repo) => EnvelopeQuarantine(
      repository: repo,
      clock: clock,
      appBuild: 0,
      identityFingerprint: 'me',
    );

    test('versión no soportada: se custodia localmente y se acusa el relay',
        () async {
      final repo = _FakeQuarantineRepo();
      final b = node(
        pollInterval: const Duration(hours: 1),
        quarantine: engine(repo),
      );
      await b.client.start();

      final Uint8List payload = Uint8List(kMinEnvelopeBytes);
      payload[0] = 2; // versión desconocida → cuarentena
      relay.envelopes.add(
        _rawRow(
          idSeed: 21,
          recipientHex: relay.hintHexOf(b.keys.publicKey),
          payload: payload,
        ),
      );

      expect(await b.client.fetch(), isEmpty);
      expect(repo.items, hasLength(1)); // custodiado localmente
      expect(relay.envelopes, isEmpty); // acusado: traslado de custodia

      await b.client.dispose();
    });

    test('si la custodia falla: NO se acusa y la fila queda en el relay',
        () async {
      final repo = _FakeQuarantineRepo()..failAll = true;
      final b = node(
        pollInterval: const Duration(hours: 1),
        quarantine: engine(repo),
      );
      await b.client.start();

      final Uint8List payload = Uint8List(kMinEnvelopeBytes);
      payload[0] = 2;
      relay.envelopes.add(
        _rawRow(
          idSeed: 22,
          recipientHex: relay.hintHexOf(b.keys.publicKey),
          payload: payload,
        ),
      );

      expect(await b.client.fetch(), isEmpty);
      expect(repo.items, isEmpty);
      expect(relay.envelopes, hasLength(1)); // permanece para reintento

      await b.client.dispose();
    });
  });
}
