// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/domain/contracts/repositories.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/message.dart';
import 'package:qbola/domain/models/outbox_entry.dart';
import 'package:qbola/domain/models/transport.dart';
import 'package:qbola/domain/services/outbox_scheduler.dart';

/// Implementación real del [OutboxScheduler] (P2.3).
///
/// Drena la cola de salida: toma las entradas **accionables**
/// ([OutboxRepository.due]), sella y deposita el mensaje, y según el resultado:
///  - aceptado / entregado → `waitingAck` (el relay acusó el sobre: un tick);
///  - error / inalcanzable → `retryWait` con **backoff exponencial** y jitter;
///  - rechazado → `failed` (permanente);
///  - expirado (TTL, 24 h) → `expired`.
///
/// **Idempotencia:** el `envelopeId` es determinista (deriva del `messageId`),
/// así que reintentar re-sella el mismo sobre y el relay lo descarta por clave
/// (T9); el receptor deduplica por `messageId`. Reintentar **nunca** duplica.
///
/// **Offline:** si [isOnline] devuelve `false`, el tick **no toca** la cola (no
/// quema intentos); al volver la conexión, el siguiente tick reanuda.
final class OutboxDrainer implements OutboxScheduler {
  OutboxDrainer({
    required OutboxRepository outbox,
    required MessageRepository messages,
    required Future<SendResult> Function(Message message) send,
    required Clock clock,
    bool Function()? isOnline,
    Duration interval = const Duration(seconds: 5),
    int batchSize = 50,
    Duration entryTtl = const Duration(hours: 24),
    Duration maxBackoff = const Duration(minutes: 5),
    Duration Function(int attempts)? backoff,
  }) : _outbox = outbox,
       _messages = messages,
       _send = send,
       _clock = clock,
       _isOnline = isOnline ?? _alwaysOnline,
       _interval = interval,
       _batchSize = batchSize,
       _entryTtl = entryTtl,
       _backoff =
           backoff ??
           ((int attempts) =>
               _exponentialBackoff(attempts, maxBackoff: maxBackoff));

  final OutboxRepository _outbox;
  final MessageRepository _messages;
  final Future<SendResult> Function(Message message) _send;
  final Clock _clock;
  final bool Function() _isOnline;
  final Duration _interval;
  final int _batchSize;

  /// Vigencia de una entrada desde su primer intento. Pasado el TTL, la entrada
  /// pasa a `expired` y deja de intentarse.
  final Duration _entryTtl;

  /// Estrategia de retroceso entre reintentos (inyectable en tests).
  final Duration Function(int attempts) _backoff;

  final StreamController<OutboxEntry> _updates =
      StreamController<OutboxEntry>.broadcast();

  Timer? _timer;
  bool _running = false;
  bool _ticking = false;
  bool _kickAgain = false;

  /// Cambios de estado de la cola, para que la UI refleje el envío real.
  Stream<OutboxEntry> get updates => _updates.stream;

  /// `true` si el ciclo periódico está activo.
  bool get isRunning => _running;

  @override
  Future<void> start() async {
    if (_running) {
      return;
    }
    _running = true;
    _timer = Timer.periodic(_interval, (Timer _) => unawaited(tick()));
    unawaited(tick());
  }

  @override
  Future<void> stop() async {
    if (!_running) {
      return;
    }
    _running = false;
    _timer?.cancel();
    _timer = null;
  }

  /// Pide un tick inmediato (p. ej. al encolar un mensaje o recuperar la red).
  ///
  /// Si ya hay un tick en curso, se encola **uno** más; no se apilan.
  void kick() {
    if (_ticking) {
      _kickAgain = true;
      return;
    }
    unawaited(tick());
  }

  /// Reanuda **ya** los reintentos en espera (al recuperar la conexión).
  ///
  /// Limpia el `nextAttemptAt` pendiente de cada entrada `retryWait` y drena, de
  /// modo que tras una caída larga no haya que esperar a que venza el backoff.
  Future<void> resumeNow() async {
    try {
      final List<OutboxEntry> waiting = await _outbox.retries(limit: _batchSize);
      for (final OutboxEntry entry in waiting) {
        await _outbox.update(entry.copyWith(clearNextAttemptAt: true));
      }
    } catch (error) {
      _diag('resumeNow falló: $error');
    }
    if (_ticking) {
      _kickAgain = true;
    } else {
      await tick();
    }
  }

  @override
  Future<void> tick() async {
    if (_ticking) {
      return;
    }
    if (!_isOnline()) {
      // Sin conexión: no se toca la cola para no quemar intentos.
      return;
    }
    _ticking = true;
    // Si el ciclo periódico se detiene a mitad de un tick, se corta el drenaje.
    // Un tick directo (tests, kick) siempre drena por completo.
    final bool periodic = _running;
    try {
      await _sweepExpired();
      final List<OutboxEntry> due = await _outbox.due(
        _clock.now(),
        limit: _batchSize,
      );
      for (final OutboxEntry entry in due) {
        if (periodic && !_running) {
          break;
        }
        await _attempt(entry);
      }
    } catch (error) {
      _diag('tick falló: $error');
    } finally {
      _ticking = false;
      if (_kickAgain) {
        _kickAgain = false;
        unawaited(tick());
      }
    }
  }

  /// Libera recursos (detiene el ciclo y cierra el stream de cambios).
  Future<void> dispose() async {
    await stop();
    await _updates.close();
  }

  /// Un intento de envío sobre [entry].
  Future<void> _attempt(OutboxEntry entry) async {
    // La vigencia arranca en el primer intento.
    final OutboxEntry base = entry.expiresAt == null
        ? entry.copyWith(expiresAt: _clock.now().add(_entryTtl))
        : entry;

    final Message? message = await _messages.findById(base.messageId);
    if (message == null) {
      // Mensaje ausente (p. ej. chat vaciado): no hay nada que enviar.
      await _outbox.remove(base.messageId);
      _emit(base.copyWith(state: OutboxState.failed, clearNextAttemptAt: true));
      return;
    }

    final OutboxEntry sending = base.copyWith(state: OutboxState.sending);
    await _outbox.update(sending);
    _emit(sending);

    SendResult result;
    try {
      result = await _send(message);
    } catch (error) {
      result = SendError('$error');
    }
    if (result is! SendAccepted && result is! SendDelivered) {
      _diag('envío no aceptado (${base.messageId.value}): $result');
    }

    final OutboxEntry next = switch (result) {
      SendAccepted() || SendDelivered() => sending.copyWith(
        state: OutboxState.waitingAck,
        clearNextAttemptAt: true,
      ),
      SendRejected() => sending.copyWith(
        state: OutboxState.failed,
        clearNextAttemptAt: true,
      ),
      SendUnreachable() || SendError() => _withRetry(sending),
    };

    await _outbox.update(next);
    _emit(next);
  }

  /// Programa un reintento con backoff creciente según [OutboxEntry.attempts].
  OutboxEntry _withRetry(OutboxEntry entry) {
    final int attempts = entry.attempts + 1;
    return entry.copyWith(
      state: OutboxState.retryWait,
      attempts: attempts,
      nextAttemptAt: _clock.now().add(_backoff(attempts)),
    );
  }

  /// Marca como `expired` las entradas que superaron su TTL.
  Future<void> _sweepExpired() async {
    final List<OutboxEntry> expired = await _outbox.expired(
      _clock.now(),
      limit: _batchSize,
    );
    for (final OutboxEntry entry in expired) {
      final OutboxEntry next = entry.copyWith(
        state: OutboxState.expired,
        clearNextAttemptAt: true,
      );
      await _outbox.update(next);
      _emit(next);
    }
  }

  void _emit(OutboxEntry entry) {
    if (!_updates.isClosed) {
      _updates.add(entry);
    }
  }
}

bool _alwaysOnline() => true;

/// Backoff exponencial (2^(n-1) s) con tope y ±20 % de jitter.
///
/// El jitter evita que varios dispositivos reintenten al unísono tras una caída.
Duration _exponentialBackoff(
  int attempts, {
  required Duration maxBackoff,
}) {
  final int exponent = (attempts - 1).clamp(0, 20);
  final int cappedSeconds = min(1 << exponent, maxBackoff.inSeconds);
  final int jitterRange = max(1, (cappedSeconds * 0.2).round());
  final int jitter = _random.nextInt(jitterRange * 2 + 1) - jitterRange;
  return Duration(seconds: max(1, cappedSeconds + jitter));
}

final Random _random = Random();

/// Diagnóstico del outbox, **solo en debug**.
void _diag(String message) {
  assert(() {
    debugPrint('[QBOLA-OUTBOX] $message');
    return true;
  }());
}
