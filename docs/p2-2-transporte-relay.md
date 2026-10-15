# P2.2 — Transporte mínimo por relay (DISEÑO CONGELADO)

> Estado: **DISEÑO CONGELADO (T1..T12) — pendiente de autorización de
> implementación.** No se ha escrito código de transporte ni de relay.
> Construye sobre **P2.1 (Local Messaging PMVP)**, el **`Envelope v1`** congelado
> y los contratos `Transport`/`TransportManager`/`SendResult` de P0.
> **No** incluye audio (P2.4), notificaciones (P2.5), ratchet v2, cifrado de
> adjuntos ni grupos.

## 1. Objetivo y no-alcance

**Objetivo único:** que dos dispositivos intercambien los **Envelopes v1 ya
sellados** a través de un **relay store-and-forward ciego**, con acuse de
transporte y deduplicación. Es el eslabón que convierte el mensaje local de P2.1
en un mensaje realmente entregado.

**Incluye:**
- Protocolo de buzón (depositar, mantener, entregar, borrar).
- `RelayTransport` implementando el contrato `Transport` **sin cambios**.
- Sobre de transporte = bytes del Envelope v1 (ya definido).
- Alta/autenticación de dispositivo y ligado de buzón.
- Dedup de ingest y expiración por TTL.
- Materialización del buzón en un backend gestionado (Supabase).

**No incluye:** audio/adjuntos, notificaciones del sistema, recibos E2E de
entrega/lectura, multi-relay, descubrimiento, P2P directo.

## 2. Frontera de confianza (invariante)

El relay **nunca** ve texto en claro. El sellado ocurre en el dispositivo y el
sobre que sale ya es ciphertext firmado:

```
Qbola (A)                                                       Relay (ciego)                     Qbola (B)
─────────                                                       ─────────────                     ─────────
plaintext
   │
   ▼
BlobStore local (cifrado, P2.1)
   │  payloadRef
   ▼
Envelope v1 (seal: X25519 + XChaCha20 + firma Ed25519)
   │
   ▼
EnvelopeCodecV1.encode()  ──►  bytes: Header(124) || Ciphertext || Signature(64)
                                   │
                                   ▼
                            RelayTransport.send()
                                   │  PUT (bytes opacos)
                                   ▼
                            ┌───────────────────────┐
                            │  Mailbox store-and-fwd│   ← solo ve bytes + hints + tamaño + tiempo
                            │  (sin claves, sin      │
                            │   descifrado)          │
                            └───────────────────────┘
                                   │  push (Realtime) / pull
                                   ▼
                            RelayTransport.incoming
                                   │
                                   ▼
                         EnvelopeService.open()  →  MessagePayload
                                   │
                                   ▼
                            BlobStore local (B)  →  plaintext
```

**Invariante normativa:** si el relay pudiera leer el contenido, el diseño está
roto. El relay no recibe claves, no verifica firmas de contenido ni descifra.

## 3. Contratos usados (sin cambios)

- [`Transport`](../lib/domain/contracts/transport.dart) y `TransportManager`
  (`dispatch(envelope, recipient)`), `TransportCapabilities`, `TransportLink`,
  `SendResult`.
- [`EnvelopeCodecV1`](../lib/infra/codec/envelope_codec_v1.dart) — **ya
  implementado**: `Header(124) || Ciphertext || Signature(64)`.
- [`EnvelopeService.open`](../lib/infra/codec/envelope_service.dart) con
  `isMessageSeen` (dedup) y `resolveSenderSigningKey` (binding de contacto).
- [`OutboxScheduler`](../lib/domain/services/outbox_scheduler.dart) y
  `OutboxRepository.due()`.
- [`MessagingService.handleIncoming`](../lib/domain/services/messaging_service.dart)
  (se completa en esta fase: apertura + persistencia).
- `ReceiptRepository` (reservado para recibos; no se usa en P2.2).

## 4. Decisiones ratificadas (congelado)

| DTO | Resolución |
|---|---|
| **T1** | **Unidad de transporte = `Envelope v1` serializado** con `EnvelopeCodecV1` (`Header‖Ciphertext‖Signature`). No se define ningún sobre nuevo. |
| **T2** | **Direccionamiento por `recipientHint`** (26 chars Crockford Base32). El relay indexa el buzón por hint; **nunca** conoce `IdentityId`, claves ni `conversationId`. |
| **T3** | **Relay store-and-forward ciego**: depositar, mantener, entregar, borrar. No descifra, no reordena, no inspecciona contenido. |
| **T4** | **Alta/autenticación de dispositivo** por *challenge-response* con la clave **Ed25519 de identidad** (ya existente): el dispositivo firma un nonce del relay y recibe una sesión. **No** se añade ningún secreto nuevo al `KeyStore` (P1.6 intacto). |
| **T5** | **Buzón = `recipientHint`**. El depósito lo puede hacer cualquier dispositivo autenticado; la **lectura/borrado** quedan restringidos al dueño del buzón (claim verificado). |
| **T6** | **Push + pull**: suscripción (Realtime) para entrega inmediata; *pull* con cursor como respaldo y para *backfill* tras reconexión. |
| **T7** | **ACK de transporte**: al confirmar la descarga, el receptor borra el sobre del relay. Es acuse de **transporte**, no recibo E2E. |
| **T8** | **Recibos E2E (entrega/lectura) fuera de P2.2**: hoy `MessagePayload.contentType` no tiene valor de recibo; añadirlos sería una extensión de protocolo. Se difieren. |
| **T9** | **Dedup de ingest por `messageId`** (`messages.exists`). `isEnvelopeSeen` se **omite**: `envelopeId` ⇔ `messageId` es 1:1 por construcción (invariante I3 del Envelope v1), así que no hace falta tabla extra. El relay deduplica **depósitos** por `envelopeId` (PUT idempotente). |
| **T10** | **TTL**: `expiresAt = createdAt + ttl` (ya en el header). El relay descarta y borra expirados y **nunca** entrega un sobre expirado. |
| **T11** | **Mapeo `SendResult`**: `SendAccepted` = el relay aceptó el sobre (no implica entrega al destinatario); `SendUnreachable` = sin red/relay; `SendError` = fallo transitorio; `SendRejected` = tamaño/validación. `SendDelivered` queda **reservado** (requiere notificación de consumo del relay; post-MVP). |
| **T12** | **Tamaño**: el transporte admite hasta `kMaxEnvelopeBytes` (65 740). Suficiente para texto; audio/archivos (P2.4) irán por **blob + referencia**, no dentro del envelope. |

## 5. Protocolo lógico (relay-agnóstico)

Cuatro operaciones lógicas. Ninguna revela contenido.

| Op. | Dirección | Entrada | Salida | Idempotente |
|---|---|---|---|---|
| **REGISTER** | dispositivo → relay | `hint`, `signingPubKey`, firma del nonce | sesión/token | sí (re-alta reutiliza el mismo buzón) |
| **DEPOSIT** | emisor → relay | `recipientHint`, `envelopeId`, bytes del sobre | acuse | sí (por `envelopeId`) |
| **FETCH** | receptor → relay (pull o suscripción) | `ownHint`, cursor | lista de `{envelopeId, bytes}` no expirados | sí (cursor) |
| **DELETE** | receptor → relay | `ownHint`, `envelopeId` | — | sí |

Reglas:
- Un sobre solo se entrega si `now < expiresAt`.
- El relay puede descartar sobres de buzones sin actividad tras el TTL.
- El receptor procesa en orden de llegada; el orden lógico real lo fija `seq`
  (Lamport) del payload, no el relay.

## 6. Dedup, ACK y estados

- **Emisor:** `OutboxScheduler.tick()` toma `outbox.due(now)`, sella el
  `Envelope` desde el blob local, hace `DEPOSIT` y actualiza el estado de la
  entrada. Reintentos con backoff (P2.3 afina la política).
- **Receptor:** `incoming` → `EnvelopeService.open(isMessageSeen: messages.exists)`
  → persistir mensaje + blob → `DELETE` en el relay (T7). Reenviar el mismo
  envelope es inocuo (dedup por `messageId`).
- **Estados visibles:** `queued` (en outbox) → `sending` (tick en curso) →
  `waitingAck` (depositado, `SendAccepted`). `delivered`/`read` quedan para los
  recibos E2E (T8).

## 7. Mapeo al contrato `Transport` (sin cambios)

`RelayTransport implements Transport`:

- `id` = `'relay'`; `kind` = `TransportKind.relay`.
- `capabilities` = `maxEnvelopeSizeBytes: kMaxEnvelopeBytes`,
  `requiresInternet: true`, `supportsBackground: false` (MVP),
  `isReliable: true`, `supportsDiscovery: false`.
- `send(envelope, peer)`: usa `envelope.recipientHint` (no depende de `peer`).
  Devuelve `SendAccepted | SendUnreachable | SendRejected | SendError` (T11).
- `incoming`: emite los sobres recibidos (push o pull) **sin descifrar**.
- `links`: `TransportLink` con `PeerRef(transportAddress: senderHint,
  kind: relay)` e `identityId: null` (el hint **no** prueba identidad: §4.1 del
  Envelope v1).

`TransportManager` (implementación MVP): un único `RelayTransport`; `dispatch`
delega en él. La elección multi-transporte y el routing avanzado son posteriores.

## 8. Materialización en Supabase (el relay es la materialización, no el punto de partida)

**Orden obligatorio:** primero el protocolo (§5) y `RelayTransport` (§7);
Supabase es **solo** la implementación del buzón. No se empieza por las tablas.

> **Diseño congelado del Paso 3** (modelo de datos, modelo de amenaza, `deviceId`
> vs `identityId`, RLS, tests de aislamiento y flujo T4 Ed25519):
> [`p2-2-paso3-supabase.md`](./p2-2-paso3-supabase.md) (S1..S10). Este §8 queda
> como resumen; el detalle y las políticas vigentes están en ese documento.


Esquema propuesto (Postgres):

```
devices(
  user_id        uuid primary key references auth.users,
  recipient_hint text unique not null,
  signing_pubkey bytea not null,
  registered_at  timestamptz not null
)

mailbox_envelopes(
  envelope_id    text primary key,
  recipient_hint text not null,
  sender_hint    text not null,
  payload        bytea not null,          -- bytes del Envelope v1 (opaco)
  created_at     timestamptz not null,
  expires_at     timestamptz not null
)
```

- **Auth:** Supabase Auth (alta de dispositivo anónima/por identidad). El JWT lo
  gestiona el cliente; no se persiste un secreto nuevo en el dispositivo (T4).
- **RLS:**
  - `INSERT` en `mailbox_envelopes`: cualquier dispositivo autenticado (depósito).
  - `SELECT`/`DELETE`: solo si `recipient_hint` pertenece al `user_id` del JWT
    (`recipient_hint in (select recipient_hint from devices where user_id = auth.uid())`).
- **Realtime:** habilitado en `mailbox_envelopes`, filtrado por `recipient_hint`
  (push). `FETCH` por cursor cubre reconexión y *backfill* (T6).
- **TTL:** filtrar por `expires_at > now()`; limpieza periódica (job/`pg_cron`).
- **Cifrado en reposo:** el de la plataforma; además el contenido ya es ciphertext.
- **Storage:** **no** se usa en P2.2 (reservado para adjuntos en P2.4).

## 9. Modelo de amenaza y fugas de metadata

- **Protege:** contenido (el relay es ciego a él por construcción).
- **Fuga conocida (provisional):** el relay ve `recipientHint`, `senderHint`,
  tamaño y tiempos. `senderHint` en claro es la fuga **D15** ya documentada en
  Envelope v1 (§4.1 / §18) y se acepta provisionalmente.
- **Disponibilidad:** un relay malicioso podría no entregar o borrar; el modelo
  asume *store-and-forward honesto pero curioso*. Endurecimiento (relay múltiple,
  detección de supresión) es posterior.
- **Squatting de buzón:** mitigado con el claim verificado (T5); riesgo residual
  de disponibilidad, no de confidencialidad.

## 10. Puntos abiertos (resueltos en 3.4 / P2.3)

- **Estado de UI por mensaje:** **resuelto** en P2.3 con
  `OutboxRepository.findByMessageId` + suscripción a los cambios del drainer.
  Ver [`p2-3-offline-outbox.md`](./p2-3-offline-outbox.md).
- **Persistencia del token/sesión de relay:** resuelto en 3.4: la sesión vive
  cifrada en el `KeyStore` (alias `qbola.relay_state`).
- **Política de reintentos/backoff:** **resuelto** en P2.3 (exponencial con
  jitter ±20 %, tope 5 min, expiración a 24 h).

## 11. Criterios de aceptación

**Host:**
1. `RelayTransport` pasa la **misma suite de contrato** que `LoopbackTransport`.
2. `EnvelopeCodecV1.encode → decode` es idempotente para todos los `SendResult`.
3. Dedup: entregar dos veces el mismo envelope crea **un** mensaje.

**Dispositivo / integración:**
4. A (Uruguay) → relay → B (Cuba): B recibe, descifra y muestra el texto.
5. B offline: A deposita; al reconectar B, el sobre se entrega (store-and-forward).
6. Tras `DELETE`, el sobre desaparece del relay.
7. El relay **no** contiene texto en claro ni claves (inspección de `payload`).
8. Cerrar y reabrir ambos dispositivos no pierde ni duplica mensajes.

## 12. Orden de implementación

1. `RelayTransport` + suite de contrato (contra un relay falso en memoria).
2. Completar `MessagingService.handleIncoming` (apertura + dedup + blob).
3. Materialización Supabase (tablas, RLS, Realtime) + alta de dispositivo.
4. Cableado en `AppServices`/UI del estado saliente (`sending/waitingAck`).
5. E2E real entre el teléfono y el emulador.

## 13. No-alcance explícito

Grupos · adjuntos/audio (P2.4) · notificaciones (P2.5) · recibos E2E (T8) ·
multi-relay · P2P directo · descubrimiento · ratchet v2 · *sealed sender*
definitivo · relay a través de terceros (§14).

## 14. Futuro (fuera de 1.0): relay a través de terceros

> **No implementado.** Anotado como roadmap; el encuadre de producto está en
> `qbola-1-0-ui-ux.md` §15.1.

**Qué es.** Cuando un dispositivo **no tiene internet**, un **tercero** (otro
dispositivo Qbolá cercano con conexión) hace de puente hacia el relay para que
los mensajes dirigidos a destinatarios lejanos igual lleguen.

**Por qué encaja con esta arquitectura.** La frontera de confianza (§2) **no
cambia**: el sobre ya viaja cifrado de extremo a extremo y el relay es ciego. El
tercero transporta **bytes opacos**: no descifra, no firma y no conoce el
contenido. Es **un transportista más**, equivalente a un relay intermedio.

**Forma técnica tentativa.** El tercero implementa el mismo puerto
`RelayClient` (`deposit`) contra el relay real; el emisor le entrega el sobre ya
sellado (`Envelope v1`) por un canal local (BLE / Wi-Fi Direct / hotspot). El
dedup por `envelopeId` (T9) hace que un reenvío de más sea inocuo, y el `ack`
(T7) sigue siendo del buzón del destinatario, no del tercero.

**Requisitos de producto (confirmados con el operador).**
- **Consentimiento en los dos lados**: el emisor acepta salir por la conexión de
  un tercero (mini modal); el tercero autoriza prestarla (ajuste revocable).
- **Alcance limitado** a **texto, audio de voz e imágenes**. Quedan fuera las
  **videollamadas** (tiempo real) y el **envío de vídeos** (tamaño y ancho de
  banda).

**Puntos abiertos.** Descubrimiento y elección del tercero · definición exacta de
sus "contactos de confianza" · control y aviso del consumo de datos del que
presta la conexión · metadata nueva que se expone (el tercero ve *cuándo* y
*cuánto*, nunca *qué*).
