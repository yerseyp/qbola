# P2 — Almacenamiento local (SQLCipher) (DISEÑO)

> Estado: **APROBADA e implementada.** Diseño congelado M1..M8, con **M1 y M7
> revisados** (ver §3.1): `sqlcipher_flutter_libs` quedó EOL y se sustituye por
> los build hooks de `package:sqlite3` 3.x (`source: sqlcipher`), que aportan un
> binario SQLCipher precompilado también para Windows (sin MSVC). Esto hace
> viable el cifrado real **en host y en dispositivo** (M7 satisfecho por el
> motor; **no** se aplica M7-a).
> Construye sobre P1.3/P1.4/P1.5a (vaults) y P1.6 (DMK en hardware).
> **No** incluye mensajería (flujo), transporte, blobs/adjuntos ni UI.

## 1. Objetivo y no-alcance

**Objetivo único:** implementar el puerto `LocalStore` sobre **SQLite cifrado
(SQLCipher, D7)** y, encima, los **repositorios de dominio** que hoy no tienen
persistencia: conversaciones, mensajes, outbox, routing, recibos y eventos de
confianza. Es la base de datos local que consumirá P3 (mensajería).

**Incluye:**
- `LocalStore` real (apertura, transacciones, cierre) con clave derivada de la DMK.
- Esquema v1 + migraciones versionadas.
- Implementación de los repositorios que tienen modelo de dominio.
- Tests de host (lógica) + verificación de cifrado en dispositivo.

**No incluye:** flujo de mensajería, transporte, `BlobStore`/adjuntos, backup,
`settings`/`data_policy`/`event_log` (sin modelo/uso aún), UI.

## 2. Contratos (sin cambios)

Se implementan puertos ya definidos; **no se modifican**:

- [`LocalStore`](../lib/domain/contracts/local_store.dart): `initialize()`,
  `runInTransaction(action)`, `close()`.
- [`ConversationRepository`, `MessageRepository`, `OutboxRepository`,
  `RoutingRepository`](../lib/domain/contracts/repositories.dart).
- [`ReceiptRepository`, `TrustEventRepository`](../lib/domain/contracts/receipt_repository.dart).

`IdentityRepository` y `ContactRepository` existen como puertos, pero sus datos
**ya** viven en los vaults (P1.4/P1.5a): no se duplican (ver M4).

## 3. Decisiones ratificadas (congelado)

| DTO | Resolución |
|---|---|
| **M1** | Motor: **`drift` 2.33.0 + `package:sqlite3` 3.x** con **build hooks** (`sqlite3: source: sqlcipher`). La BD cifrada se abre con `NativeDatabase` en host y dispositivo. Añade codegen (`drift_dev` + `build_runner`). **Revisión** de `sqlcipher_flutter_libs` (EOL) — ver §3.1. |
| **M2** | Clave de la BD: `crypto_kdf(DMK, "qbl-lcl1", subKeyId=3)` (identidad=1, contactos=2, **BD=3**), vía `PRAGMA key` (hex). |
| **M3** | Tablas v1: `conversations`, `messages`, `outbox`, `delivery_receipts`, `read_receipts`, `routing_cache`, `trust_events`. **No** se crean `identity` ni `contacts` (ya en los vaults). Se difieren `message_attachments`, `blobs`, `settings`, `data_policy`, `event_log`. |
| **M4** | `IdentityRepository`/`ContactRepository`: **no** se implementan en P2 (los cubren los vaults). Se documenta la asimetría. |
| **M5** | Migraciones con `PRAGMA user_version` + lista ordenada; `initialize()` abre y migra. |
| **M6** | Fichero: `<directorio de datos>/qbola.db` (junto a `identity.vault`/`contacts.vault`). |
| **M7** | **Cifrado también en host: SATISFECHO por el motor.** El binario SQLCipher precompilado que aporta el hook de `package:sqlite3` se carga en los tests de host (Windows) y cifra de verdad: **no** hace falta vendorizar nada a mano ni compilar con MSVC. En consecuencia **no se aplica el fallback M7-a**. Verificado: `PRAGMA cipher_version` = `4.18.0 community`. |
| **M8** | Índices/PK: `messages(conversationId, seq)` único + `messages(messageId)` PK; `outbox(messageId)` PK; dedup por clave primaria. |

### 3.1 Revisión de M1 (sqlcipher_flutter_libs → hooks)

Durante la verificación previa a la implementación se confirmó que:

- **`sqlcipher_flutter_libs` está EOL** (`0.7.0+eol`): *"Starting from version
  0.7.0, this package no longer does anything"*. Drift ≥ 2.32 ya no lo requiere.
- El mecanismo vigente de `package:sqlite3` 3.x son los **build hooks**, que
  descargan binarios precompilados (SQLite, **SQLCipher** y SQLite3MultipleCiphers)
  para todas las plataformas soportadas, **incluido Windows x64**.
- Selección en `pubspec.yaml`:
  ```yaml
  hooks:
    user_defines:
      sqlite3:
        source: sqlcipher
  ```
- **No se requiere MSVC** (que sí está ausente en este entorno). Por tanto M7
  queda cubierto por el motor y no se aplica M7-a.
- `drift`/`drift_dev` se fijan a **2.33.0**: las versiones ≥ 2.34 exigen
  `analyzer >=13`, incompatible con los pines `test`/`test_api`/`matcher` de
  `flutter_test` (SDK).

## 4. Esquema v1 propuesto

```
conversations(id TEXT PK, contactId TEXT, ephemeralTtlMs INTEGER NULL,
              lastMessageAt INTEGER NULL, unreadCount INTEGER NOT NULL DEFAULT 0)

messages(id TEXT PK, conversationId TEXT NOT NULL, senderId TEXT NOT NULL,
         recipientId TEXT NOT NULL, seq INTEGER NOT NULL, createdAt INTEGER NOT NULL,
         expiresAt INTEGER NULL, contentType INTEGER NOT NULL,
         payloadRefId TEXT NULL, payloadRefType TEXT NULL, payloadRefSize INTEGER NULL,
         replyTo TEXT NULL,
         UNIQUE(conversationId, seq))

outbox(messageId TEXT PK, state INTEGER NOT NULL, attempts INTEGER NOT NULL DEFAULT 0,
       priority INTEGER NOT NULL DEFAULT 0, nextAttemptAt INTEGER NULL, expiresAt INTEGER NULL)

delivery_receipts(receiptId TEXT PK, envelopeId TEXT NOT NULL, at INTEGER NOT NULL,
                  signature BLOB NULL)

read_receipts(receiptId TEXT PK, messageId TEXT NOT NULL, at INTEGER NOT NULL,
              signature BLOB NULL)

routing_cache(peerId TEXT PK, nextHop TEXT NOT NULL, transport INTEGER NOT NULL,
              lastSeen INTEGER NOT NULL, ttlMs INTEGER NOT NULL,
              pathQuality REAL NOT NULL DEFAULT 0, confidence REAL NOT NULL DEFAULT 0)

trust_events(id INTEGER PK AUTOINCREMENT, contactId TEXT NOT NULL, type INTEGER NOT NULL,
             at INTEGER NOT NULL, details TEXT NULL)
```

- Timestamps en **milisegundos UTC**; enums y `contentType` por **tablas wire** con
  0 reservado (mismo criterio que P1.5a), nunca `.index` directo.
- `BlobRef` se desnormaliza en `messages` (id/tipo/tamaño) mientras los blobs no
  estén en alcance.

## 5. Modelo de amenaza

- **Protege:** lectura de la BD en reposo (SQLCipher AES-256). La clave se deriva
  de la DMK, que a su vez la custodia el hardware (P1.6). Sin la DMK, la BD es
  ilegible; con PIN incorrecto, no se abre.
- **NO protege:** dispositivo rooteado/jailbreak con ataque activo, memoria del
  proceso, ni el contenido de adjuntos (fuera de alcance).
- **Coherencia:** si se borra la DMK (P1.6), la BD queda ilegible — mismo
  comportamiento explícito que los vaults.

## 6. Criterios de aceptación

**Host (`flutter test` / `dart test`):**
1. Repositorios: round-trip por entidad; dedup de mensajes por PK; orden por
   `seq`; `outbox.due(now)` por prioridad/`nextAttemptAt`; `routing.prune(now)`;
   `byConversation(limit, before)`.
2. **Cifrado real (M7)**: abrir la BD con clave correcta funciona; con clave
   distinta **falla**; y el fichero **no** tiene la cabecera de SQLite estándar
   (está cifrado). Se ejecuta en host (`flutter test`) y en dispositivo
   (`integration_test`).
3. `flutter analyze` limpio y suite existente verde.

**Dispositivo (integration_test):**
4. La BD se crea **cifrada**; `initialize()` no abre sin la clave correcta.
5. Reabrir con la **misma DMK** recupera los datos; con otra clave falla.
6. E2E: crear conversación/mensaje → cerrar la app → reabrir → datos recuperados.

## 7. Riesgos

- **Compatibilidad** de `drift`/`sqlcipher_flutter_libs` con Flutter 3.44 / Dart
  3.12 y deps nativas nuevas (como `jni` en `path_provider`): **verificar antes de
  fijar versiones**.
- **M7 (binario SQLCipher para Windows host)**: **resuelto.** El hook descarga un
  binario precompilado (no requiere MSVC). Riesgo residual: el build SQLCipher de
  `package:sqlite3` es *community edition*, enlaza OpenSSL en algunas plataformas
  y puede traer una SQLite algo más antigua que el build normal.
- **Versiones**: `drift`/`drift_dev` fijados a 2.33.0 por el conflicto de
  `analyzer` (ver §3.1).
- **Modelo sin uso aún**: `settings`/`data_policy`/`event_log` se difieren para no
  diseñar columnas sin consumidor real.

## 8. Entregables previstos

- `lib/infra/storage/` — implementación de `LocalStore` (SQLCipher) + esquema.
- `lib/infra/repository/` — implementación de los repositorios.
- Cableado en `AppServices.bootstrap()` (se construye el `LocalStore`; **sin**
  tocar vaults). La **apertura es perezosa**: la clave sale de la DMK (M2) y en el
  arranque puede no existir todavía (instalación nueva), así que `initialize()` se
  invoca cuando la identidad ya está disponible.
- Tests host de repositorios + `integration_test` de cifrado en dispositivo.
- Actualización de `pubspec.yaml` (motor + libs nativas, según M1).

## 9. Después de P2

P3 (mensajería) sobre `LocalStore` + el `Envelope v1` ya congelado: redactar →
cifrar+firmar → guardar → outbox, y recepción → verificar → descifrar → guardar.

### 9.1 Nota de transición — nomenclatura de la ruta de uso familiar

Para poner Qbola en uso real (familia) antes de cerrar el endurecimiento, la
mensajería se ejecuta como una **ruta de uso familiar MVP** por etapas. La
primera etapa es **P2.1**, que construye **sobre** este documento (no lo
reemplaza): `P2` sigue siendo el almacenamiento local ya cerrado en M1..M8.

| Etapa | Contenido | Estado |
|---|---|---|
| **P2.1 — Local Messaging PMVP** | Texto cifrado en `BlobStore` local + conversaciones/mensajes/outbox sobre `LocalStore` + UI de chat. Sin transporte. | implementada; verificada en Android (emulador API 37), dispositivo físico pendiente |
| **P2.2 — Transporte mínimo** | Relay store-and-forward ciego (`RelayTransport` + relay gestionado), *outgoing seal*, *incoming open*, dedup. Diseño congelado en [`p2-2-transporte-relay.md`](./p2-2-transporte-relay.md) (T1..T12). | diseño congelado; implementación pendiente |
| **P2.3 — Offline/outbox** | `OutboxDrainer`: envío único con reintentos (backoff exponencial) y expiración a 24 h; sin conexión no quema intentos y al reconectar reanuda de inmediato. Diseño en [`p2-3-offline-outbox.md`](./p2-3-offline-outbox.md). | implementada y verificada en dispositivo (offline → reenvío al reconectar) |
| **P2.4 — Audio push-to-talk** | Mensajes de voz inline (AAC-LC/M4A) sobre `BlobStore` + `Envelope` + relay. Contrato en [`p2-4-audio.md`](./p2-4-audio.md). | implementada; verificada E2E (grabar/enviar/recibir/reproducir) entre teléfono y emulador |
| **P2.5 — Notificaciones** | Avisos de mensajes nuevos. | pendiente |
| **Fase 7.1 — Llamada de voz 1:1** | WebRTC P2P (audio) con señalización E2EE cifrada y firmada por Broadcast dedicado (`qbola-call-<conversationId>`). STUN-first; TURN **opcional** (no requisito). Arquitectura en [`p2-6-llamadas-voz.md`](./p2-6-llamadas-voz.md). | llamada 1:1 implementada; vídeo, segundo plano e historial pendientes |

**Nota de nomenclatura:** "P2.1" designa la primera etapa de la mensajería y **no**
debe confundirse con el `P2` de este documento (almacenamiento local). Se evita
llamar "P2.5" a la mensajería para no colisionar con la etapa de **notificaciones**
de la ruta. El endurecimiento (ratchet v2, cifrado de adjuntos, routing avanzado)
queda para después de la ruta familiar.

**Frontera de confianza que el relay nunca cruza:**

```
Qbola → plaintext → BlobStore local → E2EE (Envelope v1) → RelayTransport → relay
```

El *relay* solo transporta ciphertext: es **ciego al contenido** por construcción
(el `Envelope` va cifrado y firmado antes de salir del dispositivo).

