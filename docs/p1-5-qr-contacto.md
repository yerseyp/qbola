# P1.5 — QR de identidad + contacto, y marca (DISEÑO)

> Estado: **PROPUESTA — pendiente de ratificación (DTO-1..DTO-4).** No se ha escrito código.
> Construye sobre P1.3 (IdentityCard) y P1.4 (vault). **No** incluye transporte,
> mensajería, SQLCipher ni backup.

## 1. Alcance y no-alcance

**Incluye:**
- **Formato del QR** de la `IdentityCard` y su **codec** (texto ⇄ tarjeta).
- **Generación del QR** (render) a partir de la tarjeta.
- **Flujo de agregar contacto**: escanear/pegar → decodificar → verificar firma → mostrar **fingerprint** → confirmar (verificación fuera de banda) → `Contact` aceptado.
- **Marca**: logo como asset, **icono** y **splash**, y pantallas mínimas de **onboarding**/identidad.

**No incluye:**
- Transporte/intercambio P2P real (LAN/BLE/Internet).
- Mensajería.
- SQLCipher / BD.
- Backup.
- Publicar en tiendas.

## 2. Formato del QR (DTO-1)

```
QR := "qbola:card:" || CrockfordBase32(IdentityCard.binario)
```

- **Crockford Base32** de los bytes de la tarjeta (ya definidos en P1.3): todo el
  contenido (incluido el alias) cae en el **alfabeto alfanumérico de QR** → modo
  alfanumérico (más denso y legible).
- **No** se añade checksum propio: un carácter mal leído produce una tarjeta cuya
  `selfSignature` **no verifica** → detectado. El prefijo `qbola:card:` fija el tipo
  (futuro: `qbola:contact:`, `qbola:msg:`…).
- Tamaño típico: ~133–200 B de tarjeta → ~215–320 caracteres → QR escaneable.
- Alternativa `qbola://card/<base64>`: descartada por modo byte menos eficiente.

## 3. Generación y escaneo (DTO-2)

| Pieza | Propuesta |
|---|---|
| Códec del payload | **puro Dart**, en `lib/domain/contact/` (testeable en host) |
| Render del QR | `qr_flutter` (o `qr` + painter mínimo) — solo UI |
| **Escaneo por cámara** | `mobile_scanner` (plugin de plataforma) — **DTO-2** |
| **Entrada por código pegado** | siempre disponible y **testeable** (el spec ya admite "QR o código") |

## 4. Flujo de contacto

```
Tarjeta A  → QR/código → B lo recibe
  → decode (formato + Crockford)
  → verify(selfSignature)                // integridad
  → derivar id + fingerprint             // de la clave Ed25519
  → B confirma el fingerprint con A fuera de banda   // autenticidad
  → Contact(status: accepted, source: qr, verifiedAt)
```

- La verificación **criptográfica** (firma) no basta: la **autenticidad** exige
  comparar el **fingerprint** fuera de banda (spec §7 y §18 de P1.1).
- Cambio de identidad futuro: si el `id` ya existe con **otra** clave → `TrustEvent`.

## 5. Persistencia de contactos (DTO-3)

`ContactRepository` existe como puerto. Opciones:
- **A —** Implementación **en memoria** en P1.5 (flujo real y testeable); la
  persistencia llega con la fase de BD (SQLCipher). Sin duplicar almacenamiento.
- **B —** Persistir ya en un contenedor cifrado propio (patrón P1.4). Duplica el
  mecanismo de almacenamiento antes de la BD.

## 6. Marca: logo, icono, splash y onboarding (DTO-4)

- **Asset:** copiar `qbola-logo.webp` → `assets/branding/qbola-logo.webp` y declararlo
  en `pubspec.yaml`. Flutter renderiza `.webp` nativamente (onboarding/splash en app).
- **Icono nativo:** Android/iOS necesitan **PNG** (mipmaps/AppIcon). El `.webp` debe
  **convertirse**: vía `package:image` (dev-dep) o aportando PNGs.
- **Splash:** `flutter_native_splash` (dev-dep) o implementación manual mínima.
- **Onboarding:** pantallas mínimas (bienvenida + identidad + agregar contacto) con la
  cabecera del logo. La UI solo consume los servicios ya existentes.
- **Advertencia:** no puedo *ver* la imagen (binaria >64 KB); la integro tal cual.
  Debo saber si tiene **transparencia** y **proporción** aptas para icono (cuadrado).

## 7. Tests previstos

- **Códec QR**: encode/decode round-trip; prefijo/versión; longitud y caracteres inválidos;
  truncamiento; tarjeta con firma inválida → rechazo.
- **Flujo de contacto** (repositorio falso): alta aceptada, verificación por fingerprint,
  detección de identidad ya existente con otra clave.
- **UI**: smoke test de que el onboarding arranca.

## 8. DTO a ratificar

- **DTO-1** — Formato del QR: `qbola:card:<Crockford>` (recomendado) vs `qbola://…/base64`.
- **DTO-2** — Escaneo por cámara: incluir `mobile_scanner` ahora **vs** solo códec + generación + código pegado (cámara en fase de plataforma).
- **DTO-3** — Contactos: en memoria ahora (recomendado) **vs** contenedor cifrado propio ya.
- **DTO-4** — Icono/splash: autorizar dev-deps (`image`, `flutter_launcher_icons`, `flutter_native_splash`) **vs** tú aportas los PNGs y evitamos dependencias.

## 9. Riesgos

- El **escaneo por cámara** no es testeable en host (depende de dispositivo).
- La **conversión de icono** desde `.webp` puede requerir tooling; no puedo validar el
  resultado visualmente.
- La disciplina "UI fina" del roadmap se relaja aquí por decisión explícita del usuario.

## 10. Resoluciones ratificadas (congelado)

| DTO | Resolución |
|---|---|
| DTO-1 | QR = `qbola:card:` + **Crockford Base32** de los bytes de la `IdentityCard` |
| DTO-2 | **Incluir cámara ya** (`mobile_scanner`), además del códec y la entrada por código |
| DTO-3 | **Contenedor cifrado propio para contactos** (doble envoltura DMK+PIN, patrón P1.4) |
| DTO-4 | Autorizadas dev-deps (`image`, `flutter_launcher_icons`, `flutter_native_splash`); el agente genera los derivados |

### Contenedor de contactos (formato congelado)

Mismo esquema que el vault de identidad (cabecera autenticada de 80 B, doble
envoltura DMK+PIN), fichero `contacts.vault`, con registro = lista de contactos:

```
ContactsRecord := version(1) || count(4) || count × Entry
Entry := idLen(1)||id || aliasLen(1)||alias || signingPub(32) || exchangePub(32)
         || status(1) || source(1) || addedAtMs(8) || verifiedAtMs(8; 0 = null)
```

El `fingerprint` se **deriva** de `signingPub` (no se almacena).

### Staging de P1.5

- **P1.5a — núcleo lógico (testeable en host):** códec del QR, alta/verificación de
  contacto, contenedor cifrado de contactos.
- **P1.5b — marca/UI:** asset del logo, icono, splash y onboarding mínimo.
- **P1.5c — plataforma:** integración de `mobile_scanner` (cámara) y permisos.

> La sub-fase de cámara **no es testeable en host**: se valida en dispositivo.

## 11. Resoluciones de P1.5a (congelado)

Ambigüedades reportadas antes de implementar y ratificadas:

| DTO | Resolución |
|---|---|
| DTO-5 | Clave del contenedor de contactos: `crypto_kdf(DMK, "qbl-lcl1", subKeyId=2)` (identidad usa 1) |
| DTO-6 | Tablas wire con 0 reservado: status `1 unknown, 2 pending, 3 accepted, 4 blocked`; source `1 qr, 2 code, 3 direct`; resto → `InvalidContact` |
| DTO-7 | `contacts.vault.delete()` borra **solo** el fichero de contactos (no la DMK) |
| DTO-8 | Nuevo puerto `ContactsVault` (`exists` / `save(contacts, pin)` / `load(pin)` / `delete`), análogo a `IdentityVault` |

Notas de implementación congeladas:
- Mismo esquema de contenedor que P1.4 (magic `QBLV`, cabecera autenticada de 80 B, doble envoltura DMK+PIN).
- `save` **requiere** que exista la DMK (la crea el vault de identidad); si falta → `StorageFailure`.
- Un byte `status`/`source` fuera de tabla dentro de un registro descifrado → `IntegrityFailure` (corrupción).
- Unificación futura (no ahora): extraer el contenedor compartido entre identidad y contactos.

## 12. P1.5b — Branding + onboarding (congelado)

| DTO | Resolución |
|---|---|
| DTO-9 | Onboarding **funcional**: bienvenida → alias + PIN → crea identidad y la guarda → pantalla de identidad (ID, fingerprint) |
| DTO-10 | **Incluir render del QR** (`qr_flutter`); la lectura por cámara sigue en P1.5c |
| DTO-11 | Fondo **negro** para icono y splash |
| DTO-12 | Directorio de datos: **`path_provider`** (dependencia prod oficial) → `getApplicationDocumentsDirectory()`. Los vaults de identidad/contactos viven ahí. |
| DTO-13 | DMK entre reinicios: **fallo explícito**. Si hay vault pero no DMK (reinicio sin KeyStore hardware), el onboarding muestra un error y ofrece crear identidad de nuevo. **No** se añade KeyStore de software persistente; sigue pendiente el PoC de KeyStore hardware (P1.4). |

Imagen inspeccionada: `qbola-logo.webp` es **1600×1600**, VP8X **con canal alfa** → apta para icono/splash.

Pipeline de marca:
- **Asset:** `assets/branding/qbola-logo.webp` + PNG derivado (1024²) vía `package:image`.
- **Icono:** Android adaptativo (foreground = logo, fondo **negro**) + AppIcon iOS, con `flutter_launcher_icons`.
- **Splash:** fondo **negro**, logo centrado, con `flutter_native_splash`.
- **Deps:** `qr_flutter` (prod); `image`, `flutter_launcher_icons`, `flutter_native_splash` (dev). *(Autorizadas en DTO-4.)*

UI de onboarding (mínima, consume los servicios ya existentes):
1. **Bienvenida:** logo + “Crear identidad”.
2. **Crear identidad:** alias + PIN → `IdentityFactory.generate` → `IdentityVault.save`.
3. **Identidad:** ID, fingerprint y **QR** (render del código `qbola:card:`).
4. **Añadir contacto:** pegar/escanear código → `QrPayloadCodec.decode` → `ContactRegistrar` → `ContactsVault.save`.

Notas:
- Se introduce un **estado de aplicación mínimo** (controlador) para conectar UI ↔ servicios.
- **No** se incluye `mobile_scanner` ni permisos de cámara (P1.5c).
- Tras regenerar la config nativa, `flutter run` debe **reiniciarse**.

## 13. P1.5c — Cámara QR (congelado)

| DTO | Resolución |
|---|---|
| DTO-14 | Dependencia **`mobile_scanner`** (prod). No se añade ninguna otra dependencia de cámara. |
| DTO-15 | Permisos: `android.permission.CAMERA` en `android/app/src/main/AndroidManifest.xml`; `NSCameraUsageDescription` en `ios/Runner/Info.plist`. |
| DTO-16 | La cámara vive en una **pantalla dedicada** (`ScanQrScreen`) que **solo devuelve el texto crudo** escaneado; la verificación y confirmación existentes no cambian. |
| DTO-17 | Se **mantiene la entrada manual** (pegar el código) como alternativa a la cámara. |

Alcance estricto (no reabrir P1.5a):
- **No** se modifica `CryptoProvider`, `QrPayloadCodec`, `IdentityCardCodec`, `ContactRegistrar`, `ContactsVault` ni el modelo de contacto.
- La cámara **solo** aporta el texto `qbola:card:...`; se reutiliza `previewContact` → `acceptContact` tal cual.
- La nueva superficie de riesgo queda aislada en: cámara + permisos + UX de escaneo.
- **No testeable en host**: se valida en dispositivo (permiso de cámara + lectura real de un QR).

Flujo: Añadir contacto → “Escanear con cámara” → `ScanQrScreen` → detecta `qbola:card:...` → devuelve el texto → preview existente → confirmar → `ContactsVault`.
