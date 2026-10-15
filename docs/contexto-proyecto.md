# Contexto del proyecto Qbolá — dónde estamos

> **Léeme primero** si abres este repositorio en un IDE/agente nuevo, o si
> acabas de reinstalar el equipo. Resume **qué es Qbolá, cómo está organizado,
> en qué punto está el desarrollo y cuál es el próximo paso**, para no perder el
> hilo de la conversación.
>
> **Fecha:** 2026-10-15 · **Proyecto:** `D:\qbola` (copia del original
> `C:\Users\yerse\Desktop\Qbola`) · **Versión:** `1.0.5+7001`.
>
> Entorno de desarrollo y reinstalación:
> [entorno-desarrollo.md](file:///D:/qbola/docs/entorno-desarrollo.md).

---

## 1. Qué es Qbolá

App de **mensajería privada P2P** (Flutter, Android/iOS) con:

- **Cifrado E2E** con **libsodium** (XChaCha20-Poly1305 + Ed25519 + BLAKE2b),
  más keystore de hardware en Android (`docs/p1-0-auditoria-cripto.md`,
  `docs/p1-6-keystore-hardware.md`).
- **Offline-first**: almacenamiento local cifrado (drift sobre SQLCipher),
  cola de salida persistente con reintentos y ACK
  (`docs/p2-almacenamiento-local.md`, `docs/p2-3-offline-outbox.md`).
- **Relay propio sobre Supabase** para el transporte de sobres cuando no hay
  P2P (`docs/p2-2-transporte-relay.md`, `docs/p2-2-paso3-supabase.md`).
- **Llamadas de voz** con WebRTC (`docs/p2-6-llamadas-voz.md`, `docs/p2-7-turn-coturn.md`).
- **Identidad y descubrimiento**: `@usuario` (`docs/username-discovery.md`),
  QR de contacto, presencia (`docs/presence.md`).
- **Visores de archivos internos** (`docs/qbola-file-experience.md`).

**Visión:** que el **transporte sea intercambiable** (Internet → Nearby/LAN →
mesh/multi-hop) sin tocar el cifrado E2E ni el formato del sobre, con **ahorro de
datos y batería** como prioridad (escenario Cuba). El documento maestro de esta
visión es [red de nodos.txt](file:///D:/qbola/red%20de%20nodos.txt).

---

## 2. Cómo está organizado el código

```
lib/
├── core/     Dart puro (clock, codec base32, errores, logging, random, result)
├── domain/   Contratos + modelos + políticas. Dart PURO, sin Flutter ni infra.
│             (contracts/, models/, services/, policy/, routing/, identity/, call/)
├── infra/    Implementaciones: crypto (libsodium), storage (drift), transport
│             (relay/LAN/loopback), messaging, call, viewer runtime, releases…
├── ui/       Widgets y pantallas (theme/, chat/, shell/, onboarding/, settings/, viewer/)
└── app/      Composición e inyección: controllers, servicios, arranque (app.dart, app_services.dart)
```

- La frontera **domain = Dart puro** está protegida por un test:
  `test/architecture/domain_purity_test.dart`.
- El registro de visores de archivos está en un solo sitio:
  `lib/ui/viewer/system_file_viewer.dart` → `buildQbolaFileViewers()`.
- Documentos de estado del proyecto: `CHANGELOG.md` (histórico por versión) y
  `pubspec.yaml:version` (versión vigente).

---

## 3. Estado actual (2026-10-15)

| Aspecto | Valor |
|---|---|
| Versión (`pubspec.yaml`) | **`1.0.5+7001`** |
| Última entrada de `CHANGELOG.md` | `1.0.5+7001` — 2026-10-11 |
| `flutter analyze` | Limpio |
| Tests | **982 en verde** (medido al 2026-10-11) |
| Plataforma objetivo | Android (APK); iOS configurado pero **requiere Mac** |
| Backend | Supabase, proyecto ref **`fuwxnprnfwhwkewbffov`** |

### Estado de Git (¡importante!)

- Remoto: `origin` → `https://github.com/yerseyp/qbola.git`, rama **`main`**.
- **El repositorio tiene UN solo commit** (`37735e8 chore: version inicial del
  proyecto Qbola y landing de descargas`).
- **Todo el desarrollo real está sin commitear**: `git status` lista ~332
  entradas (89 modificados, 243 nuevos sin seguimiento). **La copia a `D:\qbola`
  preserva ese árbol de trabajo**, que es la fuente de verdad — no la historia de
  Git.
- Hay archivos modificados el **2026-10-15**
  (`lib/ui/chat/chat_screen.dart`, `lib/app/call_controller.dart`) que **no**
  tienen entrada en el `CHANGELOG.md`: trabajo reciente aún no documentado.

---

## 4. Líneas de trabajo abiertas

| Línea | Documento | Estado |
|---|---|---|
| **PE · Rendimiento, ahorro de datos y batería** | `docs/pe-rendimiento-datos.md` | **Activa.** PE1–PE5 implementados; **PE8** (apertura de la app + arranque del relay) implementado y medido. Síntoma reportado por el usuario: *los mensajes tardan en llegar y las llamadas tardan en establecerse*. Pendiente del plan: **caché del canal de llamada por TTL** y **reenvío de `offer` con ack**. |
| **C9 · Transporte cercano / LAN / mesh** | `docs/c9-0-…` a `docs/c9-22-validacion-fisica.md` | Diseño/estudio. `c9-22` = **preparación de la validación física completada, ejecución física NO realizada** (hacen falta dos Android). |
| **FV · Visores de archivos** | `docs/qbola-file-experience.md`, `fv4-file-viewers.md`, `fv5-office-viewers.md` | Implementados en `lib/ui/viewer/` (imagen, vídeo, audio, PDF, texto/código, Office, comprimidos, APK, SVG) con tests `test/ui/file_viewers_fv*_test.dart`. |
| **ST · Emojis y stickers** | `docs/qbola-file-experience.md` (línea FV/ST), `paraponerendocs.txt` | Congelado para después de FV. Decisión registrada: un sticker **no** debe viajar como `document`. |
| **P1.6 · Backup y restauración** | [copia de seguridad.txt](file:///D:/qbola/copia%20de%20seguridad.txt) | **Especificado y auditado, NO implementado.** Solo existen los contratos/modelos base (`lib/domain/contracts/backup_service.dart`, `lib/domain/models/backup.dart`). No hay entradas en el `CHANGELOG`. |
| **P0/P1/P2 (base)** | `docs/p0-…`, `docs/p1-…`, `docs/p2-…` | Completadas: esqueleto y contratos, cripto, identidad, persistencia, QR de contacto, transporte relay, outbox offline, audio, llamadas, TURN. |

---

## 5. Convenciones de trabajo del repo (respetarlas)

1. **Cada cambio de código sube `version:` en `pubspec.yaml`** (el build **solo
   sube**, nunca baja) **y añade una entrada en `CHANGELOG.md`**.
2. Antes de dar algo por terminado: **`flutter analyze` limpio** + **tests en
   verde** (la suite completa; hoy 982).
3. **No romper funcionalidad existente** ni los tests actuales.
4. **No duplicar** criptografía, almacenamiento ni arquitectura: reutilizar lo que
   ya existe (`lib/domain/contracts/`).
5. **No tocar el protocolo E2E, el cifrado, el formato del sobre ni las RLS del
   relay** sin una decisión explícita.
6. Comentarios y documentación **en español**; los documentos de fase congelan
   decisiones (no se reinterpretan).
7. La documentación estratégica vive en `docs/` (y los `.txt` de especificación en
   la raíz del repo).

---

## 6. Mapa de la documentación (`docs/`)

**Especificación y arquitectura**
- `especificacion maestra v1.0.txt`, `matiz de viabilidad tecnica.txt` (raíz de `docs/`)
- `fase-0-arquitectura.md`, `p0-esqueleto-y-contratos.md`

**Fases base**
- `p1-0-auditoria-cripto.md`, `p1-1-envelope-v1.md`, `p1-3-identidad.md`,
  `p1-4-persistencia.md`, `p1-5-qr-contacto.md`, `p1-6-keystore-hardware.md`
- `p2-almacenamiento-local.md`, `p2-2-transporte-relay.md`,
  `p2-2-paso3-supabase.md`, `p2-3-offline-outbox.md`, `p2-4-audio.md`,
  `p2-6-llamadas-voz.md`, `p2-7-turn-coturn.md`

**UI/UX y funciones**
- `qbola-1-0-ui-ux.md` (referencia de diseño de la 1.0),
  `qbola-descargas.md`, `username-discovery.md`, `presence.md`, `call-log.md`

**Archivos y medios**
- `qbola-file-experience.md`, `fv4-file-viewers.md`, `fv5-office-viewers.md`

**Transporte cercano / mesh (C9)**
- `c9-0-investigacion-nearby-mesh.md` … `c9-22-validacion-fisica.md`

**Rendimiento (PE)**
- `pe-rendimiento-datos.md`

**Otros**
- `verificacion-chat/` (capturas de verificación en emulador)
- `copia de seguridad.txt` (spec de P1.6, raíz del repo)
- `red de nodos.txt` (visión de conectividad P2P/mesh, raíz del repo)

---

## 7. Backend e infraestructura

| Pieza | Valor |
|---|---|
| Supabase (proyecto) | ref **`fuwxnprnfwhwkewbffov`** (`supabase/.temp/linked-project.json`) |
| Migraciones | `supabase/migrations/0001…0055` (aplicadas por SQL en el Dashboard o con `supabase db push`) |
| Edge Functions | `relay-push`, `relay-register-challenge`, `turn-credentials`, `username-resolve` |
| Push | Firebase Cloud Messaging + función `relay-push` (secreto `FCM_SERVICE_ACCOUNT`) |
| TURN/STUN | STUN Google por defecto + TURN opcional vía `turn-credentials` (`docs/c8-5-turn-plan.md`) |
| Landing | `landing/` publicado por **Netlify** (`netlify.toml`); el APK se sirve desde **GitHub Releases** |
| Release de la app | `landing/release.ps1` (compila, sube el APK a GitHub Releases y actualiza `landing/index.html`) |

---

## 8. Cómo retomar el trabajo

1. Leer **este documento** (§3 y §4) + las **últimas entradas** de `CHANGELOG.md`.
2. Abrir el documento de la línea activa (**PE**: `docs/pe-rendimiento-datos.md`)
   y respetar sus secciones «Restricciones (congelado)» y «Condición de cierre».
3. Verificar el estado real antes de tocar nada:
   ```powershell
   cd D:\qbola
   flutter analyze
   flutter test
   ```
4. Recordar la convención: **subir `version:` en `pubspec.yaml` + entrada en
   `CHANGELOG.md`** con cada cambio.
5. **Recomendado:** hacer un `commit` del estado actual (hay ~332 archivos sin
   commitear y la historia de Git no refleja el proyecto real). Así el avance no
   depende de un único árbol de trabajo sin respaldo.
