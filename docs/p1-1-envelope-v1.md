# P1.1 — Diseño y auditoría: **Provisional E2EE Envelope v1**

> Estado: **SPEC REVISADA** — revisión documental aplicada (5 puntos cerrados, Anexo F).
> Pendiente de **aprobación final** antes de implementar. No se ha implementado código.
> Base criptográfica: `CryptoProvider` (libsodium) de P1.0, **sin cambios de contrato**.
>
> ## ⚠️ Declaración obligatoria
>
> **Envelope v1 NO proporciona Forward Secrecy ni Post-Compromise Security.**
>
> No hay ratchet de sesión. La clave de cifrado se deriva de un X25519 **efímero por
> mensaje**, pero no existe evolución de estado criptográfico entre mensajes.
>
> **Por qué exactamente** (flujo de ataque sobre v1):
>
> ```text
> Recipient static X25519 private key          (comprometida)
>         +
> captured envelope (Header || Ciphertext || Signature)
>         ↓
> recompute DH = X25519(recipientStaticSecret, header.ephemeralPublicKey)
>         ↓
> derive encKey = crypto_kdf(DH, context="qbl-msg1", subKeyId=1, len=32)
>         ↓
> AEAD_decrypt(ciphertext, encKey, header.nonce, aad = Header)
>         ↓
> plaintext
> ```
>
> Es decir: la clave **estática** del destinatario basta para descifrar **todo** lo
> capturado dirigido a él. Eso es propio de un diseño **efímero-estático**, no de una
> sesión ratcheada. Un "E2EE funcionando" aquí **no** significa "protocolo moderno con
> ratchet": eso llega en `Envelope v2` (Double Ratchet / Signal), para el que este
> diseño deja espacio (§17).

---

## 0. Alcance y no-alcance

**Congela:** la unidad de transporte cifrada extremo a extremo, su formato binario, su
canonicalización, la derivación de claves, el orden cifrar/firmar, las validaciones,
el anti-replay, los límites y los vectores de prueba.

**No cubre (otras fases):** persistencia, `Outbox`, `KeyStore`/DMK, backup, transporte
(LAN/BLE/Internet/relay), routing multi-salto, UI, contactos.

**Implementable con el `CryptoProvider` ya congelado** (no requiere cambios de
contrato): usa `secureRandomBytes`, `generateExchangeKeyPair`, `x25519SharedSecret`,
`deriveSubKey`, `genericHash`, `aeadEncrypt`, `aeadDecrypt`, `sign`, `verify`.

---

## 1. Estructura exacta del envelope

El envelope es **opaco** para el transporte y el relay:

```
Envelope := Header(124 bytes) || Ciphertext(N bytes) || Signature(64 bytes)
```

### 1.1 Header (124 bytes, big-endian, offsets fijos)

| Off | Size | Campo | Tipo | Descripción |
|----:|-----:|-------|------|-------------|
| 0 | 1 | `version` | uint8 | `0x01` |
| 1 | 1 | `headerLength` | uint8 | `124` |
| 2 | 2 | `flags` | uint16 | `0x0000` en v1. **≠0 → rechazar** |
| 4 | 16 | `envelopeId` | bytes | §3 |
| 20 | 16 | `recipientIdHint` | bytes | §4 |
| 36 | 16 | `senderIdHint` | bytes | §4 |
| 52 | 32 | `ephemeralPublicKey` | bytes | X25519 efímera del emisor |
| 84 | 24 | `nonce` | bytes | XChaCha20-Poly1305 (CSPRNG) |
| 108 | 8 | `createdAtMs` | uint64 | reloj del emisor (ms epoch) |
| 116 | 4 | `ttlSeconds` | uint32 | vigencia |
| 120 | 1 | `hopLimit` | uint8 | saltos restantes |
| 121 | 3 | `reserved` | bytes | **debe ser cero** |

**Verificación de offsets (Anexo E.1):** 1+1+2+16+16+16+32+24+8+4+1+3 = **124** ✓

### 1.2 Ciphertext (variable)

Salida del AEAD en modo combinado: `CT || TAG(16)` → `len = len(plaintext) + 16`.

### 1.3 Signature (64 bytes)

Firma Ed25519 detached sobre `Header || Ciphertext` (§10, §11).

### 1.4 Longitudes

`len(envelope) = 124 + len(ciphertext) + 64`. Mínimo válido: **204** bytes.

---

## 2. Serialización / canonicalización

- **Binario, determinista, big-endian, offsets fijos.** **NO JSON.**
- Sin campos opcionales ni orden variable → **la canonicalización es la disposición de
  bytes**; no existe forma canónica alternativa.
- `flags` y `reserved` deben ser **cero** en v1; cualquier byte no-cero **invalida** el
  envelope (evita ambigüedad de parseo). Su uso futuro exige **nueva versión**.
- `headerLength` es una **comprobación redundante dentro de la versión**: para
  `version=1` debe valer exactamente `124`; si no → `InvalidEnvelope`. La **versión es
  la que gobierna el layout** (un parser v1 rechaza `version≠1` en el paso 2 de §12,
  antes de usar `headerLength`).
- **Resistencia a truncamiento:** toda longitud se valida (§12); nunca se lee fuera de rango.

### 2.1 Payload interno (**MessagePayload v1**) — dentro del ciphertext

| Off | Size | Campo | Tipo |
|----:|-----:|-------|------|
| 0 | 1 | `payloadVersion` | uint8 = `0x01` |
| 1 | 1 | `contentType` | uint8 (mapa de `MessageContentType`) |
| 2 | 2 | `payloadFlags` | uint16 = `0x0000` |
| 4 | 16 | `envelopeId` | bytes — **debe coincidir con el header** |
| 20 | 16 | `messageId` | bytes (§2.2) |
| 36 | 16 | `conversationId` | bytes (§2.3) |
| 52 | 32 | `senderEd25519PublicKey` | bytes — **solo consistencia, NUNCA fuente de confianza** |
| 84 | 8 | `seq` | uint64 (§2.4) |
| 92 | 8 | `createdAtMs` | uint64 |
| 100 | 8 | `expiresAtMs` | uint64 (`0` = sin expiración) |
| 108 | 16 | `replyTo` | bytes (messageId; ceros = ninguno) |
| 124 | 2 | `bodyLength` | uint16 |
| 126 | … | `body` | `bodyLength` bytes |

Parte fija: **126** bytes. `body` se interpreta según `contentType` (para `text`, UTF-8).
Los **medios no viajan inline**: `body` es un descriptor de referencia a blob (§14).

---

### 2.2 `messageId` (definición congelada)

> **`messageId` NO es un `String` libre.** Es un identificador binario con formato,
> generador y alcance de unicidad definidos. Este bloque es normativo.

| Propiedad | Valor congelado |
|---|---|
| **Tamaño** | 16 bytes |
| **Formato** | **ULID binario**: `48 bits` de timestamp (ms epoch, big-endian) + `80 bits` aleatorios (CSPRNG) |
| **Representación textual** | Crockford Base32 (26 caracteres); **solo UI/logs**. En el cable se usan los 16 bytes |
| **Quién lo genera** | El **cliente emisor** (`Outbox` / `MessagingService`), en el dispositivo del remitente |
| **Cuándo** | En la **creación del mensaje**, **antes** de cifrar; puede crearse **offline** |
| **Inmutabilidad** | Fijo durante toda la vida del mensaje; **sobrevive a reintentos** (no se regenera) |
| **Aleatoriedad** | No es contador: 80 bits de CSPRNG ⇒ colisión despreciable |
| **Alcance de unicidad** | **Global dentro de Qbola** |
| **¿Puede repetirse entre conversaciones?** | **No.** Único globalmente; un mensaje pertenece a una sola conversación |
| **¿Está firmado?** | **Sí**, implícitamente: va **dentro** del payload AEAD (autenticado por el tag) y por tanto cubierto por la firma Ed25519 sobre el ciphertext. Además, `envelopeId` lo **compromete transitivamente** (§3) |
| **Dónde aparece** | `MessagePayload` @ offset **20**, 16 bytes. **No** aparece en el header (privacidad) |

**Consecuencia para el splicing (punto 5):** como `messageId` **no** está en el header,
la invariante se expresa sobre `envelopeId`; y `envelopeId` compromete a `messageId`
por construcción (§3). Ver §13-Invariantes.

### 2.3 `conversationId` (definición congelada)

| Propiedad | Valor congelado |
|---|---|
| **Tamaño** | 16 bytes |
| **Formato / derivación** | `conversationId = BLAKE2b256( "qbl1-convid" \|\| edPubA \|\| edPubB )[0..15]`, donde `edPubA`/`edPubB` son las claves Ed25519 de ambas identidades **ordenadas lexicográficamente** |
| **Quién lo genera** | **Ambas partes** lo calculan de forma determinista; **no hay negociación** |
| **Alcance** | Único por par de identidades; estable en el tiempo |
| **Dónde aparece** | `MessagePayload` @ offset **36** |

### 2.4 `seq` (definición congelada)

| Propiedad | Valor congelado |
|---|---|
| **Tamaño** | 8 bytes (uint64, big-endian) |
| **Semántica** | Contador **Lamport por (emisor, conversación)**, monótono creciente |
| **Uso** | **Orden lógico y UX**. **NO es frontera de seguridad** |
| **Autenticidad** | Va autenticado (dentro del payload), pero un peer puede mentir dentro de **su propio** espacio de secuencia |

---

## 3. `envelopeId`

- **Tamaño:** 16 bytes.
- **Determinista** (idempotencia de retransmisión y ACK):
  ```
  envelopeId = BLAKE2b256( "qbl1-envid" || recipientIdHint || messageId )[0..15]
  ```
  `"qbl1-envid"` es separación de dominio.
- **Compromete transitivamente a `messageId`**: dado un `recipientIdHint` fijo, el id
  determina el `messageId` que lo produjo. Esto es lo que permite expresar la invariante
  anti-splicing sobre `envelopeId` (§13) aunque `messageId` esté dentro del payload.
- **Ventaja (mantenida):** mensaje → `envelopeId` fijo → reintento → mismo `envelopeId` →
  dedup/ACK idempotentes. Crítico en Wi‑Fi local, BLE, store‑and‑forward, relay,
  multi‑hop y conexiones intermitentes.
- **Coste documentado:** un relay puede correlacionar repeticiones del mismo
  `(recipiente, messageId)`. **Aceptado en v1** (documentado en Anexo C).
- No es secreto y **no sustituye** a `messageId` para la deduplicación final (§13).

---

## 4. `recipientIdHint` y `senderIdHint`

- **Tamaño:** 16 bytes cada uno (128 bits).
- Derivados de la **clave pública Ed25519** del sujeto (no del alias ni del ID textual):
  ```
  hint(P) = BLAKE2b256( "qbl1-hint" || P.ed25519PublicKey )[0..15]
  ```
- Ambos van en el header ⇒ **autenticados** por el AEAD (AAD) y por la firma.

### 4.1 `senderIdHint` — **solo selector de lookup, NUNCA prueba de identidad**

**Regla normativa:** `senderIdHint` sirve **exclusivamente** para localizar la clave con
la que intentar la verificación. **No es autenticación** y **16 bytes no son una
identidad criptográfica**.

```
senderIdHint
    ↓ lookup en contactos/identidades conocidas
Ed25519 public key  (de un binding PREVIO y confiable)
    ↓
verify(signature, Header || Ciphertext)
```

- **Si no existe un binding previo y confiable** para ese hint → **`UnknownSender`**. Se
  descarta (o cuarentena), **nunca se acepta**.
- **Prohibido (ataque de unknown-key / key substitution):** aceptar un envelope porque la
  firma sea "matemáticamente válida" con una clave que **venga junto al mensaje**. La
  clave del remitente **nunca** se toma del envelope.
- El campo `senderEd25519PublicKey` del payload (§2.1) es **solo** un chequeo de
  consistencia **post-descifrado**; **jamás** una fuente de confianza.

### 4.2 `recipientIdHint` — selección inequívoca de identidad receptora

**Regla normativa:** el hint **selecciona la identidad receptora ANTES de descifrar**.

```
recipientIdHint
    ↓ lookup en el registro local de identidades (hint → identidad)
    ↓
identidad local + su X25519 private key
    ↓
X25519(header.ephemeralPublicKey, recipientX25519Private)
```

- **Nunca** se hace *trial-decryption* ("probar mis claves X25519 hasta que alguna
  descifre"). Con múltiples identidades/espacios/conversaciones futuras, el hint debe
  **indexar** el registro.
- Si el hint no corresponde a ninguna identidad local → **`NotAddressedToMe`** (descartar).
- Colisiones de hint entre identidades locales: probabilidad `2^-128` (despreciable);
  aun así, si dos entradas coincidieran, se resuelve por identidad exacta del registro,
  no por prueba de descifrado.

---

## Binding de identidad: `IdentityId` ↔ Ed25519 ↔ X25519 (obligatorio)

> El **DH por sí solo no autentica al remitente.** La autenticidad en v1 proviene de la
> **firma Ed25519** *más* un **binding previo y confiable** entre identidad y claves.

- La identidad Qbola tiene **dos claves** derivadas del mismo `rootSeed` por KDF
  (P1.0, Opción B):
  ```
  rootSeed
    ├── crypto_kdf(context="qbl-idn1", subKeyId=1) → semilla Ed25519
    └── crypto_kdf(context="qbl-idn1", subKeyId=2) → escalar X25519
  ```
- La asociación **`IdentityId` ↔ clave Ed25519 ↔ clave X25519** se certifica con la
  **`IdentityCard`** definida en P0/P1.0, que incluye:
  `schemaVersion`, `id`, `alias`, `signingKey` (Ed25519), `exchangeKey` (X25519),
  `fingerprint` y **`selfSignature`** (firma **Ed25519** del resto de campos con la
  propia clave de firma).
- **Cadena de confianza (establecimiento de contacto):**
  ```
  IdentityCard (QR/código)
    → verify(selfSignature, card fields, card.signingKey)   // integridad de la tarjeta
    → comparación humana del fingerprint                     // autenticidad del canal
    → se almacena el binding: IdentityId ↔ {ed25519Pub, x25519Pub}
  ```
- **En el momento de recibir un envelope**, la prueba es:
  ```
  senderIdHint → (lookup) → ed25519Pub del binding almacenado → verify(signature, ...)
  ```
  **Nunca** `envelope.senderEd25519PublicKey`.
- La `x25519Pub` del contacto se considera confiable **solo** porque está dentro de la
  tarjeta firmada. Por eso `crypto_box`/DH no necesita autenticar: la autenticidad la
  aporta Ed25519.
- **Detección de cambio de identidad:** si el `senderEd25519PublicKey` del payload no
  corresponde al binding (post-descifrado), se emite un `TrustEvent` de cambio de
  identidad (nunca se actualiza en silencio).

---

## 5. `createdAt`, `ttl`, `hopLimit`

- `createdAtMs`: reloj del emisor, **no confiable**; informativo y para la ventana de
  skew. **No se usa para ordenar** (el orden es `seq`, §2.4).
- `ttlSeconds`: vigencia. **Default 86 400 s (24 h)**; rango `[60, 604 800]`.
- Expiración autoritativa: `expiresAt = createdAtMs + ttlSeconds*1000`.
- `hopLimit`: saltos restantes. **Default y máximo 8**. El relay decrementa; a 0 descarta.

---

## 6. AAD exacta

```
AAD = Header  (los 124 bytes exactos)
```

- Autentica `version`, `headerLength`, `flags`, `envelopeId`, ambos hints,
  `ephemeralPublicKey`, `nonce`, `createdAtMs`, `ttlSeconds`, `hopLimit` y `reserved`.
- Cualquier alteración del header (p. ej. `recipientIdHint`, `nonce` o
  `ephemeralPublicKey`) → **falla el tag AEAD**.
- El ciphertext **no** es AAD: es el `message` del AEAD. La firma sí cubre
  `Header || Ciphertext` ⇒ cobertura total: **todo menos la firma**.

---

## 7. Derivación de claves y contextos KDF

Registro de contextos **KDF: libsodium `crypto_kdf` (BLAKE2b)** — 8 bytes, versionado.
**No es HKDF.**

| Contexto | `subKeyId` | Uso |
|---|---|---|
| `qbl-idn1` | 1 | semilla Ed25519 de identidad |
| `qbl-idn1` | 2 | escalar X25519 de identidad |
| `qbl-msg1` | 1 | **clave de cifrado de payload de Envelope v1** |
| `qbl-msg1` | 2+ | reservado (futuro) |
| `qbl-bkp1` | 1 | clave de backup |
| `qbl-blb1` | 1 | clave de blob |
| `qbl-tst1` | 1 | solo tests |

Regla: un contexto/subclave **nunca** se reutiliza para otro propósito.

---

## 8. X25519 → clave de cifrado

**Construcción efímera-estática (tipo sealed box), por mensaje:**

```
ephPub, ephSec  ← X25519 keypair nuevo (CSPRNG)     // 1 por envelope, nunca reutilizado
DH              = X25519(ephSec, recipientX25519Pub) // 32 B; error si el resultado es cero
encKey          = crypto_kdf(masterKey=DH, context="qbl-msg1", subKeyId=1, length=32)
```

- El **emisor no** usa su X25519 de identidad para esto: la autenticidad la da Ed25519 (§10).
- El **destinatario** recalcula `DH = X25519(recipientX25519Sec, ephPub)`, donde
  `recipientX25519Sec` procede de la **identidad seleccionada por el hint** (§4.2).
- **Binding del transcript:** `recipientIdHint`, `ephemeralPublicKey` y `nonce` quedan
  ligados por el AAD (§6) y la firma.
- **Punto de orden bajo:** `crypto_scalarmult` devuelve error si el resultado es cero →
  se rechaza (`LowOrderKey`).
- Al terminar: `ephSec`, `DH`, `encKey` se descartan (zerificar donde la plataforma lo permita).

---

## 9. XChaCha20-Poly1305

- `encrypt(message=payload, key=encKey, nonce=header.nonce, additionalData=AAD)`.
- Salida combinada: `CT || TAG(16)`.
- `nonce`: **24 bytes aleatorios (CSPRNG) por envelope**, en el header. Con clave efímera
  por mensaje, la repetición de `(clave, nonce)` es despreciable.
- `decrypt` **debe** fallar si el tag o el AAD no coinciden; nunca devolver datos sin verificar.

---

## 10. Firma Ed25519

- **Detached**, 64 bytes: `signature = Ed25519_sign(senderEd25519Secret, Header || Ciphertext)`.
- Se verifica con la clave Ed25519 del remitente, **resuelta vía `senderIdHint` sobre un
  binding previo** (§4.1, "Binding de identidad"). Si no hay binding → `UnknownSender`.
- **Firma obligatoria**: sin firma válida se descarta.

---

## 11. Orden exacto de cifrado y firma (encrypt-then-sign)

**Emisor:**
1. Resolver contacto → `recipientEd25519Pub`, `recipientX25519Pub`.
2. `ephPub, ephSec ← generateExchangeKeyPair()`; `nonce ← secureRandomBytes(24)`.
3. Calcular hints; obtener `messageId` (ULID, §2.2); calcular `envelopeId` (§3) y
   `conversationId` (§2.3).
4. Construir `MessagePayload` (incluye `envelopeId`).
5. Ensamblar `Header`.
6. `DH → encKey` (§8).
7. `ciphertext = AEAD_encrypt(payload, encKey, nonce, aad=Header)`.
8. `signature = Ed25519_sign(senderSec, Header || ciphertext)`.
9. `envelope = Header || ciphertext || signature`.
10. Descartar `ephSec`, `DH`, `encKey`.

**Justificación:** *encrypt-then-sign* evita exponer el AEAD a entradas no autenticadas
por el remitente y hace que la firma cubra el tag de integridad.

---

## 12. Validaciones antes de descifrar

Orden exacto (fallar pronto; **ninguna** operación costosa antes de lo barato):

1. `len ≥ 204` y `len ≤ MAX_ENVELOPE_BYTES` → `InvalidEnvelope` / `EnvelopeTooLarge`.
2. `version == 1` → `UnsupportedVersion`.
3. `headerLength == 124` → `InvalidEnvelope`.
4. `flags == 0` y `reserved == 0` → `UnsupportedFlags` / `InvalidEnvelope`.
5. `len(ciphertext) = len − 124 − 64 ≥ 16` → `InvalidEnvelope`.
6. `recipientIdHint` ∈ registro local → si no, `NotAddressedToMe`; **selecciona la identidad**.
7. `now ≤ createdAtMs + ttl*1000` → `EnvelopeExpired`.
8. `createdAtMs ≤ now + MAX_CLOCK_SKEW` → `ClockSkewExceeded`.
9. `envelopeId` no visto → si visto, `DuplicateEnvelope` (descarte idempotente).
10. Existe binding para `senderIdHint` → si no, `UnknownSender`.
11. `Ed25519_verify(senderPub, Header||Ciphertext)` → `SignatureInvalid`.
12. `X25519(recipientSec_de_la_identidad_seleccionada, ephPub) ≠ 0` → `LowOrderKey`.

**Solo entonces** se descifra:

13. `DH → encKey`; `AEAD_decrypt(..., aad=Header)` → `DecryptionFailed`.
14. Parsear payload; `payloadVersion==1`; `payload.envelopeId == header.envelopeId` → `InvalidPayload`.
15. `payload.senderEd25519PublicKey` correspondiente al `senderIdHint` (consistencia) → `InvalidPayload` / `TrustEvent`.
16. Dedup `messageId` → `DuplicateMessage` (idempotente).
17. Entregar; marcar vistos; emitir `DeliveryReceipt`.

### Notas de orden (Anexo E.4/E.5)

- **Sin dependencia circular:** cada paso usa solo datos ya disponibles o resultados de
  pasos **anteriores**. La clave de verificación (paso 11) se obtiene del binding
  resuelto en el paso 10, que depende solo del hint (paso 6) — nunca del descifrado.
- **Nada costoso antes de lo barato:** longitudes/versión/flags/TTL/hints/dedup/lookup
  (pasos 1–10) son baratos; recién en 11–12 ocurre criptografía (Ed25519 verify, X25519)
  y en 13 el AEAD. **No** se hace `X25519` ni `AEAD` ni `Ed25519` antes de validar
  tamaño, versión y TTL.

---

## 13. Replay / deduplicación

### Estados distintos (no confundir)

| Resultado | Causa | Acción |
|---|---|---|
| `EnvelopeExpired` | `now > expiresAt` (estado **temporal**) | descartar |
| `DuplicateEnvelope` | `envelopeId` ya visto (estado **pre-descifrado**) | descartar, idempotente |
| `DuplicateMessage` | `messageId` ya almacenado (estado **post-descifrado**) | descartar, idempotente |

- Un **replay malicioso** de un envelope capturado **se manifiesta** como
  `DuplicateEnvelope` (mismo `envelopeId`) si ocurre dentro de la retención, o como
  `EnvelopeExpired` si ya pasó el TTL. **No** es un cuarto estado: es una **causa**, no
  un resultado. La dedup trata igual reintento legítimo y replay (no distinguimos intención).
- **Envelope:** caché acotada de `envelopeId` con retención
  `min(ttl + MAX_CLOCK_SKEW, 7 días)`.
- **Mensaje:** dedup por `messageId` (fuente de verdad).
- **Relay:** dedup por `envelopeId`; **no** descifra ni conoce `messageId`.

### Invariantes anti-transplante y anti-splicing (normativas)

- **I1 — Transplante a otro destinatario: IMPOSIBLE.**
  `recipientIdHint` está en el header y forma parte del **AAD** y de la **firma**. Cambiar
  el hint para redirigir el envelope rompe el AAD y la firma; y el receptor usa el hint
  para **seleccionar su identidad** (paso 6). Un envelope dirigido a A no es aceptado
  por B (`NotAddressedToMe`), y aunque se forzara, `DH` con otra clave produce otra
  `encKey` → `DecryptionFailed`.
- **I2 — Inserción de ciphertext ajeno: IMPOSIBLE.**
  `AAD = Header` incluye `envelopeId`, `nonce` y `ephemeralPublicKey`. Insertar el
  ciphertext de otro envelope bajo un header distinto hace fallar el tag AEAD.
- **I3 — Consistencia interna obligatoria (post-descifrado):**
  **`payload.envelopeId == header.envelopeId`** es condición **obligatoria**.
  Como `messageId` **no** viaja en el header (privacidad), **no** se exige
  `payload.messageId == header.messageId`; en su lugar aplica I4.
- **I4 — Compromiso transitivo de `messageId`:**
  `envelopeId = H("qbl1-envid" || recipientIdHint || messageId)` ⇒ fijado el
  `recipientIdHint`, la igualdad de I3 **compromete** el `messageId` (§3). Cualquier
  intento de reutilizar un `envelopeId` con otro `messageId` es detectable.

---

## 14. Límites de tamaño

| Límite | Valor |
|---|---|
| `MAX_PLAINTEXT_BYTES` | 65 536 (64 KiB) |
| `AEAD_TAG_BYTES` | 16 |
| `ED25519_SIGNATURE_BYTES` | 64 |
| `HEADER_BYTES` | 124 |
| `MAX_ENVELOPE_BYTES` | 65 740 (= 124 + 65 536 + 16 + 64) |
| `MIN_ENVELOPE_BYTES` | 204 |
| `TTL_DEFAULT` / rango | 86 400 s / [60, 604 800] |
| `HOP_LIMIT_DEFAULT_MAX` | 8 |
| `MAX_CLOCK_SKEW` | 300 s |

Medios fuera del envelope (referencia por blob). El transporte puede imponer un límite
menor (`TransportCapabilities.maxEnvelopeSizeBytes`): si `len(envelope)` lo excede →
`EnvelopeTooLarge` (sin fragmentar en v1).

---

## 15. Golden vectors

Directorio `test/vectors/` (`envelope_v1`). **Requisito de testabilidad:** el
constructor debe permitir **inyectar `ephemeralSecret` y `nonce`** para obtener bytes
deterministas.

Cobertura **obligatoria**:

1. **Round-trip determinista:** claves fijas (de seeds conocidas), `messageId`,
   `conversationId`, `createdAtMs`, `ttl`, `hopLimit`, `ephSec` y `nonce` fijos →
   `header`, `ciphertext`, `signature` y `envelope` completos esperados (hex).
2. **Derivados:** `hint(pub)`, `envelopeId(recipientHint, messageId)`, `conversationId`.
3. **AEAD crudo** con la `encKey` derivada del DH (además del vector de P1.0).
4. **Tampering de CADA campo del header** (uno por vector): `version`, `headerLength`,
   `flags`, `envelopeId`, **`recipientIdHint`**, **`senderIdHint`**, **`ephemeralPublicKey`**,
   **`nonce`**, `createdAtMs`, `ttlSeconds`, `hopLimit`, `reserved`.
5. **Tampering de `ciphertext`** (flip de 1 bit) y **de `signature`** (flip de 1 bit).
6. **Truncamiento** en varios puntos (204−1, mitad, header+1).
7. **Transplante a otro destinatario** (I1) → rechazado.
8. **Inserción de ciphertext ajeno** (I2) → rechazado.
9. **Replay** → `DuplicateEnvelope`; **mensaje repetido** → `DuplicateMessage`; **pasado el TTL** → `EnvelopeExpired`.
10. **Remitente desconocido** → `UnknownSender`; **firma con clave no ligada al hint** → `SignatureInvalid`.
11. **Clave X25519 de orden bajo** como `ephemeralPublicKey` → `LowOrderKey`.
12. **`payload.envelopeId ≠ header.envelopeId`** → `InvalidPayload`.

Cross-check independiente ya disponible (P1.0): RFC 8032 (Ed25519), RFC 7748 (X25519),
BLAKE2b-256("abc") y vectores de regresión de AEAD y `crypto_kdf`.

---

## 16. Qué cubre y qué **no** cubre Envelope v1

**Cubre:** confidencialidad E2EE del payload (relay ciego al contenido); integridad y
autenticidad (AEAD + firma Ed25519 sobre binding previo); anti-replay (dedup +
TTL + skew); idempotencia de retransmisión y ACK; order-independence (apto para
store-and-forward); versionado/extensibilidad; anti-downgrade básico.

**NO cubre (explícito):**
- ⚠️ **Forward Secrecy: NO.** Ver el flujo `recompute DH → encKey → decrypt` del encabezado.
- ⚠️ **Post-Compromise Security: NO.** No hay recuperación automática tras compromiso.
- **Ratchet de sesión:** NO.
- **Ocultar el remitente (sealed sender):** NO en v1 (§18).
- **Ocultar metadata de routing:** NO (`recipientIdHint`, `senderIdHint`, tamaños, tiempos).
- **Anonimato:** NO (la firma identifica al remitente).
- **Denegación de existencia / repudio:** NO.
- **Entrega:** NO (gestionada por Outbox/Transport).
- **Grupos:** NO (1:1). **Fragmentación de medios:** NO.

---

## 17. Compatibilidad futura con Double Ratchet / Signal

- **Versionado doble:** `version` (header) y `payloadVersion` (payload) → `v2` puede cambiar
  la derivación de `encKey` (de efímera-estática a clave de sesión de ratchet) **sin**
  cambiar el framing externo.
- **Header extensible:** `headerLength` permite añadir campos (contador de ratchet,
  id de sesión, prekeys) manteniendo el prefijo común.
- **`flags` reservado:** podrá señalizar "sealed sender" o "sesión establecida".
- **Semántica estable:** `messageId`, `seq`, dedup y receipts se conservan.
- **Regla:** mientras v1 esté en uso, **prohibido** presentarlo como "protocolo final".

---

## 18. Sealed Sender provisional

- En v1 el **`senderIdHint` viaja en claro** → seudónimo estable por identidad para relays
  y observadores del transporte.
- Motivo: el destinatario necesita **seleccionar la clave de verificación antes de
  descifrar** (§12.10–11) sin prueba y error.
- **Mejora prevista (v2):** omitir `senderIdHint`; incluir un certificado de remitente
  dentro del ciphertext; el destinatario **prueba a descifrar** contra sus contactos
  (coste O(contactos), aceptable), señalizado con `flags`.
- Marcado como **D15 — PROVISIONAL**.

---

## 19. Errores de protocolo

| Código | Causa | Acción |
|---|---|---|
| `InvalidEnvelope` | parseo/longitudes/`headerLength`/`reserved`≠0/ciphertext<16 | descartar |
| `UnsupportedVersion` | `version` desconocida | descartar |
| `UnsupportedFlags` | `flags` ≠ 0 | descartar |
| `EnvelopeTooLarge` | excede límite | descartar |
| `NotAddressedToMe` | `recipientIdHint` ∉ registro | descartar |
| `EnvelopeExpired` | `now > expiresAt` | descartar |
| `ClockSkewExceeded` | `createdAtMs > now + MAX_CLOCK_SKEW` | descartar |
| `HopLimitExceeded` | relay con `hopLimit == 0` | descartar |
| `DuplicateEnvelope` | `envelopeId` ya visto | descartar (idempotente) |
| `DuplicateMessage` | `messageId` ya almacenado | descartar (idempotente) |
| `UnknownSender` | sin binding para `senderIdHint` | cuarentena / descartar |
| `SignatureInvalid` | firma Ed25519 no válida | descartar (+ `TrustEvent` si procede) |
| `LowOrderKey` | DH X25519 = 0 | descartar |
| `DecryptionFailed` | tag AEAD / AAD | descartar |
| `InvalidPayload` | payload mal formado o `envelopeId` no coincide | descartar |

Se mapean al vocabulario `DomainError` de P0; los que no tengan equivalente se añadirán
en implementación **sin** cambiar la semántica existente.

---

## 20. Criterios de aceptación y tests

**Criterios de aceptación (P1.2 "terminada" cuando):**
1. Envelope A→B se descifra y B obtiene el payload.
2. Los 12 campos del header, ciphertext, signature y truncamiento producen su error esperado (§15.4–6).
3. **Transplante a otro destinatario** e **inserción de ciphertext ajeno** son rechazados (I1/I2).
4. **`payload.envelopeId ≠ header.envelopeId`** es rechazado (I3).
5. Reenviar el mismo envelope es **idempotente** (un solo mensaje).
6. `EnvelopeExpired`, `DuplicateEnvelope` y `DuplicateMessage` son **estados distintos** (§13).
7. `UnknownSender` no se acepta aunque la firma sea válida con una clave provista junto al mensaje.
8. Golden vectors reproducen bytes exactos; `flutter analyze` y tests verdes.
9. La misma suite pasa en escritorio **y** en Android (integration_test).
10. **Ninguna** ruta descifra sin verificar tag y firma.

**Tests previstos:**
- Unitarios (dominio, `dart test`): `hint`/`envelopeId`/`conversationId`; parseo/canonicalización;
  límites; skew; máquina de dedup con estados distintos; invariantes I1–I4 (con un
  doble de `CryptoProvider`).
- Infra (crypto, `flutter test`): `DH→encKey`; AEAD con AAD; firma/verificación;
  **golden vectors de envelope completo** (con `ephSec`/`nonce` inyectados).
- Integración (Android, integration_test): A→B por `LoopbackTransport` (P1.2/P3).

---

## Anexo A — Constantes congeladas

```
VERSION=1 ; HEADER_BYTES=124 ; FLAGS_V1=0x0000
ENVELOPE_ID_BYTES=16 ; HINT_BYTES=16 ; EPHEMERAL_PUBLIC_BYTES=32 ; NONCE_BYTES=24
AEAD_KEY_BYTES=32 ; AEAD_TAG_BYTES=16 ; ED25519_SIGNATURE_BYTES=64
MESSAGE_ID_BYTES=16 ; CONVERSATION_ID_BYTES=16 ; SEQ_BYTES=8
MAX_PLAINTEXT_BYTES=65536 ; MAX_ENVELOPE_BYTES=65740 ; MIN_ENVELOPE_BYTES=204
TTL_DEFAULT_SECONDS=86400 ; TTL_RANGE=[60,604800] ; HOP_LIMIT_DEFAULT_MAX=8
MAX_CLOCK_SKEW_SECONDS=300 ; MAX_DEDUP_RETENTION=7 días
Hash=BLAKE2b-256 ; KDF=libsodium crypto_kdf (BLAKE2b) ; AEAD=XChaCha20-Poly1305 IETF
Firma=Ed25519 detached
```

## Anexo B — Decisiones congeladas vs. abiertas

**Congeladas:** estructura y offsets; canonicalización; tamaños de IDs/hints;
**`messageId` (ULID binario, global, del emisor, firmado)**, **`conversationId`
(determinista)** y **`seq`**; **binding `IdentityId`↔Ed25519↔X25519 vía `IdentityCard`**;
**`senderIdHint` = solo lookup, nunca autenticación**; **selección de identidad por
`recipientIdHint` sin trial-decrypt**; construcción efímera-estática; AAD = header;
encrypt-then-sign; orden de validaciones; KDF y contextos; límites; anti-replay;
`envelopeId` determinista; invariantes I1–I4.

**Abiertas (no bloquean P1.2):**
- Formato del `body` para `contentType != text` (descriptor de blob).
- `MAX_ENVELOPE_BYTES` frente a límites por transporte (BLE será menor).
- Política de cuarentena para `UnknownSender` (descartar vs. guardar cifrado).
- Representación textual definitiva de `messageId` para UI (Crockford propuesto).

## Anexo C — Autoevaluación de riesgos

| # | Riesgo | Estado |
|---|---|---|
| 1 | Sin FS/PCS | **Aceptado (D4 provisional)**; v2 con ratchet |
| 2 | `senderIdHint` en claro (D15) | **Aceptado**; sealed sender en v2 |
| 3 | `envelopeId` determinista permite correlación | Aceptado (documentado, útil para relés) |
| 4 | `createdAtMs` no confiable | Mitigado: solo skew/expiry, no orden |
| 5 | Clave maestra del KDF = DH | Correcto; transcript ligado por AAD+firma |
| 6 | Punto de orden bajo | Rechazado por libsodium |
| 7 | Reutilización de clave efímera | Imposible por diseño |
| 8 | Splicing de ciphertext | Bloqueado (AAD liga header) — I2 |
| 9 | Transplante a otro destinatario | Bloqueado (hint en AAD+firma) — I1 |
| 10 | Unknown-key attack | Bloqueado (clave solo de binding previo) — §4.1 |
| 11 | Downgrade | Bloqueado (`version`/`flags`/`reserved`) |
| 12 | Metadata de routing visible | Aceptado |
| 13 | *Cache pollution* por `envelopeId` forjados | **Residual**: mitigar con rate limiting en fase antiabuso |

## Anexo D — Nota de implementación (para P1.2, **no** ahora)

Implementar v1 requerirá **extender el modelo de dominio `Envelope`** (añadir
`ephemeralPublicKey` y `nonce`; `senderHint` obligatorio) y **añadir tipos** para
`messageId`/`conversationId` (bytes) y el codec de `MessagePayload v1`. El contrato
`CryptoProvider` **no** cambia. Este documento no modifica ningún archivo de `lib/`.

## Anexo E — Verificación de consistencia (revisión documental)

| # | Comprobación solicitada | Resultado |
|---|---|---|
| E.1 | Offsets del Header suman 124 | ✅ `1+1+2+16+16+16+32+24+8+4+1+3 = 124` |
| E.2 | Todos los campos de las fórmulas existen | ✅ `recipientIdHint`, `messageId`, `ed25519PublicKey`, `ephemeralPublicKey`, `nonce` y todos los campos del header están en §1.1/§2.1 |
| E.3 | `messageId` está definido | ✅ §"Definición congelada…" (tamaño, formato, generador, momento, unicidad, firma, posición); ya **no** es un `String` |
| E.4 | El orden de validación no tiene dependencia circular | ✅ §12: cada paso usa datos previos; la clave de verificación proviene del binding (paso 10) y del hint (paso 6), nunca del descifrado |
| E.5 | Nada costoso antes de validar tamaño/versión/TTL | ✅ pasos 1–10 baratos; crypto en 11–13 |
| E.6 | `recipientIdHint` selecciona inequívocamente la identidad | ✅ §4.2 (registro hint→identidad; sin trial-decrypt) |
| E.7 | `senderIdHint` nunca se considera autenticación | ✅ §4.1 + "Binding de identidad" (prohibición explícita) |
| E.8 | `IdentityCard`/`selfSignature` establece el binding Ed25519↔X25519 | ✅ §"Binding de identidad" (cadena de confianza) |
| E.9 | `headerLength` no permite reinterpretaciones ambiguas | ✅ §2 (`version` gobierna el layout; `headerLength` redundante y exacto por versión) |
| E.10 | `reserved` debe ser cero en v1 | ✅ §1.1/§2 (no-cero ⇒ `InvalidEnvelope`; uso futuro ⇒ nueva versión) |
| E.11 | Golden vectors cubren tampering de **cada** campo del header | ✅ §15.4 (12 campos) |
| E.12 | Vectores específicos de `senderIdHint`, `recipientIdHint`, `envelopeId`, `nonce`, `ephemeral key`, `ciphertext` | ✅ §15.4–5 (explícitos) |
| E.13 | Un envelope válido no puede transplantarse a otro destinatario | ✅ I1 |
| E.14 | Un ciphertext ajeno no puede insertarse | ✅ I2 |
| E.15 | Replay, duplicate y expired son estados distintos | ✅ §13 (tabla de estados; replay = causa, no estado) |

**Hallazgos menores (sin bloquear):**
- `flags` y `reserved` son ambos "deben ser cero": redundancia **intencional** (defensa en
  profundidad y versionado futuro).
- `senderEd25519PublicKey` en el payload podría tentar a usarse como confianza:
  **prohibido explícitamente**; candidato a eliminarse en v2 (sealed sender).
- La caché de dedup es vulnerable a *pollution* con `envelopeId` forjados únicos:
  se mitiga con **rate limiting** en la fase de antiabuso (Anexo C.13).

## Anexo F — Revisión P1.1 (cambios de esta revisión documental)

1. **`messageId` congelado** como ULID binario (16 B), generado por el cliente emisor,
   antes de cifrar, globalmente único, firmado y comprometido por `envelopeId`; se
   definieron también `conversationId` y `seq`.
2. **Binding de identidad explícito**: `IdentityId`↔Ed25519↔X25519 certificado por
   `IdentityCard.selfSignature`; la autenticidad = firma Ed25519 **+** binding confiable
   (el DH no autentica).
3. **`senderIdHint` = solo lookup**, nunca prueba de identidad; `UnknownSender` si no hay
   binding; prohibido aceptar claves provistas junto al mensaje (unknown-key attack).
4. **`recipientIdHint` selecciona la identidad** antes de descifrar; **prohibido** el
   *trial-decryption*.
5. **Invariantes I1–I4**: transplante imposible, inserción de ciphertext imposible,
   `payload.envelopeId == header.envelopeId` obligatorio, y compromiso transitivo de
   `messageId` (al no viajar `messageId` en el header, la igualdad de `envelopeId`
   cumple la función equivalentemente).
6. **FS/PCS reexplicado** con el flujo `recompute DH → encKey → decrypt`.
7. Añadida la **verificación de consistencia** (Anexo E) y esta trazabilidad (Anexo F).

## Anexo G — Adenda P1.2 (congelada antes de implementar)

Cierra 3 huecos de nivel **wire** detectados en la pasada de conformidad previa a P1.2.

### G.1 Tabla `MessageContentType` → uint8

| uint8 | tipo |
|---:|---|
| 0 | **reservado / inválido** (payload v1 con 0 → `InvalidPayload`) |
| 1 | `text` |
| 2 | `audio` |
| 3 | `image` |
| 4 | `video` |
| 5 | `document` |
| 6 | `contact` |
| 7–255 | reservado → `InvalidPayload` |

**Prohibido** derivar el valor de `MessageContentType.index`: reordenar el enum **no**
debe cambiar el protocolo.

### G.2 Representación de los identificadores de 16 bytes

- La **representación textual canónica** de los 16 bytes de `envelopeId`,
  `recipientIdHint`, `senderIdHint`, `messageId` y `conversationId` es
  **Crockford Base32** (26 caracteres, alfabeto sin `I`/`L`/`O`/`U`), exactamente los 16 bytes.
- Los tipos de dominio de P0 (`EnvelopeId`, `EnvelopeHint`, `MessageId`,
  `ConversationId`) **son** esa representación: no se duplican tipos ni se rompe P0 ni el transporte.
- El codec hace encode/decode **exacto** (26 chars ⇄ 16 B); una cadena no canónica →
  `InvalidEnvelope` (o `InvalidPayload` si está en el payload).
- Requiere añadir un **decoder** Crockford en `lib/core/codec/base32.dart`.

### G.3 Decisiones estructurales

- Codec concreto en `lib/infra/codec/` (implementa el puerto `EnvelopeCodec` de P0).
- `Envelope` se **extiende de forma aditiva** (`ephemeralPublicKey`, `nonce`;
  `senderHint` pasa a obligatorio) para no tocar `LoopbackTransport` ni su test.
- `body` con `contentType != text` queda **fuera de v1** (Anexo B lo deja ABIERTO).
