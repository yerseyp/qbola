# C9.17 · Handshake LAN autenticado para Nearby

Estado: **implementado y probado en laboratorio** (loopback TCP + UDP en memoria).
Requiere **verificación con dos teléfonos físicos** para darse por validado.

## 1. Objetivo y alcance

Integrar las primitivas de `PeerAuthChallenge` (C9.16) y `PeerAuthenticator` en
el flujo TCP real de `LanTransport`, de modo que una identidad descubierta por
UDP **no se considere confiable** hasta completar una prueba criptográfica de
posesión de clave.

Límites respetados:

- `Envelope v1` **sin cambios** (formato y semántica intactos).
- Nearby **no se activa por defecto**.
- **No** se integra `PeerFileTransfer`, ni `NearbyGateway`, ni el *forwarding* mesh.
- **No** se debilita la validación de firmas existente.
- **No** se declara seguridad del canal TCP: solo se implementa **autenticación
  de identidad**, no confidencialidad de transporte.

## 2. Decisión de diseño

El handshake se ejecuta en la **capa de transporte**, antes de aceptar cualquier
sobre. No se modifica el protocolo de mensajes de Qbolá (el sobre E2E sigue
siendo la unidad opaca). Se reutiliza la primitiva de desafío‑respuesta como
**dos autenticaciones unidireccionales cruzadas** dentro del mismo intercambio.

**No** se introduce intercambio de claves ni cifrado de canal TCP: eso sería un
protocolo nuevo y habría requerido aprobación previa. La firma del handshake
**no aporta confidencialidad**.

## 3. Protocolo (3 mensajes, versión 1)

Roles: **iniciador** = cliente TCP (el que envía); **respondedor** = servidor TCP.

```
I → R   challenge   = PeerAuthChallenge(challenger=I, responder=R, nonce_I)
R → I   reply       = challenge_I || firma_R(64) || challenge_R
I → R   response    = firma_I(64)
```

- `challenge_X` = `version(1) | idLen(1) | id(16) | nonce(32) | challengerLen | challengerId | responderLen | responderId | createdAtMs(8) | expiresAtMs(8)`.
- Firma = Ed25519 sobre los **bytes canónicos** del desafío
  (`signingBytes()` = `"qbl-peer-auth1" || version || id || nonce || challengerId || responderId || createdAtMs || expiresAtMs`,
  con separadores `0x00` y **separación de dominio**).
- `firma_R` prueba que R posee la clave de la identidad **esperada** por I.
- `firma_I` prueba que I posee la clave de su identidad, sobre el nonce **fresco**
  de R.

Cada firma liga: **ambas identidades**, **ambos nonces**, **el rol** de cada
extremo (challenger/responder se intercambian) y la **versión de protocolo**
(protegida por ir dentro de los bytes firmados → anti‑downgrade).

### Estados del handshake

`authenticated`, `peerUnknown`, `invalidChallenge`, `unsupportedVersion`,
`invalidProof`, `notAuthorized`, `ioFailure`.

## 4. Framing del transporte (separación control/dato)

```
frame = [u32 big-endian longitud][tipo(1)][carga]
tipo: 0x01 = sobre (kLanFrameEnvelope)   0x02 = control (kLanFrameHandshake)
```

- El servidor **solo** acepta como primer frame un `kLanFrameHandshake`; un
  sobre antes de autenticar hace fallar el handshake y la conexión se cierra sin
  acuse.
- Tras autenticar y autorizar, el servidor acepta **un** frame de sobre
  (`kLanFrameEnvelope`) y responde el byte de acuse `kLanAckByte` (0x01).
- La existencia del tipo de frame **separa** explícitamente el control del
  framing de sobres existente.

Semántica de `SendAccepted` intacta: el acuse TCP **no** equivale a entrega al
destinatario (eso lo confirma el recibo E2E).

## 5. Integración en `LanTransport`

- `send()` (iniciador): conecta → handshake → si autentica, envía el sobre y
  espera acuse. Si el handshake falla, devuelve `SendUnreachable` para que el
  `TransportManager` **caiga al relay** (entrega segura por Supabase).
- `_handle()` (respondedor): handshake → autorización → sobre → acuse. Cualquier
  fallo cierra sin acuse y **sin emitir** nada.
- La autorización (`isAuthorized`) se aplica **después de autenticar** y **antes**
  de aceptar el sobre. El iniciador, además, comprueba la autorización **antes**
  de emitir tráfico (un contacto bloqueado no genera conexión).
- `PeerAuthProvider` es un puerto de **dominio**; su implementación real
  (`ContactsPeerAuthProvider`) resuelve la clave esperada desde contactos y
  autorizaciones guardadas: **nunca** se acepta una clave recibida por la
  conexión, y un anuncio UDP **no** basta para autenticar.

### Límites de recursos

- Tamaño máximo de frame de control: `kLanHandshakeMaxFrame` = 640 B.
- Longitud máxima de ID en el handshake: `kLanHandshakeMaxIdBytes` = 96.
- Timeout de handshake (`handshakeTimeout`, por defecto 5 s).
- Tope de conexiones pendientes (`maxPendingConnections`, por defecto 64): se
  rechaza el exceso antes de autenticar.
- `PeerAuthenticator` acota desafíos pendientes/consumidos.
- Cada conexión usa un `PeerAuthenticator` **fresco** (sin estado compartido
  entre conexiones).

## 6. Garantías reales y límites

**Garantiza:**

- Autenticación **mutua** de identidad: cada extremo prueba poseer la clave
  privada de una identidad **ya conocida** (contacto aceptado o autorización).
- Anti‑suplantación: una identidad anunciada por UDP no determina por sí sola la
  identidad autenticada.
- Anti‑replay/anti‑reflexión: nonces frescos por sesión, desafíos consumidos una
  vez, roles ligados, `decodeChallenge` rechaza bytes sobrantes (evita reenviar
  una `reply` como `challenge`).
- Anti‑downgrade: la versión va dentro de los bytes firmados; versiones no
  soportadas se rechazan.
- Rechazo de sobres antes de autenticar.

**No garantiza (límites explícitos):**

- **Confidencialidad del canal TCP**: el handshake solo autentica identidad. El
  canal no está cifrado; el secreto lo aporta el **sobre E2E**. Un observador de
  la LAN puede ver el framing (no el contenido del sobre).
- **Resistencia a MITM activo sobre el canal** más allá de la autenticación
  (no hay clave de sesión ni *binding* al canal).
- **Autorización interactiva** de peers desconocidos: hoy solo se autentican
  contactos aceptados o autorizaciones guardadas; el caso "desconocido → pedir
  permiso al usuario" no tiene UI en esta fase.
- La firma del handshake **no** sustituye el cifrado de transporte ni la
  validación E2E.

## 7. Archivos

**Nuevos**

- `lib/domain/contracts/peer_auth_provider.dart` — puerto del handshake.
- `lib/infra/transport/lan_handshake.dart` — máquina de estados + resultado.
- `lib/infra/transport/lan_handshake_codec.dart` — códec de frames de control.
- `lib/infra/nearby/contacts_peer_auth_provider.dart` — provider real
  (contactos + autorizaciones).
- `test/infra/transport/lan_handshake_test.dart` — 11 pruebas de protocolo.
- `test/infra/transport/lan_transport_auth_test.dart` — 6 pruebas de transporte.

**Modificados**

- `lib/domain/models/peer_auth_challenge.dart` — `kPeerAuthProtocolVersion`,
  `protocolVersion` firmado, `kPeerAuthSignatureBytes`.
- `lib/domain/services/peer_authenticator.dart` — `unsupportedVersion`.
- `lib/infra/transport/lan_transport.dart` — framing con tipo, handshake,
  límites, fallback seguro.
- `lib/infra/nearby/nearby_runtime.dart` — inyecta provider + fábrica; caja de
  autorizaciones compartida.
- `lib/app/app_services.dart` — pasa `signingSecretKey`; sin clave no se crea
  el runtime (no se acepta LAN sin autenticar).
- `test/infra/nearby/nearby_runtime_test.dart` — nuevo parámetro.

## 8. Pruebas (mapeo al spec)

| # | Caso | Dónde |
|---|------|-------|
| 1 | Handshake mutuo válido | `lan_handshake_test` (1) |
| 2 | Clave privada incorrecta | (2) |
| 3 | Identidad anunciada falsificada | (3) |
| 4 | Replay / reflexión | (4), (5), (6) |
| 5 | Nonces repetidos / fuera de orden | (5), (6) |
| 6 | Versión incompatible / downgrade | (7) |
| 7 | Sobre antes de autenticar | `lan_transport_auth_test` |
| 8 | Contacto revocado durante la conexión | (9), (10) |
| 9 | Frames sobredimensionados / timeout | (11) + `lan_transport_auth_test` |
| 10 | Conexiones concurrentes / recursos | `lan_transport_auth_test` |
| 11 | Fallo LAN → recuperación por Supabase | `lan_transport_auth_test` |
| 12 | Sin regresiones | suite completa |

Resultados: `flutter analyze` sin incidencias; **936** pruebas en verde
(+17 sobre las 919 previas).

## 9. Pasos que requieren dos teléfonos físicos

- Verificar el handshake real sobre Wi‑Fi (descubrimiento UDP → TCP → auth).
- Medir latencia del handshake en dispositivo y comportamiento con pérdida de
  paquetes.
- Confirmar que un tercer dispositivo (identidad desconocida) **no** completa el
  handshake ni entrega sobres.
- Confirmar la caída a Supabase cuando la LAN falla o el peer no autentica.

## 10. Decisión pendiente de aprobación

No fue necesario introducir un protocolo nuevo. Se mantiene, **sin aprobar**,
la posibilidad de un **canal de transporte cifrado** (intercambio de claves +
derivación + protección anti‑downgrade). Si se desea confidencialidad de la LAN,
debe presentarse como propuesta separada antes de implementarse.
