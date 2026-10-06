# P1.0 — Auditoría y PoC criptográfico

> Estado: **P1.0 COMPLETADO** (pendiente de aprobación antes de P1.1).
> Verificación realizada en Windows x64 con libsodium 1.0.20 precompilado.
> La verificación en dispositivo Android/iOS queda pendiente (ver §10 y §11).

---

## 1. Backend elegido

**libsodium**, a través del paquete Dart `sodium` (bindings de Skycoder42), con
los binarios nativos precompilados de `sodium_libs`.

- Primitivas: implementadas por libsodium (no por nosotros).
- Licencias: `sodium` → **BSD-3-Clause**; libsodium → **ISC**. Ambas permisivas
  y compatibles con el proyecto.
- Plataformas del binding: Android, iOS, Linux, macOS, Windows, Web.
- **No se ha escrito ninguna primitiva criptográfica propia.**

### Alternativas evaluadas

| Opción | Motivo por el que no se eligió |
|---|---|
| `sodium` 4.x (binarios vía build hooks) | Requiere compilar libsodium en cada plataforma; en Windows exige Visual Studio (`vswhere`/MSVC). En este entorno no compila. Es la ruta deseable a futuro, no viable hoy. |
| `cryptography` / `cryptography_plus` (Dart puro) | Aporta HKDF y Argon2id, pero no cubre XChaCha20-Poly1305 AEAD de forma estándar ni memoria segura; añadiría una segunda pila criptográfica. |
| `pointycastle` (Dart puro) | Muy amplio pero de bajo nivel; obliga a componer construcciones a mano. No cumple "no inventar cripto". |
| FFI propio a libsodium | Duplicaría el binding mantenido por terceros y aumentaría la superficie de error. |

### Decisión de versión — SOLUCIÓN TEMPORAL EXPLÍCITA (condición C4)

Se usa **`sodium 3.4.6` + `sodium_libs 3.4.6+4`** (binarios precompilados).
Es una **solución temporal explícita**, **no** la arquitectura definitiva. La
verificación de C4 (§C4) confirma que `sodium 4.x` no es viable en el entorno
actual; los criterios de salida están en §C4.

---

## C4 — Verificación / migración a `sodium` 4.x (RESUELTA: temporal confirmado)

Se intentó migrar a `sodium 4.x` y se documenta el bloqueo exacto:

| Comprobación | Resultado |
|---|---|
| `sodium >=4.1.0` con Flutter 3.44 / Dart 3.12 | ❌ **Incompatible**: `sodium 4.1.x` exige `Dart >=3.13.0 <4.0.0`. Requeriría subir Flutter. |
| `sodium 4.0.4` (rama compatible con Dart 3.12) | ✅ Resuelve dependencias, ❌ **no compila en Windows** |
| Build hook en Windows | ❌ `Exception: Unable to find vswhere...` → exige **Visual Studio** con la carga de trabajo "Desktop development with C++" (MSVC). |

Evidencia literal (hook de `sodium 4.0.4`):

```text
Exception: Unable to find vswhere in any of the following locations:
C:\Program Files (x86)\Microsoft Visual Studio\Installer\vswhere.exe
C:\Program Files\Microsoft Visual Studio\Installer\vswhere.exe
#0  WindowsBuilder._vsWhere (package:sodium/src/hooks/sodium_builder/windows_builder.dart:295)
...
Building assets for package:sodium failed.
build.dart returned with exit code: 255.
```

Hallazgos adicionales:

- El hook **compila libsodium desde fuente** en cada plataforma y **no** ofrece
  usar una librería precompilada (solo `NIX_SKIP_SODIUM_BUILD_HOOKS=1`, que deja
  el paquete inoperante). No existe variable para inyectar un `libsodium` propio.
- `flutter doctor` en el host: **Visual Studio no instalado**; Android SDK 36.1
  presente pero con JDK mal configurado ("Could not determine java version") y
  licencias sin aceptar; sin emulador/dispositivo Android activo; iOS no
  disponible en Windows.
- `sodium 4.1.0+` **añade bindings de HKDF** (`crypto_kdf_hkdf`) y sube a
  libsodium 1.0.22. Relevante solo para una futura revisión del KDF; **hoy no
  cambia la decisión** (seguimos con `crypto_kdf`).

### Conclusión de C4

- **Windows (host de desarrollo y tests)**: `sodium 4.x` **bloqueado** por
  ausencia de MSVC. `3.4.6 + sodium_libs` queda como **solución temporal
  explícita**.
- **Android / iOS**: el mismo hook compila libsodium con NDK/Xcode —las cadenas
  de compilación estándar de esos objetivos—, por lo que `4.x` es **viable en
  teoría**, pero **no verificado** desde este host.

### Criterios de salida (migración a 4.x) — deuda a cerrar

1. Subir Flutter a una versión con **Dart ≥3.13** (requisito de `sodium 4.1.x`).
2. Instalar **VS Build Tools** ("Desktop development with C++") en el host
   Windows, **o** estandarizar que los tests de crypto corren en **CI (Linux)**
   y/o en **dispositivo**.
3. Verificar build + tests en **Android ARM64** e **iOS ARM64** reales.
4. Revisar el KDF a la luz de la llegada de HKDF en `4.1.x` (hoy: mantener
   `crypto_kdf`).

> Mientras C4 no se cierre, `sodium_libs` **no es arquitectura definitiva**.

---

## 2. Dependencias

```yaml
dependencies:
  sodium: ^3.4.6          # bindings a libsodium (BSD-3-Clause)
  sodium_libs: ^3.4.6     # binarios nativos precompilados
```

- La crypto vive **solo** en `lib/infra/crypto/`.
- El binario nativo de escritorio se descarga a `tool/libsodium/` (ignorado por
  Git). CI lo descarga automáticamente; en local:
  ```powershell
  curl.exe -L -o tool/libsodium/libsodium-1.0.20-windows.zip `
    "https://github.com/Skycoder42/libsodium_dart_bindings/releases/download/libsodium-binaries/v1.0.20%2B19056898356/libsodium-1.0.20-windows.zip"
  Expand-Archive tool/libsodium/libsodium-1.0.20-windows.zip tool/libsodium/windows
  ```
- El loader (`lib/infra/crypto/sodium_loader.dart`) resuelve la librería por
  plataforma y admite `QBOLA_LIBSODIUM_PATH` para tests/CI.

---

## 3. Primitivas disponibles

| Primitiva | API de libsodium | Estado |
|---|---|---|
| Ed25519: keypair, seed-keypair, firma detached, verificación | `crypto_sign_*` | ✅ |
| X25519: keypair, `seed → base`, escalar·punto | `crypto_box_keypair`, `crypto_scalarmult_*` | ✅ |
| XChaCha20-Poly1305 AEAD (con AAD) | `crypto_aead_xchacha20poly1305_ietf_*` | ✅ |
| BLAKE2b (hash genérico) | `crypto_generichash` | ✅ |
| KDF con separación de dominio | `crypto_kdf_derive_from_key` | ✅ |
| Argon2id | `crypto_pwhash` (ARGON2ID13) | ✅ |
| CSPRNG del sistema | `randombytes_buf` | ✅ |
| Memoria segura (mlock/mprotect/memzero) | `sodium_malloc` y familia | ✅ (API `SecureKey`) |

## 4. Primitivas NO disponibles

| Primitiva | Estado | Alternativa adoptada |
|---|---|---|
| **HKDF (SHA-256/512)** | ❌ **El binding Dart no lo expone** (libsodium sí lo tiene desde 1.0.19, pero `package:sodium` 3.x solo liga `crypto_kdf_derive_from_key`). | `crypto_kdf` (BLAKE2b) con separación de dominio vía `context` + `subkeyId`. Ver §6. |
| Conversión Ed25519 → X25519 | ❌ no se usa | Se evita por completo generando pares independientes (§5). |
| Comparación en tiempo constante utilizable desde el dominio | API nativa disponible, pero el material secreto se maneja por bytes en el contrato | Pendiente de integración en P1.1+ |

> **Terminología precisa (obligatoria).** En Qbola hablamos de **KDF: libsodium
> `crypto_kdf` (BLAKE2b)**. **No** decimos "HKDF" ni "compatible con HKDF": no
> son lo mismo. `crypto_kdf` deriva subclaves de una clave maestra mediante
> `context` + `subkey_id`, que es exactamente su mecanismo de separación de
> dominios.

**Consecuencia contractual:** el contrato `CryptoProvider` cambió respecto a P0
(`deriveKey` con HKDF → `deriveSubKey` con `crypto_kdf`). Es un cambio
**forzado por la criptografía**, permitido explícitamente por la revisión de P0.

---

## 5. Decisión Ed25519 / X25519 — Opción B

**Recomendación: derivar ambos pares de una raíz (seed) mediante KDF con
separación de dominio (Opción B).**

```
rootSeed (32 bytes, CSPRNG)
   ├─ deriveSubKey(rootSeed, context='qbl-idn1', subKeyId=1) → seed Ed25519  → sign.seedKeyPair()
   └─ deriveSubKey(rootSeed, context='qbl-idn1', subKeyId=2) → escalar X25519 → scalarmult.base()
```

Cumple el orden de prioridades pedido:

1. **Seguridad:** los dos secretos están **criptográficamente separados**
   (derivados de una misma raíz mediante KDF con dominios distintos). **No** son
   "claves independientes" en el sentido de secretos generados por separado, y
   **no** hay conversión Ed25519→X25519 (prohibida).
2. **Compatibilidad:** usa solo primitivas presentes en el backend (`seedKeyPair`
   y `scalarmult.base`), ambas validadas en el PoC.
3. **Recuperación:** un único secreto raíz en el backup restaura toda la
   identidad.
4. **Simplicidad:** un solo material sensible a proteger y respaldar.
5. **Interoperabilidad futura:** el esquema de derivación queda documentado y es
   reproducible; un ratchet posterior reutiliza el par X25519.

La Opción A (dos pares CSPRNG independientes) es también correcta, pero obliga a
respaldar dos secretos y complica la recuperación, sin ventaja de seguridad.

(La implementación de la identidad corresponde a P1.1.)

---

## 6. Diseño de CryptoProvider

- Contrato en `lib/domain/contracts/crypto_provider.dart` (Dart puro).
- Implementación en `lib/infra/crypto/libsodium_crypto_provider.dart`.
- El dominio **no** conoce libsodium, FFI, punteros ni memoria nativa
  (verificado por `test/architecture/domain_purity_test.dart`).

```
Domain:  CryptoProvider   ← contrato
Infra:   LibsodiumCryptoProvider(SodiumSumo) : CryptoProvider
```

Grupos del contrato: aleatoriedad (CSPRNG), Ed25519, X25519, KDF con separación
de dominio, hash genérico (BLAKE2b), AEAD XChaCha20-Poly1305 y Argon2id.

**Separación de dominios (KDF).** Contextos de 8 bytes, uno por propósito:

| Contexto | Propósito |
|---|---|
| `qbl-idn1` | material de identidad |
| `qbl-msg1` | clave de mensaje |
| `qbl-bkp1` | clave de backup |
| `qbl-blb1` | clave de blobs |
| `qbl-tst1` | uso en tests |

Una clave derivada para un propósito nunca se reutiliza en otro; hay tests que lo
comprueban (distinto `context` y distinto `subKeyId` → distinta clave).

**El protocolo `Provisional E2EE Envelope v1` NO se implementa en P1.0.** El PoC
verifica que las primitivas permiten construirlo: X25519 → KDF → XChaCha20-Poly1305
(con AAD) → firma Ed25519. Propiedades y límites siguen siendo los de D4
(confidencialidad, integridad, autenticidad y anti-replay en dominio; **sin**
forward secrecy, **sin** post-compromise security, **sin** ratchet).

---

## 7. Golden vectors

En `test/vectors/golden_vectors.dart`, con mezcla de valores conocidos y de
regresión:

- **RFC 8032 Ed25519 TEST 1**: seed → clave pública y firma de mensaje vacío.
- **RFC 7748 X25519 §6.1**: claves públicas de Alice/Bob y secreto compartido.
- **BLAKE2b-256("abc")**: valor conocido e independiente.
- **Regresión** (generados por libsodium, regrabables con
  `dart run tool/generate_golden_vectors.dart`): Ed25519, X25519, KDF, AEAD y
  fingerprint.

Permiten detectar que una actualización de dependencia cambió un resultado, sin
depender de roundtrips `generate→encrypt→decrypt`.

---

## 8. Parámetros preliminares de Argon2id

Medición en **escritorio Windows** (procesador de desarrollo), tarea
`test/infra/crypto/argon2id_poc_test.dart`:

| Perfil | opsLimit | memLimit | Tiempo medido |
|---|---|---|---|
| interactive | 2 | 64 MiB | ~66–70 ms |
| moderate | 3 | 256 MiB | ~405–444 ms |
| sensitive | 4 | 1024 MiB | ~2.2–2.4 s |

**Interpretación (provisional):**
- `sensitive` (1 GiB) es excesivo para gama baja: riesgo de OOM y varios segundos.
- Candidato para **PIN local**: `interactive` (y `moderate` si el dispositivo lo
  tolera).
- Candidato para **backup / Recovery Secret**: `moderate`, subiendo a `sensitive`
  solo tras medir en dispositivo real.

**No se fijan parámetros definitivos** hasta medir en Android de gama baja,
Android moderno e iPhone (§11).

---

## 9. Resultados de tests

| Comando | Resultado |
|---|---|
| `flutter analyze` | **No issues found!** |
| `flutter test` | **98 tests, todos aprobados** |
| `dart test test/core test/domain test/architecture test/infra/loopback_transport_test.dart` | **60 tests aprobados** (núcleo sin Flutter) |

La suite de contrato (`test/infra/crypto/crypto_provider_contract.dart`) es
reutilizable: cualquier backend futuro debe pasarla sin cambios.

---

## 10. Riesgos

1. **`sodium_libs` discontinuado (deuda C4).** La combinación elegida funciona,
   pero es **temporal explícita**; su mantenimiento no está garantizado. Cierre
   según §C4 (subir Flutter a Dart ≥3.13 + MSVC o CI/dispositivo + verificación
   Android/iOS).
2. **Windows sin toolchain C.** `sodium 4.x` no compila sin MSVC; se depende del
   binario precompilado vendorizado. En CI (Linux) se descarga el binario
   equivalente.
3. **Sin HKDF en el binding.** Se sustituye por `crypto_kdf` (BLAKE2b). Es una
   primitiva equivalente para derivación de subclaves, pero implica que el
   material maestro del KDF debe ser de 32 bytes.
4. **Memoria sensible.** `SecureKey` protege en memoria nativa
   (`sodium_malloc`/`mlock`/`mprotect`/`memzero`), pero `extractBytes()` copia el
   secreto a memoria gestionada por Dart, que **no** puede zerificarse de forma
   garantizada. La copia a bytes es inevitable al cruzar el contrato → se debe
   minimizar su vida útil. No se promete memoria segura más allá de lo que la
   plataforma garantiza.
5. **Verificación en dispositivo pendiente.** Solo se validó Windows x64. Falta
   Android ARM64 e iOS ARM64 (aunque el binding y los binarios los soportan).
6. **Integridad del binario nativo.** El binario precompilado debe fijarse por
   versión; CI lo descarga de un release concreto. Convendría verificar su hash.

---

## 11. Decisiones que quedan abiertas

- **Versión de backend a largo plazo (C4)**: cerrar la migración a `sodium 4.x`
  según los criterios de salida de §C4, o mantener binarios precompilados con
  hash fijado documentando la excepción.
- **PoC Android real** (ARM64): build + primitivas + rendimiento.
- **PoC iOS real** (ARM64): build + primitivas.
- **Integridad/versionado de binarios nativos**: fijar hash del binario
  precompilado vendorizado y verificarlo en CI.
- **Registro de contextos KDF**: nombres definitivos y política para añadir
  contextos nuevos.
- **Longitud final del fingerprint**: 160 bits (20 bytes) propuestos; revisar con
  la UI de verificación.
- **Parámetros finales de Argon2id**: requieren medición en dispositivo real.
- **Alcance del backup**: qué se incluye (privacidad vs recuperabilidad).

---

## 12. Estado

**P1.0 COMPLETADO.** Condición **C4 RESUELTA**: se verificó `sodium 4.x` y se
documentó el bloqueo exacto; `3.4.6 + sodium_libs` queda como **solución temporal
explícita** con criterios de salida (§C4). Pendientes formales: PoC Android/iOS
reales, Argon2id móvil, integridad/versionado de binarios, contextos KDF
definitivos, fingerprint definitivo y alcance del backup.

No se ha iniciado P1.1. No se implementó identidad persistente, KeyStore, DMK,
SQLCipher, backup, QR, contactos, mensajes, envelope completo, UI de producto,
transporte ni sockets.

---

## Anexo — Evidencia de no-cripto-casera

- Todas las operaciones delegan en libsodium vía `SecuredKey`/APIs nativas.
- No existe implementación propia de: Ed25519, X25519, XChaCha20-Poly1305, HKDF,
  Argon2id, generadores aleatorios ni comparaciones criptográficas.
- Lo único "propio" es codificación Base32 Crockford (`lib/core/codec/base32.dart`),
  que es **codificación**, no criptografía.
