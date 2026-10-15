# PE · Rendimiento, ahorro de datos y batería — plan

> **Estado:** **PE1–PE5 implementados**; **PE8 (apertura de la app y arranque del
> relay) implementado y medido en dispositivo**. PE0 (medición) omitido por
> decisión del usuario.
> **Prioridad del proyecto** (ver `red de nodos.txt` §28): *seguridad + confiabilidad
> + **ahorro de datos** + funcionamiento offline + **bajo consumo de batería** +
> compatibilidad multiplataforma.*
> **Síntoma actual reportado:** los **mensajes tardan en llegar** y las **llamadas
> tardan en establecerse**.
> **Regla:** este documento **congela decisiones**. No se toca el protocolo E2E, el
> cifrado, las RLS del relay ni el contrato de los visores.

---

## 1. Objetivo y alcance

Hacer Qbolá **rápida**, con **bajo consumo de datos** y **batería**, sin degradar
seguridad, confiabilidad ni la experiencia offline. Cuatro frentes aprobados:

1. **Red y ahorro de datos** — polling, realtime, descargas, caché. **Prioridad 1:**
   ataca directamente la latencia de mensajes y llamadas.
2. **Arranque y UI** — primer frame, listas, reconstrucciones.
3. **Cripto fuera del hilo de UI** — AEAD/firma/hashing en isolates.
4. **Base de datos y memoria** — índices, N+1, decodificación de imágenes.

---

## 2. Diagnóstico (hechos, con evidencia)

### 2.1 Red y ahorro de datos

| Qué | Hallazgo | Ubicación |
| --- | --- | --- |
| Polling del relay | **cada 3 s, fijo, sin backoff** | `supabase_relay_client.dart:65,160` |
| `fetch` de sobres | **sin `.limit`** (trae todo lo pendiente) | `supabase_relay_client.dart:263-270` |
| Realtime | canal **broadcast** `qbola-mail`; cada poke dispara un `fetch` inmediato | `supabase_relay_client.dart:473-502` |
| Outbox | **cada 5 s** + backoff por entrada (tope 5 min, ±20 %) | `outbox_drainer.dart:39,92,262-271` |
| Latencia (health) | **cada 15 s** | `network_monitor.dart:62,169` |
| Canales de llamada | **abiertos permanentemente** mientras hay shell (uno por contacto) | `call_signaling.dart:107-128` |
| Reenvío de `offer` | **cada 2 s**; ICE cada ~6 s | `call_controller.dart:53,59,359` |
| Espera de suscripción | hasta **5 s** al estado `subscribed` | `call_signaling.dart:238-241` |
| Descarga de adjuntos | **archivo entero a memoria**, sin rangos ni reanudación | `supabase_file_store.dart:130-177` |
| Caché de adjuntos | persistente cifrada (256 MiB) + política red medida — **ya ayuda** | `attachment_cache.dart`, `attachment_download_policy.dart` |

### 2.2 Arranque y UI

| Qué | Hallazgo | Ubicación |
| --- | --- | --- |
| Ajustes al arranque | **21 lecturas + 21 `jsonDecode`** del mismo `settings.json` antes del primer frame | `settings_controller.dart:244-291`, `settings_store.dart:22-58` |
| Lista de chats | **`ListView` no virtualizado** | `chats_screen.dart:268-283` |
| Reconstrucciones globales | `notifyListeners()` global reconstruye chat y lista varias veces por evento | `conversations_controller.dart:214-229,875-929,1073-1100`; `chat_screen.dart:1122-1132,1237` |
| `conversations` getter | reconstruye y reordena la lista en **cada acceso** | `conversations_controller.dart:213-229` |

### 2.3 Cripto

| Qué | Hallazgo | Ubicación |
| --- | --- | --- |
| **Ningún** isolate | AEAD (XChaCha20-Poly1305), Ed25519 y BLAKE2b corren **síncronos en el hilo de UI** | `libsodium_crypto_provider.dart:149-202`, `envelope_service.dart:134-404` |
| Caché/descarga | `_encrypt`/`_decrypt` + digest sobre el archivo completo, en el hilo de UI | `attachment_cache.dart:388-436` |

### 2.4 Base de datos y memoria

| Qué | Hallazgo | Ubicación |
| --- | --- | --- |
| Índices | **cero índices secundarios** en todas las tablas | `qbola_database.dart:16-169` |
| N+1 anidado | `_loadPersisted` recorre conversaciones × mensajes, con query por mensaje | `conversations_controller.dart:1137-1167` |
| Consultas sin índice | `byConversation`, `due`, `expired`, `deleteExpired`… | `drift_repositories.dart:118-139,213-269,513-518` |
| Imágenes | `Image.memory`/`Image.file` **sin `cacheWidth`/`cacheHeight`** | `file_message_bubble.dart:237-243`, `image_viewer.dart:255-263` |

---

## 3. Hipótesis de latencia (mensajes y llamadas)

- **Mensajes entrantes:** el camino rápido es el **poke de Realtime → `fetch`
  inmediato**. Si el poke no llega (canal no suscrito, token vencido, red en
  segundo plano), el mensaje espera al **polling de 3 s** → hasta ~3 s de retraso.
  El `fetch` **sin `.limit`** y con `order by created_at` agrava el tiempo de la
  consulta cuando el buzón tiene cola.
- **Mensajes salientes:** `kick()` debería enviar ya; si el outbox está en backoff
  por un fallo previo, espera hasta **5 s** entre reintentos.
- **Llamadas:** al entrar al shell se abren **todos** los canales de llamada; si la
  app acaba de arrancar (o volvió del segundo plano), la suscripción puede tardar
  hasta **5 s**, y el reenvío de la `offer` es **cada 2 s**. Eso explica el
  «tarda en establecerse».

Estas hipótesis se **verifican con métricas** en PE0 antes de cambiar nada.

---

## 4. Fases (pequeñas, cada una verde)

### PE0 · Línea base (medición, sin cambios de comportamiento)
- Instrumentar (solo en depuración) y medir:
  - **latencia de entrega**: `deposit` en A → `fetch`/persistencia/UI en B;
  - **latencia de llamada**: `offer` emitida → `incomingCall` en el otro extremo;
  - nº de `fetch` por minuto y tamaño medio de la respuesta;
  - tiempo de arranque hasta primer frame y hasta lista de chats pintada.
- Entregable: `docs/pe-linea-base.md` con números reales (emulador/dispositivo).

### PE1 · Red y ahorro de datos (**prioridad: latencia**) — ✅ implementado
- ✅ **`fetch` con `.limit` (200)**: no traer colas enormes de golpe; con
  `order by created_at` + ACK que borra lo entregado, los ciclos siguientes traen
  el resto (converge).
- ✅ **Polling adaptativo** (autocontenido, no `Timer.periodic`): el poke de
  Realtime es el **camino rápido** (dispara `fetch` inmediato y vuelve al intervalo
  base); en reposo y con el canal suscrito el polling se **espacia hasta 30 s**
  (ahorro); **backoff exponencial** ante errores (hasta 60 s). Sin Realtime, la
  cadencia se mantiene en 3 s para no subir la latencia.
- ◑ **Canal de llamada**: suscripción **en paralelo** al arrancar y **bajo demanda**
  en `send()` (una llamada tras arrancar ya no se pierde). Pendiente: cachear por
  TTL y reenvío de `offer` con ack.
- ✅ **`NetworkMonitor`**: sondeo de latencia **adaptativo** — se espacia de
  15 s hasta 60 s mientras la calidad no cambie y vuelve a 15 s en cuanto hay
  tráfico o cambia la calidad; además se **detiene** al pasar a segundo plano
  (ahí el indicador no se ve y era gasto de datos puro).
- ✅ **Presencia en lote** (migración `0050`): `presence_of_many` responde la
  presencia de **todos** los contactos en **una** llamada (antes era 1 + N
  peticiones HTTPS cada 45 s: 20 contactos ⇒ 20 peticiones por ciclo).
- Criterio: menos peticiones/minuto en reposo **y** latencia de mensaje/llamada
  igual o mejor. (Sin línea base medida: PE0 omitido.)

### PE2 · Arranque y UI — ✅ implementado
- ✅ Leer `settings.json` **una vez** por carga (`SettingsStore.readAll()`; antes
  21 lecturas + 21 `jsonDecode`).
- ✅ `ListView.builder` en la lista de chats (`_ChatRow` para la secuencia mixta).
- ✅ Cachear el getter `conversations` (invalidado en cada `notifyListeners()`).
- ✅ **Coalescer avisos:** `notifyListeners()` agrupa varios cambios del mismo turno
  del bucle de eventos en **una sola** reconstrucción (ráfagas de acuses o estados
  de outbox). Un notificador por-conversación queda como refactor futuro.

### PE3 · Cripto fuera del hilo de UI — ✅ implementado (alcance acotado)
- ✅ **Isolate trabajador de larga vida** (`CryptoWorker`): carga libsodium una vez
  y ejecuta AEAD y BLAKE2b fuera del hilo de UI, con resultados idénticos al
  proveedor síncrono.
- ✅ Conectado a los caminos **pesados**: AEAD + hash de **adjuntos** en
  `AttachmentCache` y `SupabaseFileStore` (hasta ~50 MiB).
- ◑ **Alcance deliberado**: `seal`/`open` de **sobres** (≤ 64 KB) y
  `deriveHint/EnvelopeId` **siguen en el hilo de UI** — su coste es despreciable y
  moverlos cambiaría el contrato síncrono de `CryptoProvider` con más riesgo que
  beneficio. Se revisará solo si aparece un problema real.
- Sin cambios de protocolo, cifrado ni contratos; opt-in con respaldo en línea.

### PE4 · Base de datos y memoria — ✅ implementado
- ✅ **Índices secundarios** (`messages(conversation_id, seq)`,
  `conversations(last_message_at)`, `outbox(state, next_attempt_at)`,
  `outbox(expires_at)`, `delivery_receipts(envelope_id)`,
  `trust_events(contact_id, at)`, `quarantine_envelopes(quarantine_expires_at)`,
  `quarantine_envelopes(identity_fingerprint)`) con **migración v5** aditiva e
  idempotente (`CREATE INDEX IF NOT EXISTS`).
- ✅ **N+1 del outbox resuelto**: `_loadPersisted` resuelve el estado de los
  salientes con una sola consulta (`OutboxRepository.all()`), no una por mensaje.
- ✅ **`cacheWidth`/`cacheHeight`** en la miniatura de la burbuja (`260 px × DPR`).
  La vista de imagen a pantalla completa se deja a resolución completa a propósito
  para no degradar el zoom.

### PE5 · Arranque de la lista de chats — ✅ implementado (arreglo de fondo)
> **Síntoma:** al abrir la app, la lista de chats tarda **demasiado** en verse;
> debería aparecer **enseguida**.
- **Causa:** `ConversationsController.load()` **no avisaba a la UI** hasta terminar
  `_loadPersisted()`, que decodificaba los **cuerpos** de hasta **200 mensajes por
  conversación** (lectura de blob + descifrado AEAD) —de *todas* las
  conversaciones— solo para pintar la lista.
- ✅ **Pasos 1–2 implementados:**
  1. **Aviso incremental** por conversación: la lista aparece **progresivamente**
     en cuanto hay la primera, sin esperar al final del arranque (paso 1).
  2. **Carga ligera para la lista + historial perezoso** (arreglo de fondo): al
     arrancar se carga **solo el último mensaje** por conversación
     (`byConversation(limit: 1)`, preview + no leídos); el historial completo se
     carga al **abrir** el chat vía `ensureHistoryLoaded(Contact)`, recordado en
     `_fullyLoadedContacts` (pasos 2–3).
- ⏳ **Paso 3 (mejorable)**: `_reloadIncoming()` aún puede re-decodificar mensajes
  en cada entrante; hoy se apoya en la carga ligera y en el coalescing de avisos.
  Queda como optimización futura, no bloquea el cierre.
- **Resultado:** la lista de chats se ve **enseguida** al abrir la app.
- Métrica objetivo: lista con datos visible en **< 300 ms** desde el primer frame
  del shell.

### PE8 · Apertura de la app y arranque del relay — ✅ implementado y medido

> **Cómo se midió:** build `--release` con `--dart-define=QBOLA_STARTUP_TRACE=true`
> (marcas `[QBOLA-START]` por logcat) + `am start -W`, en **Redmi 23100RN82L
> (Android 15)**; medianas de **5 arranques en frío**. Detalle en §5.6.

**A. Apertura — la lista descifraba fotos de perfil antiguas.**
- **Causa raíz:** las fotos de perfil guardadas como `image` (de antes de tener
  tipo local propio) que siguen **pendientes en la cola de salida** no se podían
  borrar, y la lista las **descifraba una por una** en cada arranque solo para
  descubrir que estaban ocultas: medido **~50 por conversación**, 343 ms de los
  ~433 ms del «armado».
- ✅ **Reclasificación al vuelo** (`ConversationsController._reclassifyAvatarMessage`):
  si la fila antigua sigue pendiente en la cola, se guarda con el tipo **local**
  `profilePhoto` (no toca el sobre ni la entrega); si ya no está pendiente, se
  borra con su blob (como antes). El arranque siguiente la salta **sin descifrar**.
- ✅ **Canales de notificación fuera del primer frame** (`AppNotifications.warmUpChannels`,
  llamado tras `runApp`). En este equipo midió **neutro** (las llamadas de
  plataforma se serializan igual durante el arranque de la Activity), pero es lo
  correcto por diseño.
- ⛔ **Descartado por medición (revertido):** paralelizar `main()`
  (`Future.wait`/`.wait`) y **adelantar** almacén+conectividad solapándolos con la
  carga de contactos. Ambos **empeoran**: las inicializaciones compiten por el
  mismo hilo y mueven el costo de un sitio a otro sin reducirlo.

**B. Recepción — el alta del dispositivo se repetía en cada arranque.**
- **Causa raíz:** `relay.start` medía **~2 760 ms** y **2 283 ms (83 %)** eran el
  alta T4 (`relay-register-challenge` + `relay_register_commit`), **en cada
  arranque**, aunque el dispositivo ya estuviera registrado. Las RLS del buzón
  (`envelopes`) sí dependen de `devices` por `auth.uid()`, pero esa fila
  **persiste** en el servidor y la sesión se restaura (0 ms).
- ✅ **Verificar en vez de re-enrolar** (`SupabaseRelayClient._deviceRegistered`):
  se persiste la clave del último alta confirmada (`v1|deviceId|pubkey|uid`); si
  coincide, se hace **una** lectura de la propia fila en `devices` (RLS
  `devices_select_own`). Si la fila no está (p. ej. relay reiniciado) o hay error,
  **se enrola igual** — mismo protocolo, misma seguridad.

**C. Instrumentación.** `StartupTrace` se movió a `lib/core/logging/` (Dart puro)
para poder instrumentar `infra` **sin** invertir las dependencias (`app → infra`),
y se añadieron marcas por paso en `openChat`, `relay.start` y el alta.

**D. Llamadas — el teléfono queda listo para recibir antes.**
- **Causa raíz:** los canales de llamada necesitan el **JWT de Realtime**, que
  crea el relay al arrancar — y el relay arranca **después** de cargar la lista de
  chats. `CallSignaling` esperaba el token con un sondeo de 250 ms (medido:
  **500–780 ms** de espera), así que tras abrir la app el teléfono tardaba
  segundos en poder **recibir** una llamada.
- ✅ **Sesión adelantada** (`RelayClient.prepareSession`): la sesión anónima se
  prepara en cuanto hay sesión de chat (antes de `_loadPersisted`), **sin** abrir
  el buzón (sin polling ni Realtime, así que no compite con la carga de la lista);
  `relay.start` la **reutiliza**. El sondeo del token pasa a **50 ms** (solo lee un
  valor en memoria).
- ⏳ **Sin medir de extremo a extremo:** una llamada real necesita un **segundo
  extremo**. El emulador disponible quedó en `OnboardingStage.blocked` (su clave
  de dispositivo no sobrevivió al reinicio, DTO-13), así que el tramo
  `offer → timbra → conectada` **falta probarlo con un segundo teléfono**.

---

## 5. Métricas y verificación

- **Latencia de mensaje** (p50/p95) y **de llamada**, medidas en PE0 y repetidas al
  cerrar cada fase.
- **Peticiones de red/minuto** y **bytes/minuto** en reposo.
- **Frames** de la lista de chats y tiempo de arranque.
- Todo cierre de fase: `flutter analyze` limpio + **suite completa verde**.

### 5.1 · Medición en reposo (emulador, build instrumentada)

Medido con `tool/measure-data.ps1` (netstats por UID) sobre **185 s** sin tocar la app:

| Escenario | Antes | Después | Cambio |
|---|---|---|---|
| Primer plano (reposo) | 54,7 KB ↓ / 32,8 KB ↑ | 26,8 KB ↓ / 26,2 KB ↑ | **≈ −39 %** |
| Extrapolado | ≈ 1,7 MB/h | ≈ 1,0 MB/h | |
| Segundo plano (HOME) | — | **0 B** | Android congela la app; solo push |

**Hallazgo principal:** `dart:io` cierra la conexión ociosa a los **15 s** y los
ciclos del relay van cada 30-120 s, así que **cada petición abría una conexión TLS
nueva** (handshake con certificados ≈ varios KB): el mayor gasto en reposo.
Reutilizarla (keep-alive de 3 min, `buildKeepAliveClient`) recortó casi toda la
bajada. Confirmado con `ss`: **0 conexiones en TIME-WAIT** y varias `ESTAB`
persistentes a Supabase (antes: varias TIME-WAIT y una sola ESTAB).

### 5.2 · Sesión de medición (llamada de voz)

- Media **P2P directa** (srflx→srflx, `relay=false`): **≈ 31 kbps ↓ / 16 kbps ↑**.
- Media ≈ **340 KB ↓ / 175 KB ↑** en 89 s.
- **Overhead del plano de control ≈ ×2** sobre la media (señalización + candidatos
  ICE) → objetivo del punto 2 del plan.
- `turn-credentials` responde **404** (Edge Function no desplegada); la llamada
  siguió igual por STUN/P2P directo.

### 5.3 · Fase 2 · Overhead del plano de control de llamadas

**Auditoría.** La señalización va por **Broadcast de Realtime** por conversación
(`qbola-call-<id>`), sellada AEAD + firmada Ed25519 (un mensaje por señal). Se
detectó: (a) la **`offer` se reenviaba cada 2 s** y, con ella, el **lote completo
de candidatos ICE** en el tick 1 y **cada 3 ticks** — indefinidamente mientras
sonaba; (b) el receptor **ya deduplica** candidatos, así que esos reenvíos eran
gasto puro; (c) `turn-credentials` se pedía en **cada** llamada pese a dar 404.

**Cambios aplicados.**
1. Los reenvíos **se detienen** en cuanto hay **progreso del par** (mismo `callId`:
   `answer` o candidato ICE suyo). Si el lote de candidatos quedó viejo, se
   reenvía **una vez** al confirmar el progreso (cubre al que despierta tarde).
2. Se elimina la **repetición periódica** de candidatos ICE (tick 1 y cada 3
   ticks): ahora van en el trickle inicial y en el primer reenvío.
3. **Caché negativa de TURN**: 404 (no desplegada) se recuerda 10 min; un fallo
   **temporal** (timeout) **no** se cachea. Estado expuesto (`lastFailure`).
4. Despertar: se **conserva siempre** — solo podría omitirse con la garantía de
   que el receptor recibirá la `offer` y hoy no existe (documentado en el código).

**Regresión detectada y corregida (bug real, previo).** El canal de llamada se
unía **antes** de que el relay fijara el token de Realtime → canal **sin
autorizar**: podía **enviar** (el otro teléfono sonaba) pero **no recibía**
nada → las llamadas no conectaban. Ahora se espera a la sesión y se llama a
`realtime.setAuth` antes de unir; el canal reporta `subscribed` (verificado
además con un Broadcast de prueba por la API REST).

**Medición (mismo dispositivo: emulador; 15 s de timbre y llamada conectada).**

| Métrica | Antes | Después |
|---|---|---|
| Lotes de candidatos ICE re-entregados (timbre) | 4 (tick 1 + cada 6 s) | **2** (inicial + tick 1) |
| Mensajes de señalización, timbre ~15 s | ~169 (teléfono, build anterior) | **48** (emulador, esta build) |
| Reenvíos tras el progreso del par (llamada conectada) | continúan cada 6 s | **0** |
| Petición `turn-credentials` por llamada | 1 (404 cada vez) | **0** tras el primer 404 |

**Llamada conectada (85 s, emulador como llamante):** UID ≈ **710 KB ↓ / 627 KB ↑**;
media WebRTC **285,2 / 157,7 KB**. Frente a la línea base (95 s): **502/441 →
507/448 KB/min → sin cambio**. Es decir: **el total de una llamada conectada no
depende de la señalización**, está dominado por el **framing por paquete**
(RTP/UDP/IP + SRTP, ≈76 B/paquete con `ptime` de 20 ms) → **fase 3**.

### 5.4 · Fase 3 · `ptime` de Opus 20 → 40 ms (Etapa 3)

**Mecanismo.** `flutter_webrtc` **no** expone `ptime`: solo se puede fijar en el
**SDP**. libwebrtc configura **su emisor** con el `ptime` del **SDP remoto**, así
que hay que inyectarlo en **ambos** extremos (offer **y** answer). Se añade
`a=ptime:<n>` + `a=maxptime:<n>` en la sección de medios y `ptime=<n>;maxptime=<n>`
en el `fmtp` de Opus (`lib/infra/call/opus_sdp.dart`, idempotente).

**Flag.** `kOpusPtimeMs` (`--dart-define=QBOLA_OPUS_PTIME_MS`), **activado por
defecto a 40 ms**. Con el valor 0 el SDP sale sin cambios (comportamiento previo,
para volver atrás).

**Dos bugs reales encontrados y corregidos durante el experimento.**

1. El munging del `ptime` **faltaba en la `answer`**: solo se aplicaba a la
   `offer`. Por eso la recepción bajaba a ~25 pps pero la subida seguía a ~50.
2. **Llamadas caídas por un despertar tardío/duplicado.** Un sobre `kind='call'`
   del **mismo** `callId` llegó con la llamada ya `connected` (el relay lo
   entregó ~47 s tarde, tras fallos de DNS del receptor). `onIncomingWake` solo
   lo ignoraba en estado `ringing`; en `connected` caía en la política de *glare*
   → respondía `busy` → la llamada moría a los ~30 s. Ahora se ignora siempre
   que el `callId` coincida (`callId` es único por llamada).

**Medición A/B (una variable: `ptime`). Misma llamada emulador ↔ Redmi,
conectada ~120 s, apps suscritas antes de llamar, UID real por `dumpsys netstat`.**

| Métrica | A · `ptime`=40 ms | B · `ptime`=20 ms | Δ |
|---|---|---|---|
| UID total (emulador) | **647 KB/min** | 856 KB/min | **−24 %** |
| UID total (Redmi) | **651 KB/min** | 866 KB/min | **−25 %** |
| UID paquetes (emulador) | **4,24 k/min** | 7,33 k/min | **−42 %** |
| Media RTP (emulador) | 326 KB/min | 338 KB/min | ≈ igual |
| Bitrate audio (in/out) | 28,6 / 15,6 kbps | 30,7 / 15,3 kbps | ≈ igual |
| pps (in/out) | 27,2 / 28,6 | 51,1 / 48,2 | **−47 %** |

Ambos extremos coinciden (±1 %), así que el número es de **cable**, no del
contador de payload. El **bitrate no cambió**: el ahorro es **puramente el
overhead por paquete** (~100 B/paquete medido), que se reduce a la mitad al
duplicar `ptime`.

**Calidad:** el usuario la calificó **«igual o mejor»**.

**Estado:** **activado por defecto** a 40 ms. Para volver atrás:
`--dart-define=QBOLA_OPUS_PTIME_MS=0`. No se combinó `ptime` con bitrate en el
mismo experimento.

### 5.5 · Fase 3 (Etapa 4) · Tope de bitrate de Opus (~20 kbps)

**Mecanismo.** Igual que `ptime`, solo se puede fijar por **SDP**: se añade
`maxaveragebitrate=<bps>` al `fmtp` de Opus en offer **y** answer
(`applyOpusBitrate`, idempotente, mismo módulo).

**Flag.** `kOpusMaxAverageBitrateBps` (`--dart-define=QBOLA_OPUS_MAXAVG_BITRATE`),
**activado por defecto a 20000 bps**. Con el valor `0` el SDP no se toca (sin
tope).

**Verificado (llamada de 156 s, emulador ↔ Redmi).**
- El SDP local sale con `maxaveragebitrate=20000bps` y el códec **negociado** lo
  confirma: `audio/opus fmtp=maxaveragebitrate=20000;minptime=10;useinbandfec=1`.
- La media bajó de **28,6 → 16,1 kbps** (↓) y **15,6 → 8,5 kbps** (↑) → ≈**−44 %**
  de media. El tope **se aplica**: libwebrtc sí lo respeta.
- Calidad: el usuario la calificó **aceptable**.

**UID (ventana limpia, llamada de 144 s, build `1.0.5+4084`).** **488 KB/min**
(emulador) y **491 KB/min** (Redmi) frente a los **647/651 KB/min** del baseline
con `ptime`=40 sin tope → **−24/−25 %**, con los dos extremos coincidiendo ±1 %.
La media bajó de 326 a 191 KB/min (−41 %); el paso al cable queda atenuado porque
el framing por paquete no cambia con el bitrate.

**Resuelto: el «tráfico oculto» era framing, no tráfico de la app.** El
diagnóstico (`_auditStreams`, `getStats()`) muestra la cascada de contadores de la
**misma** llamada (emulador, 144 s):

| Nivel | ↓ | ↑ |
|---|---|---|
| RTP de audio (lo que reporta la app) | 291,6 KB | 161,7 KB |
| Transporte ICE (incluye SRTP + RTCP + STUN) | 441,8 KB | 324,9 KB |
| UID en el cable (incluye IP + UDP) | 612,5 KB | 530,2 KB |

Son **≈+90 B por paquete** sobre el RTP: **≈40 B** de cabeceras **IP+UDP** (que
WebRTC no cuenta) y **≈50 B** de **SRTP auth + RTCP/STUN**, más **≈16 paquetes/s
extra** que son **RTCP** (feedback de *transport-cc*). Coincide en emulador y
Redmi y en `ptime` 20 y 40 → **no hay tráfico oculto ni fuga**: es el costo normal
de WebRTC/IP. El lever real sigue siendo la **tasa de paquetes** (por eso
`ptime`=40 reduce también el RTCP).

### 5.6 · PE8 · Apertura y arranque del relay (Redmi, frío)

**Método:** 5 arranques en frío por versión (`am force-stop` + `am start -W`) y
medianas de las marcas `[QBOLA-START]`. Los milisegundos son **acumulados desde
`main()`**. Arranque **en frío** real (proceso nuevo); `primer frame` y
`identidad lista` varían ±30 ms entre tandas (ruido), por eso no se usan para
decidir.

**Apertura — carga de la lista de conversaciones**

| Marca | Antes | Después | Δ |
|---|---|---|---|
| Lista: 1ª conversación | 1332 ms | **1156 ms** | −176 |
| Lista completa (`_loadPersisted`) | 1620 ms | **1193 ms** | **−427 (−26 %)** |
| Bucle de la lista | 390–579 ms | **111 ms** | ≈−4× |
| «Armado» (descifrado) del bucle | 343–530 ms | **82 ms** | |
| Fotos de perfil descifradas | ~50 por chat | **0** | |

Causa y arreglo en §4 · PE8 · A.

**Recepción — arranque del relay (puerta del buzón)**

| Paso | Antes | Después |
|---|---|---|
| estado (KeyStore) | 42 ms | 22–43 ms |
| sesión (restaurada) | 0 ms | 0 ms |
| **alta T4** | **2283 ms (cada arranque)** | — |
| **verificar alta** | — | **324–342 ms** |
| guardar estado | 38 ms | 32–41 ms |
| realtime `setAuth` | 0 ms | 0 ms |
| backfill (`fetch`) | 386 ms | 252–856 ms |
| **`relay.start` (total)** | **~2760 ms** | **662–1248 ms** |

El alta completa (challenge + commit) solo se paga **una vez** por instalación
(cuando cambia el `deviceId`, la identidad o la sesión): en esa primera vez el
paso sigue costando ~1,8–2,3 s.

**Conclusión:** la lista de chats aparece **~180 ms antes** y se carga entera
**~430 ms antes**; el relay queda listo para **recibir** **~2 s antes**.

### 5.7 · PE8 · Llamadas — preparación para recibir (Redmi, frío)

**Método:** 4–5 arranques en frío; marcas `[QBOLA-START]` acumuadas desde `main()`.

| Marca | Antes | Después |
|---|---|---|
| Espera del **token** (JWT del relay) | 500–780 ms | **297–338 ms** |
| **Canales de llamada listos** (poder recibir) | 1607–3589 ms | **1441–1512 ms** |

El tramo `offer → timbra → conectada` **no** se midió: necesita un segundo
extremo (ver §4 · PE8 · D). La señalización en sí (canal de llamada + reenvío de
`offer`) ya se optimizó en §5.3; lo pendiente del plan sigue siendo la **caché del
canal por TTL** y el **reenvío de `offer` con ack**.

---

## 6. Restricciones (congelado)

- **No** se modifica el protocolo E2E, el cifrado, el formato del sobre ni las RLS
  del relay.
- **No** se degrada la seguridad ni la confiabilidad (ACK/cuarentena intactos).
- Los cambios de red deben **reducir** consumo **sin** empeorar la latencia; si hay
  conflicto, gana la latencia (es el síntoma reportado).

---

## 7. Condición de cierre (por fase)

- `flutter analyze` → sin issues.
- **Suite completa verde**.
- Números de PE0 (latencia/consumo) iguales o mejores.
- `CHANGELOG.md` + `version:` en `pubspec.yaml` (convención del repo).
