# P2.3 — Offline / outbox (reintentos)

Estado: **implementado**; verificado por tests. Prueba en dispositivo pendiente.

## 1. Objetivo

Que el envío sea **fiable y offline-first**: un mensaje compuesto sin conexión (o
cuya primera entrega falla) no se pierde; queda en la **cola de salida** (outbox)
y se reintenta solo, con espera creciente, hasta entregarse al relay.

## 2. Decisiones (cerradas)

| Pregunta | Decisión |
| --- | --- |
| ¿Quién envía? | **Scheduler único**: la app solo **encola** (`createOutgoing`) y hace un *kick*; el `OutboxDrainer` es el único que sella, envía y reintenta. |
| Reintentos | **Backoff exponencial** `2^(n-1) s` con tope de **5 min** y **±20 % de jitter**. Sin límite fijo de intentos. |
| Expiración | Una entrada **caduca a las 24 h** desde su primer intento (TTL por defecto del sobre) y pasa a `expired`. |

## 3. Diseño

### `OutboxDrainer` (`lib/infra/messaging/outbox_drainer.dart`)

Implementa el contrato [`OutboxScheduler`](../lib/domain/services/outbox_scheduler.dart)
(`start` / `stop` / `tick`).

- **Ciclo:** `start()` abre un `Timer.periodic` (5 s) y hace un tick inmediato;
  `kick()` fuerza un tick ya (al encolar o al recuperar red), sin apilar.
- **Tick:** barre las caducadas, toma las entradas **accionables** (`due`), y por
  cada una: `sending` → envía → según el resultado:
  - `SendAccepted` / `SendDelivered` → **`waitingAck`** (el relay acusó el sobre:
    un tick). Los recibos de entrega/lectura son P3/T8.
  - `SendUnreachable` / `SendError` → **`retryWait`** con `attempts+1` y
    `nextAttemptAt = now + backoff(attempts)`.
  - `SendRejected` → **`failed`** (permanente, no reintenta).
  - caducada → **`expired`**.
- **Offline:** si `isOnline()` es `false`, el tick **no toca** la cola (no quema
  intentos). Al volver la conexión, el siguiente tick (o un `kick`) reanuda.
- **Idempotencia:** el `envelopeId` es determinista
  (`BLAKE2b("qbl1-envid"‖recipientHint‖messageId)`), así que re-sellar y
  re-depositar el mismo mensaje choca con la clave del relay (T9, se trata como
  aceptado) y el receptor deduplica por `messageId`. **Reintentar nunca duplica.**

### Contrato del repositorio (`OutboxRepository`)

- `due(now)`: solo entradas **accionables** (`pending`, `queued`, `sending`,
  `retryWait`), no caducadas y con `nextAttemptAt` vencido. Las de estado
  **terminal** se **conservan** en la tabla y hacen de estado del mensaje.
- `expired(now)`: caducadas aún accionables (para marcarlas y depurarlas).
- `findByMessageId`: estado de un mensaje concreto (la UI lo consulta al cargar).

### Estados en la UI

El controlador se suscribe a `OutboxDrainer.updates` y mapea
`OutboxState → MessageState` (`queued`, `sending`, `waitingAck`, `delivered`,
`read`, `expired`, `failed`). Al abrir un chat, el estado de un saliente se lee
de la outbox, así **sobrevive al reinicio**.

## 4. Cableado

- `AppServices.openChat` crea el `OutboxDrainer` (solo con relay) y lo expone en
  [`ChatSession.drainer`](../lib/app/chat_session.dart). El `isOnline` deriva del
  `NetworkMonitor` (`quality != offline`).
- `ConversationsController.load()` lo arranca y se suscribe; `_disposeRelay()` lo
  detiene. `sendText` / `sendAudio` solo encolan y hacen `kick()`.

## 5. Verificación

- `flutter analyze` 🟢 · `flutter test` 🟢 **282** (5 tests nuevos del drainer +
  2 del repositorio).
- Cubierto por tests: éxito → `waitingAck`; error → `retryWait` con backoff;
  rechazo → `failed`; offline → no toca la cola; TTL → `expired`.
- **Pendiente:** prueba en dispositivo (enviar sin conexión y ver el reenvío al
  recuperarla).
