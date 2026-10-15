# Registro de llamadas

Estado: **implementado**. La bitácora es **local** (no se sincroniza con nadie) y
se muestra en dos sitios: la pestaña **Llamadas** y, intercalado, en la
**conversación**.

> `docs/p2-6-llamadas-voz.md` documenta el **protocolo** de llamadas; este
> documento cubre su **registro**.

## 1. Modelo

`lib/domain/models/call_log.dart` (Dart puro):

- `enum CallDirection { outgoing, incoming }` — sentido de la llamada.
- `enum CallOutcome { completed, missed, rejected, busy, canceled, noAnswer, failed }`
  — resultado, con `label`, `wasConnected` (solo `completed`) e `isMissed`
  (no atendida: `missed`, `noAnswer`, `rejected`).
- `class CallLogEntry` — `id` (el `callId`), `contactId`, `alias` (snapshot del
  nombre en el momento de la llamada), `direction`, `outcome`, `at`
  (fin de la llamada) y `duration` (hablada). `description` compone el texto
  («Llamada saliente · 2:31», «Llamada perdida»…).
- `callOutcomeFrom({state, outgoing, wasConnected})` — deriva el `CallOutcome`
  desde el estado **terminal** de la máquina de estados.
- `formatCallDuration(Duration)` — `m:ss` o `h:mm:ss`.

## 2. Persistencia

`lib/infra/storage/call_log_store.dart` → `<datos>/call_log.json`.

- Lista **más reciente primero**, tope de `maxEntries = 500` (se recorta).
- Serialización JSON con `at` en **UTC** (`millisecondsSinceEpoch`).
- Escrituras serializadas; un archivo corrupto se trata como vacío.
- **No se cifra**: son marcas de llamadas (contacto, sentido, duración y hora),
  no contenido de audio. La mensajería y su E2E no se tocan.

## 3. Controlador

`lib/app/call_log_controller.dart` (`ChangeNotifier`):

- `load()` lee el disco una sola vez; `entries` expone la lista inmutable.
- `record(entry)` es **idempotente por `id`**: repetir el mismo evento no
  duplica la entrada (prepend en memoria + persistencia).
- `forContact(contactId)` filtra por contacto (lo usa el chat).
- `clear()` vacía la bitácora.
- Se instancia en `OnboardingController.callLog` y se descarga con el resto.

## 4. Emisión (desde la llamada)

`lib/app/call_controller.dart` recibe `onCallLog` y llama a `_emitCallLog()` al
entrar en **cualquier estado terminal** (`ended`, `rejected`, `busy`, `failed`,
`timeout`), una sola vez por llamada:

- El **sentido** se fija al arrancar (`call()` → saliente, `_handleInvitation` →
  entrante).
- `_wasConnected` se marca al entrar en `connected` (media establecida).
- La **duración** se captura al inicio del `_teardown()` (antes de resetear el
  cronómetro).
- El resultado se deduce con `callOutcomeFrom(...)`; en `ended` sin conectar es
  `canceled` (saliente) o `missed` (entrante).
- El `callId` es el `id` de la entrada (dedupe natural). El registro es
  **best-effort**: si el callback falla, la llamada no se ve afectada.

`QbolaShell._buildCalls()` cablea `onCallLog: controller.callLog.record`.

## 5. Presentación

- **Pestaña Llamadas** (`lib/ui/shell/calls_groups_screens.dart`): lista con
  avatar, nombre, icono de sentido y `description · hora` (`HH:mm` hoy · «Ayer» ·
  `d/M`). Tocar la fila abre la conversación; el botón de la derecha **vuelve a
  llamar**. Vacío → estado vacío.
- **Conversación** (`lib/ui/chat/chat_screen.dart`): las entradas del contacto se
  **intercalan por fecha** con los mensajes como líneas de sistema centradas
  (icono + descripción + hora). No aparecen durante una búsqueda dentro del chat.
