# P2.2 Paso 3 — Relay gestionado (Supabase): datos, amenaza y RLS

> Estado: **3.2, 3.3 (T4) y 3.4/3.4.1 (cliente real + cableado en la app)
> CERRADOS.** T4 no se toca más salvo bug. Siguiente: **E2E real A↔B en
> dispositivo** (prueba manual del operador) y, tras eso, **3.5 — Realtime**
> sobre esta base ya comprobada.
> Proyecto Supabase: `fuwxnprnfwhwkewbffov` (migraciones `0020`..`0023` aplicadas).
> Construye sobre P2.2 Paso 1 (`RelayTransport` + `RelayClient`) y Paso 2
> (`handleIncoming`). Materializa el buzón de `docs/p2-2-transporte-relay.md` §8.

## 0. Orden de implementación (obligatorio)

```
modelo de datos → amenaza/permisos → RLS → tests de aislamiento → T4 Ed25519
    → RelayClient Supabase → Realtime → E2E A↔B
```

**No** se empieza por Realtime. Primero la seguridad del buzón; después la
rapidez. Ninguna tabla almacena plaintext: lo que llega a Supabase es el
`Envelope v1` cifrado.

## 1. Identidad vs dispositivo (CONGELADO)

Este es el punto que hay que fijar antes de T4. **`identityId` y `deviceId` son
conceptos distintos y nunca se mezclan.**

| Término | Qué es | Formato | Cambia | Dueño |
|---|---|---|---|---|
| **`identityId`** | La identidad criptográfica de la persona (RootSeed → Ed25519 + X25519) | `qbl1:<payload><checksum>` | Nunca (estable) | 1 por persona |
| **`deviceId`** | Una **instalación** de Qbola | Crockford Base32 (16 B) generado en el alta | Por dispositivo | N por identidad (hoy 1) |
| **`recipientHint`** | El **buzón**. `BLAKE2b256("qbl1-hint"‖ed25519Pub)[0..16]` | 16 B (`bytea`) | Nunca | 1 por identidad |
| **`senderId` / `recipientId`** | Campos de `Message`/payload: a quién pertenece el mensaje | `IdentityId` | — | Identidad |
| **`contacto`** | Relación local (vault P1.5) hacia otra identidad | — | — | Local |
| **`auth_user_id`** (Supabase) | La **sesión** de un dispositivo | `uuid` | Por instalación | 1 por dispositivo |

**Reglas congeladas:**
1. El **buzón** se indexa por `recipientHint` (**identidad**), nunca por `deviceId`.
2. La **sesión** de relay pertenece al **dispositivo** (`auth_user_id`), nunca a
   la identidad.
3. `deviceId` **no** es una dirección de mensaje: no aparece en el `Envelope` ni
   en el direccionamiento.
4. Varios dispositivos de una misma identidad comparten `recipientHint` (hoy 1:1;
   el modelo ya admite N).
5. El `recipientHint` **se deriva en el servidor** de `signing_pubkey`; el cliente
   **no lo elige** (ver §6/T4). Así nadie puede reclamar el buzón de otro.

## 2. Modelo de datos (S1..S5)

Los identificadores se guardan como **bytes crudos** (`bytea`) en la BD para no
implementar Crockford Base32 en Postgres; el `RelayClient` traduce Base32↔bytes.

```sql
-- S1 · devices: un registro por DISPOSITIVO enrolado.
create table public.devices (
  device_id      text primary key,          -- Crockford Base32 (16 B)
  recipient_hint bytea not null,            -- 16 B, DERIVADO de signing_pubkey
  signing_pubkey bytea not null,            -- Ed25519 32 B de la IDENTIDAD (MVP)
  auth_user_id   uuid not null unique,      -- sesión Supabase de ESTE dispositivo
  registered_at  timestamptz not null default now(),
  constraint devices_hint_len check (octet_length(recipient_hint) = 16),
  constraint devices_pub_len  check (octet_length(signing_pubkey) = 32)
);
create index devices_hint_idx on public.devices (recipient_hint);

-- S2/S3 · envelopes: buzón store-and-forward. SOLO ciphertext.
create table public.envelopes (
  envelope_id    bytea primary key,         -- 16 B
  recipient_hint bytea not null,            -- 16 B (buzón destino)
  sender_hint    bytea not null,            -- 16 B (fuga D15 aceptada)
  payload        bytea not null,            -- bytes del Envelope v1: Header‖Ct‖Sig (OPACO)
  size_bytes     integer not null,
  created_at     timestamptz not null,
  expires_at     timestamptz not null,
  constraint env_id_len   check (octet_length(envelope_id) = 16),
  constraint env_rh_len   check (octet_length(recipient_hint) = 16),
  constraint env_sh_len   check (octet_length(sender_hint) = 16),
  constraint env_size     check (size_bytes = octet_length(payload)
                                 and size_bytes between 204 and 65740)
);
create index envelopes_mailbox_idx on public.envelopes (recipient_hint, created_at);
create index envelopes_expires_idx on public.envelopes (expires_at);
```

- **S4 · ACK = borrado.** No se añade tabla de acks en P2.2: confirmar consumo es
  `DELETE` del sobre (T7). Una tabla `delivery_state` (para avisar al emisor de
  "entregado") queda **fuera de alcance** (T8: recibos E2E diferidos).
- **S5 · TTL.** `expires_at = created_at + ttl`; limpieza por job/`pg_cron`
  (P2.3). `on delete cascade` no aplica (no hay FKs entre buzones).
- **Sin columnas de contenido**: no hay `body`, `text`, `conversation`, `alias`
  ni nada interpretable. `payload` es opaco por contrato.

## 3. Modelo de amenaza

**Activos:** contenido de los mensajes (plaintext), claves privadas, y la
**confidencialidad del buzón** (quién puede leer qué).

**Adversarios:**
- **Relay curioso** (nosotros mismos / Supabase): debe ser **ciego al contenido**.
- **Dispositivo autenticado malicioso** (A): intenta leer/escribir/borrar el
  buzón de B o suplantar identidades.
- **Red / MITM:** irrelevante para confidencialidad (E2EE), relevante para
  integridad del depósito (mitigado por firma E2E, no por TLS solo).

**En alcance (debe quedar demostrado):**
| Amenaza | Mitigación |
|---|---|
| Supabase lee plaintext | imposible: solo recibe ciphertext (Envelope v1 sellado) |
| A lee el buzón de B | RLS: `recipient_hint ∈ hints de mis dispositivos` |
| A inserta mensajes **como si fuera** otro | doble barrera: (1) RLS exige `sender_hint` = el buzón propio del dispositivo; (2) aunque se saltara, la firma E2E del Envelope lo rechaza en B (`UnknownSender`/`SignatureInvalid`) |
| A modifica un envelope existente | **sin política UPDATE** → inmutabilidad |
| A borra mensajes de B | RLS `DELETE` restringido al buzón propio |
| A manipula acks de otro dispositivo | el ack es `DELETE` sobre el buzón propio |
| A reclama el buzón de B (squatting) | el `recipient_hint` se **deriva** de la clave y el alta exige **firma Ed25519** (T4) |
| Replay del mismo sobre | dedup por `envelope_id` (PK) + dedup por `messageId` en B |
| Abuso de TTL/expiración | `with check` limita `created_at`/`expires_at`/tamaño (§5) |

**Fuera de alcance (declarado):**
- **Spam / depósito a cualquier buzón:** es **por diseño** (store-and-forward,
  como el correo). No se puede suprimir con RLS sin un grafo de contactos en el
  relay (que rompería la privacidad). Mitigación posterior: *rate limiting*
  (P2.3). Lo importante: el spam **no** puede producir un mensaje **válido**.
- **Disponibilidad** (relay que no entrega/borra): modelo de relay *honesto pero
  curioso*. Endurecimiento posterior (multi-relay).
- **Metadatos** (`sender_hint`, tamaño, tiempos): fuga D15 aceptada.
- **Compromiso del dispositivo** (clave privada robada): fuera de alcance.

## 4. Modelo de acceso y RLS (S6..S8)

**Antes de Realtime.** Sin UPDATE. `anon` sin acceso.

```sql
alter table public.devices   enable row level security;
alter table public.envelopes enable row level security;

-- S6 · devices: cada dispositivo ve/crea únicamente SU fila.
--       El alta real NO es un INSERT directo: pasa por la RPC verificada (§6).
create policy devices_select_own on public.devices
  for select to authenticated using (auth_user_id = auth.uid());

-- S7 · envelopes: depósito autenticado, atado al PROPIO buzón (sender_hint =
--      hint de mi identidad) y con límites anti-abuso.
create policy envelopes_insert_authenticated on public.envelopes
  for insert to authenticated with check (
    sender_hint = (
      select recipient_hint from public.devices where auth_user_id = auth.uid()
    )
    and created_at <= now() + interval '5 minutes'
    and expires_at > now()
    and expires_at <= created_at + interval '7 days'
  );

-- S7b · lectura: solo el buzón propio (cualquiera de MIS dispositivos).
create policy envelopes_select_own_mailbox on public.envelopes
  for select to authenticated using (
    recipient_hint in (
      select recipient_hint from public.devices where auth_user_id = auth.uid()
    )
  );

-- S7c · ack (borrado): solo el buzón propio.
create policy envelopes_delete_own_mailbox on public.envelopes
  for delete to authenticated using (
    recipient_hint in (
      select recipient_hint from public.devices where auth_user_id = auth.uid()
    )
  );

-- S8 · NO se crea política UPDATE **ni** se concede el privilegio UPDATE:
--      los envelopes son inmutables (defensa en profundidad).
```

`devices` no recibe política de `insert` directa: el alta va por la RPC de §6
(que corre con `security definer`). Así el cliente **no** puede escribir
`identity_id`/`recipient_hint`/`signing_pubkey` a su antojo.

## 5. Tests de aislamiento (plan) — Paso 3.2

Se ejecutarán como SQL con aserciones (`set local role authenticated; set local
request.jwt.claims = '{"sub":"<uuid>"}'`), *antes* de habilitar Realtime:

1. **A no lee buzón B:** `A` autenticado → `select count(*) from envelopes where recipient_hint = <hint_B>` ⇒ **0**.
2. **A sí lee su buzón:** insertado un sobre en `<hint_A>` ⇒ `= 1`.
3. **A no borra buzón B:** `delete ... where recipient_hint = <hint_B>` ⇒ 0 filas afectadas.
4. **A no modifica envelopes:** no existe política UPDATE ⇒ `update` afecta 0 filas / error.
5. **Alta no suplantable:** `relay_register_device` con clave cuya `hint` ≠ la declarada, o firma inválida ⇒ **excepción**.
6. **`bytes` intactos:** el `payload` leído por B es **byte a byte** el depositado (ciphertext sin transformación).
7. **Dedup:** insertar el mismo `envelope_id` dos veces ⇒ una fila (PK).
8. **Ack no da contenido:** tras el ack, el emisor no obtiene acceso a nada (no hay API de lectura para el emisor).

## 6. T4 — Alta/autenticación Ed25519 (S9) — **híbrido**

**Requisito de seguridad:** la clave **privada nunca** sale del dispositivo, y
nunca termina en Supabase (ni tabla, ni Storage, ni logs). La app obtiene el
material desbloqueado por una **abstracción de identidad/crypto**, no desde la UI.

**Reparto (decidido tras verificar pgsodium en 3.3):**
- **SQL `relay_register_commit`** (RPC `SECURITY DEFINER`): verificación **Ed25519
  real** (`pgsodium.crypto_sign_verify_detached`), single-use, expiración,
  binding con `auth.uid()` e idempotencia/conflictos. **Probado** (migración
  `0021`, con vectores firmados por Dart).
- **Edge Function `relay-register-challenge`** (Deno): **solo** deriva el buzón
  (`blake2b256("qbl1-hint"‖pub)[0..16]`), genera el `nonce` CSPRNG e inserta el
  challenge con `service_role`.

**Por qué híbrido:** `pgcrypto` no hace Ed25519 y **`pgsodium` restringe
`crypto_generichash` (BLAKE2b) a `supabase_admin`/`pgsodium_keyiduser`**;
`postgres` no puede ejecutarlo ni otorgarse el permiso, así que la **derivación
del buzón no puede vivir en SQL**. La verificación Ed25519 **sí** es ejecutable, y
por eso el núcleo de seguridad queda en SQL (testeable). No se reimplementa
criptografía.

```
Qbola                          Supabase
  │ 1. auth anónima (auth.uid())         │
  │ 2. POST deviceId + signingPubkey ───►│ Edge Function: deriva recipient_hint
  │                                      │  (blake2b) + nonce → relay_challenges
  │◄──────── { challengeId, nonce } ─────┤
  │ 3. firma Ed25519 sobre                │
  │    msg = "qbl1-relay-reg|v1|" ‖       │
  │          nonce ‖ "|" ‖ deviceId ‖ "|" │
  │          ‖ auth.uid()                 │
  ├──────── { challengeId, signature } ──►│ RPC relay_register_commit:
  │                                      │  verifica Ed25519 + single-use +
  │                                      │  expiración + auth.uid() + conflictos
  │◄──────── { status: registered } ─────┤  inserta devices (SECURITY DEFINER)
```

- El `recipient_hint` **se deriva en el servidor** (Edge Function) y el cliente
  **no lo envía** → **squatting imposible** sin la clave privada.
- La firma incluye `auth.uid()` → no reutilizable desde otra sesión.
- `identity_id` **se elimina** (no derivable sin un codec Base32 en SQL y no
  necesario): la identidad queda anclada por `signing_pubkey` + `recipient_hint`.

## 7. Realtime (S10) — después de RLS

Solo tras validar §5. Suscripción a `envelopes` filtrada por el `recipient_hint`
propio (push). El *pull* por cursor (`fetch`) ya existe como respaldo/backfill
(T6). Realtime **no** añade permisos: respeta RLS.

## 8. Criterios de aprobación del Paso 3 (E2E A↔B)

```
A ──E2EE──► Supabase ──ciphertext intacto──► B ──► texto original
```
- A **≠** B; A no puede leer el buzón de B ni B el de A.
- Supabase **no** puede leer plaintext (inspección de `payload`).
- El ciphertext **no** se modifica en el trayecto.
- Replay/dedup funcionan.
- El ack **no** concede acceso al contenido.

## 9. Estado de verificación (para el registro)

| Área | Estado |
|---|---|
| `flutter analyze` (proyecto completo) | 🟢 sin issues |
| P2.2 tests (`test/infra\|domain\|core\|app\|architecture`) | 🟢 |
| E2E local (seal→relay→handleIncoming) | 🟢 |
| **3.2 · esquema + RLS aplicado** (`devices`, `envelopes`, `rls_enabled`) | 🟢 |
| **3.2 · tests de aislamiento** (atacante, 2 dispositivos, relay ciego) | 🟢 |
| **3.3 · pgsodium** | 🟢 `crypto_sign_verify_detached` ejecutable; 🔴 `crypto_generichash` (BLAKE2b) restringido a `supabase_admin`/`pgsodium_keyiduser` |
| **3.3 · T4 commit (SQL)** | 🟢 Ed25519 real + single-use + expiración + binding `auth.uid()` + conflictos (migración `0021`) |
| **3.3 · derivación blake2b (JS)** | 🟢 **byte-for-byte** vs vector Dart, validado en Node con `blakejs@1.2.1` (misma lib/construcción); Ed25519 interop tweetnacl↔libsodium 🟢 |
| **3.3 · Edge Function desplegada** | 🟢 desplegada y operativa (migración `0022`: GRANT de tabla a `service_role`) |
| **3.3.1 · redeploy limpio** | 🟢 `relay-register-challenge` redesplegada desde el `index.ts` del repo (sin diagnósticos); smoke test re-verde |
| **3.3 · Smoke test real (A ↔ relay)** | 🟢 `RESULT=SMOKE_OK`: hint byte-for-byte + `registered` + `challenge_reused` + `device_key_conflict` |
| **3.3 · Anonymous Sign-In** | 🟢 habilitado (Dashboard → Authentication → Providers) |
| **3.3 · FREEZE** | 🔒 **T4 congelado** — operacionalmente validado (Edge Function + SQL/RLS); no se toca salvo bug |
| **3.4 · `SupabaseRelayClient` (real)** | 🟢 `implements RelayClient`; auth anónima + T4 + `deposit`/`fetch`/`ack`/`incoming`(polling)/`peers`; sesión y `deviceId` en `KeyStore` (alias `qbola.relay_state`) |
| **3.4 · tests de contrato** | 🟢 13 tests: opaco byte-a-byte, buzón, aislamiento A/B, dedup, tamaño, TTL, red/timeout, no-fuga |
| **3.4.1 · cableado en la app** | 🟢 `AppServices`/`ConversationsController` + `RelayMessaging` (seal→deposit, receive→persist→ack, backfill). `InMemoryRelayClient` intacto para tests |
| **3.4.1 · E2E del cableado (host)** | 🟢 `relay_messaging_e2e_test.dart`: A→B, B→A, B offline + backfill, sobre manipulado, payload opaco, dedup |
| **Solicitudes de mensaje · MessagePayload v2** | 🟢 `senderExchangeKey` + `alias` en el payload; remitente desconocido → contacto `pending` (TOFU) verificado por hint + firma |
| **3.5 · Realtime (aviso inmediato)** | 🔒 **congelado** — **poke por Broadcast** (el emisor avisa al depositar; el receptor hace `fetch()`), **E2E A↔B** verificado en dispositivo. El **Postgres Changes** del proyecto sigue sin entregar (ver §15); el polling de 3 s queda como red de seguridad |
| **Avisos con la app cerrada (push FCM)** | 🟡 código completo y migración `0025` **aplicada**; **falta** desplegar la Edge Function `relay-push`, cargar el secreto de FCM, crear el Database Webhook y poner `google-services.json` (ver §16) |
| **Suite completa (`flutter test`)** | 🟢 **275 tests**, todos verdes |

## 10. No-alcance

Realtime antes de RLS · recibos E2E · multi-dispositivo real (el modelo lo
admite, la UI no) · rate limiting · multi-relay · cualquier almacenamiento de
plaintext.

## 11. Cierre 3.3 — acciones del operador (COMPLETADAS)

T4 quedó **criptográficamente validado en SQL** y **operacionalmente validado**
por el smoke test real. Las tres acciones que requieren credenciales del
operador se completaron:

1. **Anonymous sign-ins habilitado** (Dashboard → Authentication → Providers →
   *Allow anonymous sign-ins*). ✅
2. **Edge Function desplegada** (vía Dashboard, route A): ✅ (`relay-register-challenge`).
   ```bash
   supabase init            # si no existe supabase/config.toml
   supabase link --project-ref fuwxnprnfwhwkewbffov
   supabase functions deploy relay-register-challenge
   ```
3. **Smoke test real** (script incluido): ✅
   ```bash
   npm i @supabase/supabase-js tweetnacl
   node tool/relay_t4_smoke_test.mjs
   ```
   Verifica, contra el relay real: firma local == vector Dart, challenge,
   `commit=registered`, `recipient_hint == 135480b9ba468983de5fdd7bed22c885`
   (byte-for-byte), `challenge_reused` y `device_key_conflict`.

**Estado de la derivación BLAKE2b (JS ↔ Dart):** validada **byte-for-byte** en
Node con `blakejs@1.2.1` (los dos vectores coinciden). La interop Ed25519
(tweetnacl ↔ libsodium) también coincide con `sig_a1_ok`.

**T4 queda integrado y CONGELADO**: smoke test real verde con la Edge Function
limpia desplegada. No se modifica salvo bug.

## 12. 3.4 — `RelayClient` real sobre Supabase (implementado)

Implementación: [`lib/infra/transport/supabase_relay_client.dart`](../lib/infra/transport/supabase_relay_client.dart)
(`SupabaseRelayClient implements RelayClient`). Es un **drop-in** del mismo puerto
que `InMemoryRelayClient`: **no** se toca `RelayTransport`, `LocalMessagingService`,
`Envelope v1` ni el almacenamiento local.

**Decisiones (confirmadas con el operador):**
- **Cliente HTTP:** paquete `supabase` **Dart puro** (GoTrue + PostgREST). Se le
  inyecta un `httpClient`, lo que hace el cliente testeable en Dart puro.
- **Persistencia de sesión y `deviceId`:** un blob JSON en el `KeyStore` con alias
  propio (`kRelayStateAlias = 'qbola.relay_state'`); hardware-backed en móvil,
  `InMemoryKeyStore` en tests. La sesión (incluido el `refresh_token`) **nunca**
  va en claro a disco.

**Mapeo contrato ↔ relay (equivalente al de referencia):**

| Operación | Implementación |
|---|---|
| `start()` | auth anónima (o `recoverSession`), `deviceId` estable, alta **T4**, arranque del polling |
| `deposit(env)` | `INSERT` en `envelopes`; `payload` = `EnvelopeCodecV1.encode(env)` (**opaco**) |
| `fetch()` | `SELECT payload` de mi buzón, `expires_at > now()` (RLS filtra) |
| `ack(id)` | `DELETE by envelope_id` (RLS restringe a mi buzón) |
| `incoming` / `peers` | **polling** de `fetch()` (sin Realtime; Realtime es 3.5) |
| `stop()` / `dispose()` | cancelar el timer / cerrar streams |

**T4 en el cliente:** `relay-register-challenge` (Edge Function) → firma Ed25519
del mensaje canónico `"qbl1-relay-reg|v1|"‖nonce‖"|"‖deviceId‖"|"‖uid` → RPC
`relay_register_commit`. Estados aceptados: `registered`, `already_registered`,
`session_already_registered`.

**Clasificación de errores:**
- `deposit`: `accepted` (incluye `23505`, depósito idempotente T9), `rejected`
  (RLS `42501`, check `23514`, o validación local), `unavailable` (red/timeout).
- `fetch`/`ack`/`start`: `TransportUnavailable` (reintentable) o `IntegrityFailure`
  (rechazo criptográfico del alta).
- Las excepciones **nunca** incluyen el contenido del sobre ni secretos.

**Configuración:** `kQbolaSupabaseUrl` / `kQbolaSupabaseAnonKey`, sobreescribibles
con `--dart-define=QBOLA_SUPABASE_URL=…` / `QBOLA_SUPABASE_ANON_KEY=…` (la `anon
key` es pública por diseño). `buildSupabaseRelayClient(...)` construye el
`SupabaseClient` con `requestTimeout` en PostgREST.

**Verificación (host):** [`test/infra/supabase_relay_client_test.dart`](../test/infra/supabase_relay_client_test.dart)
(13 tests) ejercita el cliente **real** (SDK de Supabase) contra un relay falso
inyectado como `httpClient` (`MockClient`) que emula GoTrue/PostgREST/Edge
Function/RLS: payload **byte-a-byte**, buzón correcto, aislamiento A/B, dedup,
límites de tamaño, TTL, errores de red/timeout en depósito/fetch/ack/alta,
`incoming`/`peers` sin duplicar, persistencia tras reinicio y no-fuga de contenido.

**Pendiente (fuera de 3.4):** cableado en `AppServices`/UI y E2E real A↔B en
dispositivo; **Realtime es 3.5** encima de esta base ya comprobada.

## 13. 3.4.1 — Cableado en la app + E2E

**Qué se cableó (sin tocar `RelayTransport`, `Envelope v1` ni el almacén local):**

- `AppServices.bootstrap()` construye el `SupabaseClient` del relay
  (`buildSupabaseRelayClient()`) y el `KeyStore` del estado (`kRelayStateAlias`).
- `AppServices.openChat(...)` acepta `signingSecretKey`/`exchangeSecretKey` y, con
  relay configurado, incluye en el `ChatSession` un `RelayMessaging` sobre
  `SupabaseRelayClient` + `RelayTransport`.
- `OnboardingController` expone `signingSecretKeyProvider` /
  `exchangeSecretKeyProvider` (material desbloqueado; `null` si está bloqueada).
- `ConversationsController` arranca el relay al abrir la sesión, envía al
  redactar (sella + deposita) y refresca la UI cuando llega un entrante.
- `LocalMessagingService.sealOutgoing(message)`: sella el saliente con
  `EnvelopeService.seal`. **No transmite.**
- `RelayMessaging` (nuevo, `lib/infra/messaging/relay_messaging.dart`):
  **enviar** = sellar + depositar; **recibir** = `handleIncoming` (abrir + dedup +
  persistir) y **solo entonces** `ack` (T7); `backfill()` (T6) al arrancar para
  recuperar lo pendiente tras reconexión.
- `InMemoryRelayClient` **sigue disponible** para tests (no se eliminó).

**Flujo en runtime:** desbloquear/crear identidad → `openChat` →
`RelayMessaging.start()` (auth anónima + alta T4 + polling/backfill). Enviar un
texto lo sella y deposita; recibir lo abre, lo persiste (SQLCipher + blob) y lo
acusa.

**Verificación (host):** `flutter analyze` 🟢 · `flutter test` 🟢 **265**.
Incluye `test/infra/relay_messaging_e2e_test.dart` (A→B, B→A, B offline +
backfill, sobre manipulado, payload opaco, dedup).

**Prueba manual en dispositivo (operador):** instalar el APK de pruebas en dos
dispositivos; en cada uno crear identidad; **intercambiar contacto por QR** en
ambos sentidos (A↔B); probar A→B, B→A, cerrar B → A envía → abrir B (el
`backfill` recupera) y confirmar en el Dashboard que `envelopes.payload` es
opaco. Ver la sección de estado §9.

## 14. Solicitudes de mensaje (remitente desconocido) — **MessagePayload v2**

**Objetivo de producto:** que alguien pueda escribir a otra persona **sin que
estén en contactos** (p. ej. compartiendo su QR/clave) y que, al recibir, esa
persona pueda **aceptar el mensaje y el contacto** (modelo "solicitud de
mensaje", tipo Signal). Antes, un remitente desconocido se descartaba con
`UnknownSender`.

**Por qué v2:** el `MessagePayload v1` no incluía la **clave de intercambio**
del remitente, así que el receptor podía descifrar (AEAD con X25519 efímero del
header) pero **no podía responder** ni identificar al remitente. v2 añade:

- `senderExchangeKey` (X25519, 32 B): permite **responder** tras aceptar.
- `alias` (UTF-8, ≤ 32 B): nombre visible para mostrar la solicitud.

Layout v2 (159 B fijos + alias + body), documentado en
`lib/domain/models/envelope_constants.dart`.

**Cambios (sin tocar `RelayTransport` ni el almacén local):**

- **Codec** (`message_payload_codec_v1.dart`): `encode`/`decode` despachan por
  `version`; v1 rechaza `senderExchangeKey`/`alias` (compatibilidad de vectores
  fijos), v2 los exige.
- **`EnvelopeService.seal`**: si hay `senderExchangeKey`, sella en v2 (con
  `alias`); si no, mantiene v1.
- **`EnvelopeService.open(..., allowUnknownSender: true)`**: cuando el
  `senderHint` no corresponde a ningún contacto **conocido**, descifra y verifica
  la firma contra la clave que el propio payload **afirma** (TOFU), exigiendo
  además `deriveHint(payload.senderSigningKey) == senderHint` y
  `payload.senderExchangeKey != null`. Con remitente conocido se conserva la
  verificación firma-antes-de-descifrar.
- **`LocalMessagingService.handleIncoming`**: resuelve el contacto por hint;
  `blocked` → descarta; desconocido → construye el contacto `pending`
  (`source: direct`, id = `buildPublicIdentityId`, fingerprint derivado) y avisa
  por `onPendingContact` **antes** de persistir el mensaje.
- **App**: `ConversationsController` → `AppServices.openChat` → `LocalMessagingService`
  cablean `onPendingContact` a `OnboardingController.addPendingContact`, que
  persiste el contacto en el vault cifrado. `blockContact` marca `blocked`.
- **UI**: en **Chats**, sección **"Solicitudes"** (contactos `pending`) separada
  de los chats; en el **chat** de una solicitud, el composer se sustituye por una
  barra **Aceptar / Bloquear** (aceptar usa `acceptContact`; bloquear usa
  `blockContact` y cierra el chat).

**Verificación (host):** `flutter analyze` 🟢 · `flutter test` 🟢 **266**.
Cubre codec v1↔v2 byte-a-byte, apertura con remitente desconocido (y rechazo si
falta `senderExchangeKey`), solicitud persistida + callback, y remitente
bloqueado descartado sin persistir.

## 15. 3.5 — Realtime (aviso inmediato de sobres)

**Objetivo:** que un mensaje entrante aparezca **casi al instante**, en lugar de
esperar hasta 3 s al siguiente ciclo de polling. Iniciativa acordada: Realtime
**acelera una ruta ya probada**, no la sustituye.

**Infraestructura (migración `0024_relay_realtime_envelopes.sql`):**

- Publica `public.envelopes` en la publicación `supabase_realtime` (idempotente).
- No cambia RLS: el servidor sigue aplicando `envelopes_select_own_mailbox` al
  emitir los cambios, así que un suscriptor solo recibe su buzón.
- El relay sigue ciego: Realtime transporta la fila con `payload` **opaco**; no
  descifra nada.

**Cliente (`SupabaseRelayClient`):**

- Tras el alta T4, se fija el JWT anónimo (`realtime.setAuth`) y se abre el canal
  **Broadcast** compartido `qbola-mail` (evento `mail`).
- Un aviso entrante **no se usa como dato**: solo dispara un `fetch()` (fuente de
  verdad). Aunque llegaran avisos de más o de menos, la entrega correcta depende
  de `fetch()` + RLS (y `fetch()` deduplica).
- El **polling de 3 s se mantiene** como red de seguridad (eventos perdidos,
  reconexión del socket, cierre de la app).
- **Aditivo por diseño:** el polling arranca primero y todo el alta de Realtime
  va en `try/catch`; si el websocket o el token fallan, el relay sigue operativo
  por polling. `useRealtime: false` desactiva el canal (tests/escritorio).

**Verificación (host):** `flutter analyze` 🟢 · `flutter test` 🟢 **282**. Los
tests de contrato del relay corren con `useRealtime: false` (sin websocket real).

**Estado de la entrega (evidencia del fallo de Postgres Changes):**

La suscripción funciona a nivel de canal y el CDC consume el WAL, pero el
**servidor no entrega los eventos**. Comprobado con
`tool/relay_realtime_probe.mjs` (usuario anónimo real + fila en `devices`,
suscrito a `envelopes`, insertando en su propio buzón):

- `SUBSCRIBED` ✅ en teléfono, emulador y sonda; sin errores de canal/token.
- `realtime.subscription` del servidor registra la suscripción
  (`entity=envelopes`, `claims.sub` correcto) ✅.
- `wal_level=logical` ✅ · `public.envelopes` en `supabase_realtime` con
  `insert/update/delete=true` ✅ · slots de replicación activos ✅.
- El CDC **consume**: el `confirmed_flush_lsn` del slot de Realtime avanza tras
  una escritura (`0/3C0046F0 → 0/3D000060`).
- Aun así: **`RESULT=RT_FAIL`**, tanto a nivel de tabla como de esquema, con y
  sin RLS, con una tabla mínima sin RLS, desde el cliente Dart **y** desde
  `supabase-js`, y tras forzar la recarga de la publicación.

→ Descartados esquema, RLS, publicación y cliente: es del **servicio Realtime
del proyecto**.

**Acotado con precisión:** **Broadcast SÍ funciona** (`RESULT=BC_OK`, canal
público entre dos usuarios anónimos). El servicio Realtime está vivo y entrega
WebSocket; lo que falla es **solo el camino de Postgres Changes (CDC/WAL)** de
este proyecto. Eso abre un cierre sin depender de soporte: usar un **aviso por
Broadcast** como disparador de `fetch()` (la arquitectura "Realtime = poke,
`fetch` = verdad" no cambia).

**Solución implementada (cierre de 3.5 sin depender de Supabase):** el poke por
**Broadcast del emisor**. Tras un depósito aceptado, el emisor publica `mail`
en el canal compartido `qbola-mail` (payload vacío); todos los clientes
suscritos hacen `fetch()` inmediato. La arquitectura no cambia: Realtime sigue
siendo solo un aviso y `fetch()` + RLS la fuente de verdad (deduplica, así que
un poke de más es inocuo). El binding de `postgres_changes` **se eliminó**:
dependencia rota en este proyecto y fuente de inestabilidad del canal; el
reproductor queda para soporte. El polling de 3 s se mantiene como red de
seguridad.

**Verificado en dispositivo (E2E A↔B — cierre de 3.5):** con teléfono y
emulador en el chat del uno al otro:

- **Teléfono → emulador:** un mensaje simple + varios seguidos; cada uno llegó
  **una sola vez** y produjo su `[QBOLA-RELAY] realtime poke → fetch`
  (5 avisos / 5 mensajes), sin `deposit rechazado`, `poll error` ni
  `poke no enviado`.
- **Emulador → teléfono:** respuesta recibida en el teléfono (confirmada por el
  operador).
- **Solicitud de mensaje:** apareció la barra "Esta persona no está en tus
  contactos…"; al pulsar **Aceptar**, el contacto pasó a **Verificado** y se
  habilitó el composer (MessagePayload v2, §14).
- **Persistencia:** `force-stop` + relanzar → los mensajes siguen en SQLite tras
  reconectar el relay, **sin duplicados**.

**Criterio de cierre cumplido:** el poke despierta al receptor → `fetch()`
recupera el Envelope → RLS decide qué se entrega → la deduplicación garantiza
idempotencia → el polling mantiene la recuperación si se pierde el poke.
**3.5 queda congelado** (no se revisa salvo bug real).

**Opcional (operador):** abrir caso a Supabase por el Postgres Changes
(reproductor: `node tool/relay_realtime_probe.mjs`).

## 16. Avisos con la app cerrada · push ciego (FCM) — **casi completo (falta rol IAM)**

**Motivo.** Con la app cerrada no queda ningún proceso consultando el buzón, así
que el mensaje se queda ahí hasta que alguien abra la app (§15: el polling de 3 s
y el poke viven dentro del proceso). Para avisar **hace falta un push**. Se
eligió el **push ciego** por Firebase Cloud Messaging: el relay avisa al
dispositivo con un texto **genérico** ("Tenés un mensaje nuevo") y **nunca**
viajan el contenido ni el remitente.

**Ya hecho (código en el repo; migraciones y Edge Function aplicadas):**

| Pieza | Estado |
|---|---|
| `supabase/migrations/0025_relay_push_tokens.sql` → `devices.push_token` + RPC `relay_register_push_token` / `relay_forget_push_token` (SECURITY DEFINER: cada dispositivo solo toca su fila) | 🟢 **aplicada** |
| `supabase/migrations/0026_relay_push_webhook.sql` → trigger `relay_push_on_envelope` (AFTER INSERT en `envelopes`) → `pg_net` → `relay-push`; secreto propio en Vault; `grant select on devices to service_role` | 🟢 **aplicada** |
| `supabase/functions/relay-push/index.ts` → busca los tokens del buzón (`recipient_hint`) y envía por FCM HTTP v1 (OAuth2 firmado con WebCrypto, sin `google-auth-library`) | 🟢 **desplegada** (`--no-verify-jwt`) |
| Cliente: `firebase_core` + `firebase_messaging`, `lib/app/push_notifications.dart` (arranque, permiso, token y refresco) y registro del token al arrancar el relay (`RelayClient.registerPushToken`) | 🟢 |
| Canal Android `qbola_push` (con sonido: con la app cerrada nadie reproduce el sonido propio) | 🟢 |
| `android/app/google-services.json` (proyecto `qbola-b9137`) + Gradle `com.google.gms.google-services` (se aplica solo si el archivo existe) | 🟢 |
| Rol IAM de la cuenta de servicio para **enviar** por FCM | 🔴 **PENDIENTE** (ver punto D) |

### Paso a paso desde cero

> Requisitos: cuenta Google, acceso al proyecto Supabase
> `fuwxnprnfwhwkewbffov` (rol owner), **Supabase CLI** instalada
> (`supabase --version`) y el repo abierto. Nada de esto toca el código: el
> cliente ya está listo.

**A. Firebase (consola, `console.firebase.google.com`)**

1. **Crear el proyecto:** *Agregar proyecto* → nombre `Qbola` → Google Analytics
   **se puede desactivar** (no se usa) → *Crear proyecto*.
2. **Registrar la app Android:** en el proyecto → ⚙️ *Configuración del proyecto*
   → pestaña **General** → *Tus apps* → icono **Android** → nombre de paquete
   **exacto**: `com.qbola.qbola` → *Registrar app*. (El **SHA-1 no hace falta**:
   solo se usa para Auth/Dynamic Links, no para FCM.)
3. **Descargar `google-services.json`** y dejarlo en
   `android/app/google-services.json`. Comprobar que `package_name` sea
   `com.qbola.qbola`. **No** se commitea.
4. **Cuenta de servicio:** ⚙️ *Configuración del proyecto* → pestaña **Cuentas de
   servicio* → *Generar nueva clave privada* → *Generar clave*. Se descarga un
   JSON; ese archivo es el secreto del punto **B**. **No** se commitea.

**B. Desplegar la Edge Function y cargar el secreto**

Hay **dos caminos**; el B-alt (Dashboard) **no requiere instalar nada**.

*B-alt. Sin CLI (recomendado si no tienes `supabase` instalado):*

1. Dashboard → **Edge Functions** → *Create a new function* → nombre
   `relay-push` → pegar el contenido de
   `supabase/functions/relay-push/index.ts` → **Deploy**.
2. Dashboard → **Project Settings** → **Edge Functions** → *Manage secrets* (o
   *Secrets*) → agregar `FCM_SERVICE_ACCOUNT` con el **JSON de la cuenta de
   servicio en una sola línea** (punto A4).

*B-cli. Con Supabase CLI (desde la raíz del repo):*

1. Autenticarse:
   ```bash
   supabase login
   ```
2. Enlazar el proyecto:
   ```bash
   supabase link --project-ref fuwxnprnfwhwkewbffov
   ```
3. Desplegar la función:
   ```bash
   supabase functions deploy relay-push
   ```
4. Cargar el secreto de FCM. Hay que pasarlo **en una sola línea**. En PowerShell:
   ```powershell
   $sa = (Get-Content service-account.json -Raw | ConvertFrom-Json | ConvertTo-Json -Compress)
   supabase secrets set FCM_SERVICE_ACCOUNT="$sa"
   ```
   (El JSON de la cuenta de servicio también trae `private_key` con `\n`: el
   *compress* los deja válidos.)

**C. Trigger del aviso (ya aplicado por la migración `0026`)**

El **"Database Webhook"** del Dashboard **ya no existe** en la UI actual. Se
reemplazó por la misma mecánica hecha en SQL (`0026_relay_push_webhook.sql`):

```
INSERT en public.envelopes
        ↓  trigger relay_push_on_envelope (AFTER INSERT)
   net.http_post (pg_net) → /functions/v1/relay-push
        Authorization: Bearer <RELAY_PUSH_WEBHOOK_SECRET>
        ↓
   relay-push valida el secreto propio (no `service_role`)
        ↓ lee devices (service_role) → FCM HTTP v1
```

- El secreto vive en los **secretos de la Edge Function**
  (`RELAY_PUSH_WEBHOOK_SECRET`) y en **Vault** (`relay_push_webhook_secret`); el
  trigger lo lee de Vault. Nunca se versiona.
- `relay-push` se despliega con `--no-verify-jwt` (el secreto propio no es un
  JWT); la función valida el header ella misma.
- La función lee `devices` con `service_role`: por eso la migración incluye
  `grant select on public.devices to service_role`. Sin ese GRANT, PostgREST
  responde `42501 permission denied for table devices`.

**D. Rol IAM para enviar por FCM (ÚNICO PENDIENTE)**

La cuenta de servicio debe poder **enviar** mensajes. Sin esto, FCM responde
`403 Permission 'cloudmessaging.messages.create' denied`.

Google Cloud Console → `https://console.cloud.google.com/iam-admin/iam?project=qbola-b9137`
→ *Otorgar acceso*:

- **Principal:** `firebase-adminsdk-fbsvc@qbola-b9137.iam.gserviceaccount.com`
- **Rol:** *Firebase Cloud Messaging API Admin* (`roles/firebasecloudmessaging.admin`)
  — o bien *Firebase Admin SDK Administrator Service Agent*
  (`roles/firebase.sdkAdminServiceAgent`)

Con ese rol, el circuito de push queda cerrado.

**E. Recompilar el APK**

Con `google-services.json` ya presente, el plugin de Gradle se engancha solo:
```bash
flutter build apk --release
```
Instalar en el dispositivo y **abrir la app al menos una vez** (es cuando se pide
permiso de notificaciones y se registra el token).

### Problemas comunes

| Síntoma | Causa probable | Solución |
|---|---|---|
| La app no compila tras agregar `google-services.json` | `package_name` distinto de `com.qbola.qbola` | Corregir la app Android en Firebase y volver a descargar el JSON. |
| La función responde `403 FORBIDDEN` | El secreto del trigger no coincide con el de la Edge Function | El trigger lee de Vault `relay_push_webhook_secret`; debe tener el **mismo valor** que `RELAY_PUSH_WEBHOOK_SECRET`. |
| La función responde `500 STORAGE` con `42501 permission denied for table devices` | Falta el GRANT a `service_role` | Ya lo aplica `0026`; si no, `grant select on public.devices to service_role;`. |
| La función responde `500` con `403 cloudmessaging.messages.create denied` | La cuenta de servicio no tiene rol de FCM | Otorgar el rol del punto **D**. |
| La función responde `NOT_CONFIGURED` | Falta `FCM_SERVICE_ACCOUNT` | Repetir el punto **B**. |
| `devices.push_token` sigue `null` | La app no se abrió tras instalar o Firebase no arrancó | Abrir la app; comprobar en logs que no diga *"Avisos push no disponibles"*. |
| Llega el aviso pero **sin sonido** | El canal `qbola_push` no existe aún | Abrir la app una vez (lo crea al arrancar) y revisar que las notificaciones del canal no estén silenciadas. |
| El trigger no dispara el POST | `pg_net` no está habilitado o no hay respuesta | `create extension if not exists pg_net;` y revisar `select * from net._http_response order by id desc limit 5;`. |

### Cómo verificar

Instalar en dos dispositivos (A y B), intercambiar contacto por QR, **cerrar B
por completo** (no solo mandarlo a segundo plano), enviar desde A y comprobar que
a B le llega *"Tenés un mensaje nuevo"* con sonido. En el Dashboard,
`devices.push_token` de B debe quedar cargado.

### Límites conocidos

- Si el operador **fuerza la detención** de la app (Ajustes → Detener), Android
  bloquea los avisos hasta reabrirla. Es comportamiento del sistema.
- El aviso es **genérico**: con el vault bloqueado no se puede descifrar quién
  escribió ni qué dice.
- El interruptor *Sonido* de Ajustes controla el sonido propio de la app; el
  canal de push (`qbola_push`) siempre suena.
