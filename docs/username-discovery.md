# Descubrimiento global por `@username` con control de privacidad

> **Estado:** especificación **congelada**. **FASE 0 (auditoría) entregada** y
> **FASE 1 (base de datos + RLS + RPCs firmadas + Edge Function) implementada y
> verificada** contra el Supabase del proyecto.
> Fuente: `@nickactualizacion.txt` (requisitos del producto).
> Regla del proyecto: no se toca el protocolo E2E, el cifrado, el transporte ni
> las RLS de `devices`/`envelopes`. Nada de directorios públicos.

---

# Parte I · Especificación (resumen normativo)

## 1. Objetivo

Cada usuario puede tener, **opcionalmente**, un identificador `@username`
(ej. `@yersey`) para que otra persona pueda **iniciar contacto** con él sin
conocer su teléfono ni otro dato personal. Debe existir un control de
privacidad: **encontrarme por @usuario (ON/OFF)**.

## 2. Lo que NO es (prohibido)

No es una red social ni un directorio público. **No** habrá:

- listado de usuarios, búsqueda parcial, autocompletado;
- endpoint que permita descargar usuarios ni enumeración masiva;
- perfiles públicos, seguidores, recomendaciones, "personas que quizás conozcas";
- publicidad, sincronización completa de contactos, federación externa;
- `username` como identidad criptográfica ni sustituto de claves.

El modelo es: **si conozco el `@username` exacto, puedo intentar iniciar contacto.**

## 3. Separación Identidad / Privacidad

```text
Identity                        Privacy
 ├── identidad de dispositivo    └── descubribilidad del username
 ├── identidad criptográfica
 └── username
```

`discoverable = false` **no** significa `username deleted`:

| Acción | Username | Identidad E2E | Contactos | Conversaciones |
| --- | --- | --- | --- | --- |
| `discoverable = false` | se conserva | intacta | intactos | intactas |
| Cambiar username | cambia | intacta | intactos | intactas |
| Eliminar username | se libera | intacta | intactos | intactas |

## 4. Política de username (normalización y unicidad)

- **Normalización**: `NFKC` → `trim` → **minúsculas ASCII**.
  `@Yersey`, `@yersey`, `@YERSEY` → **el mismo** `yersey` (colisionan).
- **Unicidad**: sobre el valor **normalizado** (`username_normalized UNIQUE`).
- **Alfabeto**: `a-z`, `0-9`, `_`. Debe **empezar y terminar** en alfanumérico
  (sin `_` al inicio/fin, sin `__` consecutivos). Sin puntos ni guiones.
- **Longitud**: mín. **3**, máx. **32** (se recomienda 4+ para reducir squatting).
- **Reservados**: `qbola`, `admin`, `root`, `support`, `help`, `settings`,
  `system`, `null`, `undefined`, `me`, `you`, `official`, `mod`, `staff`, …
- **Prohibidos**: lista de términos ofensivos/suplantatorios (ES/EN), revisable.
- **Solo dígitos**: prohibido un username compuesto solo por dígitos (evita
  confundirlo con identificadores técnicos).
- **Cambios**: máx. **2 cambios / 30 días**.
- **Liberación**: al cambiar o eliminar, el nombre anterior entra en **cooldown
  de 90 días** antes de poder ser reclamado por otro.
- **Colisiones**: si el normalizado ya existe → error uniforme `username_taken`.

## 5. Seguridad y anti-enumeración (requisitos)

- Prohibido permitir `select * from usernames` (o equivalente) para enumerar.
- La resolución debe pasar por un **punto diseñado específicamente** con:
  rate limiting **por cuenta e IP**, respuestas **uniformes**, cooldown,
  detección de abuso, bloqueo temporal y auditoría.
- Con `discoverable = false`, la respuesta externa debe ser **indistinguible**
  de un username inexistente.
- La información devuelta es **mínima**: solo lo necesario para iniciar contacto.
  **Nunca**: teléfono, email, IP, ubicación, última conexión, dispositivos,
  tokens FCM ni datos internos de Supabase.

## 6. Flujos

**Crear / cambiar / desactivar (yo):** Ajustes → Privacidad → Descubribilidad.
**Buscar (otro):** Nuevo contacto → Buscar por `@usuario` (solo exacto) →
identidad → **solicitud de contacto** → Aceptar / Rechazar / Bloquear.

Encontrar un username **no** crea una conversación aceptada: se usa el flujo de
**solicitudes** ya existente en Qbolá.

## 7. Alcance de la primera versión

```text
username exacto + discoverability ON/OFF + resolución segura
+ solicitud de contacto + integración con identidad existente + QR
```

---

# Parte II · FASE 0 — Auditoría

## 8. Arquitectura real relevante (hechos, con evidencia)

### 8.1 Identidad y claves

| Pieza | Dónde | Nota |
| --- | --- | --- |
| `Identity` (id, alias, signingKey Ed25519, exchangeKey X25519, createdAt, version) | `lib/domain/models/identity.dart:11` | Único dato humano: `alias` |
| `IdentityCard` (firmada con Ed25519, 64 B de `selfSignature`) | `lib/domain/models/identity.dart:59` | Es lo que se comparte |
| Generación por `RootSeed` | `lib/domain/identity/identity_factory.dart:28,50` | `deriveSubKey` (BLAKE2b) → 2 pares independientes |
| Persistencia | `lib/infra/storage/identity_vault.dart:37` (`identity.vault`) | DMK + PIN opcional |
| **ID público** | `lib/domain/identity/public_identity_id.dart:38` | `qbl1:<base32(Ed25519Pub)>+checksum`; también es `ContactId` |
| `fingerprint` | `lib/domain/identity/identity_fingerprint.dart:25` | BLAKE2b(Ed25519Pub) → 20 B |
| `recipient_hint` (16 B) | `lib/infra/codec/envelope_service.dart:50` | `BLAKE2b256("qbl1-hint"‖pub)[0..15]`; **se deriva, no se guarda** |

**No existe "perfil"** (nombre visible, bio, foto). Solo `alias`. Tampoco existe
tabla de identidades en el servidor.

### 8.2 Contactos, Vault y solicitudes

| Pieza | Dónde | Nota |
| --- | --- | --- |
| `Contact` | `lib/domain/models/contact.dart:6` | `id, alias, signingKey, exchangeKey, fingerprint, status, source, addedAt, verifiedAt` |
| `ContactStatus` | `lib/domain/models/enums.dart:12` | `unknown, pending, accepted, blocked, changed` |
| `ContactSource` | `lib/domain/models/enums.dart:15` | `qr, code, direct` (wire 1..3 en `contact_wire.dart:9-37`) |
| Alta desde tarjeta | `lib/domain/contact/contact_registrar.dart:22` | `buildFromCard` (por defecto `pending`), `register`, `markVerified` |
| Vault de contactos | `lib/infra/storage/contacts_vault.dart:32` (`contacts.vault`) | `VaultContainer` cifrado (DMK + PIN) |
| Entrante de **desconocido** → contacto `pending` | `lib/infra/messaging/local_messaging_service.dart:252-261, 323-357` | alias provisional `Nuevo · ABCD` |
| Persistir pendiente | `lib/app/onboarding_controller.dart:506` (`addPendingContact`) | no degrada un contacto existente |
| Aceptar / bloquear | `lib/app/onboarding_controller.dart:469` / `:529` | **no hay "rechazar sin bloquear"** ni desbloqueo |
| UI de solicitud | `lib/ui/chat/chat_screen.dart:1391` (`_MessageRequestBar`) + `chats_screen.dart:83-97` | "Solicitudes" separadas de "Chats" |

### 8.3 QR y códigos

| Pieza | Dónde | Nota |
| --- | --- | --- |
| `QrPayloadCodec` | `lib/domain/contact/qr_payload_codec.dart:10,19` | Único esquema: **`qbola:card:`** + Base32 de la tarjeta |
| `IdentityCardCodec` | `lib/domain/identity/identity_card_codec.dart:23` | `version‖signingPub(32)‖exchangePub(32)‖aliasLen(1)‖alias‖selfSig(64)`; **verifica firma** |
| Compartir | `lib/ui/onboarding/my_qr_screen.dart:13` + `qr_panel.dart` / `qr_export.dart` | |
| Importar | `lib/ui/onboarding/add_contact_options_screen.dart:16` → `add_contact_screen.dart:16` | escanear / imagen / código |

### 8.4 Servidor Supabase (estado actual)

- **Solo 4 tablas** en `public`: `devices`, `envelopes`, `relay_challenges`,
  `relay_telemetry`. **No existe** `profiles`, `users`, `identities`,
  `usernames` ni `handles`.
- **RLS**: `devices` → `SELECT` solo de la fila propia (`0004:50-54`); `envelopes`
  → `INSERT` atado al buzón propio con límites temporales, `SELECT/DELETE` solo
  del buzón propio, **sin UPDATE** (`0004:56-87`). `relay_challenges` y
  `relay_telemetry`: RLS sin políticas (solo `service_role`/triggers).
- **Auth**: sesión **anónima** de Supabase; `devices.auth_user_id UNIQUE` ata 1
  fila por sesión. El `recipient_hint` se **deriva en el servidor** en el
  enrolamiento (`supabase/functions/relay-register-challenge/index.ts:97-102`).
- **Edge Functions**: `relay-register-challenge`, `relay-push`,
  `turn-credentials`.
- **Firma Ed25519 verificable en SQL**: `pgsodium.crypto_sign_verify_detached`
  (grant en `0017`, uso en `0027_relay_reenroll_rebind.sql:68-72`).
- **No hay rate limiting** ni tabla de contadores ni `pg_cron`.
- **Última migración**: `0030`. La siguiente es **`0031`**. (Ojo: hay dos `0026`.)
- **El cliente no escribe nada propio** salvo `envelopes`, su `push_token` y los
  objetos de Storage. **No hay resolución remota de identidades**: hoy la
  resolución del remitente es **local**, iterando contactos por hint
  (`local_messaging_service.dart:476-501`).

### 8.5 Ajustes

`SettingsController` (`lib/app/settings_controller.dart:118-142`) persiste claves
en `settings.json` **sin cifrar**. Ya existe la sección **Privacidad**
(`lib/ui/settings/settings_screen.dart:561-602`) con `ContactPolicy`,
`readReceipts`, `OnlineVisibility`, `messagePreview`. Punto natural para colocar
"Descubribilidad".

## 9. Clasificación

### REUTILIZAR
- `IdentityCardCodec` + `QrPayloadCodec` (la tarjeta ya es **auto-verificable**:
  el servidor no puede falsificar identidades).
- `ContactRegistrar` + `ContactsVault` (alta y persistencia).
- Flujo de **contactos `pending`** y su UI (solicitudes).
- Sellado E2E de sobres (`envelope_service.dart`) — una solicitud es un **sobre
  v2 normal** con el payload actual.
- Patrón de Edge Function + RPC `SECURITY DEFINER` + verificación Ed25519 (T4).
- `settings_controller` + sección Privacidad.
- `pgsodium.crypto_sign_verify_detached` ya habilitado.

### MODIFICAR
- `ContactSource`: añadir valor **`username`** (wire `4`; el formato del vault es
  1 byte → retrocompatible). Actualizar `contact_wire.dart` y tests.
- `SettingsController`: nueva clave `username_discoverable` + estado local del
  username (para la UI), sin tocar las existentes.
- `settings_screen.dart`: bloque de "Descubribilidad" + "Mi @usuario".
- `add_contact_options_screen.dart` / `add_contact_screen.dart`: entrada "Buscar
  por @usuario" (exacta).
- `app_services.dart`: cableado del nuevo servicio/resolver.

### CREAR
- `supabase/migrations/0031_username_discovery.sql` (tabla + RLS + RPCs).
- Edge Function `username-resolve` (resolución con límites por IP y cuenta).
- Flutter: modelo + contrato (`UsernameService`/`UsernameResolver`), implementación
  (`infra`), controlador, y UI (Ajustes → Descubribilidad; Nuevo contacto → Buscar
  por @usuario; pantalla "Mi @usuario").
- Tests (ver §14).

### NO TOCAR
- Protocolo E2E, cifrado, `Envelope v1`, outbox, transporte, `KeyStore`/DMK.
- RLS de `devices` y `envelopes`.
- Formato de `identity.vault` / `contacts.vault` (salvo el valor nuevo de source).

## 10. Arquitectura propuesta

```text
Flutter (Ajustes → Privacidad / Nuevo contacto → Buscar @usuario)
        │
UsernameRepository (cliente, Dart)
        │
   ┌────┴──────────────────────────────┐
   │ escrituras (firmadas Ed25519)     │ lectura (resolución)
   ▼                                   ▼
RPC SECURITY DEFINER              Edge Function `username-resolve`
 username_publish / release         (rate limit por IP + cuenta,
   verifica firma con pgsodium       respuesta uniforme)
   │                                   │
   └──────────► tabla `usernames` ◄────┘
        (RLS activado, SIN políticas → invisible a anon/authenticated)
        │
        ▼
UsernameResolver (dominio) → IdentityCard verificada
        │
        ▼
Contact request (sobre v2 existente) → ContactsVault → E2E → conversación
```

**Anclaje**: el username se ata a la **clave de firma Ed25519**
(`signing_pubkey`), **no** a `auth_user_id` (que cambia al reinstalar o perder la
sesión anónima) ni al `alias` (que puede cambiar). Así el username sobrevive a
reinstalaciones, se puede reclamar probando posesión de la clave, y no duplica
identidad.

**Cambio de transporte**: la resolución inicial requiere Internet, pero **la
identidad resultante es la misma** que ya usa Nearby/Relay/Mesh (tarjeta + claves
públicas). El username **no** entra en el camino del mensaje: es solo un
`username → card` bootstrap.

## 11. Diseño del servidor

### 11.1 Tabla `usernames` (migración `0031`)

```text
usernames
  id                  uuid pk default gen_random_uuid()
  username            text not null            -- forma mostrada
  username_normalized text not null unique     -- unicidad real
  signing_pubkey      bytea not null unique    -- ancla = identidad Ed25519 (32 B)
  card                bytea not null           -- IdentityCard firmada (auto-verificable)
  discoverable        boolean not null default false
  created_at          timestamptz not null default now()
  updated_at          timestamptz not null default now()
  check (octet_length(signing_pubkey) = 32)
  check (octet_length(card) between 48 and 512)
  check (username_normalized ~ '^[a-z0-9]([a-z0-9_]*[a-z0-9])?$')
  check (char_length(username_normalized) between 3 and 32)
create index on usernames (signing_pubkey);
```
Más la tabla de liberados (cooldown) `username_releases(username_normalized pk,
released_at, expires_at)` y la de límites `username_lookup_rate(auth_user_id pk,
window_started_at, count)`.

> `unique` en `signing_pubkey` garantiza **1 username por identidad**.
> `discoverable` por defecto **`false`** (privacidad por defecto); la UI de
> creación ofrece activarlo explícitamente. *(Punto a confirmar con el producto.)*

### 11.2 RLS

- `alter table usernames enable row level security;` **sin ninguna política** →
  `anon`/`authenticated` **no** pueden `select/insert/update/delete`. Solo
  `service_role` y funciones `SECURITY DEFINER`.
- Igual para `username_releases` y `username_lookup_rate`.
- Se mantiene `REVOKE ALL ... FROM anon, authenticated`.

### 11.3 RPCs (`SECURITY DEFINER`, `search_path = public, pgsodium`)

| RPC | Firma | Qué hace |
| --- | --- | --- |
| `username_publish` | `(text, bytea card, boolean discoverable, bytea sig)` | Crea/cambia username; exige **firma Ed25519** de `qbl1-username|v1|<normalized>|<pubkey_hex>|<auth.uid()>`; valida política (reservados/prohibidos/longitud/cambios); único por identidad; libera el anterior con cooldown |
| `username_release` | `(bytea sig)` | Elimina el username (registra cooldown 90 d) |
| `username_resolve` | `(text)` — **solo** invocable por la Edge Function (`service_role`) | Devuelve `card` **solo** si existe **y** `discoverable`; si no, **cero filas** |

`username_publish`/`username_release`: `REVOKE ALL FROM public, anon` +
`GRANT EXECUTE TO authenticated` (igual que T4). `username_resolve`:
`REVOKE ALL FROM public, anon, authenticated` (solo `service_role`).

### 11.4 Edge Function `username-resolve`

- Recibe `{ username }`, obtiene `auth.uid()` del JWT y la IP (`x-forwarded-for`).
- Aplica **rate limiting**: por cuenta **y** por IP (ventana deslizante).
- Llama a `username_resolve` con `service_role`.
- **Respuesta uniforme**: `{ found: false }` tanto para inexistente como para
  `discoverable = false` (mismo cuerpo y sin filtrar por timing evitable).
- Si encuentra: `{ found: true, card: "<Base32>", qr: "qbola:card:<...>" }` (~300–400 B).
- Registra el intento (auditoría) sin guardar el username consultado en claro más
  de lo necesario.

## 12. Privacidad (qué conoce quién)

| Dato | Servidor | Usuario que busca | Usuario contactado |
| --- | --- | --- | --- |
| Username | sí (es el índice) | sí (lo teclea) | sí (lo ve en la solicitud) |
| Identidad (claves públicas) | sí (necesario para resolver) | sí, si `discoverable` | sí |
| Teléfono / email | **no existe** | no | no |
| IP | la ve la Edge Function (rate limit); no se persiste ligada al username | no | no |
| Token FCM | sí, en `devices` (ruta de push actual) | **no** | no |
| Profile name (`alias`) | solo dentro de la `card` firmada | sí (para confirmar identidad) | sí |
| Quién consultó a quién | no (no se registra el par) | — | no |
| `discoverable = false` | el servidor lo sabe, el cliente **no puede distinguirlo** de inexistente | respuesta idéntica a inexistente | — |

Notas: `recipient_hint` se deriva de la clave pública, así que el mapeo
`username → identidad` no revela nada que no sea ya público. El servidor **no**
aprende contactos ni conversaciones (las solicitudes siguen siendo sobres E2E).

## 13. Caché local (`username → card`)

- TTL **24 h** en el almacén local; la `card` se **re-verifica** (firma) al
  cargar (una caché manipulada no puede fabricar identidades).
- **Invalidar** si: el usuario bloquea a ese contacto; falla el sellado/la
  solicitud (identidad incongruente); el usuario cambia/elimina su propio
  username; pasó el TTL.
- Guardar `resolved_at` para mostrar "verificado hace X" si hiciera falta.

## 14. Tests propuestos

- **Unit (normalización/política)**: normalización (mayúsculas/espacios/NFKC),
  alfabeto, longitud, reservados, prohibidos, solo dígitos, colisiones.
- **Unit (dominio)**: `username → card` (verificación de firma), caché con TTL e
  invalidaciones.
- **SQL/RPC** (mismo estilo que `0021_relay_t4_tests.sql`): `publish` crea y
  cambia; unicidad; firma inválida → error; `resolve` con `discoverable` ON/OFF;
  inexistente; respuesta uniforme; imposible `select` directo (RLS).
- **Rate limit**: exceder el límite por cuenta y por IP.
- **Contact request**: enviar/aceptar/bloquear desde un username; bloquear impide
  volver a solicitar.
- **Integración**: `username → identity → E2E` (sobre v2 real); `username → contact`
  (source `username`); `username → QR` (compartir la tarjeta).
- **Regresión**: suites existentes (E2E/envelopes/relay) verdes.

## 15. Riesgos

| # | Riesgo | Nivel | Mitigación |
| --- | --- | --- | --- |
| U1 | Enumeración de usernames | 🟠 | RLS sin políticas + `resolve` solo por EF + rate limit cuenta+IP + respuesta uniforme + auditoría |
| U2 | Evasión creando sesiones anónimas nuevas | 🟠 | límite por **IP** en la EF + detección de anomalías (PoW/atestación más adelante) |
| U3 | Squatting / marcas | 🟡 | reservados + prohibidos + cooldown 90 d + límite de cambios |
| U4 | Rotación de identidad deja el username huérfano | 🟡 | el ancla es `signing_pubkey`; cambiar de identidad requiere republicar (documentado) |
| U5 | El servidor aprende qué se consulta | 🟡 | no persistir el username en claro en la auditoría; minimizar logs |
| U6 | Fuga por timing | 🟡 | consulta por índice único (uniforme); respuesta idéntica |
| U7 | Reclamación tras liberar | 🟡 | cooldown 90 d |
| U8 | Alias del usuario revelado en la resolución | 🟡 | devolver `card` (necesaria para el flujo); decisión de producto |

## 16. Archivos a crear / modificar (previsto)

**Crear**
- `supabase/migrations/0031_username_discovery.sql`
- `supabase/functions/username-resolve/index.ts`
- `lib/domain/models/username.dart` · `lib/domain/username/username_policy.dart`
- `lib/domain/contracts/username_service.dart` (publish/release/resolve)
- `lib/infra/username/supabase_username_service.dart`
- `lib/app/username_controller.dart`
- `lib/ui/settings/username_screen.dart` (Mi @usuario / Descubribilidad)
- `lib/ui/onboarding/search_username_screen.dart`
- Tests: `test/domain/username_policy_test.dart`, `test/app/username_controller_test.dart`,
  `test/ui/username_*_test.dart`, y SQL en la migración.

**Modificar**
- `lib/domain/models/enums.dart` + `contact_wire.dart` (`ContactSource.username`)
- `lib/app/settings_controller.dart` + `lib/ui/settings/settings_screen.dart`
- `lib/ui/onboarding/add_contact_options_screen.dart` (+ `add_contact_screen.dart`)
- `lib/app/app_services.dart`, `docs/qbola-1-0-ui-ux.md`

## 17. Fases (según el documento de requisitos)

| Fase | Contenido | Estado |
| --- | --- | --- |
| **FASE 0** | Auditoría + arquitectura + riesgos | ✅ entregada (§8–§16) |
| **FASE 1** | Base de datos + RLS + RPCs + Edge Function | ✅ **implementada y verificada** (§19) |
| FASE 2 | Cliente del servicio/resolver en Flutter (infra) | ✅ **implementada y verificada** (§20) |
| FASE 3 | Flutter models/repository | ✅ **implementada y verificada** (§20) |
| FASE 4 | UI (Ajustes + Buscar) | ✅ **implementada** (§21) |
| **FASE A** | Nombre único (alias = `@usuario`) en alta, Ajustes y Perfil | ✅ **implementada** (§22) |
| **FASE B** | Foto de perfil (E2E a los contactos que elijas) | ✅ **implementada** (§23) |
| FASE 5 | Contact requests | ✅ **implementada** (§24) |
| FASE 6 | QR (reutilizar `qbola:card:`) | ✅ cubierta por el QR existente (§24.4) |
| FASE 7 | Anti-spam / rate limiting (refinado) | ✅ **implementada** (§25) |
| FASE 8 | Tests completos | ✅ **implementada** (§25.4) |
| FASE 9 | Pruebas reales Android | ⏳ pendiente |

## 18. Decisiones confirmadas

1. ✅ **Descubribilidad por defecto: OFF** (privacidad primero). La UI de creación
   ofrecerá activarla explícitamente.
2. ✅ **La resolución devuelve la `IdentityCard`** (que incluye el `alias`) para que
   el buscador confirme la identidad; el cliente verifica la firma Ed25519.
3. ✅ **"Rechazar" ≡ bloquear** (sin cambios en el modelo de contactos).
4. ✅ **Límites iniciales**: 10 resoluciones/min y 30/hora por cuenta; 60/min por
   IP; 2 cambios de username / 30 días; cooldown 90 días. (Queda para FASE 7 el
   máximo de solicitudes pendientes hacia el mismo usuario.)
5. ✅ **QR: se reutiliza `qbola:card:`**; `qbola:user:@x` queda descartado por ahora.

---

## 19. FASE 1 — entregado y verificado

### 19.1 Artefactos

| Artefacto | Ruta |
| --- | --- |
| Migración (tablas + política + RPCs) | `supabase/migrations/0031_username_discovery.sql` |
| Tests SQL de servidor (21 casos) | `supabase/migrations/0032_username_discovery_tests.sql` |
| Edge Function de resolución | `supabase/functions/username-resolve/index.ts` |
| Generador de vectores (tarjetas + firmas) | `tool/generate_username_vectors.dart` |

### 19.2 Esquema aplicado (verificado en el proyecto)

- `usernames` (RLS **sin políticas**): `username_normalized` **único**,
  `signing_pubkey` **único**, `card` (IdentityCard firmada), `discoverable`
  `false` por defecto.
- `username_releases` (cooldown 90 días + registro de cambios por identidad).
- `username_lookup_rate` (contadores de ventana).
- `username_reserved` (39 palabras: reservadas de servicio + bloqueadas).

### 19.3 RPC (todas `SECURITY DEFINER`)

| RPC | Permiso | Firma canónica |
| --- | --- | --- |
| `username_publish(text, bytea, boolean, bytea)` | `authenticated` | `qbl1-username\|v1\|<norm>\|<pub_hex>\|<uid>` |
| `username_release(text, bytea)` | `authenticated` | `qbl1-username-release\|v1\|<norm>\|<pub_hex>\|<uid>` |
| `username_resolve(text)` | solo `service_role` | — |
| `username_rate_take(text, int, int)` | solo `service_role` | — |

La identidad se toma de `devices` (el dispositivo enrolado de la sesión): la
tarjeta debe contener **esa misma** clave y la firma se verifica con
`pgsodium.crypto_sign_verify_detached` (igual que T4).

### 19.4 Verificación ejecutada (21 casos, todos verdes)

`0032` se aplicó sin excepción en el Supabase del proyecto:

- **Normalización**: `  @YerSey  ` → `yersey`; `@YERSEY` reusa la misma firma.
- **Descubribilidad**: `false` → la resolución devuelve **0 filas** (idéntico a
  inexistente); al activarla devuelve 1 fila con la tarjeta correcta.
- **Unicidad**: otro identidad pidiendo `yersey` → `username_taken`.
- **Política**: reservado (`admin`), corto (`ab`) y solo dígitos (`12345`) →
  `username_invalid`.
- **Firma**: firma de otro mensaje → `signature_invalid`; tarjeta de otra
  identidad → `key_mismatch`; sesión sin dispositivo → `device_not_enrolled`.
- **Cambio/cooldown**: el nombre liberado no se resuelve y no se puede reclamar
  (`username_unavailable`); 2 cambios permitidos y el 3.º → `too_many_changes`.
- **RLS**: `authenticated` **no** puede leer `usernames`
  (`insufficient_privilege`); `anon` **no** puede ejecutar `username_publish`.
- **Rate limit**: el 3.ᵉʳ intento con límite 2 → bloqueado.

### 19.5 Edge Function desplegada y verificada

`supabase functions deploy username-resolve` ejecutado contra el proyecto
(`fuwxnprnfwhwkewbffov`). Comprobado en remoto:

| Caso | Resultado |
| --- | --- |
| Sin `Authorization` | `401 { error: 'NO_SESSION' }` |
| Username inexistente | `200 { found: false }` |
| Username reservado/malformado (`@ADMIN`) | `200 { found: false }` (uniforme) |

Despliegue manual (cuando cambie la función):

```bash
supabase functions deploy username-resolve
```

### 19.6 Siguiente

FASE 2/3 (cliente Dart) → ya entregada, ver §20.

---

## 20. FASE 2/3 — entregado y verificado (cliente Dart, sin UI)

Cliente Flutter del `@username` sobre el mismo patrón que T4 (sesión anónima +
`rpc` + `functions.invoke`). **Sin UI**: la interfaz llega en FASE 4.

### 20.1 Artefactos

| Artefacto | Ruta | Rol |
| --- | --- | --- |
| Política espejo (normalización + validación) | `lib/domain/username/username_policy.dart` | Igual que `qbola_username_*` del servidor |
| Modelos y estados | `lib/domain/models/username.dart` | `OwnUsername`, `UsernameResolution`, `UsernameLookup`, enums de estado |
| Puerto de dominio | `lib/domain/contracts/username_service.dart` | `mine` / `publish` / `release` / `resolve` |
| Implementación | `lib/infra/username/supabase_username_service.dart` | RPC + Edge Function sobre el relay |
| Caché local | `lib/infra/username/username_cache.dart` | `username → card` con TTL 24 h |
| Controlador | `lib/app/username_controller.dart` | `ChangeNotifier` que orquesta los flujos |
| Migración RPC propia | `supabase/migrations/0033_username_mine.sql` | `username_mine()` |
| Tests SQL de `username_mine` | `supabase/migrations/0034_username_mine_tests.sql` | 6 casos |
| Cableado | `lib/app/app_services.dart` | `usernameService` + `usernameCache` |

### 20.2 Política espejo

`normalizeUsername` (quita `@`, `trim`, minúsculas) y `usernamePolicyError`
replican la política del servidor: longitud **3–32**, juego `a-z0-9_`, sin `__`,
no solo dígitos y **39 palabras reservadas**. `publish` **valida en local y no
llama al servidor** si el nombre es inválido (ahorra una ida y vuelta y evita
filtrar intentos obvios).

### 20.3 Firma y mensajes canónicos

Deben coincidir byte a byte con `0031`; se envía el nombre **normalizado**:

- `publish`: `qbl1-username|v1|<normalized>|<pub_hex>|<uid>`
- `release`: `qbl1-username-release|v1|<normalized>|<pub_hex>|<uid>`

`resolve` llama a la Edge Function `username-resolve` y mapea `429` → `limited`
(sin distinguir "no encontrado" de "no descubrible": ambos son `notFound`).

### 20.4 Caché (`username → card`)

- TTL de **24 h** (`kUsernameCacheTtl`) en `username_cache.json`.
- Al leer, **re-verifica la firma Ed25519** de la tarjeta cacheada antes de
  confiar en ella (una caché manipulada no crea identidades falsas).
- Un resultado **"no encontrado" NO se cachea** (no se envenena la caché con la
  ausencia de un nombre que puede reclamarse luego).

### 20.5 Verificación ejecutada

- **Migraciones 0033/0034 aplicadas y verdes** en el Supabase del proyecto
  (6 casos: sin sesión, con identidad, sin username, `discoverable`, etc.).
- **25 tests** nuevos: `test/domain/username_policy_test.dart`,
  `test/infra/username/username_cache_test.dart`,
  `test/app/username_controller_test.dart` (`_FakeUsernameService`).
- **Suite completa: 636 verdes** (`flutter test`) y **`flutter analyze` sin
  issues**.
- Sin cambios en protocolo, cifrado ni transporte.

### 20.6 Siguiente

FASE 4 (UI) → ya entregada, ver §21.

---

## 21. FASE 4 — entregado (UI)

Interfaz del `@username`: crear/gestionar el nombre propio y buscar contactos
por nombre. **Sin cambios** en protocolo, cifrado ni transporte.

### 21.1 Artefactos

| Artefacto | Ruta | Rol |
| --- | --- | --- |
| "Mi @usuario" | `lib/ui/settings/username_screen.dart` | Crear/cambiar, toggle de descubribilidad, copiar/compartir/liberar |
| Fila en Ajustes | `lib/ui/settings/settings_screen.dart` | Privacidad → "Mi @usuario" (estado en vivo) |
| "Buscar por @usuario" | `lib/ui/onboarding/search_username_screen.dart` | Resolver nombre exacto → alta de contacto |
| Opción de alta | `lib/ui/onboarding/add_contact_options_screen.dart` | 4.ª tarjeta "Buscar por @usuario" |
| Puente | `lib/app/onboarding_controller.dart` | `username` (único por sesión) |

### 21.2 Flujo "Mi @usuario"

- **Crear/cambiar**: diálogo con el campo (prefijo `@`, validación local por
  `usernamePolicyError`) y un interruptor de descubribilidad (**OFF** por
  defecto). Al guardar se llama `publish`; el resultado se traduce a un mensaje.
- **Descubribilidad**: el interruptor de la pantalla vuelve a `publish` con el
  mismo nombre y el nuevo valor (no cambia el nombre ni consume un cambio).
- **Copiar / Compartir**: al portapapeles (`@nombre`) y por la hoja del sistema.
- **Liberar**: confirmación destructiva → `release` (cooldown 90 días); no toca
  identidad, contactos ni chats.

### 21.3 Flujo "Buscar por @usuario"

1. Se normaliza y valida el texto en local (`isValidUsername`).
2. `UsernameController.resolve` (caché → Edge Function) devuelve la tarjeta con
   la firma **ya verificada**.
3. *(FASE 5 → §24)* Se muestra la identidad y se envía una **solicitud de
   contacto**; ya no se reutiliza el alta por QR (`codeForCard` se retiró).
4. `notFound` ("no existe o no descubrible", indistinguibles), `limited`
   (límite de consultas) y `unavailable` (red) se explican con mensajes propios.

### 21.4 Verificación

- `flutter analyze` → **sin issues**.
- Suite completa → **636 verdes**.
- Sin tests de UI nuevos (los flujos se apoyan en controladores ya cubiertos);
  la validación manual se hace en el emulador/dispositivo.

### 21.5 Siguiente

FASE 5 y 6 pendientes; entre medias se entregó la **FASE A** (§22), que cambia el
modelo de nombre.

---

## 22. FASE A — nombre único (alias = `@usuario`)

Cambio de producto: el **alias** de la tarjeta firmada y el **`@usuario`** dejan
de ser dos valores y pasan a ser **uno solo**. Decisiones tomadas con el usuario:

1. ✅ **Un solo nombre**: el que se elige es alias y `@usuario` a la vez.
2. ✅ **Descubribilidad activa desde el alta** (queda hasta que el usuario la
   quite), mostrada como un interruptor explícito.
3. ✅ El nombre se elige **en el primer arranque** y se ve/cambia en Ajustes y
   en Perfil.

### 22.1 Consecuencias del modelo

- El nombre debe cumplir la **política del `@usuario`** (3–32, `a-z0-9_`, sin
  `__`, no solo dígitos, sin reservados y **único globalmente**).
- Un usuario con un alias antiguo que no cumpla esa política (p. ej. "Juan
  Pérez") verá que **su nombre no sirve como `@usuario`** y deberá elegir uno
  nuevo; el cambio renombra también la tarjeta.
- Cambiar de nombre cuenta para el **límite de 2 cambios/30 días** del servidor.
  Cambiar solo la **descubribilidad** (mismo nombre) **no** consume cambios:
  `username_publish` solo cuenta cuando `username_normalized` cambia (§19.3).
- Las **claves, el ID y la huella digital no cambian** al renombrar: el alias se
  re-firma a partir del mismo `RootSeed`.

### 22.2 Artefactos

| Artefacto | Ruta | Rol |
| --- | --- | --- |
| Alta con el nombre | `lib/ui/onboarding/create_identity_screen.dart` | Paso "Tu nombre" + interruptor + publicación al crear |
| Cambio atómico | `lib/app/onboarding_controller.dart` | `name` + `changeName()` (publica y solo entonces persiste) |
| Pantalla "Mi nombre" | `lib/ui/settings/name_screen.dart` | Cambiar/visibilidad/copiar/compartir/liberar (sustituye a `username_screen.dart`) |
| Ajustes | `lib/ui/settings/settings_screen.dart` | "Mi alias" + "@usuario" fusionados en **"Mi nombre"** |
| Perfil | `lib/ui/shell/profile_screen.dart` | Muestra el nombre/`@usuario` y da acceso |
| Adopción de estado | `lib/app/username_controller.dart` | `adopt()` + `messageForStatus()` público |

### 22.3 Cambio atómico (`changeName`)

1. Valida la política **en local**.
2. Construye la identidad con el nombre nuevo **sin guardarla** y re-firma la
   tarjeta.
3. Publica con esa tarjeta (`username_publish`). Si el servidor rechaza
   (ocupado, cooldown, límite de cambios, sin red…), **no se toca nada**.
4. Solo si el servidor acepta: guarda la identidad renombrada y adopta el
   estado en `UsernameController` (refresca la caché `nombre → tarjeta`).

Así nunca queda un alias sin `@usuario` (ni al revés).

### 22.4 Alta sin bloquear y publicación automática

Si al crear la identidad la publicación falla (sin red, nombre ocupado), el
asistente **continúa**: la identidad ya está creada y se muestra un aviso.

La publicación es **automática**: **no** hay botón «Publicar». Se reintenta sola
al arrancar la app (`QbolaShell` → `ensureUsernamePublished`) y al abrir
**Mi nombre**. El único control es el interruptor **«Permitirme ser encontrado»**
(`setDiscoverable`): al desactivarlo, el servidor responde «no existe» para ese
nombre, así que dejas de ser encontrable (no solo invisible en las búsquedas).

### 22.5 Verificación

- `flutter analyze` → **sin issues**.
- Suite completa → **639 verdes** (3 tests nuevos de `adopt` y
  `messageForStatus`).
- Sin cambios en protocolo, cifrado ni transporte.

### 22.6 Siguiente

FASE B (foto de perfil) → entregada, ver §23.

---

## 23. FASE B — foto de perfil (E2E)

La foto **no** puede ir en la `IdentityCard` (protocolo congelado) ni se añaden
valores al `MessagePayload` (`payloadFlags` debe ser 0 en v1/v2). Por eso se
reparte con el **envío de archivos E2E** que ya existe y se marca con un **nombre
de archivo reservado** dentro del descriptor cifrado.

Decisiones tomadas con el usuario:

1. ✅ Entrega **E2E** al conjunto de contactos que elija la política (elegido
   frente al "servicio de perfil en el relay").
2. ✅ Visibilidad con **4 opciones** (Todos · Solo mis contactos · Solo los que yo
   elija · Nadie).
3. ✅ Se implementa **después** de la unificación del nombre (§22).

### 23.1 Mecanismo (sin cambios de protocolo)

- **Marcador**: `kProfilePhotoFileName = 'qbola-avatar.jpg'` viaja en el campo
  `name` del `FileAttachment` (dentro del sobre, cifrado E2E).
- **Envío**: `ConversationsController.sendFile(..., name: kProfilePhotoFileName,
  mimeType: 'image/jpeg')` — el mismo camino que cualquier imagen.
- **Recepción**: al cargar/recibir mensajes, los adjuntos entrantes con ese
  nombre se descargan una vez y se guardan como **avatar del contacto**
  (`profile/contacts/<id>.jpg`). Las filas de esa foto **no se muestran** como
  mensajes de chat (ni en la conversación ni en el preview de la lista) y no
  cuentan como no leídas: `ConversationController._toViewMessage` devuelve
  `null` para ellas.
- **Envío automático**: el shell (`_shareProfilePhoto`) reparte la foto a los
  contactos que marca la visibilidad al cargar, al cambiar la foto o la
  visibilidad, y al agregar un contacto. No hay botón «Compartir».

### 23.2 Artefactos

| Artefacto | Ruta | Rol |
| --- | --- | --- |
| Marcador y política | `lib/domain/models/profile_photo.dart` | `kProfilePhotoFileName`, `PhotoVisibility` |
| Almacén local | `lib/infra/storage/profile_photo_store.dart` | Mi foto, fotos de contactos y estado |
| Controlador | `lib/app/profile_photo_controller.dart` | Foto, política, elegidos, envíos y avatares |
| Edición desde el avatar | `lib/ui/shell/profile_screen.dart` | Tocar el avatar abre `_ProfilePhotoSheet` (elegir/cambiar/quitar + visibilidad) |
| Envío + recepción | `lib/app/conversations_controller.dart` | `sendFile` (sin burbuja), `_buildViewMessages` + `_absorbProfilePhotoMessage` |
| Reparto automático | `lib/ui/shell/qbola_shell.dart` | `_shareProfilePhoto` (E2E) y guarda la foto recibida |
| Avatares | `lib/ui/shell/contacts_screen.dart`, `lib/ui/chat/chat_screen.dart` | Muestran la foto del contacto |

### 23.3 Detalles

- **Sin reenvíos innecesarios**: se guarda la huella de la foto enviada y el
  conjunto de destinatarios; al cambiar la foto se invalida y se vuelve a
  repartir. La política "Todos" se resuelve contra los contactos actuales.
- **Por defecto**: la visibilidad arranca en **«Solo mis contactos»**.
- **Edición intuitiva**: no hay pantalla "Mi foto de perfil"; se toca el **avatar**
  en Perfil (donde salen las iniciales) y se abre una hoja.
- **Tope** de 2 MB (imagen de avatar; ahorro de datos) y recorte a 512 px en la
  galería.
- **Privacidad**: la foto local no se cifra (es material que el usuario decide
  compartir); los vaults de identidad y contactos siguen cifrados. La foto
  viaja cifrada E2E y el relay solo ve un objeto opaco.

### 23.4 Verificación

- `flutter analyze` → **sin issues**.
- Suite completa → **684 verdes**.
- Sin cambios en protocolo, cifrado ni transporte.

### 23.5 Siguiente

Sin pendientes en esta fase: el reparto es **automático** (incluidos los
contactos nuevos) y la foto no ensucia las conversaciones.

---

## 24. FASE 5 — solicitud de contacto (y FASE 6)

Cierra el flujo pedido en §35: `Nuevo contacto → Buscar @usuario → @yersey →
**Solicitar contacto** → E2E → Conversación`.

### 24.1 Qué cambia

Antes, "Buscar por @usuario" reutilizaba el alta por QR y guardaba el contacto
como **verificado**. Ahora:

1. Se resuelve el nombre (tarjeta firmada, verificada).
2. Se muestra la identidad encontrada (nombre + huella) y un botón **Solicitar
   contacto**.
3. Se registra el contacto con el estado nuevo **`requested`** (fuente
   `username`) y se envía el **primer mensaje**, que *es* la solicitud.

El receptor ya tenía el mecanismo: un mensaje de un remitente desconocido crea un
contacto **`pending`** y el chat ofrece **Aceptar/Bloquear**. No se añade ningún
tipo de mensaje ni campo nuevo al protocolo.

### 24.2 Por qué un estado nuevo (`requested`)

`pending` está reservado a las solicitudes **entrantes** (la lista de Chats las
separa y el chat muestra Aceptar/Bloquear en lugar del compositor). Si el emisor
guardara el contacto como `pending`, vería su propia solicitud como si fuera
entrante. `accepted` implicaría "verificado", y la resolución por `@usuario` **no**
sustituye a la comparación de huella en persona.

`requested` = «agregado para conversar, **sin verificar**»: aparece en la lista
normal de Chats, con compositor, y el indicador de verificación sigue en
«sin verificar» (como `pending`).

### 24.3 Artefactos

| Artefacto | Ruta | Rol |
| --- | --- | --- |
| Estados | `lib/domain/models/enums.dart` | `ContactStatus.requested`, `ContactSource.username` |
| Wire del vault | `lib/domain/models/contact_wire.dart` | `requested` → 6, `username` → 4 |
| Solicitud | `lib/app/onboarding_controller.dart` | `requestContact(card)` (una por identidad) |
| UI | `lib/ui/onboarding/search_username_screen.dart` | Muestra la identidad y envía la solicitud |

### 24.4 FASE 6 (QR)

Se mantiene la decisión de §18.5: **se reutiliza `qbola:card:`** y `qbola:user:@x`
queda descartado. El QR de "Mi QR" ya comparte la tarjeta, que ahora lleva el
**nombre único** (§22), así que la FASE 6 no requiere artefactos nuevos.

### 24.5 Anti-spam (adelanto de FASE 7)

- **Una solicitud por identidad**: `requestContact` no vuelve a pedir si ya es
  contacto (el botón pasa a "Ya es contacto").
- Límites de resolución ya activos (§19.4) + bloqueo del receptor.

Queda para la FASE 7 el refinado (p. ej. ventana temporal entre solicitudes).

### 24.6 Verificación

- `flutter analyze` → **sin issues**.
- Suite completa → **649 verdes** (1 test nuevo: round-trip de `requested` +
  `username` en el vault).
- Sin cambios en protocolo, cifrado ni transporte.

---

## 25. FASE 7 y FASE 8 — anti-spam refinado y tests

### 25.1 Límites ya existentes (§19.4)

- Resolución: **10/min y 30/h por cuenta**, **60/min por IP** (Edge Function).
- Publicación: **2 cambios de nombre / 30 días**, cooldown de **90 días** por
  nombre liberado, 39 palabras reservadas.
- Una **solicitud por identidad** (§24.5).

### 25.2 Añadido en FASE 7 (cliente)

Las solicitudes viajan como **mensajes E2E**, así que no hay un registro en el
servidor donde contar; el límite se aplica en el cliente:

| Regla | Valor | Efecto |
| --- | --- | --- |
| Cooldown por identidad | 24 h | No se repite una solicitud a la misma persona (aunque la elimines o la bloquees) |
| Límite por ventana | 20 / 24 h | No se puede escribirle a media agenda de golpe |

Lógica **pura** en `lib/domain/contact/contact_request_policy.dart`
(`decideContactRequest`, `contactRequestCooldownRemaining`), persistencia en
`lib/infra/storage/contact_request_store.dart` (`contact_requests.json`, UTC), y
aplicación en `OnboardingController.requestContact`.

`ContactRequestResult` traduce todo a cinco estados para la UI: `sent`,
`alreadyContact`, `cooldown` (con tiempo restante), `rateLimited`, `failed`.

> El receptor **siempre** puede bloquear; el bloqueo descarta al remitente en la
> recepción (§19). Estos límites son la barrera del **emisor**.

### 25.3 Por qué en el cliente

Un límite en el servidor exigiría registrar cada solicitud en Supabase, lo que
revelaría **con quién intentas hablar** — justo lo que el modelo de privacidad
evita (el relay es ciego). El coste aceptado: un cliente modificado podría
saltarse el límite, pero el receptor sigue protegido con **bloqueo** + el límite
de resolución por IP/cuenta.

### 25.4 Tests (FASE 8)

| Área | Test |
| --- | --- |
| Política (permitido / cooldown / borde / límite por ventana / ventana vencida / prioridad) | `test/domain/contact/contact_request_policy_test.dart` |
| Almacén (vacío, round-trip, reemplazo, corrupto, `clear`) | `test/infra/storage/contact_request_store_test.dart` |
| Receptor: remitente desconocido → contacto `pending` | `test/infra/messaging/local_messaging_service_incoming_test.dart` |
| Vault: `requested` + `username` round-trip | `test/infra/storage/contacts_vault_test.dart` |

**662 verdes** y `flutter analyze` sin issues.

### 25.5 Pendiente (FASE 9)

Pruebas en **dispositivos Android reales**: instalar el APK de build **2062** en
dos teléfonos y recorrer el flujo completo (`Mi nombre` → buscar `@usuario` →
solicitud → aceptar → conversación; y la foto de perfil).
