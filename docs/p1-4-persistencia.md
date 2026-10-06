# P1.4 — Persistencia de identidad + KeyStore + DMK (DISEÑO)

> Estado: **CONGELADO** (DTO-1..DTO-4 ratificadas). Fuente de verdad de la
> persistencia de identidad. Implementado en `lib/domain/` y `lib/infra/storage/`.
>
> **DTO-2 ratificado = DMK + PIN (Argon2id) ahora**: doble envoltura de los
> secretos. El PIN se recibe por API (sin UI todavía).
>
> **Revisión — DTO-2b (PIN opcional)**: el contenedor pasa a **v2** con un flag
> `pinEnabled`. La doble envoltura DMK + PIN se mantiene cuando el usuario
> **activa** el PIN; si lo deja **desactivado** (por defecto), el registro se
> protege **solo** con la DMK del almacén de hardware y se omite la capa interna.
> Se siguen **leyendo** contenedores **v1** (siempre con PIN); se **escribe**
> siempre v2. Formato en `lib/infra/storage/vault_container.dart`; estado del
> ajuste en Ajustes → Seguridad.
>
> **Revisión — DTO-2c (desbloqueo rápido con biometría)**: con PIN activo, el
> usuario puede activar **Ajustes → Seguridad → Biometría**. Qbola guarda el PIN
> envuelto por una clave AES del Keystore **bajo un alias propio**
> (`qbola.biometric_pin`, distinto de `qbola.dmk`) y la biometría actúa como
> **barrera de acceso** antes de leerlo. **No** cambia el formato del vault: el
> PIN sigue abriendo el registro y el hardware protege su copia en reposo. El
> desbloqueo rápido se olvida al quitar el PIN, al crear una identidad nueva o al
> desactivarlo desde Ajustes. Ver `lib/app/biometric_unlock.dart`.

## 1. Alcance y no-alcance

**Incluye:**
- Ciclo de vida de la **DMK** (generar / cargar / borrar) vía el puerto `KeyStore`.
- **Persistencia de la identidad** (RootSeed + datos públicos) en un **contenedor cifrado versionado** con **doble envoltura** (DMK + PIN).
- **Detección de corrupción**, **escritura atómica** y **migración** por versión.
- `KeyStore` **en memoria** para tests/dev y la lógica end-to-end probada en host.

**No incluye (fases distintas):**
- UI de desbloqueo / teclado de PIN (el PIN entra por API).
- SQLCipher / base de datos de contactos y mensajes.
- QR y backup cifrado.
- **Integración hardware real** (Android Keystore / iOS Keychain): sigue **PoC** (requiere dispositivo).

## 2. Arquitectura de almacenamiento (DTO-1 — vault dedicado)

```
KeyStore (puerto)        → la DMK (secreto de dispositivo; hardware en producción)
IdentityVault (puerto)   → la identidad cifrada (contenedor en disco)
```

- El contenedor vive en el **directorio privado de la app** (inyectado por DI).
- **SQLCipher/Drift NO se introducen aquí**: llegan con contactos/mensajes.

## 3. Jerarquía de secretos con doble envoltura (DTO-2)

```
RootSeed (32 B, CSPRNG)                         ← se persiste (doble-envuelto)
  ├── crypto_kdf("qbl-idn1", 1) → Ed25519
  └── crypto_kdf("qbl-idn1", 2) → X25519

DMK (32 B, CSPRNG, en KeyStore hardware)        ← NUNCA en claro en disco
  └── crypto_kdf("qbl-lcl1", 1) → vaultKey      (capa 1 / externa)

PIN (usuario)                                    ← entra por API
  └── Argon2id(pin, salt, ops, mem) → KEK_pin    (capa 2 / interna)
```

- **Capa interna** = registro cifrado con `KEK_pin` (Argon2id).
- **Capa externa** = blob interno cifrado con `vaultKey` (DMK).
- Se necesitan **ambas** (DMK *y* PIN) para descifrar. Cambiar el PIN re-cifra solo
  la capa interna; cambiar la DMK re-cifra solo la externa.

## 4. DMK y PIN

- **DMK:** 32 B de CSPRNG; `KeyStore.storeMasterKey`; se genera en el primer `save`.
- **PIN:** valor del usuario, mínimo 4 caracteres; `KEK_pin = Argon2id(pin, salt, ops, mem, 32)`.
- **Parámetros Argon2id (ops/mem):** se leen del `CryptoProvider` (perfil interactivo)
  y se **almacenan en el contenedor** (versionados) para poder ajustarlos sin romper
  ficheros existentes. **Provisional** hasta el PoC móvil.

## 5. Contenedor y registro

```
Container := magic("QBLV",4) || version(1) || reserved(3,ceros)
             || argonOps(4) || argonMem(4) || salt(16)
             || innerNonce(24) || outerNonce(24) || ciphertext||tag(...)
AAD := cabecera (80 bytes)
```

- `vaultKey = crypto_kdf(DMK, "qbl-lcl1", 1, 32)`.
- `inner  = AEAD(record, key=KEK_pin, nonce=innerNonce, aad=cabecera)`.
- `outer  = AEAD(inner,  key=vaultKey, nonce=outerNonce, aad=cabecera)`.

```
Record := version(1) || rootSeed(32) || createdAtMs(8) || identityVersion(4)
          || aliasLen(1) || alias(UTF-8,≤64) || idLen(1) || id(UTF-8,61)
```

- `id` se guarda como **cross-check** (debe coincidir con el derivado del RootSeed).
- `fingerprint` **no** se guarda: se deriva.

## 6. Puertos

| Puerto | Acción P1.4 |
|---|---|
| `KeyStore` (existente) | `InMemoryKeyStore` (tests/dev). Sin cambios de firma. |
| `IdentityVault` (**nuevo**) | `exists()` · `save(material, pin)` · `load(pin)` · `delete()`. |
| `IdentityRepository` (existente) | Sin usar para identidad (el vault lo cubre con atomicidad); queda para la fase de BD. |

## 7. KeyStore por plataforma (DTO-4)

| Plataforma | Implementación | Estado |
|---|---|---|
| Android | Android Keystore (vía `PlatformBridge`) | **PoC** (dispositivo) |
| iOS | Keychain / Secure Enclave (vía `PlatformBridge`) | **PoC** (dispositivo) |
| Tests / desktop | `InMemoryKeyStore` | Implementado |
| Windows/desktop | **No** hay keystore persistente seguro | Solo dev (identidad no sobrevive al reinicio) |

> **Regla:** nunca se persiste la DMK en claro en disco. No hay "keystore de
> escritorio" en producción.

## 8. Corrupción, atomicidad y migración

- **Atomicidad:** escribir `<fichero>.tmp`, `flush`, borrar el destino y `rename`. Un cierre inesperado deja el fichero previo intacto.
- **Corrupción:** fallo de la capa **externa** (DMK) → `IntegrityFailure`; fallo de la capa **interna** → `VaultUnlockFailed` (PIN incorrecto *o* registro alterado; no son distinguibles con AEAD).
- **Vault presente sin DMK** → `StorageFailure` (no se pierde en silencio).
- **Migración:** campo `version`; v1 ahora; versiones futuras → `StorageFailure` hasta implementar su migración.
- **Borrado:** `delete()` elimina el fichero y la DMK.

## 9. Tests previstos (host, `flutter test`)

- `save → load` round-trip reconstruye la **misma** identidad (id, claves, alias, createdAt, versión, RootSeed).
- Sin fichero → `load()` devuelve `null`.
- PIN incorrecto → `VaultUnlockFailed`.
- Vault presente sin DMK → `StorageFailure`.
- Corrupción de un byte → `IntegrityFailure`; truncamiento → `StorageFailure`.
- `.tmp` sobrante no rompe la carga.
- `exists()` / `delete()`.

## 10. Riesgos

- **Respaldo hardware no validable en host** → la seguridad real en reposo depende del PoC de plataforma (D9).
- **Parámetros Argon2id provisionales** (medidos solo en desktop); quedan versionados en el contenedor.
- El contenedor **fija la construcción de derivación** por `version`; cambiarla cambiaría la identidad → prohibido sin bump.
- PIN recibido por API sin flujo de UI todavía (fase posterior).
