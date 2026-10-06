# P1.6 — PoC de KeyStore respaldado por hardware (DISEÑO CONGELADO)

> Estado: **DISEÑO CONGELADO (K1..K10) — pendiente de autorización de
> implementación.** No se ha escrito código.
> Construye sobre P1.4 (DMK + contenedor de doble envoltura) y cierra la
> condición **C3 / D9** (KeyStore REQUIERE PoC) y la limitación **DTO-13**.
> **No** incluye mensajería, transporte, SQLCipher ni backup.

## 1. Objetivo y no-alcance

**Objetivo único:** sustituir `InMemoryKeyStore` por un `KeyStore` cuyo material
lo proteja el almacén de claves **respaldado por hardware** del sistema, de modo
que la **DMK sobreviva entre reinicios** de la app sin quedar en claro en disco.

**Incluye:**
- Canal de plataforma propio (Kotlin `AndroidKeyStore` + Swift `Keychain`),
  expuesto mediante el puerto `PlatformBridge` ya definido en P0.
- Detección honesta de respaldo hardware (`isHardwareBackedAvailable`).
- Cableado de los vaults existentes (identidad y contactos) **sin cambiar los
  vaults**.

**No incluye:** backup/export del RootSeed · biometría de usuario · StrongBox
forzado · attestation · migración de datos · mensajería · transporte · SQLCipher.

## 2. Contratos (sin cambios)

Puertos existentes que se implementan/usan; **no se modifican**:
[`KeyStore`](../lib/domain/contracts/key_store.dart) y
[`PlatformBridge`](../lib/domain/contracts/platform_bridge.dart).

```dart
abstract class KeyStore {                       // puerto que usa el cableado
  Future<bool> isHardwareBackedAvailable();
  Future<void> storeMasterKey(Uint8List masterKey);
  Future<Uint8List?> loadMasterKey();
  Future<void> deleteMasterKey();
}

abstract class PlatformBridge {                 // puerto nativo (P0)
  Future<bool> isHardwareBackedStorageAvailable();
  Future<String> wrapKey({required Uint8List key, required String alias});
  Future<Uint8List?> unwrapKey({required String handle});
  Future<void> deleteKey({required String handle});
}
```

`IdentityVault` y `ContactsVault` no cambian. El único cambio de cableado es en
`AppServices.bootstrap()`.

## 3. Decisiones ratificadas (congelado)

| DTO | Resolución |
|---|---|
| **K1** | Mecanismo: **canal de plataforma propio** (Kotlin `AndroidKeyStore` + Swift `Keychain`). **No** se añade `flutter_secure_storage`. |
| **K2** | Ubicación: canal en `lib/infra/platform/`; `KeyStore` resultante en `lib/infra/storage/`. `InMemoryKeyStore` se conserva **solo para tests/escritorio**. |
| **K3** | Requisito: si no hay respaldo hardware, `store/load` **fallan con error explícito** (sin fallback silencioso a software). |
| **K4** | Validación en **dispositivo Android real**; emulador ≠ evidencia hardware. iOS se implementa pero **no** se certifica hasta tener dispositivo. |
| **K5** | `deleteMasterKey()` verificable (`loadMasterKey() == null`). |
| **K6** | **Sin UI nueva**; verificación por `integration_test` en dispositivo. |
| **K7** | Se implementa el puerto **`PlatformBridge`** en un único canal nativo, y `KeyStore` se monta **encima** (sin canal paralelo). El `alias` actúa como **handle estable**. |
| **K8** | Android: **clave AES-256-GCM no exportable** en el Keystore (alias `qbola.dmk`) que **envuelve** la DMK; el ciphertext `iv‖ct` se guarda en almacenamiento privado de la app. Descifrar exige el TEE. |
| **K9** | iOS: Keychain `kSecClassGenericPassword`, accesibilidad `AfterFirstUnlockThisDeviceOnly`. Custodia vía **Secure Enclave** = mejora futura (no en este PoC). |
| **K10** | `isHardwareBackedAvailable()` = `true` si el Keystore produce claves en **TEE**. Detección: sonda con una clave **EC P-256 efímera** (el proveedor `AndroidKeyStore` no expone `KeyFactory` para AES en todas las plataformas — hallazgo del PoC) y lectura de `KeyInfo.isInsideSecureHardware()`; si no es concluyente → `false`. StrongBox se registra aparte, no se exige. |
| **K11** | Override de desarrollo: `--dart-define=QBOLA_ALLOW_SOFTWARE_KEYSTORE=true` permite operar **sin TEE solo en debug** (p. ej. emulador). En release se ignora siempre. Permite validar el flujo en el emulador sin debilitar producción. |

## 4. Diseño técnico del canal

```
Canal: com.qbola/platform  (MethodChannel)
Métodos (1:1 con PlatformBridge):
  isHardwareBackedStorageAvailable()          -> Bool
  wrapKey(key: Uint8List, alias: String)      -> handle == alias
  unwrapKey(handle: String)                   -> Uint8List?  (null si no existe)
  deleteKey(handle: String)                   -> void
Errores: PlatformException(code):
  KEYSTORE_UNAVAILABLE  hardware ausente/no usable (K3)
  KEYSTORE_ERROR        fallo de la operación
```

**Android (Kotlin):**
1. `KeyGenerator` AES/GCM/NoPadding, `AndroidKeyStore`, alias `qbola.dmk`,
   `setUserAuthenticationRequired(false)`, `setRandomizedEncryptionRequired(true)`.
2. `wrapKey`: cifra la DMK con esa clave (IV aleatorio), guarda `iv‖ct` en
   `SharedPreferences` privadas; devuelve el alias como handle.
3. `unwrapKey`: descifra `iv‖ct`; si no hay material → `null`.
4. `deleteKey`: borra `iv‖ct` y `KeyStore.deleteEntry("qbola.dmk")`.
5. `isHardwareBackedStorageAvailable`: sonda con clave **EC efímera** (ver K10).

**iOS (Swift):**
1. `SecItemAdd`/`SecItemCopyMatching`/`SecItemDelete`,
   `kSecClassGenericPassword`, `kSecAttrService = "com.qbola.dmk"`,
   `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`.
2. `isHardwareBackedStorageAvailable`: `true` (Keychain disponible); Secure
   Enclave expuesto como mejora futura (K9).

**Dart (infra):**
- `MethodChannelPlatformBridge implements PlatformBridge` (`lib/infra/platform/`).
- `PlatformBridgeKeyStore implements KeyStore` (`lib/infra/storage/`), que delega
  en el bridge; mapea `PlatformException` a `KeyStoreUnavailable`/`StorageFailure`.

## 5. Cableado

- `AppServices.bootstrap()`: sustituir `InMemoryKeyStore()` por
  `PlatformBridgeKeyStore(...)`.
- **Desktop/tests**: siguen con `InMemoryKeyStore` (los 152 tests no se tocan).

## 6. Modelo de amenaza (honesto)

- **Protege:** extracción de la DMK desde el almacenamiento en reposo (Keystore la
  envuelve con una clave no exportable del TEE / Keychain la custodia).
- **NO protege:** dispositivo rooteado/jailbreak con ataque activo, malware con
  los mismos privilegios, memoria del proceso en ejecución.
- **Se pierde:** al desinstalar/borrar datos desaparece la clave del Keystore →
  DMK perdida → vaults ilegibles (esperado; recuperación = **backup cifrado del
  RootSeed**, fase futura).
- El emulador **no** ofrece TEE real: sirve para el flujo, nunca como evidencia.

## 7. Criterios de aceptación del PoC

En **dispositivo Android real** (`flutter test integration_test/... -d <device>`):

1. `isHardwareBackedAvailable()` documentado y reproducible (se registra qué
   reporta el dispositivo, incluido StrongBox).
2. `storeMasterKey(D)` → `loadMasterKey() == D`.
3. **Persistencia entre procesos**: dos invocaciones separadas del test (sin
   reinstalar); la segunda carga la DMK guardada por la primera.
4. `deleteMasterKey()` → `loadMasterKey() == null`.
5. **Extremo a extremo con los vaults**: crear identidad → cerrar app → reabrir →
   **desbloquear con PIN y recuperar identidad y contactos** (convierte en real el
   punto 12 de P1.5b y elimina DTO-13).
6. La suite de host sigue verde (152/152).

## 8. Riesgos abiertos

- **iOS** no validable en este entorno → implementado, **no certificado**.
- **`isInsideSecureHardware()`** deprecado en API 31+ (sigue operativo); puede
  requerir alternativa si el dispositivo no lo reporta.
- **Emulador**: flujo OK; "hardware-backed" no demostrable.
- `Argon2id`/DMK y el formato del contenedor: **sin cambios**.

## 9. Entregables previstos

- Canal nativo: Kotlin (Android) + Swift (iOS).
- `lib/infra/platform/method_channel_platform_bridge.dart`
- `lib/infra/storage/platform_bridge_key_store.dart`
- Cableado en `AppServices.bootstrap()`.
- `integration_test/keystore_hardware_poc_test.dart`.
- Nota de resultados por dispositivo.

## 10. Después de este PoC

Con la DMK persistida de verdad se retoma el orden del roadmap
(**P2 Almacenamiento/LocalStore → P3 Mensajería sobre `Envelope v1` → P4 Transporte**).

## 11. Resultados del PoC

### Emulador Android (Android 17 / API 37) — **no** cuenta como evidencia hardware

| Comprobación | Resultado |
|---|---|
| Canal `com.qbola/platform` operativo | ✅ |
| `store/load/delete` (roundtrip, secreto exacto) | ✅ |
| `delete → null` | ✅ |
| `isHardwareBackedStorageAvailable()` | ✅ devuelve `false` (sonda EC), **sin excepción** |
| Política K3 (sin hardware → `KeyStoreUnavailable`) | ✅ coherente |
| E2E con override K11 (debug) | ✅ crear identidad → contacto → **matar proceso** → reabrir → PIN → identidad **y** contacto recuperados |
| `flutter analyze` / `flutter test` | ✅ limpio · 165/165 |

> Hallazgo de plataforma: el proveedor `AndroidKeyStore` **no expone `KeyFactory`
> para AES** en esta plataforma → la detección TEE usa una **sonda EC efímera**
> (DTO-K10, revisado).

### Pendiente de **dispositivo Android físico**

- `isHardwareBackedStorageAvailable() == true` (TEE real) — se registra el valor
  y si hay StrongBox.
- Persistencia entre dos invocaciones del test
  (`--dart-define=KEYSTORE_PHASE=store` y luego `=verify`).
- E2E **sin** el override K11.

### iOS

Implementado (Keychain), **no certificado** (sin dispositivo).
