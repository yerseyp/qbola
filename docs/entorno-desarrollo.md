# Entorno de desarrollo — qué instalar para seguir con Qbolá

> **Para qué sirve este documento:** reinstalar Windows (o montar un equipo nuevo)
> sin perder el proyecto ni la capacidad de compilar, testear y publicar Qbolá.
>
> **Proyecto:** `D:\qbola` (copia completa del proyecto original en
> `C:\Users\yerse\Desktop\Qbola`).
>
> **Fecha:** 2026-10-15 · versión de la app al escribirlo: **1.0.5+7001**
> (ver `pubspec.yaml` y `CHANGELOG.md`).
>
> **Contexto de trabajo (en qué punto va el proyecto):**
> [contexto-proyecto.md](file:///D:/qbola/docs/contexto-proyecto.md).

---

## 1. Resumen: qué hace falta

| # | Programa | Para qué lo usa Qbolá | ¿Obligatorio? |
|---|---|---|---|
| 1 | **Git for Windows** | Control de versiones; `landing/release.ps1` hace commit y push | Sí |
| 2 | **Flutter SDK** (stable) | Compilar, testear y ejecutar la app | Sí |
| 3 | **Android SDK** (platform-tools, Platform, Build-Tools, NDK) | Compilar el APK y hablar con el teléfono por `adb` | Sí |
| 4 | **JDK 17** | Gradle/AGP del proyecto exigen Java 17 | Sí |
| 5 | **Android Studio** | Instalar/gestionar el SDK, emulador, `logcat`, JDK integrado | Muy recomendado |
| 6 | **Node.js LTS** | Scripts `tool/*.mjs`, Supabase CLI vía `npm` | Sí (para el tooling) |
| 7 | **Trae IDE** | El IDE donde se desarrolla | Sí |
| 8 | **GitHub CLI (`gh`)** | `landing/release.ps1` publica el APK en GitHub Releases | Sí, si vas a publicar |
| 9 | **Supabase CLI** | Migraciones y Edge Functions | Opcional (hay ruta por Dashboard) |
| 10 | **Windows PowerShell 5.1** | `landing/release.ps1`, `tool/measure-data.ps1` | Ya viene con Windows |

### Lo que **NO** hace falta

- **Visual Studio / MSVC**: la ruta de criptografía elegida es
  `sodium 3.4.6` + `sodium_libs` (binarios **precompilados**), precisamente para
  no depender de MSVC en Windows. Ver
  `docs/p1-0-auditoria-cripto.md` §C4 (decisión **temporary/explicit**, no
  definitiva).
- **macOS/Xcode** para Android y para todos los tests. Solo hacen falta si algún
  día se compila la app de **iOS** (requiere un Mac; no se puede en Windows).

---

## 2. Versiones que el proyecto espera

Estas salen del propio repositorio (no son recomendaciones sueltas):

| Pieza | Valor | Dónde está definido |
|---|---|---|
| Flutter / Dart | **Dart `^3.12.0`** (Flutter stable 3.44) | `pubspec.yaml` → `environment.sdk` |
| Revisión de Flutter usada | `559ffa3f75e7402d65a8def9c28389a9b2e6fe42` | `.metadata` |
| Java | **17** | `android/app/build.gradle.kts` (`sourceCompatibility`/`jvmTarget`) |
| Gradle | **9.1.0** | `android/gradle/wrapper/gradle-wrapper.properties` |
| Android Gradle Plugin | **9.0.1** | `android/settings.gradle.kts` |
| Kotlin | **2.3.20** | `android/settings.gradle.kts` |
| compileSdk / NDK | los que fije Flutter (`flutter.compileSdkVersion`, `flutter.ndkVersion`) | `android/app/build.gradle.kts` |
| SQLite/SQLCipher | binario precompilado vía `hooks` (`source: sqlcipher`) | `pubspec.yaml` (final) |

> **Importante:** `drift 2.33.0` / `drift_dev 2.33.0` están **pinneados** porque
> las versiones superiores exigen `analyzer >= 13`, que no resuelve con los pines
> de `flutter_test`. Si subes el SDK de Dart más allá de 3.12, lo más probable es
> que el `pub get` se rompa. Mantener Dart 3.12.

---

## 3. Instalación, en orden

### 3.1 Git for Windows
- Descarga: <https://git-scm.com/download/win>
- Instalación por defecto. Comprueba: `git --version`.
- Restaurar identidad y credenciales (ver §6): `~\.gitconfig` y, si usas HTTPS
  con token, el Credential Manager de Windows.

### 3.2 Flutter SDK
- Descarga: <https://docs.flutter.dev/get-started/install/windows>
- **Dejar el SDK en la misma ruta que antes si puedes: `C:\dev\flutter`**
  (evita tocar `android/local.properties` y `PATH`; igualmente Flutter regenera
  `local.properties` solo).
- Añadir `C:\dev\flutter\bin` al `PATH`.
- Comprueba:
  ```powershell
  flutter --version   # Dart debe ser 3.12.x
  ```
- Flutter stable actual seguramente sea **más nuevo** que 3.44. Si `flutter pub get`
  falla por el SDK de Dart, instala la revisión fijada:
  ```powershell
  cd C:\dev\flutter
  git fetch --all --tags
  git checkout 559ffa3f75e7402d65a8def9c28389a9b2e6fe42
  flutter --version
  ```

### 3.3 Android Studio + Android SDK
1. Descarga: <https://developer.android.com/studio>
2. Durante el asistente, deja que instale **Android SDK** en
   `%LOCALAPPDATA%\Android\Sdk` (es la ruta que espera
   `tool/measure-data.ps1`).
3. En **SDK Manager** instala:
   - **SDK Platform** (la que pida `flutter doctor`; al escribir esto, 36),
   - **Android SDK Build-Tools**,
   - **Android SDK Platform-Tools** (incluye `adb`),
   - **NDK (Side by side)** + **CMake** si `flutter doctor` los reclama por
     `flutter_webrtc` u otro plugin nativo.
4. Acepta licencias y enlaza el SDK:
   ```powershell
   flutter config --android-sdk "$env:LOCALAPPDATA\Android\Sdk"
   flutter doctor --android-licenses
   ```

### 3.4 JDK 17
- Android Studio ya trae un **JetBrains Runtime 21**; Gradle del proyecto exige
  **source/target 17**, que un JDK 21 compila sin problema.
- Si `flutter doctor` dice *"Unable to locate Java"* o *"Could not determine java
  version"* (fallo que **ya ocurrió** en este equipo, ver
  `docs/p1-0-auditoria-cripto.md` §C4), instala **Eclipse Temurin JDK 17**
  (<https://adoptium.net/temurin/releases/?version=17>) y define:
  ```powershell
  setx JAVA_HOME "C:\Program Files\Eclipse Adoptium\jdk-17.x.x"
  ```

### 3.5 Node.js
- Descarga (LTS): <https://nodejs.org>
- Se usa para `tool/relay_t4_smoke_test.mjs`, `tool/relay_realtime_probe.mjs`,
  `tool/relay_realtime_watch.mjs` (dependencias en `package.json`:
  `@supabase/supabase-js`, `tweetnacl`).
- Tras copiar el proyecto: `npm install` en `D:\qbola` (o `npm ci`).
  `node_modules/` ya viene en la copia, así que puede no ser necesario.

### 3.6 Trae IDE
- Instalar y abrir **`D:\qbola`** como carpeta de trabajo.

### 3.7 GitHub CLI (para publicar)
- Descarga: <https://cli.github.com/>
- Tras instalar: `gh auth login`.
- Requisitos de `landing/release.ps1`: remoto `origin` en GitHub
  (`https://github.com/yerseyp/qbola.git`) + `gh` autenticado.

### 3.8 Supabase CLI (opcional)
- Vía npm: `npm install -g supabase` (o Scoop).
- Proyecto enlazado (ref): **`fuwxnprnfwhwkewbffov`** (ver
  `supabase/.temp/linked-project.json` y `docs/p2-2-paso3-supabase.md` §B).
  ```powershell
  supabase login
  supabase link --project-ref fuwxnprnfwhwkewbffov
  supabase functions deploy relay-push
  ```
- **No es imprescindible**: el Dashboard web permite desplegar las Edge
  Functions y cargar secretos a mano (`docs/p2-2-paso3-supabase.md` §B-alt).

---

## 4. Verificar que todo quedó bien

```powershell
git --version
flutter --version          # Dart 3.12.x
flutter doctor -v          # Android toolchain ✓, sin errores
java -version              # 17
node --version
adb version                # %LOCALAPPDATA%\Android\Sdk\platform-tools\adb.exe
gh auth status             # solo si vas a publicar
```

---

## 5. Primeros pasos dentro del proyecto (ya copiado)

> La copia trae `build/` y `.dart_tool/` del equipo viejo: contienen **rutas
> absolutas** que ya no sirven. Se regeneran solos.

```powershell
cd D:\qbola

# 1. Dependencias (regenera .dart_tool/package_config.json y android/local.properties)
flutter pub get

# 2. Codegen de la base de datos drift (qbola_database.g.dart)
dart run build_runner build --delete-conflicting-outputs

# 3. Análisis estático (debe quedar limpio)
flutter analyze
```

Si algo se comporta raro por los restos de la copia:

```powershell
flutter clean ; flutter pub get
```

### Tests

```powershell
# Núcleo en Dart puro (sin Flutter ni emulador)
dart test test/core test/domain test/architecture `
         test/infra/loopback_transport_test.dart `
         test/infra/storage/settings_store_test.dart `
         test/infra/storage/data_usage_test.dart

# Cripto y UI (Flutter, sin emulador)
flutter test test/infra/crypto test/ui

# Suite completa (982 tests en verde al 2026-10-11)
flutter test
```

> **libsodium en Windows:** lo aporta `sodium_libs` (DLL precompilada), así que
> los tests no deberían necesitar nada. Si un test no encuentra la librería,
> apunta la ruta explícitamente con `QBOLA_LIBSODIUM_PATH` (es lo que hace el CI
> para Linux, ver `.github/workflows/ci.yml`).

### Ejecutar en el teléfono / emulador

```powershell
flutter devices
flutter run                                  # debug
flutter build apk --release                  # APK release
flutter build apk --release --split-per-abi  # por ABI (arm64 = versionCode+2000)
```

> **Firma:** hoy el APK release se firma con la **clave de debug**
> (`android/app/build.gradle.kts`: `signingConfig = signingConfigs.getByName("debug")`).
> Por eso el `debug.keystore` del perfil de usuario es **crítico** → ver §6.

### Medir consumo de datos real (opcional)

```powershell
.\tool\measure-data.ps1 -Serial emulator-5554 -Mark   # línea base
.\tool\measure-data.ps1 -Serial emulator-5554          # consumo de la prueba
```

### Publicar la landing + APK

```powershell
.\landing\release.ps1              # compila, sube a GitHub Releases y hace push
.\landing\release.ps1 -SkipBuild   # reutiliza el APK ya compilado
```
Netlify publica `landing/` automáticamente al hacer push (ver `netlify.toml`).

---

## 6. Copias fuera del proyecto (¡se pierden en la reinstalación!)

Estos archivos **no están en el repositorio** (están en el perfil de usuario) y
algunos son irrecuperables o muy incómodos de rehacer. Se copiaron a
**`D:\qbola-entorno\`** (fuera del repo, para no ensuciarlo):

| Qué | Ruta original | Por qué importa |
|---|---|---|
| **`debug.keystore`** | `C:\Users\yerse\.android\debug.keystore` | **Crítico.** El APK release se firma con la clave de *debug*. Si cambia, Android **rechaza instalar la actualización** encima de la app ya instalada en los teléfonos. |
| Config de GitHub CLI | `C:\Users\yerse\AppData\Roaming\GitHub CLI` | `hosts.yml` guarda el token OAuth → evita repetir `gh auth login`. **Contiene credenciales.** |
| Config de Supabase CLI | `C:\Users\yerse\.supabase` | Solo tiene `telemetry.json`: el CLI **no** guarda ahí el token, así que **habrá que repetir `supabase login`**. Se copió igual por completitud. |
| `~\.gitconfig` | `C:\Users\yerse\.gitconfig` | Nombre/correo de los commits. |
| **Memoria de Trae** | `C:\Users\yerse\.trae\memory` | El contexto de **todos** tus proyectos (Pronet, QuantTrade, superagro, apppizzas…). Sin esto el IDE arranca sin historial: Trae indexa la memoria **por ruta**, así que debe devolverse en la misma ruta del perfil. |
| Plugins, skills y ajustes de Trae | `C:\Users\yerse\.trae\{plugins,skills,mcps,permission,argv.json,plugin-config.json,skill-config.json,installed-plugins.json,trae-jwt-token}` | Plugins/skills instalados y configuración del IDE. |
| Claves de depuración USB | `C:\Users\yerse\.android\adbkey` y `adbkey.pub` | Autorización de tu teléfono por USB; sin ellas hay que reautorizar el dispositivo. |
| Secretos locales del repo | `qbola-b9137-firebase-adminsdk-*.json` y `android/app/google-services.json` | Ya viajan **dentro** de la copia del proyecto (están en `.gitignore`, no van a GitHub). Sin ellos el push (FCM) queda inactivo hasta descargarlos de nuevo de Firebase. |

**No hace falta copiar** (se reinstala o se regenera solo): Flutter SDK,
Android SDK, `%LOCALAPPDATA%\Pub\Cache`, `build/`, `.dart_tool/`, `node_modules/`.

> **Otros proyectos que estaban dentro de `D:\qbola`** al hacer esta copia
> (`QuantTrade`, `prueba sendfacil 1.1`, `test1`, `pronet 0.2.1`, un PDF de pago y
> `qbola-emu.log`) se movieron a **`D:\otros-proyectos\`**, junto con 7 notas
> antiguas de Qbolá que estaban en `docs/` (a `D:\otros-proyectos\notas-antiguas-qbola\`).
> Así `D:\qbola` contiene únicamente el proyecto de Qbolá.

**Memoria del IDE:** Trae guarda su memoria **por ruta de proyecto**; al abrir
`D:\qbola` no hereda la memoria ligada a `C:\Users\yerse\Desktop\Qbola`. Por eso
el contexto del proyecto vive **dentro del repositorio**, en
[contexto-proyecto.md](file:///D:/qbola/docs/contexto-proyecto.md).

---

## 7. Checklist rápido post-reinstalación

> **Antes de formatear:** si formateas también `D:`, se pierde **todo** lo de §6 y
> el propio proyecto. GitHub solo tiene el código versionado (sin los secretos de
> Firebase, sin el APK, sin `build/`). **Copia `D:\qbola` y `D:\qbola-entorno` a un
> disco externo o a la nube** antes de empezar.

- [ ] **Copiar `D:\qbola` y `D:\qbola-entorno` a un disco externo/nube** ← lo primero
- [ ] Git, Flutter, Android SDK, JDK 17, Node, Trae, `gh` instalados
- [ ] `flutter doctor -v` sin errores de toolchain Android
- [ ] `D:\qbola-entorno\debug.keystore` devuelto a `C:\Users\yerse\.android\debug.keystore`
- [ ] `D:\qbola-entorno\android-keys\adbkey` y `adbkey.pub` devueltos a `C:\Users\yerse\.android\`
- [ ] `D:\qbola-entorno\GitHub CLI` devuelto a `C:\Users\yerse\AppData\Roaming\GitHub CLI`
- [ ] `D:\qbola-entorno\gitconfig` devuelto a `C:\Users\yerse\.gitconfig`
- [ ] `D:\qbola-entorno\trae\memory` devuelto a `C:\Users\yerse\.trae\memory` (y el resto de `D:\qbola-entorno\trae\` a `C:\Users\yerse\.trae\`)
- [ ] `supabase login` (el token no se puede copiar)
- [ ] `cd D:\qbola` → `flutter pub get` → `dart run build_runner build --delete-conflicting-outputs`
- [ ] `flutter analyze` limpio y `flutter test` en verde
- [ ] `flutter run` en dispositivo/emulador OK
