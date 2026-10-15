# Qbola 1.0 — Sistema visual y UI/UX (documento maestro)

> Estado: **aprobado e implementado**. Define colores, tipografía, espaciado,
> componentes, estados y modos de color de Qbola 1.0.
> Fuente de verdad en código: `lib/ui/theme/` y `lib/ui/components/`.

---

## 1. Propósito y alcance

Este documento fija el **lenguaje visual** de Qbola 1.0 antes de construir las
pantallas. Su objetivo es que cualquier pantalla nueva se componga con piezas ya
definidas, sin inventar colores, medidas ni estados.

**Qbola 1.0 es una app de mensajería privada.** La identidad criptográfica y el
sistema QR son el diferenciador, pero viven **por debajo** de la experiencia:
el usuario solo necesita percibir *"esta persona está verificada"*.

Lo que **no** entra en V1.0 (ver §12): saldo, monedas, transferencias,
solicitudes de dinero, billetera, historial financiero, métodos de pago,
comprobantes, Mercado Pago ni ninguna UX financiera.

---

## 2. Principios de diseño

1. **La criptografía es infraestructura, no interfaz.** Nunca se muestran
   conceptos como claves, firmas o cifrado como tarea principal. Se traducen a
   un estado claro: verificado / pendiente / modificado.
2. **Una sola mirada.** Cada pantalla responde a una pregunta. La fila de chat
   responde "¿quién me habló?"; el badge de identidad responde "¿es de fiar?".
3. **Neutro y tintado.** Nunca negro ni gris puro: todas las superficies están
   tintadas hacia el índigo de marca. Sin degradados decorativos.
4. **Oscuro primero, claro de verdad.** El modo oscuro es el principal; el claro
   es una variante completa, no una corrección de última hora.
5. **Calma y velocidad.** Animaciones cortas (120–320 ms), sin rebotes. La app
   se siente inmediata, no juguetona.
6. **Confianza sin alarmismo.** El estado "identidad modificada" se comunica
   con claridad y pasos concretos, no con rojos estridentes ni tecnicismos.

---

## 3. Jerarquía de información (congelada)

```
                QBOLA 1.0
                    │
   ┌──────────┬─────┼─────┬──────────┐
   │          │     │     │          │
 Chats  Contactos  Llamadas    Grupos
   │          │     │     │          │
   └──────────┴─────┼─────┴──────────┘
                    │
   Menú ⋮ (global) → Mi perfil · Mi QR · Ajustes
```

Dentro de **Mi perfil**: Identidad → Seguridad → Privacidad → Apariencia →
Notificaciones → Datos → Ayuda → Acerca de Qbola. El perfil y **Ajustes** se
abren desde el **menú de tres puntos (⋮)** de la barra superior, presente en
todas las pestañas (antes el perfil era la pestaña "Yo").

Esta jerarquía no cambia en 1.0. Cualquier función nueva se ubica dentro de
estas ramas, no al mismo nivel.

---

## 4. Navegación

**Cuatro pestañas** en una `NavigationBar` inferior (altura 64, siempre visible):

| Pestaña | Icono (sin seleccionar) | Icono (seleccionado) | Contenido |
|---|---|---|---|
| Chats | `chat_bubble_outline` | `chat_bubble` | Conversaciones (pantalla principal) |
| Contactos | `people_outline` | `people` | Lista de contactos y alta |
| Llamadas | `call_outlined` | `call` | Llamadas 1:1 (la llamada de voz ya funciona desde el chat; falta el historial) |
| Grupos | `groups_outlined` | `groups` | Grupos (vacío hasta la mensajería) |

Reglas:

- **Chats** es la pantalla de inicio por defecto; su barra superior muestra el
  nombre de la app (**Qbolá**), no "Chats".
- El **menú de tres puntos (⋮)** de la barra superior aparece en **todas** las
  pestañas y abre: **Mi perfil** · **Mi QR** · **Ajustes**.
- El botón `+` (FAB) cambia según la pestaña:
  - En Chats: abre una **hoja inferior** con Nuevo chat · Agregar contacto.
  - En Contactos: abre la pantalla **Agregar contacto** (§5) con las tres
    tarjetas: Escanear QR · Importar QR · Introducir código.
- "Escanear QR" no vive en la hoja de Chats: forma parte de **Agregar
  contacto**, para que el flujo sea el mismo desde las dos pestañas.
- Las pantallas de detalle (chat, perfil de contacto, escáner, Mi QR) se abren
  **encima** del shell, con botón `←` para volver.
- La barra inferior es **flotante y minimalista**: contenedor con margen
  (`QbolaSpacing.lg` a los lados y `QbolaSpacing.xxl` abajo, respetando el área
  segura), esquina tipo píldora (`QbolaRadius.pill`), sombra suave, superficie
  `surfaceContainerHigh` y **solo la pestaña activa muestra su etiqueta**
  (`onlyShowSelected`). El chip de selección usa `primaryContainer` como
  indicador; el icono seleccionado sube a `onSurface`.

**Dentro de una conversación**, junto al nombre y su estado, la barra superior
muestra a la derecha el **icono de llamada** y el **menú ⋮**:

- **Llamada** (`call_outlined`): abre la pantalla de llamada con el nombre del
  contacto y los controles **altavoz**, **silencio** y **colgar**. La **llamada
  de voz 1:1 funciona** (WebRTC P2P + señalización E2EE por Supabase Realtime);
  el **vídeo** y la llamada en **segundo plano** son fases posteriores. Detalle
  en [p2-6-llamadas-voz.md](p2-6-llamadas-voz.md).
- **Menú ⋮** (hoja inferior "Opciones del chat"): **Estilos del chat** (fondo de
  la conversación, reutiliza Ajustes → Personalizar) · **Ver la multimedia** ·
  **Silenciar / Reactivar notificaciones** · **Ver contacto** · **Más**.
- **Más** (segunda hoja inferior): **Reportar** · **Bloquear** · **Vaciar chat**
  · **Crear acceso directo** · **Eliminar chat** · **Buscar**.
  - *Vaciar chat* y *Eliminar chat* borran los mensajes y sus blobs del
    dispositivo de forma **persistente** (el primero conserva el contacto).
  - *Bloquear* reutiliza el flujo de contactos; *Buscar* activa un campo de
    búsqueda que sustituye al título y filtra los mensajes de la conversación.
  - *Silenciar notificaciones* se guarda por contacto y **ya se respeta**: un
    contacto silenciado no suena ni muestra aviso del sistema.

**Control de red (velocidad + datos).** Un indicador **flotante y arrastrable**,
**sin fondo** (solo el texto, con un halo del color de la superficie para que se
lea sobre cualquier contenido). Primera línea: **velocidad de conexión** (latencia
real medida contra el relay, en ms) y **MB intercambiados con el relay**.
Segunda línea, en letra pequeña: el veredicto de qué se puede hacer —**Vídeo ·
Llamada · Audio · Texto**— coloreado en **verde** (disponible), **naranja**
(justo) o **rojo** (no recomendado), derivado de la latencia (más retardo,
menos aguanta lo interactivo). **Tocar** abre el detalle: velocidad y calidad,
enviados/recibidos, los MB de esta conversación y el veredicto de cada medio.
Vive en el overlay raíz, así que se ve **sobre toda la app** (Chats,
conversaciones, Ajustes, perfil…) y no depende de la barra superior de cada
pantalla. **Cambia de contexto solo**: muestra el total de todos los chats y, al
abrir una conversación, pasa a los MB **de esa conversación** (lo publica la
pantalla de chat). Se arrastra con el dedo; la posición queda guardada
(normalizada, para adaptarse a cualquier pantalla) y se aplica en el siguiente
arranque. No aparece durante el onboarding: hasta que el monitor arranca no hay
nada que medir. El contador son los bytes de los sobres cifrados (ida y vuelta);
la latencia se sondea periódicamente contra el backend.

**Notificaciones.** Cuando llega un mensaje nuevo, Qbolá hace tres cosas a la
vez: **marca la conversación** con un contador de no leídos (visible en la lista
de Chats y en el globo de la burbuja), reproduce el **sonido de aviso**
(`assets/sounds/notificacion.mp3`, reproducción propia vía `just_audio`) y
muestra un **aviso del sistema** tipo *heads-up* con el alias del contacto
(`flutter_local_notifications`), cuyo **número** (el globo sobre el icono de la
app) es el de mensajes sin leer. Todo respeta los ajustes: si *Notificaciones*
está apagado o el contacto está silenciado, no suena ni aparece el aviso;
*Sonido* controla solo el audio. Cada conversación tiene **un único aviso** (id
estable por contacto): los mensajes siguientes lo actualizan en vez de apilar
uno nuevo, y al **abrir y leer el chat se retira**, con lo que el globo vuelve a
cero. Si el mensaje llega al chat que se está mirando, no se muestra aviso. El
canal del sistema va sin sonido para no duplicarlo con el de la app.

**Con la app cerrada** no queda ningún proceso consultando el buzón, así que el
aviso llega por **push ciego** (Firebase Cloud Messaging): el relay avisa al
dispositivo con un texto **genérico** ("Tenés un mensaje nuevo") — nunca el
contenido ni el remitente — y el sistema lo muestra en el canal *Mensajes (en
segundo plano)*, que sí suena. Para eso el dispositivo registra su token en el
relay al arrancar (`relay_register_push_token`, migración 0025) y una Edge
Function (`relay-push`) lo envía cuando entra un sobre. Sin
`google-services.json` el push queda inactivo y todo lo demás sigue igual.

---

## 5. Fundamentos

### 5.1 Color

Acento de marca: **índigo `#4F46E5`** (continuidad con el onboarding).

**Roles Material 3 — modo claro**

| Rol | Hex |
|---|---|
| primary | `#4F46E5` |
| onPrimary | `#FFFFFF` |
| primaryContainer | `#E0E3FF` |
| onPrimaryContainer | `#1E1B4B` |
| secondary / container | `#565C8A` / `#E1E3F5` |
| tertiary / container | `#0E7490` / `#CFF3FB` |
| error / container | `#DC2626` / `#FEE2E2` |
| surface | `#FFFFFF` |
| surfaceContainerLowest / Low / · / High / Highest | `#FFFFFF` / `#F7F7FC` / `#F1F1F8` / `#EAEAF4` / `#E3E3EF` |
| onSurface | `#14141F` |
| onSurfaceVariant | `#56566B` |
| outline / outlineVariant | `#C8C8DA` / `#E3E3EF` |

**Roles Material 3 — modo oscuro**

| Rol | Hex |
|---|---|
| primary | `#8286F8` |
| onPrimary | `#1A1740` |
| primaryContainer | `#2E2A78` |
| onPrimaryContainer | `#DFE0FF` |
| secondary / container | `#BFC2E0` / `#3E4260` |
| tertiary / container | `#67D8EC` / `#0B4A5A` |
| error / container | `#FF8A8A` / `#5A1E1E` |
| surface | `#12121C` |
| surfaceContainerLowest / Low / · / High / Highest | `#0B0B12` / `#15151F` / `#181826` / `#1F1F2E` / `#272738` |
| onSurface | `#ECECF5` |
| onSurfaceVariant | `#A6A6BE` |
| outline / outlineVariant | `#3B3B52` / `#2A2A3C` |

**Colores semánticos de Qbola** (`QbolaColors`, no existen en Material 3)

| Semántico | Claro | Oscuro | Uso |
|---|---|---|---|
| `verified` | `#059669` | `#4ADE80` | Icono/punto "verificado" |
| `verifiedContainer` / `onVerifiedContainer` | `#D8F5E6` / `#064E3B` | `#10362B` / `#A7F3CE` | Badge verificado |
| `pending` | `#B45309` | `#FBBF24` | Icono "pendiente" |
| `pendingContainer` / `onPendingContainer` | `#FDF0CE` / `#6B3D0A` | `#3E2F0C` / `#FBDF9A` | Badge pendiente |
| `identityChanged` | `#DC2626` | `#FF8A8A` | Alerta de seguridad |
| `identityChangedContainer` / `on…` | `#FDE0E0` / `#7F1D1D` | `#421B1D` / `#FFC9C4` | Badge identidad modificada |
| `bubbleIncoming` / `onBubbleIncoming` | `#F1F1F8` / `#14141F` | `#1F1F2E` / `#ECECF5` | Burbuja entrante |
| `bubbleOutgoing` / `onBubbleOutgoing` | `#4F46E5` / `#FFFFFF` | `#4F46E5` / `#FFFFFF` | Burbuja saliente |
| `online` | `#059669` | `#4ADE80` | Punto de presencia |

Reglas de color:

- **Prohibido** negro/gris puro, degradados decorativos y texto gris sobre
  fondos de color.
- El color de marca se reserva para **acciones y verificación**; las
  superficies y textos no compiten con él.
- Acceso en código: `QbolaColors.of(context)` o `Theme.of(context).colorScheme`.

### 5.2 Tipografía

Qbola usa la **tipografía del sistema** (SF Pro en iOS, Roboto en Android):
es lo idiomático en mensajería, no requiere descargar fuentes y prioriza la
legibilidad. Una fuente de marca propia queda para una fase posterior.

| Rol | Tamaño / Alto | Peso | Uso |
|---|---|---|---|
| displayLarge | 34 / 1.15 | 700 | Marca, onboarding |
| displaySmall | 28 / 1.2 | 700 | Titular de bienvenida |
| headlineSmall | 22 / 1.3 | 700 | Título destacado |
| titleLarge | 20 / 1.3 | 600 | Cabecera de pantalla (AppBar) |
| titleMedium | 17 / 1.35 | 600 | Nombre en filas |
| titleSmall | 15 / 1.35 | 600 | Subtítulos de sección |
| bodyLarge | 16 / 1.45 | 400 | Texto de mensajes |
| bodyMedium | 15 / 1.45 | 400 | Cuerpo por defecto |
| bodySmall | 13 / 1.4 | 400 | Metadatos, pies |
| labelLarge | 15 / 1.3 | 600 | Texto de botones |
| labelMedium | 13 / 1.3 | 500 | Etiquetas, badges |
| labelSmall | 11 / 1.3 | 500 | Hora, contadores |

**Monoespaciada** (`QbolaTypography.mono`): **obligatoria** para ID de Qbola y
huellas digitales, para poder comparar carácter a carácter en la verificación
en persona.

### 5.3 Espaciado

Escala en múltiplos de 4 (base 8):

| Token | px | Uso típico |
|---|---|---|
| `hair` | 2 | Entre label y valor |
| `xs` | 4 | Separaciones internas mínimas |
| `sm` | 8 | Separación entre icono y texto |
| `md` | 12 | Gap de filas, padding vertical |
| `lg` | 16 | **Margen lateral de pantalla**, padding de tarjeta |
| `xl` | 20 | Separaciones amplias |
| `xxl` | 24 | Entre secciones |
| `xxxl` | 32 | Estados vacíos, onboarding |
| `huge` | 40 | Bloques de marca |

Atajos: `QbolaSpacing.screen` (= `lg`), `QbolaSpacing.section` (= `xxl`),
`QbolaSpacing.card` (= `lg`).

### 5.4 Radios

| Token | px | Uso |
|---|---|---|
| `sm` | 8 | Elementos pequeños, esquina "cola" de burbuja |
| `md` | 12 | Botones, campos, filas |
| `lg` | 16 | Tarjetas, contenedores |
| `xl` | 20 | Bloques destacados, QR |
| `xxl` | 28 | Hojas inferiores |
| `pill` | 999 | Badges, chips, búsqueda redondeada |

### 5.5 Elevación y bordes

- **Sin sombras decorativas.** La jerarquía se expresa con **superficie**
  (`surfaceContainer*`) y **bordes finos** (`outlineVariant`, 1 px).
- Elevación 0 en AppBar, tarjetas y navegación inferior. El FAB usa elevación 2.
- Una sola superficie por bloque: **nada de tarjetas dentro de tarjetas**.

### 5.6 Iconografía

- Familia: Material Symbols (`Icons.*`).
- Tamaños: 18 (dentro de badges), 22 (acción estándar), 28 (cabecera),
  44 (ilustración de estado vacío).
- Área táctil mínima: 48×48.
- Glifos recurrentes:

| Concepto | Icono |
|---|---|
| Verificado | `verified_user` |
| Pendiente | `schedule` |
| Identidad modificada | `gpp_maybe` |
| Mi QR / mostrar | `qr_code_2` |
| Escanear | `qr_code_scanner` |
| Nuevo / agregar | `add` |
| Seguridad | `lock_outline` |
| Ajustes | `settings_outlined` |
| Buscar | `search` |
| Enviar | `send` |

### 5.7 Movimiento

| Token | Duración | Uso |
|---|---|---|
| `fast` | 120 ms | Ripple, cambio de estado |
| `normal` | 200 ms | Aparición, transición de pantalla |
| `slow` | 320 ms | Hojas inferiores, overlays |

Curvas: `easeOutCubic` (estándar) y `easeOutQuart` (entradas destacadas).
**Prohibido** `bounce`/`elastic`.

---

## 6. Componentes

Inventario en `lib/ui/components/`. Todos usan tokens; ninguno define colores
propios.

### 6.1 Avatar — `QbolaAvatar`
Círculo con iniciales (o imagen). Rota el fondo entre
`primaryContainer`/`secondaryContainer`/`tertiaryContainer` de forma
determinista según el nombre. Punto de presencia opcional.
Tamaños: 32 / 44 / 56 / 96.

### 6.2 Estado de identidad — `IdentityStatusBadge`
Píldora con icono + etiqueta. Es el **diferenciador visual** de Qbola.
Estados: verificado, pendiente, modificada. Variante `compact` para filas.
Tipo de UI `IdentityVerificationState` (desacoplado del dominio: las pantallas
traducen `ContactStatus` y el flag `identityChanged`).

### 6.3 Filas — `QbolaListTile` / `QbolaChatTile` / `QbolaContactTile`
`QbolaListTile` es la primitiva (leading + título + subtítulo + trailing).
`QbolaChatTile` añade avatar con presencia, preview y contador de no leídos.
`QbolaContactTile` usa el badge de identidad como subtítulo.

### 6.4 Burbuja de chat — `ChatBubble`
Entrante (izquierda, `bubbleIncoming`) y saliente (derecha, `bubbleOutgoing`).
La esquina "de cola" reduce el radio a `sm`; sin rabos triangulares. Ancho
máximo 78 % de la pantalla. Pie con hora y, en salientes, **indicador de estado
del mensaje**, que refleja el estado real y no lo anticipa:

| Estado del mensaje | Icono |
|---|---|
| En cola (sin transporte: el caso normal hoy) | `schedule` |
| Entregado / leído (cuando existan los recibos) | `done_all` |
| Fallido | `error_outline` |

Qbola **no** muestra ✓/✓✓ hasta que el estado es real: no se finge la entrega.

### 6.5 Búsqueda — `QbolaSearchField`
Redondeado (`pill`), relleno, con lupa y botón de limpiar. Puede ser de solo
lectura para abrir otra pantalla (patrón "buscar conversaciones").

### 6.6 Secciones y ajustes — `QbolaSectionHeader` / `QbolaSectionCard` / `QbolaSettingsTile`
Cabecera de sección, tarjeta contenedora (filas + divisores finos) y fila de
ajuste (icono, título, subtítulo, trailing). Acciones destructivas en `error`.

### 6.7 Valor etiquetado — `QbolaLabeledValue`
Etiqueta + valor seleccionable en monoespaciada. Para **ID de Qbola** y
**huella digital**.

### 6.8 Panel QR — `QrPanel`
Marco blanco (`#FFFFFF`) con el QR siempre en módulo oscuro, independiente del
tema: condición para que cualquier cámara lo lea. Admite caption y etiqueta
accesible.

### 6.9 Estado vacío — `QbolaEmptyState`
Icono en círculo + título + mensaje + acción. Para listas sin contenido.

### 6.10 Aviso — `NoticeBanner` (existente)
Banner informativo/error del onboarding, reutilizado tal cual.

### 6.11 Botones
- **Primario**: `FilledButton` (alto 52, radio `md`).
- **Secundario**: `OutlinedButton` (borde `outline`).
- **Terciario/texto**: `TextButton` (`primary`).
- **Icono**: `IconButton` (área 48).
Los estilos ya vienen del tema; no se sobreescriben por pantalla.

---

## 7. Estados de identidad

| Estado | Color | Etiqueta | Copy para el usuario |
|---|---|---|---|
| Verificada | `verified` | Identidad verificada | 🟢 Identidad verificada |
| Pendiente | `pending` | Verificación pendiente | 🟡 Verificación pendiente |
| Modificada | `identityChanged` | Identidad modificada | 🔴 Identidad modificada |

**Identidad modificada** es un caso de seguridad y merece pantalla propia:

> **La identidad de este contacto cambió.**
> Por seguridad, Qbola requiere que vuelvas a verificarlo antes de continuar.

El botón primario se deshabilita hasta re-verificar. En el **detalle de
contacto** "Enviar mensaje" queda inactivo, y en el **chat** el composer se
sustituye por el aviso con la acción "Volver a verificar": no se puede escribir
hasta re-verificar. Se **prohíbe** aceptar el cambio en silencio
(comportamiento ya existente en `previewContact` / `identityChanged`).

---

## 8. Modo claro y oscuro

- La app arranca con `ThemeMode.system`.
- El selector manual (Sistema / Claro / Oscuro) vivirá en
  **Menú ⋮ → Ajustes → Apariencia**.
- Ambos modos usan los mismos tokens semánticos; ningún componente consulta
  `Brightness` directamente salvo para variantes legítimas.
- El `QrPanel` es la única superficie **siempre blanca** en ambos modos.

---

## 9. Splash y marca

- **Splash**: fondo negro (`#000000`) con el **wordmark** de Qbola (el nombre,
  sin fondo) centrado (`flutter_native_splash`). El wordmark se genera con
  margen de seguridad para que la máscara del splash de Android 12 no recorte el
  nombre. El splash **sí** conserva el fondo negro.
- El **wordmark** del splash y el de la app (`QbolaLogo`) vienen en blanco; en la
  app se tiñen con el color del texto del tema (`onSurface`) para verse completos
  tanto en tema claro como oscuro.
- El **asset de marca** y el **asset específico del launcher** están separados
  (ver §9.1).

### 9.1 Icono de aplicación (Android Adaptive Icon)

**Objetivo.** Que el icono de Qbola no sea un cuadrado con fondo negro, sino
**solo el símbolo/letras de Qbola flotando** sobre lo que muestre el launcher.

**Estructura de un adaptive icon.** Android no usa un PNG plano: compone dos
capas y luego aplica su propia máscara.

```
Qbola icon
├── foreground → logo QBOLA transparente (dentro del área segura)
└── background → transparente
```

**Restricción de Android.** La capa `background` de un adaptive icon no es un
PNG normal: el launcher puede envolver el icono o aplicar su propio tratamiento.
De ahí dos caminos:

- **Opción A (adoptada).** Foreground **transparente** con solo QBOLA dentro del
  área segura, y background **transparente**. Se elimina el fondo negro de
  P1.5b. El launcher aplica su tratamiento y el artwork no lleva cuadrado detrás.
- **Opción B (alternativa).** PNG/WebP con alpha como icono legacy. Puede verse
  idéntico en algunos launchers, pero otros lo envuelven o lo meten dentro de una
  forma. Es el comportamiento de `ic_launcher.png` en Android < 8.

**Lo que NO se hace.**

- No se pone un cuadrado negro detrás del logo.
- No se añade un círculo artificial: la marca debe parecer flotante.
- No se toca el logo de marca (`qbola-logo.png`); el icono de launcher es un
  asset **distinto**.

**Separación de assets.**

| Asset | Rol | ¿Se embebe en la app? |
|---|---|---|
| `assets/branding/qbola-wordmark.png` | Wordmark (nombre, sin fondo): splash nativo y `QbolaLogo` (welcome, perfil, QR, compartir) | Sí |
| `assets/branding/qbola-logo.png` | Símbolo de marca (solo fuente del icono de launcher) | No (solo launcher) |
| `assets/branding/qbola-icon-foreground.png` | Capa `foreground` del adaptive icon: símbolo centrado dentro del área segura | No (solo launcher) |
| `assets/branding/qbola-icon-background.png` | Capa `background` del adaptive icon: lienzo transparente | No (solo launcher) |

> El wordmark es un asset **distinto** del símbolo del icono: uno es el nombre
> (splash/marca) y el otro el símbolo del launcher. El wordmark se compone en un
> lienzo cuadrado con el nombre dentro del **62 %** central, para que la máscara
> del splash de Android 12 no lo recorte.

**Área segura.** El foreground es un lienzo de 108×108 dp del que solo los
72×72 dp centrales están garantizados frente a la máscara. El generador encuadra
el artwork en el **66 % central** (≈72/108) para que ninguna máscara lo recorte.

**Proceso (nunca se editan los archivos generados a mano).**

1. `tool/generate_brand_assets.dart` produce el wordmark y las dos capas del
   icono (más el símbolo de launcher) a partir de `qbola-wordmark.webp` y
   `qbola-logo.webp`.
2. `flutter_native_splash` regenera el splash (Android/iOS) desde el wordmark.
3. `flutter_launcher_icons` regenera los iconos usando
   `adaptive_icon_foreground` + `adaptive_icon_background` transparentes e
   `adaptive_icon_foreground_inset: 0` (el área segura ya viene resuelta en el
   PNG del generador).
4. Se comprueba en emulador/dispositivo.

---

## 10. Accesibilidad

- Área táctil mínima 48×48 en todos los controles.
- Contraste AA: en modo oscuro el acento `#4F46E5` se usa **solo con texto
  blanco**; para textos de acento sobre superficie se usa `primary` (`#8286F8`).
- Los estados de identidad **no** se comunican solo por color: siempre llevan
  icono y texto.
- Los valores monoespaciados son seleccionables.
- Etiquetas semánticas en QR e iconos sin texto.

---

## 11. Mapa de pantallas de V1.0

Implementadas (shell + pantallas de detalle). El detalle funcional vive en el
código; aquí queda el mapa de referencia:

**Primer uso (asistente).** Al abrir por primera vez: **Bienvenida** (logo, sin
repetir el nombre de la app) → **Antes de empezar** (Términos y privacidad) →
**Alias** → **Seguridad** (PIN y biometría, ambos opcionales; la biometría
requiere PIN) → **Respaldo** (informativo) → **Notificaciones** → *se crea la
identidad* → **Tu QR** (compartir/copiar) → **Primer contacto** (opcional) →
**Listo**. Cada paso muestra "Paso X de N" con barra de progreso.

1. **Chats** (inicio): buscador + lista de conversaciones + FAB (hoja inferior).
   Sobre la app flota el chip de **red** (velocidad + MB; ver §4).
2. **Chat**: cabecera con estado del contacto, **llamada** y **menú ⋮**
   (Estilos del chat · Ver la multimedia · Silenciar · Ver contacto · Más:
   Reportar · Bloquear · Vaciar chat · Crear acceso directo · Eliminar chat ·
   Buscar), mensajes y composer con `+`. Si la identidad está modificada, el
   composer se bloquea (§7).
3. **Llamada**: pantalla oscura con el nombre del contacto, **altavoz**,
   **vídeo**, **silencio** y **finalizar** (sin transporte todavía).
4. **Multimedia de la conversación**: imágenes, vídeos y audio compartidos
   (estado vacío honesto hasta que lleguen los adjuntos).
5. **Identidad del contacto**: avatar, estado, huella, seguridad y acciones
   (Compartir · Eliminar; "Volver a verificar" si cambió). Se abre desde el chat
   (cabecera o ⋮ → Ver contacto), no desde Contactos.
6. **Contactos**: buscador + lista con estado + FAB (abre Agregar contacto).
   Tocar un contacto abre **su conversación**.
7. **Agregar contacto** (pantalla): Escanear QR · Importar QR · Introducir
   código. **Verificar contacto** muestra solo alias + huella (sin el ID
   técnico) y, al confirmar, cierra el alta y **abre la conversación** con el
   contacto recién guardado.
8. **Escáner QR**: marco de escaneo, linterna, entrada manual y confirmación.
9. **Mi QR**: QR propio, nombre, estado y acciones **Compartir · Guardar ·
   Copiar código**.
10. **Mi perfil** (menú ⋮): avatar, estado e identidad, y accesos a Ajustes.
11. **Ajustes**: Cuenta · Seguridad · Privacidad · Chat · Personalizar ·
    Notificaciones · Apariencia · Datos · Ayuda · Acerca de Qbola.

---

## 12. Fuera de alcance de 1.0

Queda explícitamente fuera y no debe filtrarse a la UI:

saldo · monedas · transferencias · solicitudes de dinero · billetera ·
historial financiero · métodos de pago · operaciones financieras ·
comprobantes · Mercado Pago · cualquier UX financiera.

Una eventual **Qbola Wallet** se diseñará como capa sobre la app de mensajería,
sin rehacer la base.

---

## 13. Implementación en código

| Archivo | Contenido |
|---|---|
| `lib/ui/theme/qbola_tokens.dart` | Espaciado, radios, tamaños, duraciones, curvas |
| `lib/ui/theme/qbola_colors.dart` | Paleta, `ColorScheme` claro/oscuro, `QbolaColors` |
| `lib/ui/theme/qbola_typography.dart` | Escala tipográfica y monoespaciada |
| `lib/ui/theme/qbola_theme.dart` | `QbolaTheme.light()` / `QbolaTheme.dark()` |
| `lib/ui/components/qbola_avatar.dart` | Avatar |
| `lib/ui/components/identity_status_badge.dart` | Estado de identidad |
| `lib/ui/components/list_tiles.dart` | Filas base / chat / contacto |
| `lib/ui/components/chat_bubble.dart` | Burbuja de mensaje |
| `lib/ui/components/qbola_search_field.dart` | Campo de búsqueda |
| `lib/ui/components/qbola_section.dart` | Secciones y ajustes |
| `lib/ui/components/qbola_value.dart` | ID y huella |
| `lib/ui/components/qr_panel.dart` | Panel QR |
| `lib/ui/components/qbola_empty_state.dart` | Estado vacío |
| `lib/ui/chat/chat_screen.dart` | Conversación: cabecera (llamada + ⋮), mensajes, composer y búsqueda |
| `lib/ui/chat/call_screen.dart` | Pantalla de llamada (altavoz · vídeo · silencio · finalizar) |
| `lib/ui/chat/chat_media_screen.dart` | Multimedia de la conversación |
| `lib/app/active_chat.dart` | Conversación abierta (`ActiveChatController`/`ActiveChatScope`) |
| `lib/app/network_monitor.dart` | Monitor de red: latencia al relay + tráfico (bytes) |
| `lib/app/notifications.dart` | Avisos del sistema (canal + permiso) vía `flutter_local_notifications` |
| `lib/app/notification_sound.dart` | Sonido de mensaje nuevo (`assets/sounds/notificacion.mp3`) |
| `lib/app/push_notifications.dart` | Avisos push (FCM) para la app cerrada |
| `supabase/migrations/0025_relay_push_tokens.sql` | Token de aviso por dispositivo + RPC de registro |
| `supabase/functions/relay-push/index.ts` | Envía el push ciego cuando entra un sobre |
| `lib/ui/components/network_indicator.dart` | HUD de red sin fondo: velocidad + MB, veredicto por medio (verde/naranja/rojo) y detalle al tocar |
| `lib/ui/components/qr_export.dart` | Exportar QR (compartir/guardar/copiar) reutilizable |
| `lib/ui/settings/personalize_screen.dart` | Fondo de chat (Estilos del chat) |

**Cómo usarlo**

```dart
// Tema (ya aplicado en lib/app/app.dart)
MaterialApp(
  theme: QbolaTheme.light(),
  darkTheme: QbolaTheme.dark(),
  themeMode: ThemeMode.system,
);

// Colores semánticos
final qbola = QbolaColors.of(context);

// Medidas
Padding(padding: EdgeInsets.all(QbolaSpacing.lg), child: ...)
```

---

## 14. Próximos pasos

1. ~~Revisar y aprobar este documento.~~ (aprobado)
2. ~~Migrar las pantallas de onboarding a los componentes nuevos.~~ (hecho)
3. ~~Construir el shell de navegación (Chats / Contactos / Llamadas / Grupos,
   con el perfil y Ajustes en el menú ⋮) y las pantallas del §11.~~ (hecho)
4. ~~Añadir el selector de Apariencia en Ajustes.~~ (hecho)
5. Seguir sustituyendo los apartados "Próximamente" de Ajustes. Ya son reales
   **Ayuda** (Centro de ayuda · Información de seguridad · Reportar problema),
   **Términos**, **Privacidad**, **Datos** (Almacenamiento · Caché · Multimedia),
   las preferencias de **Notificaciones**, **Seguridad** (Biometría, Bloqueo
   automático, Protección de identidad, Almacenamiento seguro y Dispositivos y
   sesiones —hoy solo el dispositivo y la sesión actuales—),
   **Cuenta → Contactos**, las preferencias de **Privacidad** (Quién puede
   contactarme, Confirmaciones de lectura y Estado en línea, ya almacenadas; su
   efecto se aplica cuando llegue la mensajería), las de **Chat** (Multimedia
   por tipo y Descargas, que mide y libera la multimedia descargada) y
   **Personalizar** (fondo de chat: cuatro fondos integrados en `assets/fondos/`
   o una foto personal de la galería, guardada en `backgrounds/` del directorio
   de datos; se aplica ya en la pantalla de chat). El **menú ⋮ del chat** ya
   funciona: *Estilos del chat* (fondo), *Ver la multimedia* (estado vacío),
   *Silenciar notificaciones* (por contacto, persistido), *Ver contacto*,
   *Bloquear*, *Vaciar chat* y *Eliminar chat* (borran mensajes y blobs de
   forma persistente) y *Buscar* (filtra la conversación). *Reportar* y *Crear
   acceso directo* quedan como avisos honestos. La **llamada de voz 1:1 ya
   funciona** desde la cabecera del chat (altavoz · silencio · colgar, con
   aceptar/rechazar en la entrante); el **vídeo** y el **historial de llamadas**
   son posteriores (ver [p2-6-llamadas-voz.md](p2-6-llamadas-voz.md)). El
   **control de red** ya es real: latencia medida contra el relay
   y bytes de los sobres cifrados, en un HUD **flotante, arrastrable y sin fondo**
   sobre toda la app que pasa del total de los chats a la conversación abierta
   sin intervención, con el veredicto por medio (Vídeo · Llamada · Audio · Texto)
   en verde/naranja/rojo y detalle al tocar. Las **notificaciones** también son
   reales: contador de no leídos por conversación, sonido de aviso propio y aviso
   del sistema (*heads-up*), con interruptores en Ajustes → Notificaciones y
   respeto del silencio por contacto. Para la **app cerrada** se añadió el **push
   ciego** (FCM): el código (migración 0025, Edge Function `relay-push`, cliente)
   ya está hecho; **queda pendiente la parte de Firebase** —crear el proyecto,
   poner `google-services.json`, desplegar la función con su secreto y crear el
   Database Webhook—, detallada en
   [p2-2-paso3-supabase.md](p2-2-paso3-supabase.md) §16. Queda **pendiente de la
   mensajería** la **vinculación multi-dispositivo**. Las **llamadas de voz 1:1**
   en primer plano ya están implementadas; quedan pendientes el **vídeo**, la
   llamada en **segundo plano** y el **historial de llamadas**.
6. Fuente de marca propia, hoy pospuesta a favor de la tipografía del sistema
   (§5.2).

---

## 15. Ideas para versiones futuras

> **Nada de esta sección está implementado.** Es material de roadmap: se anota
> para no perder el diseño acordado, no es compromiso de 1.0.

### 15.1 Conectividad de terceros (salir por la conexión de otro)

**Idea.** Que un dispositivo **sin internet** pueda usar la conexión de un
**tercero** (otro dispositivo Qbolá cercano que sí la tenga) para que sus
mensajes hacia destinatarios lejanos igual lleguen al relay.

**Consentimiento explícito, siempre.** No se activa en silencio: al detectar que
no hay conexión, se muestra un **mini modal**:

> **Sin conexión a internet**
> ¿Querés activar la conexión de medios de terceros? Tus mensajes podrán salir
> por la conexión de alguien de confianza mientras no tengas internet.
> `Activar` · `Ahora no`

Del otro lado, el tercero también tiene que **autorizar**: él decide si presta su
conexión y puede revocarlo cuando quiera.

**Cuándo salen los mensajes.** Cuando el tercero tenga internet, haya autorizado
y el destinatario esté entre sus contactos de confianza, el mensaje se deposita
en el relay y sigue su curso normal.

**Qué habilitaría** (solo lo que aguanta la demora y el tamaño):

- mensajes de **texto**
- **audio de voz** (notas de voz)
- **imágenes**

**Qué queda fuera, explícitamente:**

- **videollamadas** (necesitan tiempo real, no store-and-forward)
- **envío de vídeos** (tamaño y ancho de banda)

**Por qué es viable en principio.** El sobre viaja **cifrado de extremo a
extremo** y el relay es **ciego**: el tercero transporta bytes opacos, no lee ni
puede leer el contenido. Salir por un tercero no cambia *qué* viaja, solo *por
dónde*. Detalle técnico en
[p2-2-transporte-relay.md](p2-2-transporte-relay.md) §14.

**Preguntas abiertas antes de implementar:** qué significa exactamente
"contactos de confianza" del tercero; cómo se descubre y elige al tercero; cómo
se le avisa y controla el consumo de datos del que presta la conexión; y qué
metadata nueva se expone (el tercero ve *cuándo* y *cuánto*, nunca *qué*).
