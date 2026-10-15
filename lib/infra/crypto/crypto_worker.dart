/// **PE3 · Isolate trabajador de criptografía pesada.**
///
/// Las operaciones AEAD (XChaCha20-Poly1305) y el hash de integridad (BLAKE2b)
/// sobre **adjuntos** —hasta ~50 MiB— se hacían en el hilo de UI y la congelaban.
/// Este módulo las ejecuta en un **isolate de larga vida** que carga libsodium
/// una sola vez.
///
/// Alcance deliberado: los **sobres E2E** (≤ 64 KB) siguen en el hilo de UI; su
/// coste es despreciable. Aquí solo va lo grande.
///
/// No cambia el protocolo ni el cifrado: el isolate usa la **misma**
/// [LibsodiumCryptoProvider] (mismas primitivas, mismos parámetros).
library;

import 'dart:async';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';
import 'package:sodium/sodium_sumo.dart';

/// Operaciones soportadas por el worker.
const String _opAeadEncrypt = 'aeadEncrypt';
const String _opAeadDecrypt = 'aeadDecrypt';
const String _opGenericHash = 'genericHash';

/// Punto de entrada del isolate (top-level: no captura clausuras).
///
/// Carga libsodium una vez, anuncia su `SendPort` a `config['to']` y atiende
/// peticiones hasta que el isolate se destruye. `config['libraryPath']` permite
/// fijar la ruta de libsodium (los tests la necesitan; en producción es `null`).
Future<void> cryptoWorkerMain(Map<String, Object?> config) async {
  final SendPort toMain = config['to']! as SendPort;
  final String? libraryPath = config['libraryPath'] as String?;
  final SodiumSumo sodium = await loadSodiumSumo(libraryPath: libraryPath);
  final LibsodiumCryptoProvider crypto = LibsodiumCryptoProvider(sodium);

  final ReceivePort requests = ReceivePort();
  toMain.send(requests.sendPort);

  await for (final Object? message in requests) {
    if (message is! Map) {
      continue;
    }
    final int id = message['id']! as int;
    try {
      final Uint8List data = message['data']! as Uint8List;
      final Uint8List? key = message['key'] as Uint8List?;
      final Uint8List? nonce = message['nonce'] as Uint8List?;
      final Uint8List? aad = message['aad'] as Uint8List?;

      final Uint8List result;
      switch (message['op']) {
        case _opAeadEncrypt:
          result = crypto.aeadEncrypt(
            plaintext: data,
            key: key!,
            nonce: nonce!,
            aad: aad!,
          );
        case _opAeadDecrypt:
          result = crypto.aeadDecrypt(
            ciphertext: data,
            key: key!,
            nonce: nonce!,
            aad: aad!,
          );
        case _opGenericHash:
          result = crypto.genericHash(
            message: data,
            outputLength: message['outLen']! as int,
          );
        default:
          throw StateError('operación desconocida: ${message['op']}');
      }
      toMain.send(<String, Object?>{'id': id, 'result': result});
    } catch (error) {
      toMain.send(<String, Object?>{'id': id, 'error': error.toString()});
    }
  }
}

/// Cliente del isolate trabajador. Arranca perezosamente al primer uso.
///
/// Todas las operaciones son **asíncronas**: si el worker no está disponible, el
/// llamador decide el respaldo (ver `AttachmentCache`/`SupabaseFileStore`).
final class CryptoWorker {
  CryptoWorker({this.libraryPath});

  /// Ruta opcional de libsodium para el isolate (los tests la necesitan).
  final String? libraryPath;

  Isolate? _isolate;
  ReceivePort? _receive;
  SendPort? _send;
  Future<SendPort>? _starting;
  final Map<int, Completer<Uint8List>> _pending =
      <int, Completer<Uint8List>>{};
  int _nextId = 1;
  bool _disposed = false;

  /// Cifra en el isolate. Ver [CryptoProvider.aeadEncrypt].
  Future<Uint8List> aeadEncrypt({
    required Uint8List plaintext,
    required Uint8List key,
    required Uint8List nonce,
    required Uint8List aad,
  }) => _run(
    _opAeadEncrypt,
    data: plaintext,
    key: key,
    nonce: nonce,
    aad: aad,
  );

  /// Descifra en el isolate. Ver [CryptoProvider.aeadDecrypt].
  Future<Uint8List> aeadDecrypt({
    required Uint8List ciphertext,
    required Uint8List key,
    required Uint8List nonce,
    required Uint8List aad,
  }) => _run(
    _opAeadDecrypt,
    data: ciphertext,
    key: key,
    nonce: nonce,
    aad: aad,
  );

  /// BLAKE2b en el isolate. Ver [CryptoProvider.genericHash].
  Future<Uint8List> genericHash({
    required Uint8List message,
    required int outputLength,
  }) => _run(_opGenericHash, data: message, outLen: outputLength);

  /// Detiene el isolate y completa con error lo que quedara pendiente.
  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    _isolate?.kill(priority: Isolate.immediate);
    _isolate = null;
    _send = null;
    _receive?.close();
    _receive = null;
    for (final Completer<Uint8List> completer in _pending.values) {
      if (!completer.isCompleted) {
        completer.completeError(StateError('crypto worker detenido'));
      }
    }
    _pending.clear();
  }

  Future<Uint8List> _run(
    String op, {
    required Uint8List data,
    Uint8List? key,
    Uint8List? nonce,
    Uint8List? aad,
    int? outLen,
  }) async {
    if (_disposed) {
      throw StateError('crypto worker detenido');
    }
    final SendPort send = await _ensureStarted();
    final int id = _nextId++;
    final Completer<Uint8List> completer = Completer<Uint8List>();
    _pending[id] = completer;
    send.send(<String, Object?>{
      'id': id,
      'op': op,
      'data': data,
      'key': key,
      'nonce': nonce,
      'aad': aad,
      'outLen': outLen,
    });
    return completer.future;
  }

  Future<SendPort> _ensureStarted() {
    final SendPort? existing = _send;
    if (existing != null) {
      return Future<SendPort>.value(existing);
    }
    return _starting ??= _start();
  }

  Future<SendPort> _start() async {
    final ReceivePort receive = ReceivePort();
    _receive = receive;
    final Completer<SendPort> ready = Completer<SendPort>();

    receive.listen((Object? message) {
      if (message is SendPort) {
        if (!ready.isCompleted) {
          ready.complete(message);
        }
        return;
      }
      if (message is Map) {
        final Completer<Uint8List>? completer =
            _pending.remove(message['id'] as int);
        if (completer == null || completer.isCompleted) {
          return;
        }
        final Object? error = message['error'];
        if (error != null) {
          completer.completeError(StateError(error.toString()));
        } else {
          completer.complete(message['result']! as Uint8List);
        }
      }
    });

    try {
      _isolate = await Isolate.spawn(
        cryptoWorkerMain,
        <String, Object?>{'to': receive.sendPort, 'libraryPath': libraryPath},
        debugName: 'qbola-crypto-worker',
      );
      final SendPort send = await ready.future;
      _send = send;
      return send;
    } catch (_) {
      // Si el arranque falla, permitir un reintento posterior.
      _starting = null;
      _receive?.close();
      _receive = null;
      rethrow;
    }
  }
}
