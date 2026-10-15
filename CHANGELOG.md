# Changelog

Todas las versiones notables de Qbolá. Formato basado en
[Keep a Changelog](https://keepachangelog.com/es/1.0.0/) y versionado
SemVer + build incremental (`MAYOR.MENOR.PARCHE+BUILD`).

Cada cambio de código sube `version:` en `pubspec.yaml` y añade una entrada aquí.

> **Numeración de build:** desde `1.0.3+2025` el build **solo sube**. Con
> `--split-per-abi` el `versionCode` del APK arm64 es `build + 2000`, así que el
> build debe crecer para que Android acepte la actualización encima.

## [1.0.5+7001] — 2026-10-11

### Corregido
- **El chat abre en el mensaje más reciente y hay una flecha para volver abajo.**
  Al abrir una conversación la vista quedaba en los mensajes antiguos: el salto al
  final solo reintentaba 4 frames y, con `ListView.builder`, el
  `maxScrollExtent` es una **estimación** que sigue creciendo mientras se maquetan
  los mensajes. Ahora se salta en cada frame **mientras el tope siga creciendo**
  hasta quedar pegado al final (antes se quedaba a mitad o al principio de las
  conversaciones largas). Además, una **flecha flotante** aparece al subir en la
  conversación y con un toque baja al último mensaje.
- **Al abrir la app, la lista de chats aparece ~180 ms antes y se carga entera
  ~430 ms antes (−26 %).** La lista venía **descifrando ~50 fotos de perfil
  antiguas por conversación** en cada arranque solo para descubrir que estaban
  ocultas (343 ms de los ~433 ms del «armado»). Ahora, al detectar una foto
  antigua guardada como `image`: si sigue **pendiente** en la cola de salida se
  **reclasifica** al tipo local `profilePhoto` (la lista la salta sin descifrar en
  los arranques siguientes) y, si ya no lo está, se borra con su blob como antes.
  Medido en Redmi: «armado» de la lista **343 → 82 ms**; avatares descifrados
  **~50 → 0** por conversación.

### Cambiado
- **El relay queda listo para recibir ~2 s antes.** El **alta del dispositivo
  (T4)** se repetía en **cada** arranque (`relay-register-challenge` +
  `relay_register_commit`: 2 283 ms de los 2 760 ms de `relay.start`) aunque el
  dispositivo ya estuviera registrado. Ahora se guarda la clave del último alta
  confirmada y, si coincide, se **verifica** que la fila sigue en `devices` (una
  lectura, ~330 ms) en vez de repetir challenge+commit. Si la fila no está (p. ej.
  relay reiniciado) o hay error, se **vuelve a enrolar** — mismo protocolo y misma
  seguridad. Medido: `relay.start` **~2760 → 662–1248 ms**.
- **Los canales de notificación se crean tras el primer frame** en vez de
  bloquear el arranque (`AppNotifications.warmUpChannels`). En el equipo medido
  resultó neutro —la plataforma serializa igual durante el arranque de la
  Activity—, pero es lo correcto por diseño.
- **El teléfono queda listo para recibir una llamada antes.** Los canales de
  llamada necesitan el JWT de Realtime, que crea el relay al arrancar (después de
  cargar la lista); `CallSignaling` lo esperaba con un sondeo de 250 ms. Ahora la
  sesión anónima se **adelanta** (`RelayClient.prepareSession`, sin abrir el
  buzón: sin polling ni Realtime) y el sondeo del token baja a 50 ms. Medido:
  espera del token **500–780 → 297–338 ms**; canales de llamada listos
  **1607–3589 → 1441–1512 ms**.

### Notas
- `StartupTrace` se movió a `lib/core/logging/` (Dart puro) para poder instrumentar
  `infra` sin invertir las dependencias (`app → infra`); se añadieron marcas por
  paso en `openChat`, `relay.start` y el alta del dispositivo.
- Descartado por medición (y revertido): paralelizar `main()` y adelantar el
  almacén local junto a la carga de contactos — ambos **empeoraban**.
- Medido en **Redmi 23100RN82L (Android 15)**, arranques en frío, medianas de 5.
  Detalle en `docs/pe-rendimiento-datos.md` (§4 · PE8 y §5.6).
- `flutter analyze` limpio; **982 tests** en verde.

## [1.0.5+4088] — 2026-10-10

### Corregido
- **Al abrir un chat se veía el principio de la conversación en vez de lo último
  escrito.** El listado no está invertido y el controlador de scroll arrancaba
  en la posición 0 (arriba); como el historial completo se carga recién al abrir
  el chat (PE5), la vista se quedaba en el primer mensaje. Ahora, al terminar de
  cargar el historial, la vista **salta al último mensaje**. Se reintenta en los
  primeros frames porque el `maxScrollExtent` de un `ListView.builder` se
  aproxima hasta que se maqueta todo el contenido.

## [1.0.5+4087] — 2026-10-09

### Cambiado
- **Las fotos de perfil tienen su propio tipo en el almacén.** Antes viajaban y
  se guardaban como `image` y solo se distinguían leyendo el nombre del
  descriptor **descifrado**; por eso la lista de conversaciones tenía que
  descifrar cada foto para saber si era visible (el «armado» de la lista medía
  336–520 ms). Ahora el mensaje se guarda con el tipo **local**
  `MessageContentType.profilePhoto` y la lista lo **salta sin descifrar**, como
  los mensajes de control. El tipo es **solo local**: en el sobre sigue
  viajando como `image` (`messageContentTypeToWire(profilePhoto) → 3`), así que
  las versiones anteriores siguen recibiendo el avatar con normalidad; el
  receptor lo reclasifica al vuelo leyendo el nombre del descriptor. Además,
  una foto de perfil ya **no suma como no leída** (no toca el contador ni el
  orden de la conversación).

### Corregido
- **Se limpia la pila de fotos de perfil acumulada.** Cada arranque reenviaba la
  foto (bug ya corregido) y dejaba cientos de mensajes-foto invisibles en el
  historial. Ahora, al recorrer una fila antigua (guardada como `image`), se
  detecta como foto de perfil, se usa para refrescar el avatar y **se borra**
  junto con su blob (salvo si un saliente aún está pendiente en la cola). La
  pila está al final de cada chat, así que el retroceso la recorre y la limpia.

### Notas
- El código de la columna `content_type` usa un mapa **local** (`local_wire.dart`:
  `profilePhoto → 9`) que reutiliza el del cableado para el resto: **sin
  migración de esquema** (la columna ya es un entero libre) ni cambios de
  protocolo.
- `flutter analyze` limpio; **801 tests** en verde (5 nuevos: `local_wire_test`
  y la reclasificación al recibir en `local_messaging_service_incoming_test`).

## [1.0.5+4086] — 2026-10-09

### Corregido
- **La foto de perfil se reenviaba a todos los contactos en cada arranque.**
  El guardián «ya enviada» (`wasSentTo`) comparaba la huella persistida con una
  recalculada, pero la huella venía de `Object.hashAll`, que Dart **aleatoriza
  en cada proceso**: el mismo contenido daba un valor distinto tras reiniciar,
  así que la comparación nunca coincidía y la foto se volvía a subir a los 5
  contactos (~7 s de datos) una y otra vez. Ahora el guardián usa una huella
  **determinista** (`stableBytesFingerprint`, FNV-1a de 64 bits), estable entre
  arranques. Bloqueado con un test de valor de referencia (golden) que falla si
  la huella vuelve a depender de la semilla del proceso.

### Cambiado
- **Carga ligera de la lista de conversaciones.** La vista previa de cada chat
  ya no arma las 200 filas de la página: retrocede solo lo necesario para
  obtener el último mensaje visible y contar los no leídos (con un tope), y
  publica **un único** `notifyListeners()` al terminar. El retroceso medía
  664–792 ms y baja a 361–502 ms en el Redmi.

### Notas
- `flutter analyze` limpio; **796 tests** en verde (5 nuevos:
  `test/core/codec/byte_utils_test.dart` y el caso de supervivencia del guardián
  tras recargar del disco en `profile_photo_controller_test.dart`).

## [1.0.5+4085] — 2026-10-09

### Corregido
- **La cápsula de grabación se asomaba alrededor del botón de grabar.** El
  overlay de grabación vive montado sobre el input (para poder deslizarse al
  pulsar) y, oculto, se dibuja desplazado a la derecha. El `Stack` no lo
  recortaba —no hay desborde de *layout*, así que no clipea— y la cápsula
  aparecía por fuera del input, sobre el botón. Ahora va dentro de un
  `ClipRRect` con la forma del input. Detectado en dispositivo (semántica):
  el cronómetro oculto se dibujaba en `[975,2237][1054,2290]`, encima del botón
  `[933,2201][1049,2316]`; tras el arreglo deja de pintarse y de exponerse.
- `ChatComposer` es pública (como `CallSlideControl`) para poder probar su
  disposición sin montar la pantalla completa.
- **El título del panel de adjuntos desbordaba con la fuente del sistema
  grande.** La cabecera era un `Row` con `Text` + `Spacer`: con una pantalla
  estrecha (320 dp) y texto ×2.0 el `Row` desbordaba a la derecha (franja
  amarilla/negra). El título pasa a `Expanded` con una línea y puntos
  suspensivos, así que cede espacio en vez de desbordar. Cubierto con un caso
  de test a 320×480 y texto ×2.0.

### Notas
- `flutter analyze` limpio; **791 tests** en verde (26 nuevos: 25 de
  `test/ui/chat_composer_layout_test.dart` y 1 caso más en
  `attachment_panel_layout_test.dart`), que cubren desborde a varios tamaños,
  escalas de texto y el recorte de la cápsula oculta de grabación.

## [1.0.5+4084] — 2026-10-09

### Cambiado (consumo de datos en llamadas)
- **Mensajes de voz con el gesto de WhatsApp.** Antes era pulsar para empezar y
  pulsar para parar; ahora: **mantener pulsado** el micrófono para grabar,
  **soltar** para enviar, **deslizar a la izquierda** para borrar y **hacia
  arriba** para bloquear (la grabación sigue sin mantener el botón y se cierra
  con los botones). Un toque demasiado corto (< 1 s) se descarta. Arranca **al
  instante**: la cápsula y el cronómetro reaccionan con la pulsación y el motor
  de grabación se enciende en paralelo (permiso y carpeta temporal se recuerdan).
  La grabación entra **deslizándose por encima** del input, que se queda montado
  para que la cápsula no cambie de ancho. Las reglas están aisladas y testeadas
  en `lib/domain/chat/voice_record_policy.dart`.
- **`ptime` de Opus a 40 ms** (`kOpusPtimeMs`, inyectado por SDP): la mitad de
  paquetes y **−25 % de datos por llamada**, medido a nivel UID con dos
  dispositivos. Revertible con `--dart-define=QBOLA_OPUS_PTIME_MS=0`.
- **Tope de bitrate de Opus** (`kOpusMaxAverageBitrateBps`, 20 kbps por defecto):
  `maxaveragebitrate` en el `fmtp`, en offer **y** answer. Verificado que
  libwebrtc lo honra (media 28,6 → 16,1 kbps, −44 %; datos de la llamada −25 %).
  Para quitar el tope: `--dart-define=QBOLA_OPUS_MAXAVG_BITRATE=0`.

### Corregido
- **El botón deslizante de la llamada se quedaba trabado.** Al aceptar una
  llamada entrante el control se congelaba a un lado y ya no dejaba colgar: los
  manejadores del gesto quedaban anulados por un `_fired` que **nunca** se
  rearmaba. Ahora el control se rearma **en cada gesto** y al cambiar de modo
  ("Rechazar" → "Cancelar"/"Colgar"). Cubierto con tests de widget.
- **Llamadas que se cortaban solas (`busy`).** Un despertar de llamada del
  **mismo** `callId` que llegaba tarde (relay) o duplicado, con la llamada ya
  conectada, se trataba como invitación nueva y respondía `busy`. Ahora se ignora
  siempre que el `callId` sea el de la llamada en curso.
- **El `ptime` solo se aplicaba a la `offer`**, no a la `answer`: por eso la
  recepción bajaba pero la subida seguía igual. Ahora se aplica a ambas.

### Añadido
- **Diagnóstico de solo-debug** (`_auditStreams`): audita todos los streams RTP y
  los contadores de transporte/par de la llamada.

### Notas
- `flutter analyze` limpio; **765 tests** en verde (incluye los del control
  deslizante, el gesto de grabación y el panel de adjuntos). Detalle de las
  mediciones en `docs/pe-rendimiento-datos.md` §5.4 y §5.5.

## [1.0.5+4083] — 2026-10-09

### Cambiado (latencia al descolgar)
- **Descolgar se refleja de inmediato.** La transición a `connecting` ocurría al
  **final** de `_completeAccept`, después de pedir la credencial TURN (red, hasta
  2 s), abrir el micrófono y negociar el SDP; por eso se seguía viendo «Llamada
  entrante» aunque ya se hubiera descolgado. Ahora el estado cambia al aceptar y
  la negociación de media sigue después: la pantalla muestra «Conectando…» al
  instante y el tono se corta.
- **TURN y micrófono en paralelo.** `_openPeer` esperaba a TURN *antes* de
  `getUserMedia`; ahora se solapan (son independientes) para no sumar sus tiempos.
- **La acción de la notificación ya no espera a la red.** `CallController.start()`
  atendía la acción Aceptar/Rechazar **después** de `_signaling.start()` (que
  puede tardar segundos en obtener el token y suscribir los canales). Ahora se
  atiende primero.
- **Arranque de la sesión en paralelo.** `openChat` abría en serie la BD cifrada,
  la caché de adjuntos y el monitor de conectividad (independientes): ahora en
  paralelo, lo que adelanta el arranque del relay y la llegada de la llamada.
- Tests: **742 en verde**; `flutter analyze` limpio.

## [1.0.5+4082] — 2026-10-09

### Corregido (aceptar desde el aviso) + medición de la apertura de chat
- **Tras aceptar ya no se vuelve a pedir aceptar.** Si la llamada se acepta sin
  tener aún el SDP, la máquina sigue en `ringing` con `acceptPending`; la pantalla
  mostraba **otra vez** el control de responder. Ahora, en ese estado solo se
  ofrece colgar/cancelar y se ve «Conectando…».
- **Un único control deslizante por estado:** hacia la **izquierda** rechaza
  (entrante) o cuelga/cancela (activa/saliente); hacia la **derecha** acepta
  **solo** en la entrante. Se retiró el control anterior de una sola dirección.
- **Medición real (PE6)** con SQLCipher + libsodium reales (host). Abrir una
  conversación **no** está dominado por la base local —lectura del historial
  3-9 ms, reapertura de la BD cifrada 6,5 ms— sino por el **descifrado de los
  cuerpos**: 20 mensajes 17 ms; 200 (tope de página) 113 ms en serie → **70 ms en
  paralelo**. La navegación **no** bloquea: el historial se carga en un
  `post-frame` con `unawaited`, así que el chat abre al instante con lo que ya
  había.
- Tests: **742 en verde**; `flutter analyze` limpio.

## [1.0.5+4081] — 2026-10-09

### Corregido (llamadas · aceptar desde la notificación · controles)
- **Aceptar/Rechazar desde la notificación funcionan siempre.** El plugin de
  notificaciones **no garantiza** entregar la acción a Dart: si Android crea una
  instancia nueva de la activity, su `onAttachedToActivity` solo cancela el aviso.
  Ahora `MainActivity` lee el `actionId` del Intent y lo enruta por el canal
  `com.qbola/call` (determinista); en arranque en frío la acción queda **pendiente**
  y el controlador la recoge con `takePendingAction`.
- **La notificación dice quién llama**, con **Aceptar en verde** y **Rechazar en
  rojo** (`titleColor`, Android 12+). Se actualiza con el nombre real en cuanto la
  app identifica el contacto, sin volver a sonar (`onlyAlertOnce`). El push sigue
  siendo ciego: el primer instante (app cerrada) muestra «Qbolá».
- **No se retira el aviso con la app en segundo plano.** Antes se cancelaba en
  cuanto la llamada existía en la app, dejando al usuario sin forma de aceptar.
- **Un solo control deslizante** en la llamada entrante: botón central; hacia la
  izquierda **cuelga**, hacia la derecha **descuelga**. Con dos acciones de
  accesibilidad para TalkBack.
- **PE6 · abrir una conversación más rápido:** el cuerpo de cada mensaje (lectura
  de blob + descifrado) se resolvía **en serie** (hasta 200 `await`); ahora en
  paralelo conservando el orden.
- Tests: **742 en verde**; `flutter analyze` limpio.

## [1.0.5+4080] — 2026-10-09

### Corregido / Añadido (llamadas · notificaciones e identidad visual)
- **Aceptar y Rechazar desde la notificación de llamada funcionan de verdad.**
  `AppNotifications` no registraba `onDidReceiveNotificationResponse`, así que
  las acciones solo abrían la app y obligaban a aceptar en la pantalla. Ahora la
  respuesta se enruta por `CallActionRouter` hasta el `CallController`, incluida
  la del arranque en frío (`getNotificationAppLaunchDetails`).
- **Una sola aceptación / un solo rechazo.** Las acciones llevan ventana de
  frescura (45 s) y una intención armada que se aplica al sonar; el estado de la
  máquina de estados impide la doble aceptación. Una notificación antigua no
  controla una sesión nueva.
- **Rechazar no abre la pantalla** y retira el aviso. **Colgar** desde el aviso
  persistente de la llamada en curso sigue por el canal nativo `com.qbola/call`.
- **Icono de Qbolá en las notificaciones.** El icono pequeño se resolvía como
  `@mipmap/ic_launcher` (icono adaptativo, no válido como silueta de la barra de
  estado); ahora es un `drawable` monocromo (`ic_stat_qbola`, generado del
  monograma de marca por `tool/generate_brand_assets.dart`) y se conserva en
  release (`keep.xml`).
- **Pantalla de llamada rediseñada** (identidad cubana contemporánea): paleta
  petróleo/turquesa/coral/amarillo, estados reales (llamando, conectando, en
  curso, en espera, ocupado, rechazada, finalizada, error de conexión),
  cronómetro, chip de ruta (P2P/Retransmisión + RTT) y halo ambiental de bajo
  coste.
- **Controles deliberados y accesibles:** deslizar para responder, rechazar y
  colgar; micrófono/altavoz/pausa de un toque con estado visual persistente.
  Cada deslizador expone `Semantics(onTap)` para TalkBack.
- **Tests**: `call_notification_action_test.dart` (enrutador, frescura y acción
  única) y caso de doble aceptación en la máquina de estados. `flutter analyze`
  limpio y suite completa: **742 verdes**.
- Sin cambios en protocolo, cifrado, señalización, ICE/TURN ni audio.

## [1.0.5+2070] — 2026-10-08

### Añadido (diagnóstico del 404 de descarga de adjuntos)
- **Trazas de sesión al firmar.** `SupabaseFileStore` registra, en cada firma de
  URL de adjunto, la sesión del cliente (`uid` y caducidad) antes de la llamada;
  y en el fallo incluye el `uid`. Permite distinguir la causa real del error.
- **Traza de cambios de sesión del relay.** `SupabaseRelayClient` registra los
  eventos de `auth.onAuthStateChange` (alta/baja/refresco) mientras está
  arrancado.

### Notas (hallazgo del diagnóstico · sin cambio de protocolo)
- Storage devuelve **HTTP 400 con `statusCode:"404"` (`NoSuchKey`)** en tres
  casos indistinguibles para el SDK: objeto inexistente, **RLS que deniega** y
  **petición SIN sesión** (el SDK cae a la `anon key`). La política
  `qbola_files_select` (0026) se verificó correcta: con un JWT real del
  destinatario la firma del objeto devuelve 200. La investigación continúa con
  la evidencia de las nuevas trazas.

## [1.0.5+2069] — 2026-10-08

### Añadido (estado en línea / fuera de línea · y limpieza de etiquetas)
- **Presencia real por relay.** Latido propio + consulta del estado de cada
  contacto: `supabase/migrations/0035_relay_presence.sql` añade
  `devices.last_seen_at` y `devices.online_visibility`, con las RPC
  `presence_ping` (publicar/retirar) y `presence_of` (consultar por hint).
  Cliente: `lib/domain/contracts/presence_service.dart`,
  `lib/infra/presence/supabase_presence_service.dart`,
  `lib/app/presence_controller.dart` (+ `PresenceScope`, montado sobre
  `MaterialApp` como `CallScope`).
- **UI**: punto verde **«En línea»** en la lista de chats, en Contactos y en el
  encabezado de la conversación («En línea» / «Última vez hace …»). Respeta el
  ajuste **Privacidad → Estado en línea** (Todos / Solo mis contactos / Nadie);
  con «Nadie» no se publica nada y no se dibuja.
- **Quitadas las etiquetas de verificación** «Verificado» y «Verificación
  pendiente» en **Contactos** y en el **chat**. Se mantiene el aviso rojo
  **«Identidad modificada»** (sigue bloqueando el envío hasta re-verificar).
- **Tests**: 3 nuevos (ventana de «en línea», visibilidad «nadie» y latidos de
  arranque/pausa/parada). Doc: `docs/presence.md`.

## [1.0.5+2068] — 2026-10-08

### Corregido (foto de perfil en la lista de chats · reaplicado)
- Se **reaplica** el arreglo anunciado en `1.0.5+2066`: la lista de chats vuelve
  a pasar el `avatarImage` del contacto (`lib/ui/shell/chats_screen.dart`). La
  edición se había perdido (solo sobrevivió el listener de `profilePhoto`), por
  lo que la foto seguía viéndose **solo** dentro de la conversación.

## [1.0.5+2067] — 2026-10-08

### Interno (diagnóstico de descargas de adjuntos)
- Al fallar la descarga, se registra en el log la **ruta del objeto** y el
  **paso** que falla (firma de la URL o GET), para distinguir "objeto
  inexistente" de "política de Storage denegada"
  (`lib/infra/storage/supabase_file_store.dart`).

## [1.0.5+2066] — 2026-10-08

### Corregido (foto de perfil en la lista de chats)
- **La foto de perfil del contacto ahora aparece también en la lista de chats**
  (`lib/ui/shell/chats_screen.dart`), igual que dentro de la conversación y en
  Contactos. El tile ya aceptaba `avatarImage`; faltaba aportarlo y escuchar
  `profilePhoto` para repintar al recibir la foto.
- **Tests**: 2 nuevos (`QbolaChatTile` con y sin `avatarImage`).

## [1.0.5+2065] — 2026-10-08

### Añadido (carpeta «Qbola Descargas» y Multimedia por tipo)
- **Carpeta pública «Qbola Descargas»** en la raíz del almacenamiento del
  teléfono (`/Qbola Descargas/<tipo>/`), donde se guardan los archivos que el
  usuario descarga. Servicio `lib/infra/storage/qbola_downloads.dart`; los
  nombres no se sobrescriben (se añade « (n)») y se sanean.
- **Permiso «Acceso a todos los archivos»** (Android 11+): el puente nativo
  (`com.qbola/platform`) expone `hasAllFilesAccess` / `requestAllFilesAccess`,
  que abre los ajustes del sistema. En Android 10 se usa
  `requestLegacyExternalStorage`.
- **Subcarpetas por tipo** (misma estructura en el teléfono y en la app):
  `fotos`, `videos`, `audio`, `documentos` y `apps`
  (`lib/domain/models/media_category.dart`).
- **Multimedia de cada conversación** (`lib/ui/chat/chat_media_screen.dart`,
  antes un marcador vacío): muestra los archivos **compartidos** (enviados y
  recibidos) en carpetas por tipo, con tamaño, fecha y sentido. Al abrir uno se
  descarga, se guarda en «Qbola Descargas» (y en la galería si es foto o vídeo)
  y se abre con el visor interno.
- **Clasificación pura y testeable** (`lib/ui/media/media_catalog.dart`):
  reutiliza el Sistema Visual de Tipos de Archivo para separar documentos de
  audio/vídeo/fotos/apps por extensión. `mimeTypeForFile` centraliza el MIME por
  extensión (antes duplicado en el chat).
- **Tests**: 12 nuevos (clasificación/agrupación y servicio de descargas);
  `flutter analyze` limpio y suite completa: **696 verdes**.

## [1.0.5+2064] — 2026-10-08

### Cambiado (foto de perfil automática · `@usuario` automático)
- **La foto de perfil ahora se reparte sola** por E2E a los contactos que marca
  la visibilidad: al elegirla o cambiarla, al cambiar la visibilidad y cuando se
  agrega un contacto. Antes había que abrir «Mi foto de perfil» y pulsar
  **Compartir** a mano (y la visibilidad por defecto era *Nadie*), por lo que en
  el otro dispositivo no se veía nada.
- **Visibilidad por defecto = «Solo mis contactos»** (antes *Nadie*).
- **Editar la foto desde el avatar**: en Perfil, tocar el avatar (las iniciales)
  abre una hoja para elegir/cambiar/quitar la foto y elegir **quién la ve**. Se
  retira la pantalla y la entrada **«Mi foto de perfil»** (Ajustes y Perfil).
- Los **mensajes técnicos de la foto** (`qbola-avatar.jpg`) ya **no aparecen** en
  la conversación: se ocultan en ambos extremos y no cuentan como no leídos
  (tampoco ensucian el preview de la lista de chats).
- **El `@usuario` se publica automáticamente**: se elimina el botón «Publicar mi
  nombre». Se publica al crear la identidad, al arrancar la app y al abrir «Mi
  nombre» (reintento si el alta falló sin red). El interruptor **«Permitirme ser
  encontrado»** sigue mandando la visibilidad: al desactivarlo, el servidor
  responde «no existe» y dejas de ser encontrable.
- Tests actualizados (visibilidad por defecto); `flutter analyze` limpio y suite
  completa: **684 verdes**.

## [1.0.5+2063] — 2026-10-08

### Añadido (registro de llamadas)
- **Bitácora local de llamadas** (`lib/domain/models/call_log.dart`,
  `lib/infra/storage/call_log_store.dart` → `call_log.json`,
  `lib/app/call_log_controller.dart`): una entrada por llamada terminada con
  sentido (saliente/entrante), resultado (hablada, perdida, rechazada, ocupado,
  cancelada, sin respuesta, fallida) y duración. Máximo 500 entradas, más
  reciente primero, idempotente por `callId`.
- El `CallController` **registra cada llamada al terminar** (estados terminales:
  colgar, rechazar, ocupado, timeout, fallo), deduciendo el resultado con
  `callOutcomeFrom(...)` y la duración hablada capturada antes del teardown.
- **Pestaña Llamadas**: reemplaza el estado vacío por la lista de llamadas con
  avatar, nombre, sentido/resultado, hora (`HH:mm` hoy · «Ayer» · `d/M`) y un
  botón para **volver a llamar**; tocar la fila abre la conversación.
- **Registro en la conversación**: las llamadas se intercalan como líneas de
  sistema en la línea de tiempo de mensajes (icono de sentido + descripción +
  hora), sin tocar el protocolo ni el transporte E2E.
- **Tests**: 22 nuevos — modelo (`formatCallDuration`, `callOutcomeFrom`,
  `description`), almacén (round-trip, recorte a `maxEntries`, archivo corrupto,
  `clear`) y controlador (carga, prepend, idempotencia, filtro por contacto,
  `clear`).
- `flutter analyze` limpio y suite completa: **684 verdes** (3 fallos flaky de
  infraestructura E2E/DB bajo ejecución paralela, verdes en aislamiento).

## [1.0.5+2062] — 2026-10-08

### Añadido (anti-spam y tests · FASE 7 y FASE 8)
- **Política anti-spam de solicitudes de contacto**
  (`lib/domain/contact/contact_request_policy.dart`, lógica pura): **cooldown de
  24 h por identidad** (no se repite una solicitud a la misma persona aunque la
  elimines o la bloquees) y **límite de 20 solicitudes nuevas por ventana de
  24 h**. El receptor siempre puede bloquear.
- **Registro local** de solicitudes enviadas
  (`lib/infra/storage/contact_request_store.dart`, `contact_requests.json`),
  serializado y en UTC.
- `OnboardingController.requestContact` ahora responde con un resultado
  explícito (`ContactRequestResult`): enviada · ya es contacto · cooldown (con
  tiempo restante) · límite · error. La pantalla explica cada caso.
- **Tests (FASE 8)**: 13 nuevos — política (todas las ramas, incluido el borde
  del cooldown y que el cooldown gana al límite) y almacén (round-trip,
  reemplazo, archivo corrupto, `clear`). El lado receptor (remitente desconocido
  → contacto pendiente) ya estaba cubierto.
- `flutter analyze` limpio y suite completa: **662 verdes**.

## [1.0.5+2061] — 2026-10-08

### Cambiado (solicitud de contacto · FASE 5)
- **"Buscar por @usuario" ahora envía una solicitud de contacto** en lugar de
  guardar el contacto como verificado. Se muestra la identidad encontrada
  (nombre + huella) y un botón **"Solicitar contacto"**.
- **Nuevo estado de contacto `requested`**: se agregó la identidad **para
  conversar** pero **sin verificar** en persona; aparece en la lista de Chats con
  el compositor normal (no como solicitud entrante) y con el indicador de
  «sin verificar».
- **Una solicitud por identidad**: si ya es contacto, no se vuelve a pedir (el
  botón pasa a "Ya es contacto"), como primera barrera anti-spam.
- El **primer mensaje es la solicitud**: quien la recibe la ve como contacto
  **pendiente** (con Aceptar/Bloquear), reutilizando el flujo `pending` y la
  infraestructura E2E ya existentes. No se duplica ni identidad, ni contactos, ni
  E2E, ni transporte.
- `ContactStatus.requested` (wire 6) y `ContactSource.username` (wire 4); el
  codec del vault los persiste. Sin cambios en el protocolo de sobres.
- Se retira `OnboardingController.codeForCard()` (ya no se reutiliza el alta por
  QR desde la búsqueda).
- `flutter analyze` limpio y suite completa: **649 verdes**.

## [1.0.5+2060] — 2026-10-08

### Añadido (foto de perfil · FASE B)
- **Mi foto de perfil**: se elige o cambia desde **Perfil** y desde **Ajustes**
  (Cuenta). Se guarda en el dispositivo y se muestra en tu avatar. Nueva pantalla
  `lib/ui/settings/profile_photo_screen.dart`.
- **Visibilidad con 4 opciones**: *Todos los que me agreguen · Solo mis contactos
  · Solo los que yo elija · Nadie*, con selección contacto a contacto.
- **Entrega E2E**: la foto se envía con el **envío de archivos cifrado** que ya
  existía (objeto en el relay ciego + descriptor dentro del sobre). Para que el
  receptor la reconozca **sin tocar el protocolo** (tarjeta y payload congelados),
  se marca con el nombre de archivo reservado `qbola-avatar.jpg`.
- **Recepción**: al llegar una foto marcada, se guarda como **avatar del
  contacto** (almacén local `profile/contacts/<id>.jpg`) y se muestra en la lista
  de Contactos y en la cabecera del chat.
- **Sin reenvíos innecesarios**: se recuerda a quién se envió la foto actual; al
  cambiarla se invalida y se vuelve a repartir. Tope de 2 MB por foto.
- Artefactos: `lib/domain/models/profile_photo.dart`,
  `lib/infra/storage/profile_photo_store.dart`,
  `lib/app/profile_photo_controller.dart`, envío/recepción en
  `lib/app/conversations_controller.dart` y wiring en `QbolaShell`.
- Sin cambios en protocolo, cifrado ni transporte. `flutter analyze` limpio y
  suite completa: **648 verdes** (9 tests nuevos).

## [1.0.5+2059] — 2026-10-08

### Cambiado (nombre único = alias = @usuario — FASE A)
- **Un solo nombre**: el alias de la tarjeta firmada y el `@usuario` pasan a ser
  **el mismo valor**. Se elige en el alta, se ve y se cambia en Ajustes y en
  Perfil, y es con el que te encuentran.
- **Alta (onboarding)**: el paso "Tu alias" es ahora **"Tu nombre"** (reglas del
  `@usuario`: 3–32, letras/números/`_`), con interruptor **"Permitirme ser
  encontrado"** activo por defecto y publicación en el relay al crear la
  identidad. Si no hay red o el nombre está ocupado, el alta **no se bloquea**:
  se avisa y se puede reintentar en Ajustes → Mi nombre.
- **Ajustes**: la fila "Mi alias" y la "@usuario" se fusionan en una sola
  **"Mi nombre"** (Cuenta) con el estado en vivo (visible/oculto/sin publicar).
- **Perfil**: muestra el nombre y su `@usuario` con el estado, y da acceso a
  gestionarlo.
- **Nueva pantalla "Mi nombre"** (`lib/ui/settings/name_screen.dart`, sustituye a
  `username_screen.dart`): cambiar el nombre, activar/desactivar la
  descubribilidad, copiar, compartir y liberar.
- **`OnboardingController.changeName()`**: cambio **atómico** — publica el
  nombre con una tarjeta re-firmada que aún no se guarda y solo persiste la
  identidad renombrada si el servidor lo acepta (nunca queda alias sin
  `@usuario`). Sustituye a `renameIdentity`.
- **`UsernameController.adopt()`** para adoptar el estado ya aplicado por el
  cambio atómico (refresca la caché) y `messageForStatus()` ahora es público.
- Las claves, el ID y la huella digital **no** cambian al renombrar. Sin cambios
  en protocolo, cifrado ni transporte. `flutter analyze` limpio y suite
  completa: **639 verdes**.

## [1.0.5+2058] — 2026-10-08

### Añadido (UI · descubrimiento por @username — FASE 4)
- **Ajustes → Privacidad → "Mi @usuario"**: nueva pantalla
  (`lib/ui/settings/username_screen.dart`) para crear o cambiar el nombre,
  activar/desactivar la **descubribilidad** (OFF por defecto), copiarlo al
  portapapeles, compartirlo por la hoja del sistema y liberarlo (con
  confirmación). Muestra en vivo el estado en la fila de Ajustes.
- **Agregar contacto → "Buscar por @usuario"**: nueva pantalla
  (`lib/ui/onboarding/search_username_screen.dart`) que resuelve un nombre
  **exacto** a la `IdentityCard` firmada y reutiliza el flujo de verificación y
  confirmación existente (`AddContactScreen`). Los casos "no existe / no
  descubrible" responden lo mismo; se distinguen `limited` (límite) y
  `unavailable` (red).
- **`OnboardingController`** expone un único `UsernameController` para toda la
  sesión y `codeForCard()` (código `qbola:card:` de una tarjeta ya verificada);
  se libera en `dispose`.
- Sin cambios en el protocolo, el cifrado ni el transporte. `flutter analyze`
  limpio y suite completa: **636 verdes**.

## [1.0.5+2057] — 2026-10-08

### Añadido (cliente · descubrimiento por @username — FASE 2 y FASE 3)
- **`lib/domain/username/username_policy.dart`**: espejo Dart de la política del
  servidor (longitud 3–32, juego `a-z0-9_`, sin `__`, sin solo dígitos, 39 palabras
  reservadas) y `normalizeUsername` (quita `@`, minúsculas, NFKC por trim).
- **`lib/domain/models/username.dart`**: `OwnUsername`, `UsernameResolution`,
  `UsernameLookup` y los enums de estado (`UsernameActionStatus`,
  `UsernameLookupStatus`) que la UI consumirá en FASE 4.
- **`lib/domain/contracts/username_service.dart`**: puerto `UsernameService`
  (`mine` / `publish` / `release` / `resolve`).
- **`lib/infra/username/supabase_username_service.dart`**: implementación sobre el
  relay; firma Ed25519 con los mensajes canónicos de `0031` y resolución vía la
  Edge Function `username-resolve` (429 → `limited`).
- **`lib/infra/username/username_cache.dart`**: caché local `username → tarjeta`
  con TTL de 24 h; al leer **re-verifica la firma** de la tarjeta antes de confiar
  en ella y **no** cachea los "no encontrado".
- **`lib/app/username_controller.dart`**: `ChangeNotifier` que orquesta `mine` /
  `publish` (validación local sin llamada al servidor) / `release` / `resolve`
  (caché primero) / `invalidate`.
- **Migración `0033_username_mine.sql`**: RPC `username_mine()` (`SECURITY
  DEFINER`) que devuelve el `@username` de la identidad enrolada de la sesión.
- **Migración `0034_username_mine_tests.sql`**: 6 casos de servidor. **Aplicadas y
  verdes** en el Supabase del proyecto.
- **Cableado** en `lib/app/app_services.dart` (cliente Supabase del relay
  compartido + `SupabaseUsernameService` + `UsernameCache`).
- **25 tests** nuevos (política, caché y controlador). Suite completa: **636
  verdes** y `flutter analyze` limpio.
- Sin cambios en el protocolo, el cifrado ni el transporte. Todavía **sin UI**
  (llega en FASE 4).

## [1.0.5+2056] — 2026-10-08

### Añadido (servidor · descubrimiento por @username — FASE 0 y FASE 1)
- **FASE 0 (auditoría)** en `docs/username-discovery.md`: especificación congelada,
  auditoría del proyecto real (identidad, contactos, Contact Vault, QR, esquema
  Supabase y RLS), arquitectura propuesta, riesgos y plan por fases.
- **Migración `0031_username_discovery.sql`**: tablas `usernames`,
  `username_releases`, `username_lookup_rate` y `username_reserved`; RLS activado
  **sin políticas** (nadie puede listar ni consultar) y RPCs `SECURITY DEFINER`:
  `username_publish` / `username_release` (firmadas con Ed25519 y atadas a la
  identidad enrolada en `devices`), `username_resolve` y `username_rate_take`
  (solo `service_role`). El `@username` se ancla a la **clave pública Ed25519**,
  no a la sesión anónima. `discoverable` por defecto **false** (privacidad).
- **Migración `0032_username_discovery_tests.sql`**: 21 casos de servidor
  (normalización, unicidad, política, firma, descubribilidad, cooldown, límite de
  cambios, RLS de `authenticated`/`anon` y rate limit). **Aplicadas y verdes** en
  el Supabase del proyecto.
- **Edge Function `username-resolve`**: resolución por nombre **exacto** con
  límites por cuenta e IP y **respuesta uniforme** (`discoverable=false` es
  indistinguible de inexistente); devuelve la `IdentityCard` firmada.
- **`tool/generate_username_vectors.dart`**: vectores (tarjetas + firmas) para los
  tests de servidor, con las identidades de prueba de T4.
- Sin cambios en el código de la app (ni protocolo, ni cifrado, ni transporte).
  La Edge Function requiere `supabase functions deploy username-resolve`.

## [1.0.5+2055] — 2026-10-08

### Añadido (envío de archivos: porcentaje de subida)
- **Progreso real de subida** al enviar un adjunto grande, igual que la descarga:
  la tarjeta muestra «Enviando… X %» con un anillo determinado.
- **Subida por streaming** (`SupabaseFileStore._uploadStreamed`): se replica el
  `multipart/form-data` del SDK de Supabase con `HttpClient` para poder **contar
  los bytes** entregados. Si el transporte propio falla, se reintenta una sola vez
  con el SDK (`uploadBinary`, sin progreso): la corrección del envío manda.
- **Contrato**: `FileTransfer.upload` acepta `onProgress` (nuevo typedef
  `FileUploadProgress`); es opcional, así que quien no lo use no cambia.
- **Burbuja inmediata** (`ConversationsController.sendFile`): al elegir un archivo
  aparece al instante una burbuja **provisional** (id `upload-N`, estado
  `sending`) con el avance; al terminar se sustituye por el mensaje real y, si
  falla, se retira mostrando el aviso de siempre. Solo se avisa cuando cambia el
  porcentaje entero (evita reconstruir por cada fragmento de 64 KiB).
- Sin cambios de protocolo ni de cifrado (el relay sigue viendo solo ciphertext).
- Tests: `test/ui/file_message_bubble_test.dart` (subida) y
  `test/infra/storage/upload_multipart_test.dart`.

## [1.0.5+2054] — 2026-10-08

### Añadido (FV7 · visores de APK y SVG)
- **`ApkViewer`** (`lib/ui/viewer/apk_viewer.dart`): al tocar un APK se muestra una
  **ficha** (sello APK, nombre, tamaño, «Aplicación Android») y la acción
  **Instalar**. La instalación la sigue haciendo **Android** (escribe el APK en un
  temporal y delega en el instalador del sistema, con sus permisos y advertencias;
  nunca silenciosa).
- **`SvgViewer`** (`lib/ui/viewer/svg_viewer.dart`): renderiza el SVG a pantalla
  completa con **zoom/arrastre** y **conmutador de fondo claro/oscuro** (útil para
  iconos monocromos). Render offline con `flutter_svg`, sin WebView.
- **Sistema visual**: `.svg` (por MIME `image/svg+xml` o extensión) se clasifica
  como **imagen con sello** (`SVG`), no como miniatura raster (que no sabría
  decodificar un vector).
- Ambos registrados en `buildQbolaFileViewers()`. Sin cambios de protocolo ni
  cifrado; reciben los bytes ya descifrados.
- Dependencia nueva: `flutter_svg`. Tests: `test/ui/file_viewers_fv7_test.dart`.

## [1.0.5+2053] — 2026-10-08

### Añadido (FV6 · visor de comprimidos ZIP/RAR/7Z)
- **`ArchiveViewer`** (`lib/ui/viewer/archive_viewer.dart`), registrado en
  `buildQbolaFileViewers()`: al tocar un comprimido se muestra su **contenido**
  (árbol de carpetas y ficheros) **sin descomprimir** — más seguro y más rápido
  (sin extracción ni escritura a disco). No toca protocolo, cifrado ni
  almacenamiento: recibe los bytes ya descifrados.
- **Lector `archive_reader.dart`**: lee la **tabla de contenidos** de un ZIP
  (por firma `PK`, no por extensión) con `ZipDecoder` y arma un árbol plano
  (carpetas primero, ordenadas, con profundidad); las carpetas que el ZIP no
  declara se deducen de las rutas. Límites: 5000 entradas y 64 MiB de origen.
- **Parseo en el hilo de UI a propósito**: de un comprimido solo se lee la tabla
  de contenidos (barata) y así se evita **duplicar** en un isolate un búfer que
  puede ser grande (prioridad del proyecto: memoria y datos).
- **RAR/7Z**: el paquete `archive` no trae decodificador puro en Dart, así que se
  avisa («todavía no se puede leer dentro de Qbolá») y se ofrece **abrir con el
  sistema**. Queda pendiente evaluar una dependencia si se quieren leer dentro.
- Tests: `test/ui/file_viewers_fv6_test.dart`. Suite completa verde.

## [1.0.5+2052] — 2026-10-08

### Añadido (lista de conversaciones · vista previa por tipo + no leídos)
- **Vista previa por tipo del último mensaje** (`lib/ui/components/chat_preview.dart`):
  la lista ya no muestra siempre el texto crudo. Ahora resume el mensaje según su
  contenido: `🎤 Mensaje de voz`, `🖼️ Foto`, `🎬 Vídeo`, `👤 Contacto` y, para
  adjuntos, `icono + nombre` reutilizando el **Sistema Visual de Tipos de Archivo**
  (`📄 presupuesto.pdf`, `📎 proyecto.zip`, `📱 app.apk`, `🎵 cancion.mp3`).
  Sin tocar el protocolo ni `MessageContentType`.
- **Énfasis de no leídos** en `QbolaChatTile`: cuando la conversación tiene
  mensajes sin leer, el nombre y la última línea se muestran en negrita y a color
  pleno (y la hora en color de marca), además del contador ya existente. La lista
  se mantiene sobria: sin colores estridentes.
- Marcar como leído al entrar al chat ya estaba (no cambia).
- Tests: `test/ui/chats_list_test.dart`. Suite completa verde.

## [1.0.5+2051] — 2026-10-08

### Cambiado (PE5 · arranque de la lista de chats — arreglo de fondo)
- **Carga ligera al arrancar.** `ConversationsController._loadPersisted()` ahora
  carga **solo el último mensaje** por conversación (`byConversation(limit: 1)`),
  suficiente para el preview y el contador de no leídos de la lista. Antes
  decodificaba hasta **200 mensajes por conversación** (lectura de blob +
  descifrado AEAD de todas) antes del primer pintado útil.
- **Historial perezoso.** Nuevo `ensureHistoryLoaded(Contact)`: al **abrir** un
  chat (desde `chat_screen.dart`) se carga el historial completo (`_pageSize`) y se
  reconstruyen los mensajes de esa conversación; se recuerda en
  `_fullyLoadedContacts` para no repetirlo. Ante fallo, la marca se retira para
  poder reintentar.
- **Aviso incremental** por conversación al cargar (la lista aparece
  **progresivamente**) y mapa `_conversationIdByContact` para resolver el historial
  bajo demanda sin recorrer todo.
- Efecto: la lista de chats se ve **enseguida** al abrir la app.
- Sin cambios de protocolo ni de cifrado. Suite completa verde.

## [1.0.5+2050] — 2026-10-08

### Cambiado (PE5 · arranque de la lista de chats — paso 1)
- **Aviso incremental al cargar conversaciones.** `ConversationsController._loadPersisted()`
  ahora notifica a medida que **cada** conversación termina de cargar, en lugar de
  esperar a decodificar **todas**. La lista de chats aparece **progresivamente** en
  cuanto hay la primera, en vez de quedar vacía hasta el final del arranque.
- Documentado como **PE5** en `docs/pe-rendimiento-datos.md` §4 (síntoma reportado,
  causa esperada y camino propuesto: carga ligera para la lista + historial
  perezoso, y no re-decodificar todo en cada mensaje entrante).
- Sin cambios de protocolo ni de cifrado. Suite completa verde.

## [1.0.5+2049] — 2026-10-08

### Cambiado (PE3 · criptografía de adjuntos fuera del hilo de UI)
- **Isolate trabajador de larga vida** (`CryptoWorker`, `lib/infra/crypto/`): carga
  libsodium **una sola vez** y ejecuta la criptografía **pesada** fuera del hilo
  principal. Verificado: produce resultados **idénticos** al proveedor síncrono
  (mismos ciphertexts BLAKE2b/AEAD), con concurrencia por id y propagación de
  errores de autenticación.
- **Alcance deliberado**: se mueve el AEAD y el hash BLAKE2b de **adjuntos**
  (hasta ~50 MiB) en la caché de adjuntos y en el almacén de archivos de Supabase.
  Los **sobres E2E** (≤ 64 KB) siguen en el hilo de UI: su coste es despreciable.
- **Opt-in y con respaldo**: la caché y el almacén aceptan el worker como
  parámetro opcional; si no está, usan el proveedor en línea (los tests existentes
  no cambian). Se crea una instancia y se comparte desde `AppServices`.
- **Sin cambios de protocolo, cifrado ni contratos**: se usan las mismas
  primitivas y parámetros.
- Tests: `test/infra/crypto/crypto_worker_test.dart`. Suite completa verde.

## [1.0.5+2048] — 2026-10-08

### Cambiado (PE2 · coalescer avisos de la UI)
- **`ConversationsController.notifyListeners()` coalesce** los avisos: varios
  cambios dentro del mismo turno del bucle de eventos (p. ej. una ráfaga de
  acuses de entrega/lectura o de estados de outbox) producen **una sola**
  reconstrucción de la pantalla, en lugar de una por evento. El estado interno se
  actualiza igual (solo se difiere el aviso al microtask siguiente) y no se avisa
  tras `dispose()`.
- Sin cambios de protocolo ni de cifrado. Suite completa verde.

## [1.0.5+2047] — 2026-10-08

### Cambiado (PE4 · base de datos y memoria)
- **Índices secundarios** en la BD local (migración **v5**, aditiva e idempotente
  con `CREATE INDEX IF NOT EXISTS`): `messages(conversation_id, seq)`,
  `conversations(last_message_at)`, `outbox(state, next_attempt_at)`,
  `outbox(expires_at)`, `delivery_receipts(envelope_id)`,
  `trust_events(contact_id, at)`, `quarantine_envelopes(quarantine_expires_at)` e
  `(identity_fingerprint)`. Antes: escaneo completo en los filtros/orden.
- **N+1 del outbox resuelto.** Al reconstruir conversaciones, el estado de los
  mensajes salientes se resuelve con **una sola consulta** (`OutboxRepository.all()`
  → mapa por `messageId`) en vez de una consulta por mensaje.
- **Miniaturas a resolución de pantalla.** La imagen de la burbuja decodifica a
  `260 px × DPR` (`cacheWidth`/`cacheHeight`) en vez de a resolución completa;
  menos memoria con muchas imágenes en la lista.
- Sin cambios de protocolo ni de cifrado. Suite completa verde.

## [1.0.5+2046] — 2026-10-08

### Cambiado (PE2 · arranque y UI)
- **Ajustes: lectura única del archivo.** `SettingsController.load()` lee
  `settings.json` **una vez** (1 lectura + 1 `jsonDecode`) en lugar de **21**
  lecturas + 21 `jsonDecode` del mismo archivo antes del primer frame.
  `SettingsStore.readAll()` expone la lectura en lote.
- **Lista de chats virtualizada.** `chats_screen` pasa de `ListView` (todos los
  tiles construidos de golpe) a `ListView.builder` sobre una secuencia mixta de
  encabezados y conversaciones (`_ChatRow`).
- **Getter `conversations` con caché.** Deja de reconstruir y reordenar la lista
  en cada acceso desde los builds; se invalida en cada `notifyListeners()`.
- Sin cambios de protocolo ni de cifrado. Suite completa verde.
- Pendiente de PE2 (más invasivo): acotar el alcance de `notifyListeners()` para
  no reconstruir la pantalla completa en cada acuse/estado de outbox.

## [1.0.5+2045] — 2026-10-08

### Cambiado (PE1 · red y latencia: mensajes y llamadas)
- **`fetch` del relay con `.limit` (200)**: no traer colas enormes de golpe; con
  `order by created_at` + ACK que borra lo entregado, los ciclos siguientes traen
  el resto (converge).
- **Polling adaptativo** (`SupabaseRelayClient`): cadencia autocontenida en vez de
  `Timer.periodic` fijo.
  - **Poke de Realtime = camino rápido**: cada aviso dispara un `fetch` inmediato y
    devuelve la cadencia al intervalo base.
  - En reposo y **con el canal Realtime suscrito**, el polling se espacia hasta
    **30 s** (ahorro de datos/batería) sin subir la latencia; sin Realtime se
    mantiene en 3 s.
  - **Backoff exponencial ante errores** (hasta 60 s) para no martillar el relay.
- **Señalización de llamadas**:
  - Canales suscritos **en paralelo** al arrancar (antes secuencial: N × espera).
  - `send()` **asegura el canal bajo demanda**: una llamada justo tras arrancar (o
    al volver del segundo plano) ya no se pierde por «contacto sin suscribir».
- Sin cambios de protocolo, cifrado ni RLS. Tests de relay y llamadas verdes;
  suite completa verde.

## [1.0.5+2044] — 2026-10-08

### Añadido (File Experience · FV5 — visores de Office DOCX/XLSX/PPTX)
- **Nueva familia visual `FileVisualFamily.office`** (aditiva, FV5.0). DOC/DOCX/ODT,
  XLS/XLSX/CSV/ODS y PPT/PPTX/ODP pasan a `office` **conservando color y glifo**
  (Word azul, Excel verde, PowerPoint naranja). Sin cambios de protocolo.
- **DOCX** (`docx_reader.dart`, `docx_viewer.dart`): parser **puro** propio sobre
  `archive`+`xml` que extrae encabezados (Heading 1–6/Title), párrafos con
  **negrita/cursiva/subrayado**, listas, **tablas** e **imágenes embebidas**;
  `DocxReaderPage` con toggle claro/oscuro de sesión.
- **XLSX / CSV** (`sheet_reader.dart`, `sheet_viewer.dart`): parser propio que lee
  hojas y valores (cadenas compartidas, inline, números, booleanos) y CSV con
  detección de separador y comillas; `SheetPage` con **cuadrícula virtualizada**
  (solo filas visibles), cabecera de columnas, números de fila y selector de hoja.
- **PPTX** (`pptx_reader.dart`, `pptx_viewer.dart`): parser propio que extrae
  **texto por forma e imágenes** por diapositiva, respetando el orden de
  `sldIdLst`; `PptxPage` paginada (swipe) con indicador de página.
- **Parseo fuera del hilo de UI** (isolate) y **límites de memoria** acotados
  (16 MiB de origen; topes de bloques/filas/columnas/celdas/diapositivas/imágenes).
  Por encima, o si el formato no es válido → aviso con **«Abrir con el sistema»**
  (sin romper el fallback histórico). Fuera de alcance (documentado): edición,
  fidelidad *pixel-perfect*, fórmulas, gráficos, animaciones, formatos binarios
  antiguos (`.doc/.xls/.ppt`) y OpenDocument.
- Registro en `buildQbolaFileViewers()` en orden `DocxViewer, SheetViewer,
  PptxViewer` (antes del fallback). Nuevas dependencias **directas** `archive` y
  `xml` (ya presentes como transitivas: sin peso binario nuevo).
- Sin cambios en caché, relay, E2E, descarga, protocolo, Supabase ni TURN.
- Tests: `docx_reader_test.dart`, `sheet_reader_test.dart`,
  `pptx_reader_test.dart`, `file_viewers_fv5_test.dart` + ajuste de
  `file_type_visual_test.dart` y `file_viewers_fv4_test.dart`. Suite completa verde.

## [1.0.5+2043] — 2026-10-08

### Añadido (File Experience · FV4.4 — búsqueda en el lector de texto)
- **Búsqueda dentro del visor** (`TextReaderPage`, `text_reader.dart`): botón
  **Buscar** en la barra superior que abre un campo; contador **«N de M»**;
  **Anterior** / **Siguiente** con recorrido **circular**; **resaltado** de todas
  las coincidencias (la actual con color propio) y **desplazamiento automático**
  a la coincidencia; **cerrar** restaura el visor sin alterar el documento.
- La comparación **no distingue mayúsculas** y opera **solo sobre el texto ya
  cargado**: en vista parcial (> 1 MiB) busca únicamente en la ventana cargada,
  nunca en lo no leído.
- Aplica a **TXT, JSON y código** (los tres comparten `TextReaderPage`).
- Tests: `test/ui/file_viewers_fv4_4_test.dart` (contador, next/prev circular,
  «0 de 0», case-insensitive, auto-scroll, cerrar conserva el documento, vista
  parcial no busca fuera de la ventana).
- **FV4 (FV4.0–FV4.4) queda cerrado:** `flutter analyze` sin issues y suite
  completa verde.

## [1.0.5+2042] — 2026-10-08

### Cambiado (mensajería · color de las plequitas de "leído")
- Las **✓✓ de "leído"** de los mensajes salientes pasan del índigo claro (que se
  confundía con la burbuja azulada) a **violeta `#8B5CF6`** (`QbolaPalette.violet500`),
  más magenta que la burbuja: se lee como morado y se distingue del estado
  "entregado". Sin cambios de lógica.

## [1.0.5+2041] — 2026-10-08

### Añadido (mensajería · responder, recibos E2E y reenviar múltiple)
- **Responder (citar) mensajes.** Deslizar una burbuja hacia la derecha (o
  mantener pulsado) la cita; el compositor muestra la cita y el envío incluye el
  `replyTo` del mensaje original. La cita se dibuja sobre el contenido en las
  burbujas de texto, audio y archivo (`ChatQuote`). El `replyTo` ya viajaba en el
  payload E2E; ahora se expone en el envío (`createOutgoing`/`sendText`/
  `sendAudio`/`sendFile`) y en `ChatMessage`.
- **Recibos E2E de entrega y lectura (T8).** Nuevo `MessageContentType.receipt`
  (wire **8**, extensión de protocolo; viaja cifrado como un sobre normal, sin
  cambios en el relay).
  - El receptor acusa **entrega** al recibir un mensaje nuevo y **lectura** al
    abrir la conversación (respeta el ajuste *Recibos de lectura* de Ajustes).
  - El emisor marca el mensaje como `delivered`/`read` en la cola de salida y lo
    refleja en la UI: **✓✓ gris** al entregar y **✓✓ morado** (marca) al leer.
  - `MessageReceipt` (descriptor JSON), `IncomingReceipt` + stream
    `MessagingService.incomingReceipts`. Los acuses son mensajes de **control**:
    no aparecen en el chat, no reordenan la conversación ni suman no leídos.
- **Reenviar a varios contactos.** El selector de reenviar pasa a ser **múltiple**
  (casillas + contador); los adjuntos/audios se preparan una sola vez y se
  reenvían a cada destino (antes: un único contacto).
- Sin cambios de protocolo más allá del nuevo contentType 8; sin migraciones de
  relay. Tests: `message_receipt_test.dart`, mapa de contentType actualizado en
  `envelope_codec_v1_test.dart`; suite completa verde.

## [1.0.5+2040] — 2026-10-08

### Añadido (File Experience · FV4 — visores de texto, JSON y código)
- **FV4.0 · Nueva familia visual `FileVisualFamily.code`** (`file_type_visual.dart`,
  valor aditivo). Las extensiones de código (`.dart`, `.py`, `.js`, `.ts`, `.html`,
  `.sql`, `.yaml`…) se clasifican como `code`; la **extensión manda** sobre el MIME
  genérico (`text/*`, `octet-stream`). CSV y JSON quedan fuera (CSV → hoja de
  cálculo; JSON → familia `text` con glifo `JSON`).
- **FV4.1 · Lector compartido + texto plano** (`text_reader.dart`):
  - Helpers puros: `decodeText`, `looksBinary`, `DecodedText` y constantes de
    límite (`kTextFullRenderMaxBytes` 1 MiB, `kTextPartialMaxLines` 20 000,
    `kTextPartialMaxBytes` 2 MiB, `kJsonPrettyMaxBytes` 256 KB).
  - **Detección binaria** (NUL / alta proporción de no imprimibles): aviso +
    «Abrir con el sistema» (fallback `SystemFileViewer`).
  - **Vista parcial** por encima de 1 MiB (tope de líneas/bytes) con aviso.
  - `TextReaderPage`: `ListView` virtualizado **por línea** con gutter de números,
    **toggle de wrap**, **toggle claro/oscuro** (de sesión, no persistido),
    **copiar** y **compartir**.
  - `TextViewer` (familia `text`, sin JSON): wrap inicial **ON**.
- **FV4.2 · JSON** (`json_viewer.dart`): `formatJsonForDisplay` (puro) indenta el
  JSON **válido y pequeño**; si es inválido o grande se muestra como texto.
- **FV4.3 · Código** (`code_viewer.dart`): `languageLabelFor` (puro) y visor con
  etiqueta de lenguaje; wrap inicial **OFF** (scroll horizontal).
- Registro en `buildQbolaFileViewers()` en orden `CodeViewer, JsonViewer,
  TextViewer`. Sin dependencias nuevas.
- Tests: `test/ui/file_viewers_fv4_test.dart` (clasificación, enrutado,
  decodificación/BOM/binario/límites, JSON y UI) + ampliación de
  `test/ui/file_type_visual_test.dart`. Ajustado el test de FV2 (el texto ya no
  cae al visor del sistema).
- **FV4.4 · búsqueda** (barra anterior/siguiente + resaltado) quedó fuera de esta
  entrega según el plan congelado; se añadió en `1.0.5+2043`, cerrando FV4.

## [1.0.5+2039] — 2026-10-08

### Añadido (P0.2 · mensajería · cuarentena local de sobres)
- **Motor de cuarentena** (`EnvelopeQuarantine`, `lib/domain/services/`): un
  sobre que no se puede entregar hoy pero podría entregarse después (firma,
  descifrado, versión, skew) se **custodia cifrado localmente** y solo entonces
  se acusa el relay (traslado de custodia, no destrucción). Cierra el bucle de
  redescargas para esas clases sin perder el envelope.
- **Sin evicción destructiva:** si no hay cupo, `put()` devuelve `rejected` →
  **no se acusa** y el sobre permanece en el relay. Nunca se borra material
  custodiado para hacer sitio.
- **Límites:** 64 items / 4 MiB globales; 8 items / 1 MiB por emisor; rate limit
  de **16 entradas nuevas/hora**; retención = `min(TTL del sobre, 7 días)`.
- **Cuarentena cifrada** dentro del SQLite/SQLCipher existente; el `payload` es
  el sobre tal cual (ciphertext E2EE), **nunca** plaintext ni claves.
- **Sin reprocesamiento automático:** `revalidate` es explícito y acotado; cada
  elemento se reintenta como mucho una vez por actualización de la app.
  Disparadores: actualización (build), cambio de identidad o acción manual.
- **Aislamiento por identidad:** los elementos de una identidad anterior **no**
  se reintentan con la nueva; quedan aislados y se purgan por TTL (no se borran
  de inmediato).
- **Wiring:** `RelayMessaging._onEnvelope` custodia + acusa; `SupabaseRelayClient.fetch`
  recibe un *sink* (opción B) para filas de clase cuarentena (`UnsupportedVersion`).
  Si la custodia falla, no se acusa. `UnsupportedFlags` pasa a cuarentena.
- **Migración local v3 → v4**: tabla `quarantine_envelopes`, migración aditiva
  (el historial no se toca).
- Sin UI. Sin cambios de protocolo/Supabase/E2E/TURN. Nueva dependencia directa:
  `package_info_plus` (build de la app para la revalidación).
- **Límites atómicos ante ráfagas:** `put`/`revalidate` se serializan en el motor
  (se ejecutan de a uno). Sin esto, una ráfaga de sobres en un mismo ciclo de
  polling corría varios `put` en paralelo y el chequeo de cupo/rate (leer →
  decidir → guardar) no era atómico, permitiendo pasar más de los permitidos.
  La cuota global ya acotaba el almacenamiento; ahora el rate limit también.
- Tests: políticas del motor (límites sin evicción, rate limit, TTL, aislamiento,
  revalidación), wiring (`put` falla → **NO** se acusa), sink de `fetch` y
  migración v3 → v4. Suite completa verde.

## [1.0.5+2038] — 2026-10-08

### Corregido (P0.1 · mensajería · ACK selectivo y bucle de sobres ilegibles)
- **El ACK de un sobre entrante vuelve a ser una decisión explícita.** Antes,
  cualquier fallo de `handleIncoming` terminaba en «no se acusa»; ahora la
  decisión se toma con una **lista blanca congelada**
  (`envelopeAckDecisionFor`, `lib/core/errors/envelope_ack_policy.dart`). Regla:
  **nunca `catch (e) → ack`**.
  - **ACK** (permanente y estructural): `NotAddressedToMe`, `EnvelopeExpired`,
    `DuplicateEnvelope`, `EnvelopeTooLarge`, `ContactBlocked`, `InvalidEnvelope`,
    `InvalidPayload`.
  - **Cuarentena** (aún sin implementar, P0.2): `SignatureInvalid`,
    `DecryptionFailed`, `UnsupportedVersion`, `ClockSkewExceeded`.
  - **NO ACK** (almacenamiento, claves, cripto ambiguo, red/timeout o
    desconocidos): se conserva el sobre para no convertir un reintento en una
    pérdida de mensajes.
- **Hueco de `fetch()` cerrado sin introducir pérdida de sobres.** Una fila que
  no se podía decodificar se saltaba en silencio: quedaba en el relay y se
  **redescargaba cada ~3 s hasta expirar** (vector de consumo/DoS). Ahora
  `fetch()` pide también `envelope_id` (la PK de la fila, identificador seguro):
  una fila **estructuralmente inválida** se acusa con ese `envelope_id` (borrado
  inequívoco, no puede alcanzar otra fila). Una fila de versión no soportada
  (cuarentena) o con `payload`/`envelope_id` no legibles **se conserva**: sin
  identificador seguro no se acusa a ciegas.
- Sin cambios de protocolo, Supabase, relay, E2E ni TURN.
- Tests: política por cada clase de error + conjunto congelado; integración de
  `RelayMessaging` (válido/NotAddressedToMe/EnvelopeExpired → acusan;
  SignatureInvalid/DecryptionFailed/UnsupportedVersion/ClockSkewExceeded y fallo
  de almacenamiento → no acusan); y `fetch()` (una fila inválida deja de
  redescargarse; versión no soportada y payload/envelope_id no legibles se
  conservan).

## [1.0.5+2037] — 2026-10-08

### Corregido (P0 · mensajería · `seq` usado como clave única)
- **El mensaje entrante podía no persistirse nunca y quedarse en bucle.** La
  tabla local `messages` tenía claves únicas basadas en `seq`
  (`UNIQUE(conversation_id, seq)` en v1). Pero `seq` es un contador Lamport
  **por (emisor, conversación)** y el contrato lo declara «**NO frontera de
  seguridad**», solo orden lógico y UX (`docs/p1-1-envelope-v1.md` §2.4). El
  dedup real es por `messageId` (T9).
- Cualquier unicidad sobre `seq` es por tanto incorrecta: los dos participantes
  llevan su propio contador (pueden repetir valor) y un contador reiniciado
  (reinstalación/restauración) también lo repite. Confirmado en el dispositivo
  con el mismo emisor y `seq = 1` en dos mensajes distintos.
- Efecto observado: `SqliteException(2067) UNIQUE constraint failed:
  messages.conversation_id, messages.seq` → el sobre **no se persistía ni se
  acusaba** → el relay lo reentregaba cada ~3 s indefinidamente (datos/batería
  de más y el mensaje sin aparecer).
- **Arreglo:** `messages` se queda **solo con la PK (`id` = `messageId`)** como
  dedup; `seq` sigue ordenando pero no restringe. Sin cambios de protocolo, de
  `seq` ni del relay.
- Migración local **v1/v2 → v3** (`kLocalStoreSchemaVersion = 3`): se recrea la
  tabla copiando las filas (solo se relajan restricciones, todo lo guardado
  sigue siendo válido).
- Diagnóstico nuevo: si un entrante no se puede persistir, se registran sus
  identificadores opacos (`messageId`, conversación, emisor, `seq`) — nunca
  contenido ni claves.
- Tests: 3 nuevos (dos emisores con `seq=1` persisten ambos y se acusan; mismo
  emisor con `seq` repetido persiste ambos; reentrega con ACK perdido). El test
  de compensación de blobs ya no depende de la restricción retirada.

### Nota
- Build `1.0.5+2037` → APK arm64 `versionCode 4037`.

## [1.0.5+2036] — 2026-10-08

### Añadido (File Experience · FV3 — lector de PDF)
- **Visor de PDF interno**: al tocar un PDF se abre **dentro** de Qbolá
  (scroll vertical, zoom por pellizco/doble toque, indicador `página / total`,
  saltar a página y cierre). Fondo oscuro por diseño.
- Registrado en `buildQbolaFileViewers()`; el resto de formatos siguen
  delegando en el visor del sistema.
- Dependencia nueva: `pdfx` (MIT; usa pdfium nativo).
- Tests: `test/ui/file_viewers_fv3_test.dart` (soporte por MIME y por
  extensión, y registro en el router). Ajustado el test de FV2 (PDF ya no cae
  al visor del sistema).

### Nota
- FV1 (fundación del visor) y FV2 (imagen, vídeo y audio internos) ya estaban
  en el árbol; se recogen por primera vez en este CHANGELOG. Roadmap completo en
  [docs/qbola-file-experience.md](docs/qbola-file-experience.md).
- Build `1.0.5+2036` → APK arm64 `versionCode 4036`.
- Pendiente dentro de FV3: **búsqueda de texto**, que requiere una capa de texto
  extraída del PDF (el render actual solo pinta páginas).

## [1.0.5+2035] — 2026-10-07

### Añadido (cliente · C8.5i + telemetría de camino ICE)
- **Tope de espera al pedir credenciales TURN (C8.5i).** `RelayTurnCredentials`
  corta a los **2 s** (`kTurnCredentialsTimeout`) y, si el endpoint tarda o
  falla, la llamada **continúa de inmediato con STUN**. TURN nunca retrasa ni
  bloquea una llamada.
- **Telemetría del camino real de la llamada.** El indicador de red ahora dice
  por dónde fue: `Directo (P2P) · srflx → srflx` o `Retransmitido (TURN) ·
  relay → relay`, y el `resumen llamada` añade `camino=…`. Los tipos
  (`host`/`srflx`/`prflx`/`relay`) ya existían; ahora se ven de punta a punta.
- Tests: 4 nuevos casos para el cliente TURN (timeout, respuesta válida y
  cacheada, 404 del endpoint y respuesta incompleta).

### Nota
- Build `1.0.5+2035` → APK arm64 `versionCode 4035`.
- **TURN sigue sin activar a propósito**: C8.5 queda como infraestructura
  *plug-and-play* a la espera de demostrar que hace falta (ver
  [docs/c8-5-turn-plan.md](docs/c8-5-turn-plan.md)). Cero gasto por ahora.

## [1.0.5+2034] — 2026-10-07

### Añadido (cliente · C8.4 — que aceptar conecte la llamada despertada)
- **El llamante retransmite la `offer`** cada 2 s mientras la llamada suena, y
  también **sus candidatos ICE**. El canal Broadcast no se persiste: si el
  receptor estaba cerrado, el SDP y los candidatos se perdían y, al despertar
  por el push, no tenía con qué responder.
- **Aceptar sin SDP ya no se queda en nada**: si el usuario pulsa Aceptar antes
  de que llegue la `offer`, la pantalla muestra «Conectando…» y la aceptación
  **se completa sola** en cuanto llega el SDP (crea la `answer` y la envía).
- Una `offer` repetida de la **misma** llamada ya recibida no se trata como
  invitación nueva (antes se respondería `busy` y cortaría la llamada recién
  aceptada).

### Nota
- Build `1.0.5+2034` → APK arm64 `versionCode 4034`.
- La ventana para aceptar sigue siendo la del timbre saliente (30 s) y la del
  entrante (45 s); al llegar por el push conviene aceptar con margen.

## [1.0.5+2033] — 2026-10-07

### Añadido (cliente + servidor · C8.3b — llamada que suena y se puede aceptar)
- **Aviso *data-only* para llamadas.** `relay-push` deja de mandar un
  `notification` para `kind='call'`: ahora manda solo `data`, con prioridad
  `high` y TTL 60 s. Antes lo pintaba Android (aviso silencioso, sin botones y
  sin que Qbolá se ejecutara). Los mensajes siguen igual (`notification`).
- **Notificación de llamada que arma la app.** Con la app cerrada o en segundo
  plano, el manejador de FCM (`onBackgroundMessage`) crea una notificación de
  **llamada**: `category=call`, persistente mientras suena, **intent de pantalla
  completa** (trae la pantalla de llamada al frente, incluso con el teléfono
  bloqueado) y botones **Aceptar / Rechazar**, con el tono propio de Qbolá
  (`res/raw/qbola_ringtone.mp3`) y vibración.
- Declarado el permiso `USE_FULL_SCREEN_INTENT`. En Android 14+ hay que
  **habilitarlo** en Ajustes → Aplicaciones → Qbolá → Acceso especial →
  Pantalla completa (sin él, Android marca `FSI_REQUESTED_BUT_DENIED` y la
  llamada se queda en un aviso con botones, sin abrir la pantalla).
- La notificación del sistema se retira en cuanto la llamada vive en la app.

### Corregido (dos fallos que **solo** aparecían en el APK release)
- **El tono desaparecía del APK.** `res/raw/qbola_ringtone.mp3` solo se
  referenciaba desde Dart (por nombre), así que el reductor de recursos lo
  eliminaba en release → crear el canal/la notificación fallaba y **no sonaba
  nada**. Se conserva con `res/raw/keep.xml` (`tools:keep`).
- **AGP renombraba los recursos** (`res/raw/qbola_ringtone.mp3` → `res/ml.mp3`)
  y `flutter_local_notifications` resuelve el tono **por nombre**
  (`getIdentifier(...)`), así que devolvía 0 y la notificación fallaba. Se
  desactiva con `android.enableResourceOptimizations=false`.
- Efecto colateral del mismo bug: en una instalación **limpia** de un APK
  release los canales (`qbola_push`, `qbola_incoming_call`) no se creaban.

### Nota
- Build `1.0.5+2033` → APK arm64 `versionCode 4033`.
- **Aceptar todavía no conecta** la llamada despertada (la `offer` viajaba por
  Broadcast y se perdió): recuperar SDP/ICE es **C8.4**. Los botones traen Qbolá
  al frente, donde está la pantalla de llamada con el tono en bucle.

## [1.0.5+2031] — 2026-10-07

### Añadido (cliente · C8.3a — mostrar la llamada entrante al despertar)
- **Tono de llamada propio.** Canal Android `qbola_incoming_call` con el tono de
  Qbolá (`res/raw/qbola_ringtone.mp3`) y **vibración**: la llamada suena como
  llamada y no como un aviso cualquiera. `relay-push` ya enruta los avisos
  `kind='call'` a este canal (coincide con `AppNotifications.incomingCallChannelId`).
- **Consumo del despertar.** `LocalMessagingService` descifra el sobre
  `kind='call'` y emite `IncomingCallWake` (`callId` + contacto) por un stream;
  `ConversationsController` lo reenvía al shell, que **muestra la pantalla de
  llamada entrante** (Aceptar/Rechazar) incluso si llegó con la app cerrada y
  **sin SDP** (la conexión se recupera en C8.4).
- Un despertar **duplicado** no vuelve a sonar (dedup por `messageId`).

### Nota
- Build `1.0.5+2031` → APK arm64 `versionCode 4031`.
- Los **botones Aceptar/Rechazar en la notificación** del sistema y el aviso
  *data-only* / pantalla completa llegan en **C8.3b**.

## [1.0.5+2030] — 2026-10-07

### Añadido (cliente · C8.2 — depositar el sobre de llamada)
- **Despertar de llamada.** Al iniciar una llamada, además de la señalización
  por Broadcast, Qbolá deposita **un** sobre `kind='call'` en el buzón del
  destinatario para que se entere **con la app cerrada** (dispara el push de
  llamada de C8.1). El sobre lleva solo `{v, id (callId), t:'ring', ts}`,
  **cifrado E2E**; **nada** de SDP/ICE (eso sigue por el canal Broadcast). Vida
  útil **mínima que admite el protocolo (~60 s)**: un aviso de llamada no
  despierta cuando la llamada ya terminó.
- `MessageContentType.call` (7): mensaje de **control** interno. **No** se
  muestra en el chat (ni burbuja ni contador de no leídos) y no altera el orden
  de la conversación; C8.3 lo consumirá para la UI de llamada entrante.
- Entrega por el **outbox** (con reintentos) y **prioridad máxima**.
- `envelopes.kind` viaja como **metadata de enrutamiento** (el relay sigue ciego
  al contenido y al remitente).

### Nota
- El cliente **deposita** el aviso, pero **todavía no lo consume**: mostrar la
  llamada entrante es C8.3 y la recuperación de SDP/ICE es C8.4.
- Build `1.0.5+2030` → APK arm64 `versionCode 4030`.

## [1.0.5+2028] — 2026-10-07

### Añadido (servidor · C8.1 — base del aviso de llamada)
- **`envelopes.kind`** (migración `0028`): etiqueta el sobre como **mensaje**
  (`'msg'`, por defecto) o **señalización de llamada** (`'call'`). Los sobres
  existentes y todo el flujo de mensajes siguen **exactamente igual** (`'msg'`).
- El trigger del webhook (`relay_push_notify`) **reenvía `kind`** a `relay-push`
  junto al buzón destino; el aviso sigue siendo **ciego** (ni contenido ni
  remitente: `kind` es solo etiqueta de enrutamiento).
- **`relay-push`** distingue el tipo: `msg` → «Tenés un mensaje nuevo»
  (`type: message`); `call` → «Llamada entrante» (`type: call`).
- **Tests de servidor** (migración `0029`): columna/`NOT NULL`/default `'msg'`,
  el `CHECK` rechaza valores inválidos, y verificación **end-to-end** de que el
  trigger reenvía el `kind` correcto en **ambas ramas** (leído de la cola de
  `pg_net`), además de comprobar que el aviso no lleva el payload.

### Nota
- Cambio **solo de servidor**: el cliente todavía **no** envía `call` (es C8.2).
  Falta desplegar la función actualizada con
  `supabase functions deploy relay-push --no-verify-jwt`.
- Build `1.0.5+2028` → APK arm64 `versionCode 4028`.

## [1.0.5+2027] — 2026-10-07

### Añadido
- **Caché persistente de adjuntos (ahorro de datos).** Un archivo descargado una
  vez se guarda **cifrado en reposo** (subclave derivada de la DMK, mismo patrón
  que los blobs) y **no se vuelve a descargar** al reabrir el chat ni al
  reiniciar Qbolá. Antes de servir una copia se verifican tamaño y digest
  (BLAKE2b-256): si no cuadran, se descarta y se vuelve a bajar en lugar de abrir
  un archivo corrupto.
- **Política de ahorro de datos.** Con copia local nunca hay red; las imágenes
  solo se descargan solas si son pequeñas (2 MiB en red no medida, 256 KiB en
  datos móviles); **documentos, vídeo, audio, APK y ZIP nunca** se descargan sin
  que el usuario lo pida.
- **Conectividad** (`connectivity_plus`): se distingue Wi-Fi/ethernet de datos
  móviles; lo desconocido se trata como medido (conservador) y sin red nada se
  auto-descarga.
- **Ajustes → Chat → Adjuntos guardados:** cuánto ocupa la caché, límite
  configurable (256 MB – 2 GB; 256 MB por defecto) con desalojo **LRU** y botón
  para vaciarla.

### Nota
- La serie de build sigue subiendo: `1.0.5+2027` → APK arm64 `versionCode 4027`.

## [1.0.4+2026] — 2026-10-07

### Añadido
- **Descarga de adjuntos con progreso real.** Se deja de usar
  `storage.download()` (bufferiza el archivo entero y no informa avance): ahora
  se pide una **URL firmada** y se hace *streaming* con el cliente HTTP del
  sistema, notificando el progreso. La tarjeta muestra `Descargando… 47 %` con
  un anillo de progreso determinado. El contrato `FileTransfer` solo gana un
  callback **opcional** (`onProgress`) y el cifrado E2E sigue intacto.
- **Acciones de mensaje al mantener pulsado:**
  - **Copiar** el texto al portapapeles.
  - **Compartir** por la hoja del sistema (texto, fotos, vídeos, documentos y
    notas de voz).
  - **Reenviar** a otro contacto de Qbolá (texto, audio o archivo). Si el
    adjunto ya está descifrado en memoria se reutiliza sin volver a bajarlo; si
    no, se descarga mostrando el progreso.

### Cambiado
- Cuando falla una descarga, la tarjeta queda en «No se pudo descargar ·
  Reintentar» y ya **no** lanza un snackbar (que además provocaba una excepción
  de `ScaffoldMessenger`). El motivo del fallo se registra como
  `[QBOLA-FILE] …` para poder diagnosticarlo.

## [1.0.3+2025] — 2026-10-07

### Nota de versión
- El build se numera **+2025** a propósito: con `--split-per-abi` el plugin de
  Flutter calcula `versionCode = ABI * 1000 + build` (arm64-v8a = 2), así que el
  APK arm64 sale con **versionCode 4025**, superior al **4024** ya instalado en
  el teléfono (del antiguo `1.0.0+24`, cuando el multiplicador de arm64 era 4).
  Resultado: la actualización se instala **encima** sin desinstalar ni perder
  chats e identidad. Si se usara `+4`, el `versionCode` sería 2004 y Android
  rechazaría la instalación por *downgrade*.

### Añadido
- **FV2 · Visores internos de imagen, vídeo y audio.** Los adjuntos ya no se
  abren con apps externas para estos tres tipos: se consumen **dentro** de
  Qbolá, reutilizando el archivo ya descifrado (sin volver a descargar).
  - **ImageViewer** — pantalla completa sobre fondo oscuro, *pinch-to-zoom*,
    doble toque (2,5×/ajuste), arrastre con zoom, cierre por deslizamiento hacia
    abajo o botón ✕, barra con nombre, guardar y compartir.
  - **VideoViewer** — reproducción interna (`video_player`) con play/pausa,
    búsqueda, barra de progreso, volumen/silencio, pantalla completa, rotación
    libre y controles que se ocultan solos.
  - **AudioViewer** — reproductor de archivos de audio (`just_audio`) con
    progreso, duración, búsqueda, play/pausa, volumen e información del archivo.
    Se mantiene **separado** de los mensajes de voz del chat.
- Registro de los tres visores en `buildQbolaFileViewers()`; el resto de
  formatos siguen delegando en el visor del sistema.

## [1.0.2+3] — 2026-10-07

### Cambiado
- **Firebase activado en el build.** Se incorpora `android/app/google-services.json`
  (proyecto `qbola-b9137`), lo que engancha el plugin de Gradle de Google
  Services. Con esto queda operativo el **push ciego (FCM)** para avisos de
  mensajes **con la app cerrada** (alta, deploy de la Edge Function `relay-push`,
  secreto y Database Webhook: ver `docs/p2-2-paso3-supabase.md` §16).

## [1.0.1+2] — 2026-10-07

### Añadido
- **C7.3 · Notificación de llamada con botones.** La notificación persistente
  usa `RemoteViews` (`DecoratedCustomViewStyle`) con botones de icono
  (Silenciar / Colgar) en lugar de texto. Se conservan las acciones de texto
  para superficies que no dibujan contenido propio (Android Auto, reloj).
- **Pausa (en espera real).** Nuevas señales `hold` / `resume` en el protocolo
  de llamada. Al pausar, la app corta el audio en ambos sentidos y avisa al par,
  que ve la llamada "En espera". Se puede pausar/reanudar desde la pantalla de
  llamada y desde la notificación del sistema.

### Cambiado
- Se incorpora **versionado automático** por entrega (`pubspec.yaml`) y este
  registro de cambios.

## [1.0.0+1] — (versión inicial)

- Base de Qbolá: identidad Ed25519/X25519, E2EE, relay Supabase, chat 1:1.
- **Llamadas de voz 1:1** por WebRTC P2P con señalización cifrada (C0–C4, C17).
- **C7.1** · Ciclo de vida: minimizar la llamada sin colgar y recuperarla desde
  la franja superior (`MiniCallBar`).
- **C7.3** · Servicio en primer plano de Android con notificación persistente
  (visible fuera de la app). Las notificaciones de mensajes quedan para una
  fase aparte.
