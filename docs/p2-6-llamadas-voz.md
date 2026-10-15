# P2.6 — Llamadas de voz y vídeo 1:1 · Arquitectura canónica

> Estado: **documento de arquitectura (fuente de verdad de Calls)**.
> Documento normativo para la capacidad de **llamadas** de Qbolá.
> Alcance implementado: **llamada de voz 1:1 en primer plano** (Fase 7.1).
> El **vídeo** (Fase 8) queda **soportado por la arquitectura** pero no
> implementado. La llamada entrante en segundo plano (push/CallKit) es 7.2.
>
> Regla de este documento: **llamadas ≠ mensajería**. La llamada es una
> **capacidad paralela**; **no** se convierte en un tipo de mensaje y **no**
> toca `Envelope v1`, `BlobStore`, `RelayClient`, `SupabaseRelayClient` ni la
> Realtime de mensajes.

Resumen de una frase:
> **Qbolá Calls: WebRTC P2P-first · Supabase signaling-only · STUN-first ·
> TURN-optional.**

---

## 0. Decisión congelada — Qbolá Calls

| Tema | Decisión |
| --- | --- |
| Media (audio/vídeo) | **WebRTC** (`flutter_webrtc`), transporte **P2P**. |
| Cifrado de medios | **DTLS-SRTP** (obligatorio en WebRTC). |
| Señalización | **Supabase Realtime · Broadcast** en canal dedicado por conversación. |
| Señalización en claro | **No.** SDP e ICE viajan **cifrados y firmados** (X25519 + Ed25519). |
| Canal de señalización | `qbola-call-<conversationId>` (derivado; **no** `qbola-mail`). |
| Supabase como relay de media | **No.** Ni audio ni vídeo pasan por Supabase. |
| STUN | **Sí** (público, configurable; facilita el P2P). |
| TURN | **Opcional** (fallback futuro; **no** requisito). |
| VPS propio | **No requerido** para llamar. |
| Credenciales TURN | **Temporales**, emitidas por Edge Function; **prohibido** credenciales estáticas dentro del APK. |
| Grupos | **No** (la spec prohíbe empezar por grupales). |
| Voz vs vídeo | **Voz primero** (7.1), **vídeo después** (Fase 8). |

Esta tabla es la referencia. Si otro documento la contradice, **prevalece este
documento** y el otro debe corregirse.

---

## 1. Arquitectura

```text
Qbolá A
   │
   │ señalización E2EE  (Broadcast · cifrada + firmada)
   ▼
Supabase Realtime  ←  solo señalización, nunca media
   │
   │ señalización E2EE
   ▼
Qbolá B

Qbolá A ◄══════════════════════════════► Qbolá B
             WebRTC P2P · audio / vídeo
             (DTLS-SRTP, ICE + STUN)
```

Tres planos **separados**:

1. **Señalización** — por Supabase Realtime (SDP, ICE, control). Cifrada y
   firmada de extremo a extremo; el servidor solo ve tráfico opaco.
2. **Media** — por WebRTC P2P entre A y B. **Nunca** por Supabase.
3. **Identidad** — Ed25519 (autenticidad) y X25519 (secreto), las **mismas
   primitivas existentes** de mensajería. No se introduce criptografía nueva.

---

## 2. Señalización

**Canal:** nombre **derivado de la conversación** para que ambos pares calculen
lo mismo sin coordinación: `qbola-call-<conversationId>`. El `conversationId`
ya es determinista a partir de las dos claves públicas
(`EnvelopeService.deriveConversationId`). Cada cliente se suscribe al canal de
sus contactos (caso familiar: suficiente). **No** se usa `qbola-mail`.

**Sobre de señal** (`CallSignal` → JSON → **sellado**), idéntico en concepto
al usado hoy:

1. `S = X25519(ownExchangeSecret, peer.exchangeKey)` (secreto compartido).
2. `K = crypto_kdf(S, contexto 'qbl-cal1', subKeyId 1, 32 B)`.
3. `nonce` = 24 B aleatorios.
4. `aad = "qbl1-call|v1|" ‖ conversationId`.
5. `ct = XChaCha20-Poly1305(json, K, nonce, aad)`.
6. `sig = Ed25519(ownSigningSecret, aad ‖ nonce ‖ ct)`.
7. Se publica `{ v: 1, f: <hint del emisor>, n: nonce, c: ct, s: sig }`.

El receptor resuelve el contacto por el `hint`, **verifica la firma** con su
clave pública (autenticidad **antes** de descifrar) y descifra con `K` derivada
de su propio secreto X25519. Un tercero que vea el Broadcast no puede leer el
SDP/ICE ni suplantar al emisor.

**Tipos de señal:** `ring` (invitación), `offer`, `answer`, `ice` (*trickle*),
`hangup`, `busy`.

> **Nota de seguridad (ver §4).** El AAD actual liga el sobre a la conversación,
> pero **no** a `callId`, secuencia ni instante. Es un punto a endurecer en la
> siguiente fase (documentado, no cerrado artificialmente).

---

## 3. WebRTC y media

WebRTC es responsable de: captura, **audio**, **vídeo** (fase 8), **ICE**,
**DTLS-SRTP** (cifrado de medios) y negociación de sesión (offer/answer).

- La media viaja **extremo a extremo entre los dos pares**.
- Cuando exista TURN (opcional), el medio **sigue cifrado** (DTLS-SRTP): el TURN
  solo reenvía paquetes cifrados y no puede leerlos.
- **Supabase nunca transporta media.**
- La UI **no** toca WebRTC directamente (spec §49): todo pasa por
  `CallController`/`CallSignaling`.

---

## 4. Seguridad de la señalización y vinculación criptográfica

### 4.1 Requisitos

La señalización debe estar: **autenticada**, **cifrada**, **firmada**,
**vinculada al contacto**, **vinculada al `callId`**, **protegida contra
replay** y **protegida contra inyección de señales de terceros**.

Estado actual (implementado):

- **Autenticada/firmada** ✅ — firma Ed25519 verificada con la clave del
  contacto **antes** de descifrar.
- **Cifrada** ✅ — XChaCha20-Poly1305 con clave derivada de X25519.
- **Vinculada al contacto** ✅ — el canal se deriva de las dos claves públicas.
- **Anti-inyección de terceros** ✅ — sin firma válida del contacto, se descarta.

### 4.2 AAD v2 + anti-replay (**C1 — congelado**)

El AAD v1 (`prefijo ‖ conversationId`) no ataba la señal a la sesión concreta:
una señal antigua podía reenviarse dentro de la conversación. **C1 lo cierra.**

**Contrato congelado (sobre v2).** El Broadcast publica un sobre **v2**:

```text
{ v: 2, f: <hint emisor>, id: <callId>, q: <seq>, t: <timestamp_ms>,
  n: <nonce>, c: <ciphertext>, s: <firma> }
```

`seq` y `timestamp` viajan en claro **dentro del AAD autenticado** (no en el
ciphertext), para que el receptor pueda reconstruir el AAD antes de verificar.

**AAD v2 (bytes canónicos, campos con longitud prefijada):**

```text
AAD v2 = "qbl1-call|v2|"
       ‖ conversationId
       ‖ callId
       ‖ seq            (uint64 BE)
       ‖ timestamp_ms   (uint64 BE)
       ‖ senderIdentity    (Ed25519 pubkey, 32 B)
       ‖ receiverIdentity  (Ed25519 pubkey, 32 B)
```

- Firma: `Ed25519(own_signing_key, AAD ‖ nonce ‖ ciphertext)`, verificada
  **antes** de descifrar.
- `senderIdentity`/`receiverIdentity` = claves **Ed25519** del emisor y del
  receptor: ata la señal a los dos extremos y evita reutilizarla en otro sentido.
- `seq` es **monótono por `callId` y por emisor** (empieza en 1).
- `timestamp` limita la antigüedad (ventana por defecto **120 s**).

**Anti-replay (guard en memoria, por `conversación|callId`):**

| Situación | Resultado |
| --- | --- |
| `seq` repetido o menor | **rechazado** (`repeatedSeq`) |
| `timestamp` fuera de ventana | **rechazado** (`staleTimestamp`) |
| `callId` de una llamada ya terminada | **rechazado** (`terminatedCall`) |
| `callId` desconocido (no es el activo) | **ignorado** por `CallController` (`signal.callId == _callId`) |

Una señal válida de una llamada anterior **no** puede reactivar una llamada
nueva con el mismo `callId` (queda terminada). El estado es **efímero** (en
memoria), coherente con el canal.

Implementación: `lib/infra/call/call_signal_sealer.dart` (AAD, sellado/apertura,
extracción de fingerprint, `CallReplayGuard`) y `lib/infra/call/call_signaling.dart`
(transporte + integración).

### 4.3 Vinculación de la sesión WebRTC con la identidad (**C1**)

Pregunta clave: *¿cómo demostramos que la conexión WebRTC pertenece al contacto
que llamó?*

**Cadena demostrable (implementada en C1):**

```text
Contacto verificado
   ↓
Identidad Ed25519 conocida
   ↓
SDP recibido (offer/answer)
   ↓
Fingerprint DTLS extraído (a=fingerprint)
   ↓
Firma Ed25519 válida (sobre AAD v2 ‖ nonce ‖ ciphertext)
   ↓
Fingerprint declarado == fingerprint extraído del SDP
   ↓
Señal aceptada (y aplicada a la RTCPeerConnection)
```

- El **fingerprint DTLS** (`a=fingerprint`) viaja **dentro del SDP**, que va
  cifrado y firmado. Además, el sellado **declara explícitamente** el fingerprint
  (`fp`) **dentro del ciphertext firmado**; al abrir se compara con el extraído
  del SDP. Si no coinciden → **señal rechazada** (`binding DTLS inválido`).
- La verificación ocurre **antes** de aplicar la señal a la `RTCPeerConnection`
  (`setRemoteDescription`/`addCandidate`), como ocurre hoy.

**Prueba negativa — obligatoria (gate de C1):**

```text
Fingerprint alterado
   ↓
firma / binding inválido
   ↓
CALL REJECTED
```

Cubierto por `test/infra/call/call_signal_sealer_test.dart`:

- NEGATIVO: SDP sin fingerprint → no se puede sellar.
- NEGATIVO: ciphertext/SDP alterado → firma/AEAD inválidos → rechazado.
- NEGATIVO: `fp` declarado ≠ fingerprint del SDP → binding inválido → rechazado.
- NEGATIVO: firma defectuosa → rechazado **antes** de descifrar.
- NEGATIVO: receptor equivocado en el AAD → rechazado.
- NEGATIVO: `callId` del sobre ≠ `callId` de la señal → rechazado.

**Duda abierta (no cerrada artificialmente).** El canal **DTLS** de WebRTC usa
su propio certificado **autofirmado**, no ligado a Ed25519 por construcción:
nuestro vínculo depende de que el SDP firmado no se pueda sustituir. Falta
**validar en dispositivo** que el fingerprint efectivo del par coincide con el
del SDP firmado (sin *munging* ni sustitución a nivel de stack). Refuerzo futuro
opcional: *insertable streams* para atar las pistas a la identidad.

> **No** se asume que "si el SDP llegó por Realtime entonces es auténtico". La
> autenticidad viene **exclusivamente** de la firma Ed25519 del contacto.

### 4.4 Ventana anti-replay (**punto 2 · implementado**)

**Motivo (evidencia).** §12.2 demostró que, aun con el emisor ya serializado
(`KeyedTaskQueue`), el transporte **entrega señales fuera de orden**: una `offer`
(`seq` menor) puede llegar después de ICE (`seq` mayor) y la regla actual
`seq <= lastSeq → repeatedSeq` la **rechaza** → la llamada no suena. La regla
estricta mono-secuencia es **incompatible con entrega desordenada**.

**Alcance — qué NO cambia.** Es un cambio **solo del receptor**:

- No cambia el **sobre v2** ni sus campos en wire.
- No cambia **AAD v2**.
- No cambia `CallSignalSealer.seal` ni el **emisor** ni su `seq` (sigue monótono
  por `callId` y emisor, empieza en 1).
- No cambia **Supabase**, el canal, **WebRTC/ICE** ni `IceCandidateBuffer`.
- Solo cambia la **regla de aceptación** del `CallReplayGuard` y su estado.

**Modelo.** Por `(conversación, callId, emisor)` se guarda una **ventana
deslizante** de ancho `W` bits sobre las últimas `W` secuencias vistas:

```text
_SenderWindow {
  int highest;   // máxima seq aceptada (0 = nada visto aún)
  int bitmap;    // W bits; bit k (k = 0..W-1) ⇔ (highest - k) ya vista
}
```

**Algoritmo (`check`, síncrono; único punto de mutación):**

```text
if (llamada terminada)             -> terminatedCall     (igual que hoy, terminal)
if (|now - timestamp| > ventana)   -> staleTimestamp     (igual que hoy)
if (highest == 0)                  -> accept seq, highest = seq
if (seq > highest):
    shift  = seq - highest
    bitmap = (shift >= W) ? 0 : (bitmap << shift)   // salto grande: resetea
    bitmap |= 1
    highest = seq
    -> accept
else:
    delta = highest - seq
    if (delta >= W)                -> tooOldSeq        (NUEVO)
    if (bitmap & (1 << delta))     -> repeatedSeq      (duplicado)
    bitmap |= (1 << delta)
    -> accept
```

**Tabla de aceptación (antes → propuesto):**

| Situación | Hoy | Propuesto |
| --- | --- | --- |
| Orden estricto (`seq = highest+1`) | accept | accept |
| **Reordenado dentro de la ventana** | **rechaza** | **accept** |
| Duplicado exacto | rechaza | rechaza (`repeatedSeq`) |
| Más antiguo que la ventana | rechaza | rechaza (`tooOldSeq`, nuevo) |
| Salto grande hacia delante (≥ W) | accept | accept (resetea bitmap) |
| `timestamp` fuera de ventana | rechaza (`staleTimestamp`) | igual |
| Llamada terminada | rechaza (`terminatedCall`) | igual |

**Constantes (congelado).** `kCallReplayWindow = 64` (64 bits = 8 B por emisor).
Una llamada emite decenas de señales y la reordenación observada fue de pocos
puestos: 64 da margen amplio con memoria acotada.

**Casos límite definidos.**
- `delta == W-1` → aceptado; `delta == W` → `tooOldSeq`.
- Salto hacia delante `≥ W` → aceptado y bitmap reseteado (no es replay).
- `highest == 0` → primera señal aceptada.
- **Regresión del bug real:** `offer(seq=1)` tras ICE(`seq≥2`) → **aceptada**.

**Duplicados vs. reordenación.** Un `seq` se acepta **una sola vez** (bit): el
duplicado exacto cae en `repeatedSeq`; el reordenado dentro de la ventana se
acepta. Esto neutraliza el efecto tanto de la reordenación como del duplicado.

**Persistencia y cierre.**
- Estado **en memoria**, por `callId` (efímero, coherente con el canal).
- `terminate` (hangup/busy) marca la llamada terminada → sigue rechazando
  señales tardías con `terminatedCall`.
- **Evicción (corrige una fuga actual) — congelado:** hoy `_byCall` crece sin
  límite. Se adopta un **LRU acotado a 32 llamadas**. Nota: evacuar una
  entrada terminada **no** permite "resucitar" la llamada, porque `CallController`
  ignora señales cuyo `callId != _callId` activo: el guard es la **segunda** capa,
  no la única.

**Concurrencia.** `check` es **síncrono** y es el único punto que muta el estado;
el runtime de Dart es de un solo hilo → no hay carrera. La cola de envío es
ortogonal.

**Interacción con offer/answer y con ICE antes del SDP remoto.**
- `offer`/`answer` son señales normales dentro de la ventana (cada emisor lleva
  su propio `seq`, ambos empiezan en 1).
- ICE que llega **mientras suena** (sin SDP remoto aún) → ya resuelto por
  `IceCandidateBuffer` (§5.2).
- ICE que llega **antes que la `offer`** (llamada aún desconocida): la ventana lo
  **acepta**, pero `CallController` lo **descarta** hoy porque `_callId` es `null`
  en ese instante. **Decidido (b1): descartar y confiar en la redundancia.** Los
  ICE perdidos son pocos y WebRTC reúne varios; en §12.2 la conexión se logró
  igual. Reevaluar un buffer "pre-offer" (b2) solo si reaparecen fallos.

**Plan de tests (obligatorios — `test/infra/call/call_signal_sealer_test.dart`).**

1. `offer → ICE → ICE` en orden → aceptados.
2. ICE reordenados dentro de la ventana (p. ej. `5,3,4`) → aceptados una vez cada uno.
3. Duplicado exacto → `repeatedSeq`.
4. `seq` por debajo de la ventana → `tooOldSeq`.
5. Límites: `delta == W-1` aceptado; `delta == W` → `tooOldSeq`.
6. Salto hacia delante `≥ W` → aceptado.
7. **Regresión del bug real:** `offer(1)` tras ICE(`2..N`) → oferta **aceptada**.
8. `timestamp` fuera de ventana → `staleTimestamp` (aun con `seq` dentro).
9. Llamada terminada → `terminatedCall`.
10. Emisores distintos no interfieren; `callId` distintos no interfieren.
11. Evicción LRU 32 (se adopta).

**Implementado (decisiones aprobadas: `W = 64`, LRU 32, ICE "pre-offer" se
descarta).** Constantes `kCallReplayWindow = 64` y `kCallReplayMaxCalls = 32` en
`lib/infra/call/call_signal_sealer.dart`; enum `CallReplayResult` ampliado con
`tooOldSeq`; tests en `test/infra/call/call_signal_sealer_test.dart`. Sin cambios
en sobre v2, AAD v2, generación de `seq`, `CallSignalSealer.seal`, Supabase ni
WebRTC/ICE.

---

### 4.5 Llamadas cruzadas (*glare*, C17) — **implementado**

**Problema.** Si A llama a B justo cuando B llama a A, hoy ambos reciben una
invitación (`ring`/`offer`) con **otro `callId`** estando en `outgoing`; como
`hasCall` es `true`, **ambos responden `busy`** y **las dos llamadas mueren**. No
hay política: el resultado es ambiguo y depende del azar del entrelazado.

**Objetivo.** Política **determinista**, **sin servidor central**, que garantice
que **sobreviva exactamente una** llamada y que **ambos extremos coincidan**.

#### 4.5.1 Definición de *glare*

Ocurre cuando, estando en `outgoing` (llamada saliente propia, **sin media**),
llega una señal de **invitación** (`ring` u `offer`) del **mismo contacto** con un
**`callId` distinto** al propio.

#### 4.5.2 Desempate (determinista y criptográfico)

Se comparan las **claves públicas de firma Ed25519** (bytes completos, orden
lexicográfico):

- `local  = identity.signingKey.bytes`
- `remote = contact.signingKey.bytes`

**Gana la clave lexicográficamente mayor.** Ambos extremos poseen *ambas* claves
(la remota es la **autenticada** por la firma Ed25519 de la señal), así que **los
dos calculan la misma decisión sin coordinarse**.

- **No** depende de relojes ni *timestamps* (evita el criterio temporal).
- La clave remota es la verificada por el sobre: **no se puede falsificar** para
  forzar el desempate.
- Caso imposible (claves iguales ⇒ misma identidad) ⇒ **no** hay *glare*; una
  invitación con la misma clave y otro `callId` se ignora como duplicado.

> La misma comparación puede hacerse con el `fingerprint` (Base32) que ya muestra
> la UI; se prefiere la **clave de firma completa** por ser el material exacto que
> verifica la señal.

#### 4.5.3 Acciones

- **Ganador** (`local > remote`): **mantiene** su llamada saliente e **ignora** la
  invitación entrante (**no** crea estado y **no** responde `busy`: el perdedor
  cancelará su propio intento). El `busy` queda reservado a invitaciones que
  llegan cuando ya hay una llamada **no reemplazable** (§4.5.4).
- **Perdedor** (`local < remote`): **abandona** su intento saliente y **atiende la
  entrante**:
  1. Envía `hangup` de **su propio `callId`** (para que el ganador limpie).
  2. Hace teardown de su `PeerConnection`/estado y **marca su `callId` como
     terminado** (`_terminated`): las señales tardías de ese `callId` se ignoran.
  3. Adopta la invitación entrante como llamada nueva (`_peer`, `_callId`,
     `_pendingOffer`) → `ringing` (suena). **No** auto-acepta; decide el usuario.

Resultado: **sobrevive solo la llamada del ganador**; el perdedor la ve como
**entrante** y el ganador continúa con su saliente. **Ambos coinciden.**

#### 4.5.4 Estados afectados

| Estado al llegar la invitación | Acción |
| --- | --- |
| `outgoing` con `callId` **distinto** | **Resolver *glare*** (ganador → **ignora**; perdedor → abandona y `ringing`). |
| `outgoing` con el **mismo** `callId` | Duplicado/eco: **ignorar** (no es *glare*). |
| `connecting` / `connected` | **`busy`** (no se abandona una llamada ya aceptada o con media). |
| `ringing` (ya suena otra entrante) con otro `callId` | **`busy`** (caso raro: dos entrantes simultáneas). |
| `ending` / terminal | **Ignorar** (señal tardía; no reactivar). |
| `idle` | Camino normal de llamada entrante. |

Nueva transición propuesta: `CallEvent.abortOutgoing` (`outgoing → idle`) para el
perdedor (cancela **antes** de cualquier media), explícita para no inventar saltos
implícitos.

#### 4.5.5 Invariantes

1. **Nunca dos llamadas activas** en un dispositivo.
2. **Nunca reactivar** una llamada terminada (`_terminated` + señales tardías).
3. **Determinista**: ambos extremos deciden lo mismo.
4. **Sin servidor**: no requiere coordinación central.
5. **Sin cambios** en sobre v2, AAD v2, generación de `seq`, `KeyedTaskQueue`,
   Supabase ni WebRTC/ICE; solo cambia el **manejo** de la invitación.

#### 4.5.6 Señales

- `busy`: se envía **solo** ante una invitación cuando ya hay una llamada **no
  reemplazable** (`ringing`/`connecting`/`connected`/`ending`); **no** en *glare*
  (ya existe el tipo).
- `hangup` del perdedor por **su propio `callId`**: cancelación (ya existe). Al
  enviarlo, el guard marca ese `callId` como terminado.
- Señales del `callId` abandonado (`answer`/`ice`/`busy`/`hangup`) → **ignoradas**
  por estar terminado.
- *(Opcional futuro)* un tipo `glare`/`cancel` con motivo; **no** necesario ahora.

#### 4.5.7 Seguridad

- El desempate usa la identidad **verificada** (Ed25519) dentro del sobre
  sellado/firmado con **AAD v2** (ata emisor, receptor, `callId`, `seq`): no se
  puede inyectar una invitación de otra sesión ni suplantar la clave.
- No se añade superficie nueva: se reutilizan `busy`/`hangup`.
- El anti-replay (§4.2/§4.4) sigue aplicando por `(conversación, callId, emisor)`,
  **independiente** del *glare*.

#### 4.5.8 Tests (deterministas, sin red)

1. **Ganador**: en `outgoing`, invitación con clave remota menor → mantiene la
   saliente, envía `busy`, no crea estado entrante.
2. **Perdedor**: clave remota mayor → `hangup` propio + teardown + marca
   terminado, y pasa a `ringing` con el `callId` entrante.
3. **Simetría**: dos instancias con el mismo par de claves → decisiones
   complementarias; **sobrevive una**.
4. **Mismo `callId`** → no es *glare* (no responde `busy`).
5. `connecting`/`connected` + invitación → `busy`; la establecida **no** se toca.
6. `ringing` + otro `callId` → `busy`.
7. **Señales tardías** del `callId` abandonado → ignoradas; **no** reactivan.
8. **Nunca dos activas**: tras el desempate, exactamente una.
9. El `busy` del ganador **no** afecta al perdedor (otro `callId`, terminado).
10. **Timeout** del ganador sin respuesta → expira normal; el perdedor sigue
    sonando.
11. Claves iguales (misma identidad) → sin *glare*.

#### 4.5.9 Decisiones (**aprobadas**)

- **(a) Desempate:** «clave de firma **mayor** gana» ✅.
- **(b) Perdedor:** **suena** y decide el usuario (no auto-acepta) ✅.
- **(c) `connecting`/`connected`:** **`busy`** (no se abandona la llamada en
  curso) ✅.

#### 4.5.10 Implementación

- `lib/domain/call/call_glare.dart` (nuevo, **puro**): `GlareDecision`,
  `InvitationAction`, `resolveGlare` (mayor gana; iguales → `none`) y
  `resolveInvitation` (política por estado).
- `lib/domain/call/call_state_machine.dart`: evento `abortOutgoing`
  (`outgoing → idle`).
- `lib/app/call_controller.dart`: `_handleInvitation` (aplica la política) y
  `_abandonOutgoingForGlare` (cancela el intento propio); el `busy` se envía solo
  cuando la llamada no es reemplazable. `ring`/`offer` pasan por aquí.
- `lib/infra/call/call_signaling.dart`: getter `localSigningKeyBytes` (solo
  lectura; para el desempate).
- `test/domain/call/call_glare_test.dart` (nuevo): desempate (win/lose/none,
  ambos sentidos, comparación byte a byte), política por estado y `abortOutgoing`.
- **Sin cambios** en sobre v2, AAD v2, generación de `seq`, `KeyedTaskQueue`,
  Supabase ni WebRTC/ICE (verificado: la suite del sealer/anti-replay sigue verde).
- **Pendiente:** prueba física de llamada cruzada (dos teléfonos a la vez).

---

## 5. ICE y modelo de conectividad

Configuración de la primera versión:

```text
ICE
 ├── host candidates   (red local directa)
 ├── STUN              (descubrir IP/puerto públicos)
 └── sin TURN obligatorio
```

`ice_config.dart` **siempre** incluye el STUN y **solo añade TURN si hay
credenciales vigentes**. STUN se fija por
`--dart-define=QBOLA_STUN_URL=...` (por defecto un STUN público). **STUN no
garantiza conectividad**: ayuda a descubrir la ruta, pero no la fuerza.

### 5.1 Casos de conectividad (documentados, sin promesas)

**Caso A — P2P directo (ideal).**

```text
A ───────────────► B
       P2P
```

**Caso B — NAT atravesable con STUN + ICE.**

```text
A ── NAT ──► Internet ◄── NAT ── B
       STUN + ICE
```

Puede funcionar. No está garantizado.

**Caso C — NAT/firewall restrictivo (P2P puede fallar).**

```text
A ── NAT restrictivo
B ── NAT restrictivo
```

La conexión directa puede ser **imposible**. La solución **futura y opcional**
sería TURN (§6).

Se documenta explícitamente que:

- NAT compatible → **puede** funcionar P2P.
- NAT/firewall restrictivo → **puede** fallar.
- NAT simétrico → **puede** impedir la conexión directa.
- **redes móviles** pueden comportarse de forma distinta a Wi-Fi.
- **Cuba y Uruguay** deben probarse específicamente (ver §12).

### 5.2 C3 — camino de red, media real y timeouts separados

**ICE gathering:** `host` → `srflx` (STUN) → `relay` (TURN **solo** si hay
credenciales vigentes). Sin TURN obligatorio.

**`connected` = media, no ICE.** El estado `connected` **no** se alcanza con
`iceConnected` (que solo confirma ICE/DTLS y mantiene la llamada en
`connecting`). Se alcanza con `mediaConnected`, que el monitor confirma por
**RTP de audio entrante** (`inbound-rtp` con `bytesReceived`/`packetsReceived`
> 0). Evita falsos positivos en NAT/móvil.

```text
ICE checking → connected → DTLS → RTP/audio entrante → mediaConnected → CONNECTED
```

**Candidate pair (sin IPs):** se registra el par **seleccionado** con:
tipo de candidato local/remoto (`host`/`srflx`/`prflx`/`relay`), protocolo
(`udp`/`tcp`), **RTT** (`currentRoundTripTime`) y **tiempo de conexión** (hasta
la primera media). **No** se guardan direcciones IP en el historial.

**Estados ICE mapeados:** `checking`, `connected`, `completed`, `failed`,
`disconnected`, `closed` (→ `CallStateMachine`: fallo → `failed`; `disconnected`
→ gracia corta y, si no se recupera, `failed`).

**Timeouts separados** (no un único 45 s):

| Fase | Estado | Duración |
| --- | --- | --- |
| Señalización (esperando `answer`) | `outgoing` | 30 s |
| Ring (entrante sonando) | `ringing` | 45 s |
| ICE (ICE aún sin conectar) | `connecting` | 20 s |
| Media (ICE ok, sin media) | `connecting` (sub-fase) | 10 s |
| Gracia tras `disconnected` | `connecting`/`connected` | 5 s |

**Fail-fast (STUN-first/TURN-optional):** si ICE falla y no hay TURN, la llamada
pasa a `failed` en cuanto se detecta; **no** se espera indefinidamente. El
tiempo máximo hasta la media está acotado por los timeouts de ICE/media.

Implementación: `lib/domain/call/call_connectivity.dart` (tipos, parsers y
política de timeouts, puros y testeados) y `lib/infra/call/ice_connectivity_monitor.dart`
(envuelve la `RTCPeerConnection`: estados ICE + `getStats()`).

> El **gate A/B/C** (Wi-Fi↔Wi-Fi, Wi-Fi↔móvil, móvil↔Wi-Fi) es una prueba
> **física** (C4): C3 entrega la instrumentación y el fail-fast, no se aprueba
> solo porque A funcione.

**Fix C4 — candidatos ICE tempranos (bug hallado en dispositivo).** Los
candidatos ICE que el llamante envía mientras el llamado aún suena (`ringing`,
con el peer connection todavía sin SDP remoto) se **descartaban**, perdiendo un
camino de conectividad completo: la llamada conectaba **solo en un sentido**
(el que podía resolver el par vía `prflx`). Ahora se **retienen** por `callId`
(`IceCandidateBuffer`) y se **vacían** tras aplicar el SDP remoto (en `accept`
y en la `answer`), sin duplicados y descartándose al terminar la llamada. La
política es Dart puro y testeable (`lib/domain/call/call_connectivity.dart`).

**Fix C4 — tipos de candidato (`IceSelectedPair`).** Los parsers de `getStats()`
necesitan el `id` de cada informe (clave que enlazan `localCandidateId` /
`remoteCandidateId`); sin propagarlo, los tipos salían `unknown`
(`flattenStats` en `lib/domain/call/call_connectivity.dart`).

**Fix C4 — serialización de señales por `callId` (bug propio de concurrencia).**
La prueba **B** (4G↔Wi-Fi) quedó **inconclusa** por un **bug propio**: el
llamante enviaba `offer` e
ICE con `unawaited()` concurrentes, de modo que los ICE (**con `seq` mayor**)
podían salir físicamente **antes** que la `offer` (`seq` menor). El receptor los
aceptaba en ese orden y luego **rechazaba la `offer` por anti-replay**
(`repeatedSeq`/fuera de orden): la llamada no sonaba. **No es NAT** ni un fallo de
TURN; es **nuestro** bug de orden de envío. La corrección **serializa los envíos
por `callId`** (`KeyedTaskQueue`): el `seq` se asigna **síncronamente** al invocar
`send()`, y la transacción (sellar → `sendBroadcastMessage`) espera a la anterior
de esa misma llamada. Cubre **todas** las señales (`ring`/`offer`/`answer`/
`ice`/`hangup`/`busy`/`reject`), no solo ICE; distintas llamadas no se bloquean
entre sí. **No** cambia `CallSignalSealer`, ni `CallReplayGuard`, ni AAD v2, ni el
`seq`/su semántica, ni Supabase, ni WebRTC/ICE. La **ventana anti-replay** queda
**explícitamente pospuesta**: primero se elimina la carrera propia y se vuelve a
medir. **Medición hecha (§12.2):** tras serializar, B conecta en ambos sentidos,
pero el transporte **sigue** entregando señales fuera de orden (una `offer`
reordenada llegó a tumbar un intento). Es decir, **ya hay evidencia** de
reordenación legítima del transporte, separada del bug propio — condición que se
había fijado para evaluar (no decidir todavía) el cambio protocolar.

---

## 6. TURN — capacidad opcional, nunca requisito

> **TURN ≠ requisito de Qbolá.** La aplicación funciona sin TURN configurado.

Flujo de decisión de la app:

```text
¿Hay credenciales TURN vigentes?
   ├── No  → STUN → intentar P2P            (redes favorables)
   └── Sí  → STUN + TURN → WebRTC elige el mejor candidate pair
```

- Sin TURN: `STUN → P2P`. En NAT estricto, la llamada **puede no conectar**; eso
  es un límite **conocido y aceptado** de la primera versión, no un error fatal.
- Con TURN: `STUN + TURN`, y **WebRTC decide automáticamente** qué par usar
  (directo si puede; retransmisión si no).
- El TURN **no** elimina DTLS-SRTP: el medio sigue cifrado E2E.

### 6.1 Edge Function `turn-credentials`

Implementación existente (se conserva, **no** es dependencia):

```text
JWT de sesión
   ↓
Edge Function turn-credentials  (valida JWT + dispositivo enrolado)
   ↓
credencial temporal (HMAC-SHA1, mecanismo REST de coturn)
   ↓
coturn (si está montado)
```

- `200` → `{ urls, username, credential, expiresAt }` (temporales, ~10 min).
- `503 NOT_CONFIGURED` → **no** es error fatal: la app **sigue con STUN**.
- `401/403` (sin sesión / sin dispositivo enrolado) → tampoco rompe la llamada:
  se sigue con STUN.
- **Jamás** hay usuario/contraseña TURN estáticos dentro del APK.

Detalle operativo de montaje de coturn (opcional): [p2-7-turn-coturn.md](./p2-7-turn-coturn.md).

---

## 7. Trickle ICE y transporte de candidatos

- Los candidatos ICE se intercambian **por la misma vía cifrada**
  (`CallSignal.type = ice`) con cada `pc.onIceCandidate`.
- La opción principal para transportarlos es **Realtime Broadcast** con payload
  E2EE y **baja latencia** (WebSocket vivo). **No** se usa uno-a-uno el relay
  store-and-forward de mensajes: la llamada necesita latencia, no persistencia.
- **Batching:** evaluar agrupar varios candidatos por publicación si el
  *trickle* genera muchas señales; en el caso 1:1 (pocos candidatos) no es
  imprescindible en v1. Decisión a validar en la PoC de trickle.
- Señales de control por el mismo canal: `ring`, `offer`, `answer`, `reject`
  (hoy `hangup` con motivo), `busy`, `hangup`.
- **Fragilidad conocida:** el canal es **efímero**. Si un par se reconecta a
  mitad de negociación, la señal se pierde y la llamada falla; reintentar es
  volver a llamar. Esto es aceptable en 7.1.

---

## 8. Privacidad — qué ve Supabase y qué no

### Supabase **puede** conocer

- la **existencia** del canal `qbola-call-<conversationId>`;
- el **tráfico Realtime** (que hay señalización en curso);
- **metadatos del transporte** necesarios para entregarla;
- **timing** aproximado;
- **tamaño** aproximado del payload.

### Supabase **no** debería conocer

- el **SDP en claro**;
- los **candidatos ICE en claro**;
- el contenido de **audio**;
- el contenido de **vídeo**;
- **claves privadas**;
- **claves de sesión** de WebRTC.

### Matices que **no** hay que ocultar

- **Realtime no "oculta las IP".** Los candidatos ICE **pueden contener
  información de red** (IPs locales/públicas). Van cifrados hacia Supabase,
  pero el **par** los recibe por diseño (es P2P). WebRTC permite **candidatos
  mDNS** (`*.local`) para no exponer la IP local al par; evaluarlo como opción.
- El **nombre del canal** deriva del `conversationId` (determinista de las dos
  claves públicas). Es opaco para Supabase (no es la identidad), pero es
  **estable**: no rota por llamada.
- El servidor ve **bytes opacos** de la señalización, no su contenido.

---

## 9. Máquina de estados de la llamada (**C2 · ajustada en C3**)

Única fuente de verdad: `lib/domain/call/call_state_machine.dart` (Dart puro,
testeable sin Flutter/WebRTC). La UI y el transporte **no** fijan el estado:
emiten **eventos**; las transiciones inválidas se **rechazan**.

```text
idle
  │  call()
  ▼
outgoing ──(peer acepta)──► connecting ──(media confirmada)──► connected
  │  (peer rechaza)           │  (iceConnected NO basta)         │
  ├────────────► rejected                                       │ hangup()
  ├────────────► busy                                           ▼
  ├────────────► timeout                                   ending ──► ended
  └────────────► failed
                 (fallo de media/ICE)
```

Estados y **justificación** de cada uno:

| Estado | Necesario para | Justificación |
| --- | --- | --- |
| `idle` | Reposo | Estado base sin llamada. |
| `outgoing` | Llamada saliente sonando | Distinguir "estoy llamando" de "estoy conectando". |
| `ringing` | Llamada entrante sonando | El receptor debe ver accept/reject **antes** de negociar. |
| `connecting` | Negociación ICE/SDP | Hay UI propia ("Conectando…") y timeout. |
| `connected` | Audio fluyendo | Arranca el temporizador de duración. |
| `ending` | Cierre en curso | Teardown no es instantáneo; evita estados intermedios inconsistentes. |
| `ended` | Terminada | Cierre normal. |
| `rejected` | El par rechazó | Motivo distinto de "colgó": UI y diagnóstico. |
| `busy` | El par está en otra llamada | Motivo distinto de fallo técnico. |
| `failed` | Fallo de media/ICE | Reintento/telemetría local. |
| `timeout` | Nadie contestó | Diferente de `failed` y de `rejected`. |

**Eventos:** `startOutgoing`, `incomingOffer`, `accept`, `reject`, `remoteAccept`,
`remoteReject`, `remoteBusy`, `iceConnected`, `mediaConnected`, `hangup`,
`remoteHangup`, `timeout`, `error`, `finish`, `reset`.

**Transiciones válidas (tabla cerrada):**

| Desde | Evento → Estado |
| --- | --- |
| `idle` | `startOutgoing`→`outgoing` · `incomingOffer`→`ringing` |
| `outgoing` | `remoteAccept`→`connecting` · `remoteReject`→`rejected` · `remoteBusy`→`busy` · `hangup`/`remoteHangup`→`ending` · `timeout`→`timeout` · `error`→`failed` |
| `ringing` | `accept`→`connecting` · `reject`→`rejected` · `hangup`/`remoteHangup`→`ending` · `timeout`→`timeout` · `error`→`failed` |
| `connecting` | `iceConnected`→`connecting` (self; ICE listo) · `mediaConnected`→`connected` · `hangup`/`remoteHangup`→`ending` · `timeout`→`timeout` · `error`→`failed` |
| `connected` | `hangup`/`remoteHangup`→`ending` · `error`→`failed` |
| `ending` | `finish`→`ended` |
| terminal (`ended`,`rejected`,`busy`,`failed`,`timeout`) | `reset`→`idle` |

Todo lo que no esté en la tabla se **rechaza** sin cambiar el estado.

**Gates de C2 (cubiertos por tests):**

| Gate | Regla | Implementación |
| --- | --- | --- |
| 1 · Doble llamada | Con una llamada viva, `incomingOffer`/`startOutgoing` se rechazan; el receptor responde `busy` sin crear sesión | máquina + `CallController` |
| 2 · Timeout | `outgoing`/`ringing`/`connecting` expiran con timeouts **separados** por fase (§5.2) | máquina + timer |
| 3 · Hangup idempotente | `hangup` repetido no rompe: `connected→ending→ended`; el siguiente `hangup` se rechaza | máquina + `CallController.hangup()` |
| 4 · Señales tardías | Tras `ended`, ninguna señal revive la llamada (todo rechazado salvo `reset`) | máquina (+ `callId` de C1) |
| 5 · Una sola llamada | Una única sesión activa por identidad/dispositivo | máquina + `hasCall` |

Notas de implementación:

- `incoming` **no** es un estado: una llamada entrante nace en `ringing`.
- Los estados terminales son `ended`, `rejected`, `busy`, `failed`, `timeout`;
  la UI cierra la pantalla ante cualquiera de ellos.
- El estado se cambia **solo** con `CallStateMachine.fire(event)`; no hay
  `setState` libre. Tests: `test/domain/call/call_state_machine_test.dart`.
- Fuera de alcance de C2 (fases posteriores): TURN, vídeo, segundo plano,
  CallKit/ConnectionService, historial, cambios de ICE, batería, relay.

---

## 10. Audio (Fase 7.1)

Alcance **1:1 voz**, app abierta. Requisitos y estado:

| Función | Estado |
| --- | --- |
| Micrófono (`getUserMedia(audio)`) | ✅ implementado |
| Altavoz / enrutado (`audio_session` + `Helper.setSpeakerphoneOn`) | ✅ implementado |
| Silencio (`track.enabled`) | ✅ implementado |
| Cancelación de eco (modo `voiceChat`) | ✅ implementado |
| Supresión de ruido (`noiseSuppression`) | ✅ implementado |
| Control automático de ganancia (`autoGainControl`) | ✅ implementado |
| Tono de llamada (ringback/ringtone, `CallTone`) | ✅ implementado |
| Colgar / rechazar | ✅ implementado |
| Estados de llamada | ⚠️ subconjunto (ver §9) |
| Duración (temporizador) | ✅ implementado |
| Nativo: `INTERNET`, `MODIFY_AUDIO_SETTINGS`, `WAKE_LOCK`; iOS `NSMicrophoneUsageDescription` | ✅ implementado |

**Fuera de 7.1:** grupos, historial persistente de llamadas, límites de datos
por llamada (`DataPolicyEngine`), segundo plano (7.2).

---

## 11. Vídeo (Fase 8) — soportado, no implementado

La arquitectura **admite** vídeo sin rediseño:

```text
camera
  ↓
WebRTC video track
  ↓
P2P  (DTLS-SRTP)
```

Reglas:

- El vídeo **nunca** pasa por Supabase.
- Se añadirá como **track** a la misma `RTCPeerConnection` (renegociación
  offer/answer) o al iniciar la llamada con `video: true`.
- Requisitos nativos adicionales: `CAMERA` (Android), `NSCameraUsageDescription`
  (iOS) y, para captura en background, los modos de plataforma.
- No se diseña aún el detalle (resolución/FPS/bitrate adaptativo): es Fase 8.

---

## 12. Pruebas

No se considera prueba suficiente **"teléfono + emulador en la misma Wi-Fi"**.

Plan por etapas (las primeras son obligatorias antes de dar por buena la
conectividad):

| # | Prueba | Red | Objetivo |
| --- | --- | --- | --- |
| 1 | Wi-Fi ↔ Wi-Fi | misma/otra Wi-Fi | P2P directo básico. |
| 2 | Wi-Fi ↔ datos móviles | NAT distinto | Cruce Wi-Fi/móvil. |
| 3 | datos móviles ↔ datos móviles | ambos móviles | NAT móvil (a menudo restrictivo). |
| 4 | Uruguay ↔ otra red geográfica | larga distancia | Latencia y NAT internacional (incl. Cuba). |
| 5 | **TURN no configurado** | cualquiera | `STUN → intentar P2P` y **medir** cuándo falla. |
| 6 | **TURN configurado** | NAT estricto | `STUN + TURN` (futuro; requiere montar coturn). |

Además: pruebas **host** (unit) del modelo de señal, de `buildIceServers`
(con/sin TURN), de la máquina de estados y de conectividad (parsers de ICE/
candidate pair y política de timeouts); y pruebas de **seguridad** de la
señalización (firma inválida, replay, inyección de tercero).

> **Gate C3 (obligatorio, en dispositivo — C4):** no se aprueba con solo A.
> Deben funcionar **A** Wi-Fi↔Wi-Fi, **B** Wi-Fi↔datos móviles y **C** datos
> móviles↔Wi-Fi. **B** es el escenario real (Cuba en móvil ↔ Uruguay en Wi-Fi).

### 12.1 Protocolo C4 — ejecución en dispositivo

C4 **no** añade arquitectura: solo valida en hardware real y registra bugs. No
introduce TURN, VPS, vídeo, background, CallKit, `ConnectionService`, historial
ni cambios en Supabase/`qbola-mail`.

**Instrumentación disponible (debug):** logs `[QBOLA-CALL]` con
`estado X → Y (evento)`, `DTLS remote efectivo=… declarado=… match=…`,
`ICE <fase>`, `media entrante confirmada: IceSelectedPair(…)`, y el rastro de
señalización `señal enviada/aceptada tipo=… seq=… call=…`, `señal descartada: …`
y `señal rechazada por anti-replay (…) tipo=… seq=… call=…`; y en código
`CallController.connectivity` / `CallController.dtlsDiagnostics`.

**Logs exactos a capturar** (`adb logcat | findstr QBOLA-CALL`):

```text
[QBOLA-CALL] estado outgoing → connecting (remoteAccept)
[QBOLA-CALL] estado connecting → connecting (iceConnected)
[QBOLA-CALL] estado connecting → connected (mediaConnected)
[QBOLA-CALL] ICE checking
[QBOLA-CALL] ICE connected
[QBOLA-CALL] media entrante confirmada: IceSelectedPair(local: srflx, remote: srflx, proto: udp, rtt: 42ms, nominated: true)
[QBOLA-CALL] DTLS remote efectivo=sha-256 AB:… declarado=sha-256 AB:… match=true
```

> **Secuencia por dispositivo:** `outgoing` es del **llamante** y `ringing` del
> **llamado**; en un solo teléfono no aparecen ambos. La cadena completa
> `outgoing → ringing → connecting → connected` se observa **entre los dos**
> dispositivos. El `match=true` de DTLS debe aparecer en **ambos**.

**Qué registrar por prueba:** ICE (tipos de candidato reunidos / par
seleccionado), Media (`mediaConnected` sí/no, RTT, tiempo de conexión),
DTLS binding (efectivo == declarado) y Candidate (tipo local/remoto +
protocolo).

**Escenarios (4 dispositivos-red):**

| # | Escenario | Objetivo |
| --- | --- | --- |
| A | Wi-Fi ↔ Wi-Fi | Cadena básica: saliente/entrante/aceptar/audio bidireccional/mute/speaker/hangup/timeout/tono/estados |
| B | Wi-Fi ↔ datos móviles | **El más importante**: ¿STUN basta sin TURN? |
| C | datos móviles ↔ Wi-Fi | NAT asimétrico |
| D | datos móviles ↔ datos móviles (Cuba ↔ Uruguay) | El más difícil y más valioso; mide cuánto hace falta TURN |

**Orden de ejecución:** A → (si A funciona) B → C → D → **tamper DTLS** aparte.

**Prueba negativa DTLS (fingerprint manipulado).** Compilar **un solo lado** con
`--dart-define=QBOLA_CALL_TAMPER_FP=true` (corrompe solo el `fp` **declarado**,
sin tocar el SDP real). Criterio de aceptación, en el **par**:

- El par registra `señal descartada: CallSignalRejected(binding DTLS inválido)`.
- **No** aparece `connecting` ni `connected` en ninguno de los dos.
- **No** aparece `media entrante confirmada`.
- El llamante termina en `timeout` (30 s) al no recibir `answer`.

No basta con que aparezca un error de fingerprint: hay que demostrar que la
llamada **no se establece**.

**Clasificación de fallos (para decidir con evidencia, no por intuición):**

| Síntoma observado | Lectura probable |
| --- | --- |
| ICE no llega a `connected`/`completed` | Conectividad/NAT |
| ICE conecta, pero nunca `media entrante confirmada` | Negociación/media |
| Llega RTP pero `match=false` (DTLS) | Binding |
| Todo OK en Wi-Fi, falla móvil↔móvil | NAT/CGNAT; **evidencia, no bug automático** |
| A/B/C OK, D falla | **Aún no** justifica TURN obligatorio |

**Tabla de resultados (entorno disponible: 1 teléfono físico + 1 emulador):**

| Prueba | Resultado | ICE | Media | DTLS binding | Candidate |
| --- | --- | --- | --- | --- | --- |
| **A** — Wi-Fi ↔ Wi-Fi (2 teléfonos) | ✅ **conecta** (misma LAN) | `checking → connected` | ✅ RTP · **RTT 3–5 ms** | ✅ `match=true` | `host`/`host`, `udp` |
| **B** — Wi-Fi ↔ móvil (teléfono en **4G**) | ✅ **conecta en ambos sentidos** (§12.2) | `checking → connected` | ✅ RTP · RTT ~100–118 ms | ✅ `match=true` | `host`/`srflx`, `udp` |
| **C** — móvil ↔ Wi-Fi | ✅ (ídem B, mismo montaje) | `checking → connected` | ✅ RTP | ✅ `match=true` | `host`/`srflx`, `udp` |
| **D** — móvil ↔ móvil (2 teléfonos en **4G**) | ✅ **conecta en ambos sentidos** | `checking → connected` | ✅ RTP · **RTT 89–143 ms** | ✅ `match=true` | `host`/`srflx`, `udp` |
| A1 emulador↔teléfono (instrumental) | ✅ conecta (tras fix C4) | `checking → connected` | ✅ RTP · 5–44 ms | ✅ `match=true` | `host`/`prflx`, `udp` |
| Negativo DTLS (tamper) | ✅ **rechazado en ambos sentidos** | — | — | `CallSignalRejected(binding DTLS inválido)` | — |

> **P2P con STUN, sin TURN, en A/B/C/D.** TURN sigue sin ser necesario en estos
> escenarios.

> **A1 no es Gate A.** El emulador vive detrás del NAT del PC (`10.0.2.x`), no
> en la LAN; emparejarlo con el teléfono obliga a hairpin NAT. Sirvió para
> hallar el bug de candidatos tempranos, no para aprobar A.

### 12.2 Prueba B/C — resultados (teléfono **4G** ↔ emulador Wi-Fi)

Montaje: el **teléfono** en **datos móviles (4G)** y el **emulador** en la Wi-Fi
del PC (dos NAT distintos). Binarios con el fix de serialización por `callId` y
captura `[QBOLA-CALL]` simultánea en ambos.

**Dirección móvil → Wi-Fi (teléfono 4G llama al emulador).**
- **Intento 1 → falló**: el emulador registró
  `señal rechazada por anti-replay (repeatedSeq) tipo=offer seq=1`. La `offer`
  (con `seq` menor) llegó **después** de ICE (con `seq` mayor) → rechazada → no
  sonó.
- **Intento 2 → ✅ conectó** con media (cadena completa `offer`/`answer` →
  `ICE checking` → `DTLS match=true` → `ICE connected` → `media entrante
  confirmada` → `connected`, candidate pair `host`/`srflx` `udp`, rtt 101 ms).

**Dirección Wi-Fi → móvil (emulador Wi-Fi llama al teléfono 4G).**
- **Intento 1 → ✅ conectó** con media (`host`/`srflx` `udp`, rtt 108–112 ms).

**Hallazgo decisivo (separa "bug nuestro" de "transporte").** El teléfono emisor
registra `señal enviada tipo=offer seq=1` **antes** de generar ICE, y el `seq` se
asigna **síncronamente** al encolar: el orden de envío es correcto. Aun así
siguen apareciendo rechazos `repeatedSeq` **en recepción** en **ambos** extremos
(p. ej. `ice seq=2`/`seq=3` en el teléfono y `ice seq=16` en el emulador; `ice
seq=3`/`ice seq=18` en la dirección inversa), y uno de ellos tumbó la `offer`
(intento 1). Como el emisor ya es ordenado, **la causa no es nuestra: es
reordenación (o duplicación) en la entrega del transporte** (Supabase Realtime
Broadcast), que no garantiza orden. ICE lo tolera (candidatos redundantes); la
**`offer` no** (una `offer` reordenada tras ICE se rechaza y la llamada no
suena). Esto es la **evidencia** que faltaba para implementar la **ventana
anti-replay** (§4.4).

**Repetición tras implementar la ventana anti-replay (§4.4).** Mismo montaje,
teléfono en 4G ↔ emulador Wi-Fi, en limpio (sin llamadas solapadas):

| Dirección | Resultado | Rechazos anti-replay |
| --- | --- | --- |
| móvil(4G) → Wi-Fi (`634237c3`) | ✅ conecta con media, `match=true`, `host`/`srflx` 109 ms | **ninguno** |
| Wi-Fi → móvil(4G) (`24b45016`) | ✅ conecta con media, `match=true`, `host`/`srflx` 130 ms | **ninguno** |

En **ambas** direcciones la llamada conectó al **primer intento** y **no** apareció
ni un `repeatedSeq` ni un `tooOldSeq`: la reordenación del transporte ya no
provoca rechazos. (Un intento previo falló porque las dos llamadas se **solaparon**
—llamada mutua simultánea, *glare*—, no por el protocolo: esa vez la `offer` no
llegó a un teléfono ocupado, sin rechazos anti-replay de por medio. En ese mismo
solapamiento se vio una vez `CallSignalRejected(versión de sobre no soportada)`,
que **no** reapareció en ejecución limpia; queda a vigilar.)

**Métricas reales de una llamada (instrumentación C4).** Se añadió una
instrumentación **solo de diagnóstico** en `IceConnectivityMonitor` (logs
`stats` cada ~2 s y `resumen llamada` al colgar, derivados de `getStats()`).
Muestra real —teléfono en **4G**, llamante, 67 s—:

| Métrica | Valor observado |
| --- | --- |
| Audio entrada | 13.8–33.4 kbps (prom. 19.9) |
| Audio salida | 16.1–33.0 kbps (prom. 22.8) |
| Datos | 163.3 KB in · 187.1 KB out |
| Paquetes | ~3060 in / ~3060 out · **pérdida 0 %** |
| Jitter | 17–21 ms (≈19 ms) |
| RTT (par seleccionado) | 90–136 ms (≈105 ms) |
| Bandwidth disponible (out) | 75–303 kbps |
| Par | `host`/`srflx`, `udp`, DTLS `match=true` |

Estos son los valores **reales** con los que se fiabiliza el indicador de red
(`lib/ui/components/network_indicator.dart`): durante una llamada, el HUD y el
modal muestran estas métricas (RTT, bitrate, pérdida, jitter, datos y si el
camino es **directo P2P** o **retransmitido/TURN**); sin llamada, siguen usando
la latencia al relay. «Vídeo» se muestra como **«No disponible»** (no hay track
hasta la Fase 8). Umbrales en `lib/domain/call/call_media_metrics.dart`.

Segunda muestra —**Wi-Fi↔Wi-Fi** (misma LAN), 19 s—:

| Métrica | 4G (67 s) | Wi-Fi LAN (19 s) |
| --- | --- | --- |
| RTT (par) | 90–136 ms (≈105) | **3–5 ms** |
| Jitter | 17–21 ms | 20–21 ms |
| Pérdida | 0 % | 0 % |
| Audio in / out | 14–33 / 16–33 kbps | 14–15 / 23–34 kbps |
| Datos | 163 KB in · 187 KB out | 15 KB in · 23 KB out |
| Par | `host`/`srflx` | `host`/`host` |

El **RTT** discrimina muy bien (≈105 ms en 4G vs ≈4 ms en LAN); el **jitter** fue
similar en ambas (≈20 ms).

> **Hallazgo lateral (riesgo C18) — corregido.** En intentos previos la `offer`
> **no se enviaba** (`sin canal de llamada … contacto sin suscribir`) aunque el
> contacto ya estaba emparejado y los **mensajes de texto funcionaban**: el canal
> de llamada de un contacto recién añadido no estaba suscrito hasta reabrir la
> app. Con la app reabierta aparecieron **6** canales (antes 5) y la llamada
> salió. **Fix:** `refreshContacts()` se invoca al **llamar**
> (`CallController.call`) y cuando **cambian los contactos** (shell →
> `CallController.refreshContacts`), con guarda `_subscribing` para no duplicar
> canales. Detalle en §13 (C18).

### 12.3 Cierre de C4 — Gates A y D

**A — Wi-Fi ↔ Wi-Fi (2 teléfonos, misma LAN).** Par **directo** `host`/`host`
`udp`, **RTT 3–5 ms**, jitter ~20 ms, **0 % pérdida**, audio 14–34 kbps. Sin TURN.

**D — móvil ↔ móvil (2 teléfonos en 4G), ambos sentidos:**

| Dirección | ICE | DTLS | Media | RTT | Jitter | Pérdida | Par |
| --- | --- | --- | --- | --- | --- | --- | --- |
| tú llamas (`8329152e`, 41 s) | ✅ `checking → connected` | `match=true` | ✅ RTP | 100–143 ms | 15–17 ms | 0 % | `host`/`srflx` |
| él te llama (`84e4ea33`) | ✅ `checking → connected` | `match=true` | ✅ RTP | 89–99 ms | 15–20 ms | 0 % | `host`/`srflx` |

Ambas con `media entrante confirmada` y camino **directo (no relay)**. Muestra de
D (41 s): 101.5 KB in · 116.8 KB out · prom. 20.1 / 23.1 kbps.

**C4 queda completo:** A/B/C/D ✅ + negativo DTLS ✅ + fixes (candidatos ICE
tempranos, tipos de candidato, serialización por `callId`, ventana anti-replay) +
instrumentación de métricas + **indicador real** en el HUD/modal.
Riesgos residuales: **C17** (*glare*) y **C12** (canal efímero).

Evidencia cruda de A1 (lado emulador, sin TURN):

```text
[QBOLA-CALL] estado idle → outgoing (startOutgoing)
[QBOLA-CALL] no se pudieron obtener credenciales TURN: 404 NOT_FOUND
[QBOLA-CALL] estado outgoing → connecting (remoteAccept)
[QBOLA-CALL] ICE checking
[QBOLA-CALL] DTLS remote efectivo=sha-256 85:68:… declarado=sha-256 85:68:… match=true
[QBOLA-CALL] ICE connected
[QBOLA-CALL] media entrante confirmada: IceSelectedPair(local: unknown, remote: unknown, proto: unknown, rtt: 29ms, nominated: true)
[QBOLA-CALL] estado connecting → connected (mediaConnected)
```

**Antes del fix:** con el **teléfono como llamante**, la llamada moría en
`connecting → timeout` (el llamado descartaba los candidatos ICE tempranos y el
teléfono no podía alcanzar al emulador → sin `prflx`). **Tras el fix**, esa misma
dirección (teléfono → emulador) conecta con media:

```text
[QBOLA-CALL] estado idle → ringing (incomingOffer)   # emulador (llamado)
[QBOLA-CALL] DTLS remote efectivo=… declarado=… match=true
[QBOLA-CALL] estado ringing → connecting (accept)
[QBOLA-CALL] ICE checking
[QBOLA-CALL] ICE connected
[QBOLA-CALL] media entrante confirmada: IceSelectedPair(local: prflx, remote: host, proto: udp, rtt: 8ms, nominated: true)
[QBOLA-CALL] estado connecting → connected (mediaConnected)
```

El fix queda **validado en ambos sentidos** (emulador↔teléfono), sin TURN.

**Prueba negativa DTLS (✅ en dispositivo, ambos sentidos).** Teléfono compilado
con `QBOLA_CALL_TAMPER_FP=true` (corrompe solo el `fp` **declarado**, sin tocar
el SDP real) y emulador normal:

```text
# Neg-B (emulador llama; teléfono manipulado)
teléfono:  señal aceptada tipo=offer seq=1 call=ff0e7917  → ringing (incomingOffer)
teléfono:  ringing → connecting (accept); señal enviada tipo=answer seq=1 call=ff0e7917
emulador:  señal descartada: CallSignalRejected(binding DTLS inválido)

# Neg-A (teléfono llama; oferta manipulada)
teléfono:  señal enviada tipo=offer seq=1 call=0f115911
emulador:  señal descartada: CallSignalRejected(binding DTLS inválido)   (nunca sonó)
```

En **ninguno** de los dos extremos apareció `media entrante confirmada` ni
`connecting → connected`: **no hay conexión parcial**.

> **Observación (explicada en Prueba B).** En un primer intento de Neg-B el
> teléfono rechazó señales por `anti-replay (repeatedSeq)` y no llegó a sonar; no
> se reprodujo con los mismos binarios. En la prueba **B** (4G↔Wi-Fi) el fenómeno
> se reprodujo y se **identificó la causa**: era un **bug propio de concurrencia**
> (señales enviadas con `unawaited()`, ICE con `seq` mayor saliendo antes que la
> `offer`). Corregido serializando los envíos por `callId` (`KeyedTaskQueue`); la
> `offer`, con `seq` menor, ya no puede llegar después de ICEs con `seq` mayor.

**Reglas de decisión (según resultados, sin parchear antes de medir):**

- **A/B/C/D OK** → P2P/STUN-first sin TURN funciona en esos escenarios.
- **D falla, A/B/C OK** → STUN-first válido; TURN queda como fallback futuro.
- **B/C fallan con frecuencia** → investigar redes móviles **antes** de tocar la
  arquitectura.
- **A falla** → parar y arreglar WebRTC antes de seguir.
- Un fallo por NAT **se registra**; **no** se “arregla” metiendo TURN y dándolo
  por bueno (destruiría el dato para decidir sin infraestructura propia).

---

## 13. Riesgos abiertos

| # | Riesgo | Nivel | Nota |
| --- | --- | --- | --- |
| C1 | **NAT simétrico** impide P2P | 🟠 | Con C3 se declara `failed` **sin esperar**; mitigación futura: TURN opcional. |
| C2 | **Redes móviles** restrictivas | 🟠 | Probar en datos reales (pruebas 2/3). |
| C3 | **Conectividad Cuba** | 🟠 | Probar específicamente (prueba 4). |
| C4 | **Llamada en segundo plano / app cerrada** | 🟠 | Se aborda en la **Fase C7** (§16): C7.3 (Android FG service) y C7.4 (iOS CallKit). La llamada **entrante** con la app cerrada (push/PushKit) sigue siendo 7.2. |
| C5 | **Batería** y wakelock durante la llamada | 🟡 | Medir consumo en dispositivo; el wakelock ya se activa en `connected`. |
| C6 | **iOS CallKit** | 🟠 | **Diseñado en §16.7 (C7.4)**; implementación cuando haya Mac + iPhone. Requisitos y revisión de Apple. |
| C7 | **Android foreground service** | 🟡 | **Diseñado en §16.9 (C7.3):** nativo Kotlin, tipo `microphone` + notificación persistente con acciones. Sin Firebase. |
| C8 | **Privacidad de candidatos ICE** | 🟡 | Posible uso de mDNS candidates. |
| C9 | **Verificación del fingerprint DTLS en dispositivo** | 🟢 | **Verificado en dispositivo (A1):** `match=true` (efectivo == declarado/autenticado). Falta la prueba negativa (tamper) en dispositivo. |
| C10 | **Disponibilidad de STUN público** | 🟡 | Permitir STUN propio por `--dart-define`. |
| C11 | **Replay de señales** | 🟢→🟡 | **Cerrado en C1** (AAD v2 + `seq`/`ts` + guard). Residual: validar en dispositivo. |
| C12 | **Canal efímero**: reconexión a mitad de negociación pierde la llamada | 🟡 | Aceptado en 7.1. |
| C13 | **Candidatos ICE tempranos descartados** | 🟢 | **Bug hallado en dispositivo (C4)** y corregido (`IceCandidateBuffer`): rompía la llamada en un sentido. |
| C14 | **Emulador detrás del NAT del PC** | 🟡 | No es un peer LAN válido; Gate A requiere 2 dispositivos reales. |
| C15 | **Reordenación de señales por concurrencia propia** | 🟢 | **Bug propio hallado en C4 (prueba B)** y corregido (`KeyedTaskQueue`: envíos serializados por `callId`, `seq` síncrono). Verificado en dispositivo: los envíos salen ordenados. |
| C16 | **Reordenación del transporte (Supabase Realtime)** | 🟢 | **Mitigado (§4.4):** ventana anti-replay implementada y verificada en dispositivo (§12.2): B en ambos sentidos conecta al primer intento **sin rechazos** (`repeatedSeq`/`tooOldSeq`). Residual: vigilar en A/D. |
| C17 | **Llamada mutua simultánea (*glare*)** | 🟢 | **Implementado (§4.5):** desempate determinista por clave de firma (**mayor gana**); el perdedor cancela su intento (marca el `callId` terminado) y adopta la entrante (`ringing`); el ganador **ignora** la invitación; `busy` solo si la llamada no es reemplazable. Sin cambios de protocolo. Pendiente: prueba física de llamada cruzada. |
| C18 | **Canal de llamada de un contacto nuevo sin suscribir** | 🟢 | **Bug hallado en C4** y corregido: `refreshContacts()` solo se llamaba en `start()`. Ahora se re-suscribe al **llamar** (`CallController.call`) y cuando **cambian los contactos** (shell → `CallController.refreshContacts`), con guarda anti-suscripción-concurrente (`_subscribing`). |

---

## 14. Plan de implementación (fases pequeñas)

- **Fase C0 (esta etapa):** documentación (este documento + `p2-7` + alineación). ✅
- **Fase C1 — Endurecer la señalización (✅ implementada):** sobre **v2** con
  **AAD v2** (`callId`/`seq`/`ts`/sender/receiver), guard **anti-replay** y
  **binding del fingerprint DTLS** con la identidad (con test negativo
  obligatorio). Archivos: `lib/infra/call/call_signal_sealer.dart` (nuevo),
  `lib/infra/call/call_signaling.dart`, `test/infra/call/call_signal_sealer_test.dart`.
  Pendiente de C1: **validación en dispositivo** del fingerprint efectivo (§4.3).
- **Fase C2 — Máquina de estados (✅ implementada):** estados/eventos explícitos,
  transiciones cerradas (rechazo de las inválidas), timeout y gates 1–5.
  Archivos: `lib/domain/call/call_state_machine.dart` (nuevo),
  `lib/app/call_controller.dart`, `lib/ui/chat/call_screen.dart`,
  `test/domain/call/call_state_machine_test.dart` (nuevo).
- **Fase C3 — Robustez ICE (✅ implementada):** `connected` solo con **media
  entrante** real (ICE≠connected), timeouts **separados** (señalización/ring/
  ICE/media/grace), **candidate pair** registrado sin IPs, estados ICE mapeados
  y **fail-fast** si ICE falla. Archivos: `lib/domain/call/call_connectivity.dart`
  (nuevo), `lib/infra/call/ice_connectivity_monitor.dart` (nuevo),
  `lib/app/call_controller.dart`, `lib/domain/call/call_state_machine.dart`,
  `test/domain/call/call_connectivity_test.dart` (nuevo).
  Pendiente de C3: **gate físico A/B/C** en C4.
- **Fase C4 — Verificación en dispositivo (✅ completada):**
  - **A/B/C/D ✅** con **dos teléfonos físicos**: A (Wi-Fi↔Wi-Fi, `host`/`host`,
    RTT 3–5 ms), B/C (Wi-Fi↔móvil 4G, ambos sentidos), **D (móvil↔móvil 4G,
    ambos sentidos, RTT 89–143 ms)** — todos **directos (P2P), sin TURN**
    (§12.3).
  - A1 (emulador↔teléfono) ✅ en ambos sentidos; **negativo DTLS ✅** (rechazo en
    ambos sentidos, sin conexión parcial).
  - **Fixes hallados y corregidos:** candidatos ICE tempranos, tipos de
    candidato, **serialización por `callId`** (bug propio de concurrencia) y
    **ventana anti-replay (§4.4)** para la reordenación del transporte.
  - **Instrumentación de métricas + indicador real** (HUD/modal) ✅.
  - **C18** (canal de contacto nuevo sin suscribir) hallado y **corregido**.
  - **Riesgos residuales:** **C17** (*glare*) y **C12** (canal efímero).
- **Fase C5 — TURN opcional (futuro):** montar coturn y ejecutar prueba 6. Solo
  si aparece un NAT/escenario donde el P2P falle (en A/B/C/D no hizo falta).
- **Fase C7 — Call Lifecycle & Background (🟡 en curso · se ejecuta ANTES de C6):**
  que la llamada se comporte como una llamada de sistema. Diseño completo en §16.
  - **C7.1 — Desacople de UI (in-app):** minimizar la pantalla de llamada,
    **`MiniCallBar`** global y navegación por la app durante la llamada. Sin
    cambios nativos. *(primera tanda aprobada)*
  - **C7.2 — Ciclo de vida de audio:** interrupciones, *becoming noisy*,
    auricular/altavoz, Bluetooth y micrófono, **sin** destruir el
    `RTCPeerConnection`.
  - **C7.3 — Android background:** foreground service (tipo `microphone`) +
    notificación persistente con acciones + pantalla bloqueada.
    *(diseño aprobado en **§16.9**; nativo Kotlin, sin Firebase)*
  - **C7.4 — iOS background:** CallKit + AVAudioSession + `UIBackgroundModes`
    (**diseño ahora; implementación cuando haya Mac + iPhone**).
  - **C7.5 — Pruebas físicas** (matriz en §16.6).
  - **Fuera de C7:** la llamada **entrante** con la app cerrada (push + PushKit)
    sigue siendo **7.2**.
- **Fase C6 — Vídeo (Fase 8):** añadir track de vídeo, permisos y controles.
  Se ejecuta **después** de C7.

---

## 15. Archivos afectados

**Documentación (esta etapa):**

- `docs/p2-6-llamadas-voz.md` (este documento).
- `docs/p2-7-turn-coturn.md` (TURN opcional).
- `docs/especificacion maestra v1.0.txt` (§40/§41).
- `docs/qbola-1-0-ui-ux.md` (estado real de las llamadas).
- `docs/p2-almacenamiento-local.md` (descripción de la etapa).

**Código (C1 · ✅ hecho):**

- `lib/infra/call/call_signal_sealer.dart` (nuevo) — AAD v2, sobre v2, sellado/
  apertura, extracción del fingerprint DTLS y `CallReplayGuard`.
- `lib/infra/call/call_signaling.dart` — usa el sealer, asigna `seq`/`timestamp`,
  verifica signing antes de descifrar, aplica el guard.
- `lib/ui/shell/qbola_shell.dart` — cablea `Clock`.
- `test/infra/call/call_signal_sealer_test.dart` (nuevo) — binding DTLS
  (positivo/negativo), AAD v2 y anti-replay.

**Código (C2 · ✅ hecho):**

- `lib/domain/call/call_state_machine.dart` (nuevo) — estados, eventos, tabla de
  transiciones cerrada, `isActive`/`isTerminal`.
- `lib/app/call_controller.dart` — emite eventos a la máquina (sin `setState`
  libre), timeout (Gate 2), `hangup` idempotente (Gate 3), `hasCall` (Gate 5).
- `lib/ui/chat/call_screen.dart` — estados nuevos y cierre ante estados
  terminales.
- `test/domain/call/call_state_machine_test.dart` (nuevo) — tabla completa,
  transiciones inválidas y gates 1–5.

**Código (C3 · ✅ hecho):**

- `lib/domain/call/call_connectivity.dart` (nuevo) — fases ICE, candidate pair
  (sin IPs), parsers `getStats`, `hasInboundAudio` y política de timeouts.
- `lib/infra/call/ice_connectivity_monitor.dart` (nuevo) — estados ICE + sondeo
  de `getStats()` → `mediaConnected`/`failed`/`disconnected`.
- `lib/domain/call/call_state_machine.dart` — `iceConnected` pasa a
  auto-transición (no `connected`).
- `lib/app/call_controller.dart` — monitor, timeouts separados, gracia de
  `disconnected` y fail-fast.
- `test/domain/call/call_connectivity_test.dart` (nuevo) — parsers y timeouts.

**Código (C4 · ✅ hecho):**

- `lib/domain/call/call_connectivity.dart` — `IceCandidateBuffer` (retención de
  candidatos ICE tempranos) y `flattenStats` (propaga el `id` de `getStats()`).
- `lib/infra/call/ice_connectivity_monitor.dart` — usa `flattenStats` para
  resolver los tipos del `IceSelectedPair`.
- `lib/app/call_controller.dart` — bufferiza/vacía candidatos ICE (fix C4); el
  `onIceCandidate` ya **no** usa `unawaited`: delega el orden en la cola.
- `lib/infra/call/keyed_task_queue.dart` (nuevo) — cola serializada por clave
  (`callId`): orden de envío == orden de `seq`.
- `lib/infra/call/call_signaling.dart` — `send()` síncrono que asigna `seq` y
  encola el envío por `callId`; `_transmit()` sella y publica en Broadcast.
- `test/domain/call/call_connectivity_test.dart` — buffer + regresión de `id`.
- `test/infra/call/keyed_task_queue_test.dart` (nuevo) — orden intra-clave,
  concurrencia, independencia entre claves, error no bloqueante y `remove`/`clear`.

**Código (indicador real de red · ✅ hecho):**

- `lib/domain/call/call_media_metrics.dart` (nuevo) — `CallMediaMetrics`,
  `CallQuality`, umbrales (`callQualityOf`) y `parseMediaCounters` (puro).
- `lib/infra/call/ice_connectivity_monitor.dart` — publica `mediaMetrics`
  (ValueNotifier) y sigue registrando `stats`/`resumen llamada` (diagnóstico).
- `lib/app/call_controller.dart` — reexpone `mediaMetrics` para la UI.
- `lib/app/network_monitor.dart` — `CapabilityStatus.unavailable` (Vídeo).
- `lib/ui/components/network_indicator.dart` — HUD y modal con métricas reales
  durante la llamada (RTT, bitrate, pérdida, jitter, datos, P2P/TURN).
- `test/domain/call/call_media_metrics_test.dart` (nuevo) — umbrales y parser.

**Código (pendiente, C4+):**

- `lib/ui/shell/calls_groups_screens.dart` — texto de la pestaña desactualizado.
- `lib/infra/call/ice_config.dart` — sin cambios en C3.

**Código (C7 · planificado, §16):**

- `lib/ui/components/mini_call_bar.dart` (nuevo) — barra de llamada activa
  global (avatar + alias + cronómetro + silenciar + volver).
- `lib/ui/shell/qbola_shell.dart` — monta la `MiniCallBar` y rastrea si la ruta
  de `CallScreen` está en primer plano.
- `lib/ui/chat/call_screen.dart` — `contact` **opcional** (reabrir desde la
  sesión), botón **minimizar** y `PopScope` explícito (minimizar ≠ colgar).
- Nativo (C7.3, futuro): `android/app/src/main/AndroidManifest.xml` (permisos
  `FOREGROUND_SERVICE`/`FOREGROUND_SERVICE_MICROPHONE`/`POST_NOTIFICATIONS` +
  `<service>`) y el servicio de llamada.

**No se tocan:** `Envelope v1`, `BlobStore`, `RelayClient`,
`SupabaseRelayClient`, Realtime de mensajes (`qbola-mail`), ni la arquitectura
de mensajería.

---

## 16. Fase C7 — Call Lifecycle & Background

> Estado: **diseño aprobado** (2026-10-07). Ejecución **antes** de C6 (vídeo).
> Primera tanda aprobada: **solo C7.1** (UI, sin cambios nativos).

### 16.1 Principio

**La llamada pertenece a la sesión, no a una pantalla.** `CallScreen` es una
vista; el estado y el `RTCPeerConnection` viven fuera de ella y sobreviven a
cualquier `push`/`pop` de rutas.

### 16.2 Estado actual (verificado en código)

Ya es cierto:

- `CallController` se crea en el **shell** y se publica por `CallScope`/`CallHost`
  ([`call_scope.dart`]), por lo que la sesión **ya sobrevive** a la pantalla.
- `CallScreen` **no** tiene `PopScope`: hacer *atrás* **no** hace teardown. El
  teardown solo ocurre por eventos de la máquina de estados
  (`hangup`/`remoteHangup`/`timeout`/`failed`).
- `CallController` ya contiene todo lo que se propuso como `CallSession`
  (`callId`, `peer`, `state`, `_pc`, streams, signaling, monitor, métricas).

Huecos reales (lo que C7 resuelve):

| # | Hueco | Fase |
| --- | --- | --- |
| 1 | **No hay forma de volver a la llamada**: al minimizarla sigue viva pero **invisible** | C7.1 |
| 2 | `CallScreen` exige `contact` por constructor: no se puede reabrir desde la sesión | C7.1 |
| 3 | **Ciclo de vida de audio**: no se escuchan `interruptionEventStream` ni `becomingNoisyEventStream` | C7.2 |
| 4 | **Sin foreground service** ni notificación de llamada en Android | C7.3 |
| 5 | **Sin CallKit/`UIBackgroundModes`** en iOS | C7.4 |

### 16.3 Decisiones congeladas

| Tema | Decisión |
| --- | --- |
| `CallSession` | **Es `CallController`**. No se renombra ni se refactoriza (sería churn sin valor). |
| Teardown | Solo por eventos de la máquina de estados. **Nunca** por navegación. |
| UI de llamada activa | `CallScreen` (vista completa) + `MiniCallBar` (global, en el shell). |
| Minimizar | *Atrás* y botón dedicado **minimizan**; no cuelgan. |
| Notificación de llamada | Sin contenido sensible: solo alias + duración + acciones. |
| iOS | Se **diseña** ahora (§16.7); se **implementa** cuando haya Mac + iPhone. |
| Fuera de alcance | Llamada **entrante** con la app cerrada (push/PushKit) = **7.2**. |

### 16.4 C7.1 — Desacople de UI (in-app) · *primera tanda*

Objetivo: poder seguir hablando mientras se usa la app con normalidad.

**Contrato nuevo de `CallScreen`**

- `contact` pasa a ser **opcional**: si es `null`, toma el par de la sesión
  (`calls.peer`). Así se puede **reabrir** sin volver a llamar.
- `start: true` sigue significando "iniciar una llamada saliente".
- Botón **minimizar** (chevron hacia abajo) además de *Colgar*; el gesto *atrás*
  también minimiza (`PopScope` explícito, sin teardown).

**`MiniCallBar` (nueva)**

- Se monta **una sola vez** en el shell, por encima de la barra de pestañas.
- Visible si: hay llamada `isActive` **y** la ruta de `CallScreen` **no** está
  en primer plano (el shell recuerda el estado de esa ruta).
- Contenido: avatar + alias + cronómetro + **silenciar** + **volver**.
- Al tocarla → reabre `CallScreen` de la sesión (idempotente: **no** crea una
  llamada nueva y **no** duplica la pantalla).
- En estados `ringing` (entrante sin aceptar) **no** se muestra: para eso ya
  está la pantalla de llamada entrante.

**Criterios de aceptación (C7.1)**

1. Minimizar desde `CallScreen` (botón o *atrás*) → la llamada **continúa**.
2. Navegar Chats ↔ Contactos ↔ Yo, abrir **otro** chat y enviar/recibir
   mensajes → la llamada **no** se corta.
3. Tocar la `MiniCallBar` → vuelve a `CallScreen` con la **misma** llamada y el
   cronómetro correcto.
4. `hangup` desde `CallScreen` **y** desde la `MiniCallBar` → termina y libera.
5. Estando minimizado, una `offer` entrante responde `busy` (no se abre una
   segunda llamada).
6. `MiniCallBar` **no** aparece en `idle`/terminal ni durante `ringing`.

**Archivos previstos:** `lib/ui/shell/qbola_shell.dart`,
`lib/ui/chat/call_screen.dart`, `lib/ui/components/mini_call_bar.dart` (nuevo).

### 16.5 C7.2–C7.3 — Audio y Android background

**C7.2 — Ciclo de vida de audio.** Con `audio_session` ya configurado
(`voiceChat` + `playAndRecord`), se añade:

- `interruptionEventStream`: `connected → audioInterrupted → connected` **sin**
  destruir el `RTCPeerConnection`.
- `becomingNoisyEventStream` (desenchufar auriculares → bajar a auricular).
- Ruteo: auricular ↔ **altavoz** ↔ Bluetooth; silencio de micrófono.
- Recuperación tras pérdida temporal de *audio focus*.

**C7.3 — Android background.** Foreground service con
`android:foregroundServiceType="microphone"` y notificación persistente:

```
📞 Llamada con <alias>      03:42
[ Volver a Qbola ]  [ Silenciar ]  [ Colgar ]
```

Permisos/declaraciones que **faltan** hoy en el manifest:
`FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MICROPHONE` (API 34+),
`POST_NOTIFICATIONS` (API 33+) y el `<service>` correspondiente. El proyecto ya
tiene canal nativo propio (`PlatformBridgeHandler.kt`) y
`flutter_local_notifications` 22.x, así que no hace falta un plugin nuevo.
**→ Diseño detallado y decisiones en §16.9.**

### 16.6 C7.5 — Pruebas físicas

| Prueba | Resultado esperado |
| --- | --- |
| `CallScreen` → Chat | continúa |
| Chat A → Chat B | continúa |
| Chats → Contactos → Yo | continúa |
| Qbola → Home | continúa (C7.3) |
| Qbola → otra app | continúa (C7.3) |
| Bloquear / desbloquear pantalla | continúa (C7.3) |
| Silenciar / colgar desde *background* | funciona (C7.3) |
| Auriculares Bluetooth (conectar/desconectar) | funciona (C7.2) |
| Interrupción de audio (otra app toma el micrófono) | la llamada **no** se rompe (C7.2) |
| Colgar | libera WebRTC/audio correctamente |

**No se promete** llamada infinita contra el sistema: si el usuario fuerza el
cierre (swipe) o el fabricante mata el proceso, la llamada **termina**. No hay
reconexión de un `RTCPeerConnection` destruido.

### 16.7 C7.4 — iOS (solo diseño por ahora)

- **CallKit** para integrar la llamada en el sistema (UI, auricular, bloqueo).
- **`AVAudioSession`** en modo `playAndRecord`/`voiceChat` (equivalente al
  `AudioSessionConfiguration` actual).
- **`UIBackgroundModes`**: `audio` (y `voip` con **PushKit** para la entrante,
  que es 7.2).
- **Explícito:** el comportamiento de Android **no** se copia a iOS. Requiere
  Mac + iPhone real y revisión de Apple (riesgo **C6** de §13).

### 16.8 No-objetivos de C7

- Vídeo (C6) y TURN (C5).
- Llamada entrante con la app **cerrada** (7.2).
- Reconexión de una sesión muerta por el sistema operativo.
- Grupos (multipartito).

---

### 16.9 C7.3 — Android foreground service (diseño)

> Decisiones aprobadas (2026-10-07): **nativo Kotlin** (sin plugin nuevo),
> notificación **desde que empieza la llamada**, alcance **solo C7.3**
> (sin Firebase/FCM).

**Por qué no hace falta Firebase.** El foreground service es un mecanismo
**local** de Android: mantiene el proceso protegido y muestra la notificación
mientras la llamada vive. FCM solo hace falta para **despertar la app cerrada**
(7.2), que está fuera de C7.3; sus pasos ya están documentados en
`docs/p2-2-paso3-supabase.md` §16.

**Piezas**

| Pieza | Rol |
| --- | --- |
| `CallService` (Kotlin, `Service`) | Servicio en primer plano, `foregroundServiceType="microphone"`; dueño de la notificación. |
| `CallActionReceiver` (Kotlin, `BroadcastReceiver`) | Recibe las acciones de la notificación y las reenvía a Dart. |
| `CallForegroundHandler` (Kotlin) | Canal `com.qbola/call`: `start`/`update`/`stop` (Dart→nativo) y `onAction` (nativo→Dart). |
| `lib/infra/call/call_foreground.dart` (nuevo) | Puerto + `MethodChannelCallForeground`; **no-op** donde no hay soporte (iOS/escritorio/tests). |
| `lib/app/call_controller.dart` | Arranca, actualiza y para el servicio; atiende las acciones. |

**Infraestructura reutilizable (decisión de arquitectura).**

La notificación es una capa **compartida** de "Qbola Notifications", no algo
exclusivo de llamadas. C7.3 implementa **solo** la notificación de llamada, pero
deja la base preparada para que la fase de mensajes la reutilice:

```
                    Qbola Notifications
                           │
             ┌─────────────┴─────────────┐
     Notificación de llamada     Notificación de mensajes
             │                           │
   Foreground Service              FCM + notificación local
             │                           │
        C7.3 — AHORA              7.2 / fase aparte
```

Se comparte: **canales Android**, permisos (`POST_NOTIFICATIONS`), iconografía,
patrón de **acciones** (PendingIntent → BroadcastReceiver → Dart), **deep links**
y la configuración de sonido/vibración/privacidad.

**Fuera de C7.3 (fase aparte):** notificaciones de mensajes de texto y de voz. Su
política de privacidad queda anotada aquí para no contradecirla después: por
defecto el aviso es **genérico** (`💬 Nuevo mensaje` / `🎤 Nuevo mensaje de voz`,
sin alias ni contenido), el audio **no** se reproduce solo (se abre Qbola y el
usuario decide), y los interruptores de contenido/sonido/vibración/pantalla
bloqueada se añadirán a Ajustes respetando la configuración de Android.

**Ciclo de vida**

- `show(alias, estado, silenciado, enEspera)` es **idempotente**: arranca el
  servicio la primera vez y actualiza la notificación después (evita carreras
  entre arrancar/actualizar, y evita la restricción de arrancar un servicio en
  primer plano desde segundo plano más de una vez).
- Se llama al entrar en `outgoing`/`ringing`, en cada transición, cada segundo
  (tick del cronómetro), al silenciar y al pausar.
- `stop()` en estado terminal / `_teardown` y en `dispose` (idempotente).

**Notificación**

- Canal `qbola_call` con `IMPORTANCE_LOW` y **sin sonido**: el tono lo pone la
  app (`CallTone`), para no duplicarlo.
- `ongoing`, `onlyAlertOnce`, categoría `CALL`; `contentIntent` → `MainActivity`.
- Texto: `Llamando…` / `Llamada entrante` / `En espera` / cronómetro.
- **Contenido propio con `RemoteViews`** (`notification_call.xml` +
  `DecoratedCustomViewStyle`): marca las **acciones como botones de icono**
  (Silenciar / Pausar / Colgar) en lugar de texto. El icono de pausa cambia a
  "reanudar" cuando la llamada está en espera. Se mantienen además las
  `.addAction()` de texto para superficies que no dibujan `RemoteViews`
  (Android Auto, reloj).

**Manifest (nuevo)**

```xml
<uses-permission android:name="android.permission.FOREGROUND_SERVICE"/>
<uses-permission android:name="android.permission.FOREGROUND_SERVICE_MICROPHONE"/>
<uses-permission android:name="android.permission.POST_NOTIFICATIONS"/>
<service android:name=".call.CallService"
    android:exported="false"
    android:foregroundServiceType="microphone"/>
<receiver android:name=".call.CallActionReceiver" android:exported="false"/>
```

**Criterios de aceptación (C7.3)**

1. Iniciar/recibir llamada → aparece la notificación (`Llamando…` / `Llamada
   entrante`), sin sonido propio.
2. Al conectar, el texto pasa al cronómetro y se actualiza cada segundo.
3. **Home**, **otra app** y **pantalla bloqueada**: la llamada continúa y la
   notificación sigue ahí.
4. **Silenciar** desde la notificación silencia el micro y el estado de la app
   coincide; **Pausar** pone la llamada en espera (el par ve "En espera") y
   **Colgar** termina la llamada y retira la notificación.
5. Colgar desde la app retira la notificación **sin restos**.
6. `POST_NOTIFICATIONS` (API 33+): si se deniega, la llamada sigue sin aviso
   visible (nunca se rompe).
7. Un aviso de mensaje entrante durante la llamada **no** pisa la notificación
   de llamada (canales e ids distintos).

**Límites**

- Si el usuario **fuerza la detención** (Ajustes → Detener) o el fabricante mata
  el proceso, la llamada **termina**: es comportamiento del sistema, no se
  promete lo contrario.
- No cubre la llamada **entrante con la app cerrada** (7.2 → FCM + CallKit).

---

### 16.10 C7.3b — Pausa (en espera real)

> Decisión aprobada (2026-10-07): la pausa es **"en espera real"**, es decir
> **avisa al par**; no es un simple silencio local.

**Modelo.** La pausa es **ortogonal** al estado de la llamada: no añade estados
a la máquina (`idle`…`connected`); solo es posible con la llamada **en curso**
(`connected`). El `CallController` la lleva con dos banderas:

| Bandera | Significado | Efecto |
| --- | --- | --- |
| `_held` | **Nosotros** pusimos la llamada en espera | Cortamos captura y reproducción; avisamos al par con `hold`. |
| `_peerHeld` | **El par** puso la llamada en espera | Solo se refleja en la UI ("En espera"); el par ya cortó su audio. |

`onHold = _held || _peerHeld` es lo que la UI usa para mostrar "En espera".

**Protocolo.** Se añaden dos señales al sobre cifrado existente (mismo canal,
mismo `seq`/anti-replay, sin cambios de formato):

- `CallSignalType.hold` → "pongo la llamada en espera".
- `CallSignalType.resume` → "reanudo la llamada".

Son señales **no terminales**: no marcan la llamada como cerrada en el guard.

**Corte de audio.** Al pausar (`_held = true`):

- **Captura:** se deshabilitan los `MediaStreamTrack` de audio locales
  (`_syncLocalAudio`, respetando el silencio: `enabled = !_muted && !_held`).
- **Reproducción:** se deshabilitan los tracks de audio de los receptores
  (`pc.getReceivers()`), de modo que **tampoco se oye** al par. Es *best-effort*:
  si falla, al menos no se transmite.
- Al reanudar se invierte el proceso y se avisa con `resume`.

**UI.**

- Pantalla de llamada: botón **Pausar / Reanudar** (solo con la llamada en
  curso) y estado "En espera".
- `MiniCallBar`: botón **Pausar / Reanudar** y subtítulo "En espera".
- Notificación: botón **Pausar / Reanudar** (icono conmutado) y texto
  "En espera". La acción `hold` viaja por el mismo canal `com.qbola/call`.

**Criterios de aceptación (pausa)**

1. Pausar en un extremo → el otro ve "En espera" y **no se oyen** en ninguna
   dirección.
2. Reanudar en el extremo que pausó → el otro vuelve al cronómetro y se
   recupera el audio bidireccional.
3. Colgar durante la pausa funciona desde cualquiera de los dos extremos.
4. La pausa se puede accionar desde la app **y** desde la notificación.

