# Fase 0 — Arquitectura y Auditoría Técnica

> Estado: **borrador para revisión** (pendiente de aprobación de la auditoría §A–§H antes de iniciar P0).
> Versión del documento: 0.2
> Este documento es la fuente canónica de la arquitectura del núcleo. Debe versionarse en Git.
> Regla: ninguna decisión PROVISIONAL o REQUIERE PoC puede presentarse como definitiva de producción.

---

## 1. Comprensión del proyecto

Núcleo de un **mensajero privado, offline-first y P2P**, sin backend obligatorio:

1. Identidad criptográfica local (sin teléfono ni correo).
2. Almacenamiento local cifrado (claves, contactos, mensajes, estados, eventos).
3. Mensajería E2EE con payload autocontenido.
4. Abstracción de transporte desacoplada (LAN, BLE, Internet, relay, store-and-forward).
5. Cola/outbox offline con reintentos, deduplicación y orden lógico.

La UI permanece fina hasta que este flujo sea sólido. Cambiar el transporte no debe afectar identidad ni mensajería.

**Restricción de producto asumida:** no habrá descubrimiento global de desconocidos. El bootstrap es por QR/código/contacto existente (matriz de viabilidad §7).

---

## 2. Decisiones técnicas

| # | Decisión | Clasificación | Justificación |
|---|---|---|---|
| D1 | Flutter (UI+dominio) + nativo Kotlin/Swift para radios y background | DEFINITIVA | Coincide con spec §46 y límites reales de BLE/Keystore/background |
| D2 | Dominio en Dart puro, sin imports de Flutter | DEFINITIVA | Tests en CI sin emulador |
| D3 | libsodium como única capa de primitivas | DEFINITIVA (binding REQUIERE PoC) | Librería auditada; cero cripto casera. El binding Flutter concreto requiere PoC |
| D4 | Mensajería del slice: sealed-box ECIES-style + firma Ed25519 | **PROVISIONAL** | Autocontenido y orden-independiente; sin forward secrecy. Ver §B y §C |
| D5 | Doble par de claves: Ed25519 (firma) + X25519 (DH) | DEFINITIVA (derivación REQUIERE PoC) | Spec §3. La derivación concreta (seed→2 pares) requiere PoC |
| D6 | ID público derivado de la clave de identidad | PROVISIONAL | Concepto definitivo; formato/encoding/versionado deben formalizarse antes de congelarse |
| D7 | SQLite cifrado con SQLCipher (drift) | DEFINITIVA | Matriz §22. Reemplazable tras el puerto `LocalStore` |
| D8 | Blob store con clave aleatoria por archivo, envuelta por DMK | DEFINITIVA | Medios fuera de la DB, sin tocar galería |
| D9 | DMK en Keystore/Keychain hardware | **REQUIERE PoC** | Modelo de dos capas es sólido; disponibilidad de hardware-backed en gama baja requiere validación |
| D10 | Primer transporte real: LAN/Wi-Fi (TCP + descubrimiento) | DEFINITIVA (estrategia) | 🟢 en matriz, cross-platform, testeable, funciona sin Internet |
| D11 | `LoopbackTransport` desde el día 1 | DEFINITIVA | Pipeline E2E en CI sin radios |
| D12 | messageId = ULID + seq Lamport por conversación | DEFINITIVA | Dedup estable + orden lógico sin relojes remotos (nota multi-dispositivo en §G) |
| D13 | Envelope opaco para el transporte | DEFINITIVA | Relay nunca lee contenido (spec §51-52) |
| D14 | Sin backend; Drive solo como almacenamiento de backup | DEFINITIVA | Backup inútil sin Recovery Secret |

**Regla de auditoría aplicada:** una decisión PROVISIONAL no se convierte en DEFINITIVA por comodidad de implementación.

---

## 3. Arquitectura por capas

```text
Presentation (Flutter UI)
        │ casos de uso
Application / Domain (Dart puro)
   IdentityService · MessagingService · ContactService
   OutboxScheduler · RoutingEngine · DataPolicyEngine · EnvelopeCodec
        │ contratos (puertos)
Infrastructure
   CryptoProvider · KeyStore · LocalStore · BlobStore
   TransportManager · {Loopback, LocalNet, BLE, Internet, Relay}
   ConnectivityMonitor · PlatformBridge (canales nativos)
```

Flujo de un mensaje:

```text
Message(dominio) → EnvelopeCodec → cifrado E2EE → Envelope(cifrado)
  → Outbox(persistido) → RoutingEngine → TransportManager
  → Transport (Loopback/LocalNet/Relay) → Peer
  → verificación → descifrado → almacenamiento local → DeliveryReceipt
```

Responsabilidades que **no se mezclan**: `Identity`, `Contact`, `Message`, `Envelope`, `Transport`, `DeliveryReceipt`, `ReadReceipt`.

---

## 4. Estructura de carpetas

```text
Qbola/
├── docs/                       # especificación maestra, matriz, este documento
├── lib/
│   ├── main.dart
│   ├── app/                    # arranque, DI, router, tema, l10n(es)
│   ├── ui/                     # onboarding, identity, contacts, chat, network
│   ├── domain/                 # DART PURO · models, contracts, services, policy, routing
│   ├── infra/                  # crypto, storage(db/keystore/blob), transport, connectivity, platform
│   └── core/                   # ids, clock, random, errors, logging, codec binario
├── android/                    # Kotlin: BLE, WifiDirect, Keystore, background
├── ios/                        # Swift: CoreBluetooth, Keychain, background modes
├── test/                       # unit (dart test)
├── integration_test/           # E2E
└── test/vectors/               # vectores golden de cripto y codec
```

`core/` y `domain/` deben ser importables sin `package:flutter`.

---

## 5. Modelo de datos

| Entidad | Campos |
|---|---|
| `Identity` | `id`, `alias`, `ed25519Pub`, `x25519Pub`, `keyVersion`, `createdAt` |
| `Contact` | `contactId`, `alias`, `ed25519Pub`, `x25519Pub`, `status`, `verifiedAt`, `fingerprint`, `addedVia` |
| `Conversation` | `id`, `contactId`, `ephemeralTTL`, `lastMessageAt`, `unreadCount` |
| `Message` | `messageId`(ULID), `conversationId`, `senderId`, `recipientId`, `seq`, `createdAt`, `expiresAt`, `contentType`, `payloadRef` |
| `Envelope` | `envelopeId`, `recipientHint`, `ttl`, `hopLimit`, `createdAt`, `ciphertext`, `signature` |
| `OutboxEntry` | `messageId`, `state`, `attempts`, `nextAttemptAt`, `priority` |
| `DeliveryReceipt` | `receiptId`, `envelopeId`, `status`, `at`, `signature` |
| `RoutingEntry` | `peerId`, `nextHop`, `lastSeen`, `pathQuality`, `transport`, `ttl`, `confidence` |

Tablas SQLCipher: `identity`, `contacts`, `conversations`, `messages`, `message_attachments`, `outbox`, `delivery_receipts`, `routing_cache`, `trust_events`, `settings`, `data_policy`, `event_log`.

---

## 6. Interfaces (puertos)

`CryptoProvider`, `KeyStore`, `IdentityRepository`, `MessageRepository`, `OutboxRepository`, `ContactRepository`, `RoutingRepository`, `LocalStore`, `BlobStore`, `EnvelopeCodec`, `Transport`, `TransportManager`, `Router`, `ConnectivityMonitor`, `DataPolicyEngine`, `BackupService`, `Clock`, `RandomSource`, `PlatformBridge`.

(Detalle de contratos mínimos en §F.)

---

## 7. Seguridad

| Uso | Primitiva |
|---|---|
| Identidad / firma | Ed25519 |
| Acuerdo de claves | X25519 |
| AEAD de mensaje | XChaCha20-Poly1305 |
| Derivación | HKDF-SHA256 / BLAKE2b |
| KDF PIN / backup | Argon2id |
| Aleatoriedad | CSPRNG del SO |
| DB local | SQLCipher AES-256 |
| Blobs | XChaCha20-Poly1305 por archivo |

---

## 8. Primer Vertical Slice

A: identidad → alias → ID → QR → backup cifrado.
B: identidad → importar tarjeta de A → verificar fingerprint → contacto aceptado.
A→B: redactar → cifrar+ firmar → guardar → outbox → transporte → verificar → descifrar → guardar → ACK.
Escenarios: sin red → reconexión → reintento → duplicado (descartado) → fuera de orden (ordenado por seq).
Criterio de salida: pipeline E2E verde en CI + PoC manual 2 Android en Wi-Fi sin Internet.

---

## 9. Tests

Unit (cripto con vectores golden, identidad, codec+fuzz, mensajería, outbox, offline, policy, routing) + integración (A/B/relay in-process, store-and-forward ciego, dedup, orden) + contrato de transporte (Loopback y LocalNet comparten suite). `dart test` sin emulador para el núcleo; `integration_test` solo para plataforma.

---

## 10. Riesgos y PoC

PoC obligatorios (matriz §PoC): P1 P2P directo Internet · P2 relay ciego · P3 multi-hop · P4 local offline · P5 background. Ver §G para riesgos abiertos.

---

## 11. Plan de implementación

P0 Esqueleto y contratos → P1 Cripto e identidad → P2 Almacenamiento → P3 Dominio de mensajería → P4 Transporte → P5 Vertical Slice E2E. Sin avanzar sin aprobación de cada fase.

---

# FASE 0.1 — Auditoría técnica

## A. Tabla de clasificación

| Decisión | Estado | Motivo |
|---|---|---|
| D1 | DEFINITIVA | Elección de plataforma; los detalles de background son PoC aparte |
| D2 | DEFINITIVA | Aislar dominio puro es estructural y difícil de revertir bien |
| D3 | DEFINITIVA (binding REQUIERE PoC) | libsodium es la elección correcta; el binding Flutter puede fallar y obliga a fallback |
| D4 | **PROVISIONAL** | Ampliamente elegido por conveniencia de pruebas; sin FS/PCS. Se sustituirá por ratchet |
| D5 | DEFINITIVA (derivación REQUIERE PoC) | Separar firma y DH es requisito; el método seed→2 pares debe validarse |
| D6 | **PROVISIONAL** | Formato aún no congelado; mal versionado rompe contactos existentes |
| D7 | DEFINITIVA | Detrás de `LocalStore`; bajo acoplamiento arquitectónico |
| D8 | DEFINITIVA | Diseño de clave por archivo + envoltura; estable |
| D9 | **REQUIERE PoC** | Hardware-backed no está garantizado en todo el parque de dispositivos |
| D10 | DEFINITIVA | Estrategia de primer transporte real |
| D11 | DEFINITIVA | Garantiza pipeline probado en CI |
| D12 | DEFINITIVA | Orden/dedup con matiz multi-dispositivo (§G) |
| D13 | DEFINITIVA | Propiedad central de privacidad |
| D14 | DEFINITIVA | Requisito de producto |

Decisiones emergentes de la auditoría:

| Nueva | Estado | Motivo |
|---|---|---|
| D15 · Sealed sender (ocultar remitente al relay) | **PROVISIONAL** | v1 filtra `senderIdHint`; mejora posterior |
| D16 · Sin estado de sesión persistente en v1 | **PROVISIONAL** | Consecuencia directa de D4 (base de la ausencia de FS) |

---

## B. Arquitectura criptográfica corregida

Correcciones aplicadas sobre la propuesta inicial de FASE 0:

1. **AAD ligado obligatoriamente.** El AEAD debe autenticar: `version · envelopeId · recipientHint · senderIdHint · createdAt · ttl · hopLimit`. Evita manipulación de metadata por relays.
2. **Encrypt-then-Sign.** Se cifra primero y se firma el contenedor canónico (header AAD + ciphertext). Nunca sign-then-encrypt.
3. **Firma obligatoria del remitente.** El sealed-box puro (tipo `crypto_box_seal`) es *anónimo* y no autentica al emisor. La firma Ed25519 sobre el contenedor es lo que aporta autenticidad e impide suplantación.
4. **Protección anti-replay explícita.** `envelopeId` único + `messageId` estable + caché de dedup acotada con expiración por TTL + ventana temporal. El receptor descarta duplicados y replays dentro de la ventana.
5. **Separación de claves por dominio via HKDF.** Cada propósito usa un `info` distinto (`qbola-id-ed25519`, `qbola-id-x25519`, `qbola-msg-key`, `qbola-blob-key`, `qbola-backup-key`). Evita reutilización de material.
6. **Derivación de identidad (D5).** Recomendación: un `seed` de 32 bytes CSPRNG → HKDF-SHA256 → dos semillas independientes (Ed25519, X25519). Alternativa estándar: conversión Ed25519→X25519 (`crypto_sign_ed25519_pk_to_curve25519`). Ambas requieren PoC; no se implementará conversión ad hoc.
7. **Nonce.** XChaCha20-Poly1305 con nonce aleatorio de 192 bits por mensaje (clave efímera por mensaje) → sin riesgo práctico de reutilización.
8. **Argon2id.** Parámetros a calibrar por PoC (memoria/tiempo en gama baja). PIN y Recovery Secret usan parámetros distintos; el backup usa los más altos.

**Estado de propiedades de seguridad (v1):**

| Propiedad | v1 (D4) | Objetivo posterior |
|---|---|---|
| Confidencialidad E2E | ✅ | ✅ |
| Autenticidad / integridad | ✅ (firma + AEAD) | ✅ |
| Anti-replay | ✅ (dedup + TTL) | ✅ |
| Forward secrecy | ❌ | ✅ vía Double Ratchet |
| Post-compromise security | ❌ | ✅ vía Double Ratchet |
| Rotación de claves de sesión | ❌ (no hay sesión) | ✅ |
| Recuperación tras compromiso de clave | Manual (rotación de identidad + reverificación) | Definida por protocolo |
| Rotación de identidad | ❌ en v1 | Procedimiento a especificar |

**Advertencia de complejidad:** no añadir más construcciones al esquema provisional (D4). Cualquier añadido (por ejemplo, doble firma, capas extra) aumenta superficie de error sin aportar FS. La solución correcta es migrar a un ratchet estándar, no reforzar el sealed-box.

---

## C. Jerarquía de secretos

```text
Recovery Secret (alta entropía, fuera del dispositivo)
        │ Argon2id (alts parámetros)
        ▼
   KEK_backup ──AEAD──▶ Backup cifrado (identidad + datos seleccionados)

PIN (nunca sale del dispositivo)
        │ Argon2id
        ▼
   KEK_pin ──envuelve──▶ Blob de claves privadas de identidad  (capa 2)

DMK (256 bits aleatorios, en Keystore/Keychain hardware)
        ├──▶ clave de SQLCipher (DB local)
        ├──▶ envuelve claves de blobs
        └──▶ envuelve (capa 1) el blob de claves privadas de identidad

Claves de identidad (Ed25519 + X25519)
        └──▶ definen la identidad; almacenadas en blob doblemente envuelto

Claves de sesión
        └──▶ v1: NO existen de forma persistente (clave efímera por mensaje)

Claves de blobs
        └──▶ aleatorias por archivo; envueltas por DMK junto a la metadata
```

**Semántica de eventos:**

- **Cambio de PIN:** se re-deriva `KEK_pin` con nueva sal y se re-envuelve el blob de claves privadas. La DMK y la DB no cambian. Operación atómica (re-envoltura + commit). El PIN no protege el backup.
- **Cambio de dispositivo:** se restaura desde un backup válido → se recupera la identidad y el alcance incluido en el backup. El nuevo dispositivo genera una **DMK nueva** (el backup depende del Recovery Secret, no de la DMK antigua).
- **Pérdida del dispositivo:** si existe backup y se conoce el Recovery Secret → recuperación completa. Si no → **pérdida real de identidad** (según spec §5).
- **Backup robado (sin Recovery Secret):** el atacante obtiene solo ciphertext + header público (versión, parámetros KDF, sal). Sin el secreto, inviable por Argon2id + AEAD. No hay datos en claro en el contenedor.
- **Backup + Recovery Secret robados:** el atacante descifra **todo el alcance del backup** (identidad, contactos y datos seleccionados) → compromiso total de ese alcance. Mitigación: minimizar el alcance del backup y no incluir historial por defecto.
- **DMK comprometida (dispositivo comprometido):** el atacante descifra la DB local y los blobs, y desenvuelve las claves de blobs. Si la app está desbloqueada (o conoce el PIN), también obtiene las claves privadas de identidad → puede suplantar al usuario. **No** compromete el backup salvo que también tenga el Recovery Secret.

---

## D. Modelo formal: Identity / Message / Envelope / Transport / Receipts

**Identity** — la identidad técnica es la clave; el alias no la sustituye.
```text
Identity        { id, alias, ed25519Pub, x25519Pub, keyVersion, createdAt }
IdentityCard    { version, id, alias, ed25519Pub, x25519Pub, fingerprint, selfSignature }
                // selfSignature: firma del resto de campos con ed25519Pub → evita manipulación
```

**Message** — entidad de dominio (contenido en claro, nunca sale sin cifrar).
```text
Message { messageId(ULID), conversationId, senderId, recipientId, seq(Lamport),
          createdAt, expiresAt, contentType, payloadRef, replyTo }
```

**Envelope** — lo único que ve el transporte. Opaco.
```text
Envelope { version, envelopeId, recipientHint, senderIdHint, ttl, hopLimit,
           createdAt, ciphertext, signature }
```

**DeliveryReceipt** / **ReadReceipt** — tipos independientes, cifrados de vuelta al emisor cuando exista ruta.
```text
DeliveryReceipt { receiptId, envelopeId, status(delivered), at, signature }
ReadReceipt     { receiptId, messageId, at, signature }
```

**Transport** — nunca expone TCP/IP/puertos/DNS/relay al dominio. `PeerRef` identifica por identidad + dirección opaca resuelta por el transporte.

**Regla de desacoplamiento:** ningún campo específico de un transporte (dirección, conexión, socket) puede entrar en `Message`. `messageId`, `seq` y las recepciones pertenecen al dominio; `envelopeId`, `hopLimit`, `ttl` son de la capa de transporte de extremo a extremo y se derivan del mensaje cuando aplica.

---

## E. Máquina de estados de Outbox

```text
                    create (offline)
                         │
                         ▼
                     [pending]
                         │ scheduler + policy permiten
                         ▼
                     [queued] ──expira──▶ [expired]
                         │ attempt
                         ▼
                    [sending] ──error/timeout──▶ [retry_wait]
                         │ transport acepta
                         ▼
                  [waiting_ack] ──ack timeout──▶ [retry_wait]
                         │ delivery receipt
                         ▼
                   [delivered]
                         │ read receipt (opcional)
                         ▼
                      [read]

  [retry_wait] ──backoff cumplido──▶ [queued]
  [retry_wait] ──maxAttempts────────▶ [failed]   (fallo permanente)
  cualquiera   ──now > expiresAt────▶ [expired]
```

- **Backoff:** exponencial con jitter (base 2 s, tope ~15 min), limitado por TTL o `maxAttempts`.
- **Idempotencia:** `messageId` es estable; el receptor deduplica por `messageId`. El transporte debe ser idempotente por `envelopeId`. Los receipts son idempotentes. Reenviar 3 veces **no** crea 3 mensajes.
- **Offline:** se crea en `pending` y permanece hasta que exista transporte válido y la política lo permita.
- **Expiración:** se evalúa siempre contra reloj local; un mensaje expirado no se reintenta.

---

## F. Contratos mínimos

Diseño de puertos (no implementación). Todo en Dart puro, sin Flutter.

```dart
abstract class Transport {
  String get id;
  TransportKind get kind;                       // loopback | localNet | ble | internet | relay
  TransportCapabilities get capabilities;       // maxMessageSize, requiresInternet, background, batteryCost
  Stream<Envelope> get incoming;
  Stream<TransportLink> get links;              // peers alcanzables por este transporte
  Future<void> start();
  Future<void> stop();
  Future<SendResult> send(Envelope envelope, PeerRef peer);
  Future<void> dispose();
}

sealed class SendResult {}
class SendAccepted  extends SendResult {}   // entregado al transporte/relay
class SendDelivered extends SendResult {}
class SendUnreachable extends SendResult {}
class SendRejected  extends SendResult {}   // p.ej. tamaño
class SendError     extends SendResult {}

abstract class EnvelopeCodec { Uint8List encode(Envelope e); Envelope decode(Uint8List b); }

abstract class Clock { DateTime now(); }
abstract class RandomSource { Uint8List bytes(int n); }

// Discovery es una abstracción propia; LocalNet la usará, el dominio no la conoce.
abstract class DiscoveryService {
  Stream<DiscoveredPeer> get peers;
  Future<void> start(); Future<void> stop();
}
```

**Requisito de contrato:** `LoopbackTransport` y `LocalNetTransport` deben pasar **la misma suite de pruebas de contrato**. No puede existir un camino de producción distinto del camino probado.

---

## G. Riesgos abiertos

| # | Riesgo | Nivel | Estado |
|---|---|---|---|
| G1 | Sin forward secrecy ni post-compromise security en v1 (D4) | 🟡 aceptado/limitado | PROVISIONAL hasta integrar ratchet |
| G2 | Filtrado de metadata: `senderIdHint`, tamaño, timing | 🟡 | D15 PROVISIONAL |
| G3 | Ejecución en background / relay permanente | 🟠 | PoC5; relay oportunista |
| G4 | Madurez del binding libsodium en Flutter | 🟠 | PoC temprano + fallback planificado |
| G5 | Hardware-backed keystore en gama baja | 🟠 | PoC9 |
| G6 | Parámetros Argon2id vs rendimiento en gama baja | 🟡 | Calibrar en P1 |
| G7 | Versionado del ID público y migración de contactos | 🟠 | Formalizar antes de congelar D6 |
| G8 | Orden multi-dispositivo (Lamport por conversación) | 🟡 | Revisar si se añade multi-device |
| G9 | Cuotas/reputación de relay sin servidor | 🟡 | Diseñar en fase de relay |
| G10 | NAT traversal / P2P directo Internet | 🟠 | PoC1 |
| G11 | Alcance del backup (privacidad vs recuperabilidad) | 🟡 | Decisión de producto pendiente |
| G12 | Receipts requieren camino de retorno → metadata | 🟡 | Diseñar con el transporte |

---

## H. Alcance exacto de P0 — Esqueleto y contratos

P0 debe producir una base **compilable, testeable y limpia**. Debe implementar:

1. Proyecto Flutter (versión estable fijada al inicio).
2. Configuración de núcleo Dart puro (regla de lint que impida importar Flutter desde `core/` y `domain/`).
3. Estructura de carpetas por capas.
4. Lints estrictos (`analysis_options.yaml`).
5. Arnés de tests (`dart test`) con al menos un test placeholder que pase.
6. CI (analyze + test).
7. Modelos de dominio: `Identity`, `IdentityCard`, `Contact`, `Conversation`, `Message`, `Envelope`, `DeliveryReceipt`, `ReadReceipt`, `OutboxEntry`, `RoutingEntry`, `PeerRef`, `TransportCapabilities`, `TransportLink`, `ConnectivityState`, `DataPolicy`.
8. Puertos/interfaces: `CryptoProvider` (+ tipos), `KeyStore`, `LocalStore`, repositorios, `BlobStore`, `EnvelopeCodec`, `Transport`, `TransportManager`, `DiscoveryService`, `Router`, `ConnectivityMonitor`, `DataPolicyEngine`, `BackupService`, `Clock`, `RandomSource`, `PlatformBridge`.
9. Tipos de error/resultado (`Result`/`Failure` + `CryptoError`, `StorageError`, `TransportError`, `PolicyError`).
10. Abstracciones `Clock`/`RandomSource` con implementaciones reales y `Fake`/`Deterministic` para tests.
11. `LoopbackTransport` como **stub que cumple el contrato `Transport`** (en memoria, sin cripto).

P0 **no** debe contener: criptografía real, SQLCipher, sockets, BLE, login, backend, UI compleja.

---

## Estado de aprobación

- FASE 0 (decisiones D1–D14): APROBADA.
- FASE 0.1 (auditoría §A–§H): APROBADA.
- P0 (esqueleto y contratos): APROBADO e iniciado. Ver `docs/p0-esqueleto-y-contratos.md`.

---

## FASE 0.1 APROBADA — correcciones finales

### C1 — Nomenclatura criptográfica

D4 pasa a denominarse **Provisional E2EE Envelope v1**. Características:

- X25519 para establecimiento de secreto;
- HKDF-SHA256 para derivación;
- XChaCha20-Poly1305 para AEAD;
- Ed25519 para autenticación/firma;
- AAD canónico;
- anti-replay mediante envelopeId/messageId + TTL + deduplicación.

Es un protocolo **provisional** para el Vertical Slice. NO debe presentarse como
protocolo de producción ni como solución definitiva de cifrado.

### C2 — Derivación Ed25519/X25519

**REQUIERE PoC.** No se implementa ninguna conversión propia entre Ed25519 y
X25519. En P0 solo se definen las interfaces y los modelos necesarios. P1 deberá
evaluar las opciones estándar disponibles en libsodium y seleccionar una
construcción segura y documentada. Está prohibido escribir una conversión
criptográfica propia para "hacer que funcione".

### C3 — KeyStore / Keychain

**REQUIERE PoC.** D9 permanece REQUIERE PoC. La arquitectura debe soportar:

- Android Keystore;
- iOS Keychain / Secure Enclave cuando sea apropiado;
- fallback seguro cuando el hardware no esté disponible.

P0 NO implementa ninguna de estas integraciones.

---

## P1.0 — Revisión del contrato criptográfico (aplicada)

La auditoría de P1.0 (`docs/p1-0-auditoria-cripto.md`) determinó que el binding
Dart de libsodium **no expone HKDF**. Como el contrato de P0 documentaba
`deriveKey` basado en HKDF-SHA256, se aplicó un cambio de contrato **forzado por
la criptografía** (permitido por la revisión de P0):

- `deriveKey({inputKeyMaterial, salt, info, length})` → **`deriveSubKey({masterKey, context, subKeyId, length})`**,
  respaldado por `crypto_kdf` de libsodium (BLAKE2b) con separación de dominio.
- El contrato `CryptoProvider` se reorganiza en grupos de **primitivas**
  (CSPRNG, Ed25519, X25519, KDF, hash, AEAD, Argon2id). Las operaciones de alto
  nivel del `Provisional E2EE Envelope v1` se construirán en su fase, no en P1.0.

Backend: **libsodium** vía `package:sodium` (BSD-3-Clause). Implementación en
`lib/infra/crypto/`; el dominio permanece libre de libsodium/FFI.
