# Presencia (en línea / última vez)

Estado **en línea** de los contactos, respetando el ajuste
**Ajustes → Privacidad → Estado en línea** (Todos / Solo mis contactos / Nadie).

## 1 · Idea

El relay es **ciego**: no conoce la lista de contactos ni el contenido. Para la
presencia solo guarda, por dispositivo:

- `devices.last_seen_at` — instante del último latido;
- `devices.online_visibility` — `everyone` | `contacts` | `nobody`.

No viaja nada por el protocolo E2E: la presencia es **metadato** del relay.

## 2 · Servidor (`supabase/migrations/0035_relay_presence.sql`)

| Objeto | Para qué |
|---|---|
| `devices.last_seen_at` | Último latido. `NULL` = nunca o no publicado. |
| `devices.online_visibility` | Quién puede verlo (por defecto `contacts`). |
| `presence_ping(p_visibility)` | Publica (o retira, con `nobody`) la presencia **propia**. |
| `presence_of(p_hint)` | Devuelve `shares` + `seen_at` de un hint concreto. |

`presence_of` solo responde a **dispositivos enrolados** (existe fila propia en
`devices`) y como mucho devuelve una fila.

## 3 · Cliente

- `lib/domain/contracts/presence_service.dart` — puerto + `PresenceSnapshot`.
- `lib/infra/presence/supabase_presence_service.dart` — RPC sobre el **mismo**
  cliente del relay (comparte sesión anónima).
- `lib/app/presence_controller.dart` — latido + consulta periódica (45 s);
  ventana de «en línea» de 80 s (tolera un ciclo perdido).
- `PresenceScope` — expone el controlador a todo el árbol (montado **sobre**
  `MaterialApp`, como `CallScope`, para que lo vean las rutas empujadas).

Ciclo de vida: el shell lo arranca al abrir la sesión; en segundo plano
(`AppLifecycleState.paused`) solo **deja de latir** (conserva la última vez:
`pause()`); al cerrar sesión se **retira** la presencia (`stop()` → `nobody`).

## 4 · Privacidad (asumida y documentada)

- `nobody`: no se publica latido y `presence_of` responde `shares = false`:
  indistinguible de «sin datos».
- La consulta es por **hint**, así que solo se puede preguntar por contactos que
  ya se conocen: el relay **no descubre** contactos nuevos.
- Aun así, el relay **sí observa qué hint consulta cada sesión**. Es un metadato
  (grafo de interés) que se asume a cambio de presencia real; no se expone
  contenido. Alternativa sin metadato: inferir «última actividad» de la propia
  mensajería E2E (menos precisa).
- La distinción `everyone` vs `contacts` no puede aplicarla el relay (no conoce
  contactos): en la práctica, quien puede consultarte es quien tiene tu hint.

## 5 · UI

- Punto **verde** en el avatar de la lista de chats y de Contactos.
- Encabezado de la conversación: **«En línea»** o **«Última vez …»**
  (`_lastSeenLabel`); si el contacto no comparte presencia, no se dibuja nada.
- El aviso rojo **«Identidad modificada»** tiene prioridad sobre la presencia.
