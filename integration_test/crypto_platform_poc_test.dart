// ignore_for_file: avoid_print

// Mini-PoC de plataforma del backend criptográfico (condición C4).
//
// Objetivo: verificar en un dispositivo o emulador REAL que libsodium carga y
// funciona con las mismas garantías que en escritorio, y medir Argon2id.
//
// Reutiliza la MISMA suite de contrato que se ejecuta en escritorio
// (test/infra/crypto/crypto_provider_contract.dart).
//
// Ejecución (con un dispositivo/emulador conectado):
//   flutter devices
//   flutter test integration_test/crypto_platform_poc_test.dart -d <deviceId>
//
// MECÁNICA DE MEDICIÓN (aislamiento y diagnóstico):
//   Cada medición de Argon2id se ejecuta en un ISOLATE PROPIO, con un timeout
//   real. Así:
//   - una operación pesada no bloquea el isolate principal ni deja el test
//     "incompleto";
//   - no hay estado/recurso retenido entre perfiles (cada uno arranca limpio);
//   - un timeout permite MATAR el isolate y reportar con precisión;
//   - todo intento registra inicio, fin, duración, excepción y timeout.
//
// POLÍTICA:
//   - `interactive` y `moderate`: OBLIGATORIOS. Si fallan o exceden su límite,
//     el PoC FALLA y se imprime `QBOLA_POC argon2id[...] FAILED reason=...`.
//   - `sensitive` (1 GiB): EXPLORATORIO. Pre-chequeo de memoria + try/catch;
//     puede reportar SKIPPED. No se elimina.
//
// No forma parte del runtime de la aplicación.

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';
import 'package:sodium/sodium_sumo.dart';

import '../test/infra/crypto/crypto_provider_contract.dart';

/// Perfiles Argon2id que deben medirse siempre.
const List<String> _requiredProfiles = <String>['interactive', 'moderate'];

/// Perfil exploratorio que puede degradarse a SKIPPED por recursos.
const String _exploratoryProfile = 'sensitive';

/// Contraseña de prueba (no es un secreto real).
const String _testPassword = 'contrasena-de-prueba';

/// Margen de memoria libre exigido antes de intentar el perfil exploratorio.
const int _exploratoryHeadroomBytes = 256 * 1024 * 1024;

/// Límites de tiempo por perfil. No se usan para "ocultar" lentitud: sirven
/// para convertir un cuelgue en un resultado explícito y accionable.
const Duration _requiredTimeout = Duration(seconds: 60);
const Duration _exploratoryTimeout = Duration(seconds: 120);

/// Resultado de una medición aislada de Argon2id.
typedef _Outcome = ({
  bool ok,
  int ops,
  int mem,
  int startMs,
  int endMs,
  int durationMs,
  int length,
  String? error,
});

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  Future<LibsodiumCryptoProvider> createProvider() async =>
      LibsodiumCryptoProvider(await loadSodiumSumo());

  // 1) Misma suite de contrato que en escritorio.
  runCryptoProviderContractTests(
    backendName: 'libsodium@${Platform.operatingSystem}',
    createProvider: createProvider,
  );

  // 2) Mediciones propias de la plataforma.
  group('Platform PoC', () {
    test('libsodium: capacidades y aviso', () async {
      final crypto = LibsodiumCryptoProvider(await loadSodiumSumo());
      print(
        'QBOLA_POC platform=${Platform.operatingSystem} '
        'os=${Platform.operatingSystemVersion} '
        'aeadKeyBytes=${crypto.aeadKeyBytes} '
        'aeadNonceBytes=${crypto.aeadNonceBytes}',
      );
      print(
        'QBOLA_POC nota=los resultados en emulador x64 NO fijan los parámetros '
        'móviles definitivos; se fijarán tras medir en dispositivos ARM64 reales.',
      );
      expect(crypto.aeadKeyBytes, 32);
      expect(crypto.aeadNonceBytes, 24);
      expect(crypto.passwordSaltBytes, isPositive);
    });

    // Un test INDEPENDIENTE por perfil obligatorio. Un fallo aquí es un fallo
    // real del PoC: se imprime FAILED y se hace fallar el test.
    for (final name in _requiredProfiles) {
      test('Argon2id obligatorio: $name', () async {
        final sodium = await loadSodiumSumo();
        final limits = _limitsFor(sodium, name);

        final outcome = await _measureIsolated(
          ops: limits.ops,
          mem: limits.mem,
          timeout: _requiredTimeout,
        );
        _logOutcome(name, outcome);

        if (!outcome.ok) {
          fail('QBOLA_POC argon2id[$name] FAILED reason=${outcome.error}');
        }
        expect(outcome.length, 32);
      });
    }

    // Perfil EXPLORATORIO (opcional): puede degradarse a SKIPPED.
    test('Argon2id exploratorio: sensitive (opcional)', () async {
      final sodium = await loadSodiumSumo();
      final limits = _limitsFor(sodium, _exploratoryProfile);
      final available = _availableMemoryBytes();
      final requiredBytes = limits.mem + _exploratoryHeadroomBytes;

      if (available != null && available < requiredBytes) {
        _logSkipped(availableBytes: available, requiredBytes: requiredBytes);
        return;
      }

      final outcome = await _measureIsolated(
        ops: limits.ops,
        mem: limits.mem,
        timeout: _exploratoryTimeout,
      );

      if (!outcome.ok) {
        _logSkipped(
          availableBytes: available,
          requiredBytes: requiredBytes,
          reason: outcome.error,
        );
        return;
      }
      _logOutcome(_exploratoryProfile, outcome);
    });
  });
}

/// Devuelve (opsLimit, memLimit) de un perfil de libsodium.
({int ops, int mem}) _limitsFor(SodiumSumo sodium, String name) =>
    switch (name) {
      'interactive' => (
        ops: sodium.crypto.pwhash.opsLimitInteractive,
        mem: sodium.crypto.pwhash.memLimitInteractive,
      ),
      'moderate' => (
        ops: sodium.crypto.pwhash.opsLimitModerate,
        mem: sodium.crypto.pwhash.memLimitModerate,
      ),
      'sensitive' => (
        ops: sodium.crypto.pwhash.opsLimitSensitive,
        mem: sodium.crypto.pwhash.memLimitSensitive,
      ),
      _ => throw ArgumentError.value(name, 'name', 'perfil Argon2id desconocido'),
    };

/// Ejecuta la medición en un isolate propio, con timeout real.
///
/// Si expira, se MATA el isolate (no queda trabajo colgando) y se devuelve un
/// [_Outcome] no exitoso con `error = 'timeout...'`.
Future<_Outcome> _measureIsolated({
  required int ops,
  required int mem,
  required Duration timeout,
}) async {
  final receivePort = ReceivePort();
  final completer = Completer<_Outcome>();
  final subscription = receivePort.listen((dynamic message) {
    if (!completer.isCompleted) {
      completer.complete(message as _Outcome);
    }
  });

  final isolate = await Isolate.spawn(
    _argon2Worker,
    (receivePort.sendPort, ops, mem),
  );

  try {
    return await completer.future.timeout(timeout);
  } on TimeoutException {
    final now = DateTime.now().millisecondsSinceEpoch;
    return (
      ok: false,
      ops: ops,
      mem: mem,
      startMs: now,
      endMs: now,
      durationMs: -1,
      length: 0,
      error: 'timeout after ${timeout.inSeconds}s',
    );
  } finally {
    isolate.kill(priority: Isolate.immediate);
    await subscription.cancel();
    receivePort.close();
  }
}

/// Punto de entrada del isolate de medición. Debe ser de nivel superior.
Future<void> _argon2Worker((SendPort, int, int) args) async {
  final (port, ops, mem) = args;
  final startMs = DateTime.now().millisecondsSinceEpoch;
  try {
    final sodium = await loadSodiumSumo();
    final crypto = LibsodiumCryptoProvider(sodium);
    final password = Uint8List.fromList(utf8.encode(_testPassword));
    final salt = crypto.secureRandomBytes(crypto.passwordSaltBytes);

    final stopwatch = Stopwatch()..start();
    final derived = crypto.passwordDeriveKey(
      password: password,
      salt: salt,
      opsLimit: ops,
      memLimit: mem,
      outputLength: 32,
    );
    stopwatch.stop();

    port.send((
      ok: true,
      ops: ops,
      mem: mem,
      startMs: startMs,
      endMs: DateTime.now().millisecondsSinceEpoch,
      durationMs: stopwatch.elapsedMilliseconds,
      length: derived.length,
      error: null,
    ));
  } catch (error) {
    port.send((
      ok: false,
      ops: ops,
      mem: mem,
      startMs: startMs,
      endMs: DateTime.now().millisecondsSinceEpoch,
      durationMs: -1,
      length: 0,
      error: error.toString(),
    ));
  }
}

void _logOutcome(String name, _Outcome outcome) {
  final start = DateTime.fromMillisecondsSinceEpoch(outcome.startMs);
  final end = DateTime.fromMillisecondsSinceEpoch(outcome.endMs);
  print(
    'QBOLA_POC argon2id[$name] ops=${outcome.ops} '
    'mem=${outcome.mem ~/ (1024 * 1024)}MiB '
    'start=${start.toIso8601String()} end=${end.toIso8601String()} '
    'durationMs=${outcome.durationMs} result=OK',
  );
}

/// Memoria disponible aproximada, en bytes, o `null` si no es fiable.
///
/// Best-effort: `/proc/meminfo` existe en Android/Linux. En plataformas donde
/// no es legible (p. ej. iOS), devuelve `null` y se intentará igual.
int? _availableMemoryBytes() {
  try {
    final file = File('/proc/meminfo');
    if (!file.existsSync()) {
      return null;
    }
    final match = RegExp(
      r'^MemAvailable:\s+(\d+)\s*kB',
      multiLine: true,
    ).firstMatch(file.readAsStringSync());
    if (match == null) {
      return null;
    }
    return int.parse(match.group(1)!) * 1024;
  } catch (_) {
    return null;
  }
}

void _logSkipped({
  required int? availableBytes,
  required int requiredBytes,
  String? reason,
}) {
  final available = availableBytes == null
      ? 'unknown'
      : '${availableBytes ~/ (1024 * 1024)}MiB';
  final required = '${requiredBytes ~/ (1024 * 1024)}MiB';
  final reasonInfo = reason == null ? '' : ' detail=$reason';
  print(
    'QBOLA_POC argon2id[$_exploratoryProfile] SKIPPED '
    'reason=insufficient_memory_or_execution_failure '
    'available=$available required=$required$reasonInfo',
  );
}
