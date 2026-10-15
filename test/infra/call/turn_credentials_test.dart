import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/infra/call/turn_credentials.dart';
import 'package:supabase/supabase.dart';

/// C8.5i: la petición de credenciales TURN es **best-effort** y con tope de
/// espera. Nunca puede retrasar el inicio de la llamada ni ser un punto único
/// de fallo.
void main() {
  SupabaseClient clientWith(MockClient httpClient) => SupabaseClient(
    'https://example.supabase.co',
    'anon-key',
    httpClient: httpClient,
    authOptions: const AuthClientOptions(autoRefreshToken: false),
  );

  test('endpoint colgado → corta por timeout y devuelve null (STUN)', () async {
    final MockClient hanging = MockClient((http.Request request) {
      // Nunca responde: simula un endpoint que se queda colgado.
      return Completer<http.Response>().future;
    });
    final RelayTurnCredentials source = RelayTurnCredentials(
      supabase: clientWith(hanging),
      clock: FakeClock(DateTime.utc(2026, 1, 1)),
      timeout: const Duration(milliseconds: 50),
    );

    final Stopwatch watch = Stopwatch()..start();
    final TurnCredentials? credentials = await source.get();
    watch.stop();

    expect(credentials, isNull);
    // Debe rendirse cerca del tope, no quedarse esperando.
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
  });

  test('respuesta válida → credenciales y se cachean hasta expirar', () async {
    int requests = 0;
    final MockClient ok = MockClient((http.Request request) async {
      requests++;
      return http.Response(
        jsonEncode(<String, Object>{
          'v': 1,
          'urls': <String>[
            'turn:turn.example.org:3478?transport=udp',
            'turns:turn.example.org:5349?transport=tcp',
          ],
          'username': '1798765400:uid-123',
          'credential': 'ZmFrZS1obWFj',
          'ttl': 1800,
          'expiresAt': '2026-01-01T00:30:00.000Z',
        }),
        200,
        headers: <String, String>{'content-type': 'application/json'},
      );
    });
    final FakeClock clock = FakeClock(DateTime.utc(2026, 1, 1));
    final RelayTurnCredentials source = RelayTurnCredentials(
      supabase: clientWith(ok),
      clock: clock,
      timeout: const Duration(milliseconds: 500),
    );

    final TurnCredentials? first = await source.get();
    expect(first, isNotNull);
    expect(first!.username, '1798765400:uid-123');
    expect(first.urls, hasLength(2));
    expect(first.urls.first, 'turn:turn.example.org:3478?transport=udp');

    // Segunda llamada dentro de la vigencia: usa la caché, no vuelve a pedir.
    await source.get();
    expect(requests, 1);
  });

  test('error del endpoint (404) → null y no rompe la llamada', () async {
    final MockClient notFound = MockClient(
      (http.Request request) async => http.Response(
        jsonEncode(<String, Object>{
          'code': 'NOT_FOUND',
          'message': 'Requested function was not found',
        }),
        404,
        headers: <String, String>{'content-type': 'application/json'},
      ),
    );
    final RelayTurnCredentials source = RelayTurnCredentials(
      supabase: clientWith(notFound),
      clock: FakeClock(DateTime.utc(2026, 1, 1)),
      timeout: const Duration(milliseconds: 500),
    );

    expect(await source.get(), isNull);
  });

  test('respuesta incompleta → null (no se inventan credenciales)', () async {
    final MockClient incomplete = MockClient(
      (http.Request request) async => http.Response(
        jsonEncode(<String, Object>{'v': 1, 'username': 'solo-usuario'}),
        200,
        headers: <String, String>{'content-type': 'application/json'},
      ),
    );
    final RelayTurnCredentials source = RelayTurnCredentials(
      supabase: clientWith(incomplete),
      clock: FakeClock(DateTime.utc(2026, 1, 1)),
      timeout: const Duration(milliseconds: 500),
    );

    expect(await source.get(), isNull);
  });

  test('404 → caché negativa: no repite la petición y se recupera al vencer',
      () async {
    int requests = 0;
    final MockClient notFound = MockClient((http.Request request) async {
      requests++;
      return http.Response(
        jsonEncode(<String, Object>{
          'code': 'NOT_FOUND',
          'message': 'Requested function was not found',
        }),
        404,
        headers: <String, String>{'content-type': 'application/json'},
      );
    });
    final FakeClock clock = FakeClock(DateTime.utc(2026, 1, 1));
    final RelayTurnCredentials source = RelayTurnCredentials(
      supabase: clientWith(notFound),
      clock: clock,
      timeout: const Duration(milliseconds: 500),
    );

    expect(await source.get(), isNull);
    expect(source.lastFailure, TurnUnavailableReason.notDeployed);
    expect(requests, 1);

    // Dentro del plazo: no vuelve a pedir (ahorro de datos).
    await source.get();
    expect(requests, 1);

    // Pasado el plazo se reintenta: si se despliega, TURN vuelve a estar activo.
    clock.advance(kTurnNegativeCacheTtl + const Duration(seconds: 1));
    await source.get();
    expect(requests, 2);
  });

  test('timeout (fallo temporal) → NO se cachea: se reintenta', () async {
    int requests = 0;
    final MockClient hanging = MockClient((http.Request request) {
      requests++;
      return Completer<http.Response>().future;
    });
    final RelayTurnCredentials source = RelayTurnCredentials(
      supabase: clientWith(hanging),
      clock: FakeClock(DateTime.utc(2026, 1, 1)),
      timeout: const Duration(milliseconds: 50),
    );

    expect(await source.get(), isNull);
    expect(source.lastFailure, TurnUnavailableReason.temporary);
    expect(await source.get(), isNull);
    // Un fallo temporal no puede convertirse en una desactivación permanente.
    expect(requests, 2);
  });
}
