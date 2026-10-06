# P1.3 — Identidad criptográfica, ID público y `IdentityCard`

> Estado: **CONGELADO** (decisiones DTO-1/DTO-2 aprobadas). Fuente de verdad del
> formato de identidad. Implementado en `lib/domain/identity/`.
>
> Alcance P1.3: generación de identidad desde el RootSeed, ID público, fingerprint
> (ya congelado en P1.0) y tarjeta de identidad con `selfSignature`.
> **No** incluye persistencia ni KeyStore/DMK (fase posterior).

## 1. RootSeed y derivación de claves (heredado de P1.0, opción B)

- `RootSeed`: **32 bytes** de CSPRNG (libsodium).
- Derivación con **`crypto_kdf` (BLAKE2b)** — **no** es HKDF:
  ```
  ed25519Seed  = crypto_kdf(rootSeed, context="qbl-idn1", subKeyId=1, len=32)
  ed25519Pair  = Ed25519_keypair_from_seed(ed25519Seed)
  x25519Scalar = crypto_kdf(rootSeed, context="qbl-idn1", subKeyId=2, len=32)
  x25519Pair   = X25519_keypair_from_scalar(x25519Scalar)
  ```
- **Sin conversión Ed25519↔X25519**: son dos secretos en dominios distintos.

## 2. ID público (DTO-1 — CONGELADO)

```
qbl1:<payload><checksum>
```

| Parte | Definición |
|---|---|
| `qbl1` | **versión del esquema** (permite coexistir `qbl2` sin romper contactos) |
| separador | `:` |
| `payload` | los **32 bytes de la clave pública Ed25519** en **Crockford Base32** (52 chars) |
| `checksum` | `BLAKE2b-256("qbl1-id" \|\| signingPub)[0..2]` en Crockford (4 chars) |

- **El ID ES la clave**: se puede recuperar la clave Ed25519 desde el ID y verificar
  el checksum; no hay un segundo identificador opaco.
- Longitud total: `5 + 52 + 4 = 61` caracteres.
- Checksum = detección de transcripción. **No** es autenticación.

## 3. Fingerprint (heredado de P1.0 — CONGELADO)

```
fingerprint = Crockford( BLAKE2b-256(signingPub)[0..20] )   // 160 bits
```
Se agrupa en bloques de 4 separados por `-`. Determinista, estable, independiente
del alias, del dispositivo y del transporte. Ver `computeIdentityFingerprint`.

## 4. IdentityCard (DTO-2 — CONGELADO)

Binario determinista, big-endian:

```
Card := version(1) || signingPub(32) || exchangePub(32) || aliasLen(1) || alias(UTF-8) || selfSignature(64)
```

- `version` = `1` (`schemaVersion`).
- `aliasLen` = longitud en bytes del alias UTF-8 (≤ 64, `Alias.maxLength`).
- `selfSignature` = **Ed25519 detached** sobre `version || signingPub || exchangePub || aliasLen || alias`
  (todo **menos** la firma), con la clave privada de firma del dueño.
- **`id` y `fingerprint` NO se transmiten**: se **derivan** de `signingPub` al
  decodificar (sin doble fuente de verdad).
- **No** incluye `createdAt` (minimiza metadata).
- Decodificar **verifica** `selfSignature`; si no verifica → `InvalidIdentity`.
- Firmar la tarjeta prueba **integridad**, no autenticidad: la autenticidad se
  establece fuera de banda comparando el **fingerprint**.

## 5. Validaciones

| Situación | Resultado |
|---|---|
| prefijo ≠ `qbl1` | `InvalidIdentity` |
| longitud del ID ≠ 61 | `InvalidIdentity` |
| payload no Crockford / ≠ 32 B | `InvalidIdentity` |
| checksum no coincide | `InvalidIdentity` |
| `RootSeed` ≠ 32 B | `InvalidIdentity` |
| `schemaVersion` ≠ 1 | `InvalidIdentity` |
| `aliasLen` > 64 | `InvalidIdentity` |
| alias no UTF-8 o vacío | `InvalidIdentity` |
| longitud de tarjeta inconsistente / truncada | `InvalidIdentity` |
| `selfSignature` no verifica | `InvalidIdentity` |

## 6. Lo que NO cubre P1.3

- Persistencia del RootSeed / claves privadas (P1.4).
- `KeyStore`/DMK y protección en reposo.
- QR (codificación visual de la tarjeta).
- Backup cifrado.
- Verificación de contacto (comparación de fingerprint fuera de banda).

## 7. Tests previstos (P1.3)

ID: construcción, round-trip ID↔clave, checksum alterado, prefijo/longitud inválidos.
RootSeed: generación 32 B, `fromRootSeed` determinista, semillas distintas → identidades distintas.
Tarjeta: `build → encode → decode` round-trip, tampering de `version`/claves/alias/firma,
truncamiento, `selfSignature` no verifica. Fingerprint derivado coincide con
`computeIdentityFingerprint`. Todos con libsodium real.
