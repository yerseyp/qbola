# C8.5 — Plan de infraestructura TURN (coturn) · **fallback de ICE**

> **Estado: PLAN + C8.5i HECHO. TURN DIFERIDO a propósito (cero gasto).**
> Nada desplegado, ningún secret creado, **ningún VPS ni dominio contratado.**
> Este documento es el entregable de la FASE 23 y el contrato de la decisión.
>
> **Decisión vigente (2026-10-07):** no se paga infraestructura hasta **demostrar
> que hace falta**. Se hizo ya todo lo que es gratis:
> - **C8.5i (hecho):** timeout de 2 s al pedir credenciales TURN → la llamada
>   sigue con STUN sin esperas. El cliente queda **listo** para TURN.
> - **Telemetría (hecha):** el indicador de red y el `resumen llamada` dicen el
>   camino real (`Directo (P2P) · srflx → srflx` / `Retransmitido (TURN) · relay →
>   relay`).
> - **Pendiente gratis:** ejecutar §19 (C8.6) y decidir con datos.
>
> Cuando los datos justifiquen TURN, activarlo es **plug-and-play**: desplegar
> `turn-credentials` + 3 secrets (§6.4) y, si hiciera falta, publicar el APK con
> el timeout. Sin tocar la arquitectura.
>
> Precedente: [p2-7-turn-coturn.md](./p2-7-turn-coturn.md) (diseño de referencia)
> y [p2-6-llamadas-voz.md](./p2-6-llamadas-voz.md) §12 (matriz de conectividad).

---

## 0. Resumen ejecutivo

| Decisión | Valor |
| --- | --- |
| Servidor | **1 VPS con coturn** (nada de clúster) |
| Ubicación | **Miami (US-East)** — alternativa São Paulo |
| Sistema | Ubuntu 24.04 LTS + Docker |
| Instalación | Contenedor `coturn/coturn` con `network_mode: host` |
| Autenticación | **TURN REST API** (`use-auth-secret` + `static-auth-secret`) |
| IP | 1 IPv4 pública (IPv6 desactivada al inicio) |
| TTL de credenciales | **1800 s (30 min)** — aprobado · ver §6.3 |
| Puertos | 3478 UDP/TCP, 5349 TCP, relay **50000–50400/UDP** |
| Secrets Supabase | `TURN_URLS`, `TURN_AUTH_SECRET`, `TURN_TTL_SECONDS` |
| Cambios en Flutter | **Ninguno obligatorio** (solo 1 mejora opcional: timeout) |
| Cambios en la Edge Function | **Ninguno** |
| Migraciones nuevas | **Ninguna** |
| Coste | **≈ 5–12 USD/mes** de VPS; el tráfico TURN entra de sobra en el plan |
| Rollback | Quitar `TURN_URLS` → la función responde 503 → la app sigue por STUN |
| ¿Requiere APK nuevo? | **No** para activar TURN (las credenciales se piden en runtime) |

**Idea clave:** TURN es un **fallback**. ICE ya prefiere lo directo por sí solo
(§10); lo único que hacemos es **poner servidores TURN a su disposición**.

---

## 1. FASE 1 — Auditoría (cerrada)

### 1.1 Diagnóstico del 404

`turn-credentials` devuelve 404 porque **la Edge Function no está desplegada**.

`supabase functions list` (proyecto `fuwxnprnfwhwkewbffov`):

| slug | versión | verify_jwt |
| --- | --- | --- |
| `relay-register-challenge` | 6 | true |
| `relay-push` | 15 | false |
| `turn-credentials` | — | **no existe** |

Descartados el resto de casos: el slug y la URL son correctos
(`RelayTurnCredentials` invoca `turn-credentials`); no es autenticación (eso daría
`401 NO_SESSION`, que emite la propia función, no 404); la función nunca responde
404; y no está desplegada con otro nombre (el listado es completo).

**Conclusión:** `turn-credentials` devuelve 404 porque no está desplegada.
**La solución correcta** es desplegarla **después de tener coturn operativo** y con
sus secrets puestos; desplegarla antes solo devolvería `503 NOT_CONFIGURED`.

### 1.2 ¿Hay servidor TURN detrás? **No.**

`supabase secrets list` solo tiene `FCM_SERVICE_ACCOUNT`,
`RELAY_PUSH_WEBHOOK_SECRET` y los inyectados por Supabase. **No existen
`TURN_URLS`, `TURN_AUTH_SECRET` ni `TURN_TTL_SECONDS`.** No hay coturn, ni
dominio TURN, ni infraestructura en el repo. La doc ya lo dice: *"no montado
coturn"*.

- **TURN encontrado:** no · **Proveedor:** ninguno (diseño previsto: coturn propio)
- **Servidor / Configuración:** no existen · **Estado:** la app sabe pedirlas y
  seguir sin ellas; no hay quién las emita ni quién las sirva.

### 1.3 Lo que ya está hecho (no repetir)

- **Cliente:** `ice_config.dart` (STUN siempre + TURN si hay credenciales),
  `CallController._openPeer()` pide credenciales antes del `RTCPeerConnection`
  (*best-effort*).
- **Servidor:** `turn-credentials/index.ts` completo (HMAC-SHA1 tipo REST, TTL
  60–3600, exige `devices.auth_user_id`).
- **Telemetría:** `IceCandidateType`, `usesRelay` y el indicador de red ya
  muestran **"Directo (P2P)"** vs **"Retransmitido (TURN)"**.

### 1.4 Huecos detectados

| # | Hueco | Impacto | ¿Bloquea C8.5? |
| --- | --- | --- | --- |
| H1 | Sin timeout al pedir credenciales TURN: `_openPeer` las **espera** antes de crear el `RTCPeerConnection` | Con TURN configurado, un endpoint lento **retrasa el inicio de la llamada** | **Sí** → se corrige en C8.5i (obligatorio) |
| H2 | `resumen llamada` no imprime el par seleccionado | Solo diagnóstico | No |
| H3 | La función no tiene *rate limiting* | Abuso con una cuenta válida | No (lo acotan las cuotas de coturn) |

---

## 2. Arquitectura final

```
┌──────────────────────────┐        ┌──────────────────────────┐
│  Qbolá (Flutter, Cuba)   │        │ Qbolá (Flutter, Uruguay) │
└────────────┬─────────────┘        └────────────┬─────────────┘
             │ 1. JWT de sesión (dispositivo)    │
             ▼                                   ▼
      ┌──────────────────────────────────────────────┐
      │  Supabase Edge Function · turn-credentials    │
      │  valida JWT → devices.auth_user_id → HMAC     │
      └───────────────────┬──────────────────────────┘
                          │ 2. { urls, username, credential, expiresAt, ttl }
                          ▼
             ┌────────────────────────────┐
             │      RTCPeerConnection     │   iceTransportPolicy = all (defecto)
             │        (libwebrtc)         │
             └───────────┬────────────────┘
                    ┌────┴─────┐
              direct pair   relay pair
              host/srflx        │
              /prflx            ▼
                    │    ┌───────────────┐
                    │    │ coturn (VPS)  │  ← solo si lo directo no conecta
                    │    └───────┬───────┘
                    └──────┬─────┘
                           ▼
                  audio Opus cifrado E2E
                  (DTLS-SRTP: coturn solo ve paquetes cifrados)
```

La **señalización** (SDP/ICE, incluida la retransmisión de C8.4) **no pasa por
TURN**: sigue por el Broadcast cifrado de Supabase. TURN solo puede llegar a
transportar **medios**, y solo cuando lo directo falla.

---

## 3. FASE 2 — Diseño del VPS

| Recurso | Recomendado | Mínimo | Por qué |
| --- | --- | --- | --- |
| CPU | 1–2 vCPU | 1 vCPU | coturn solo reenvía paquetes UDP; ~0 CPU con pocas llamadas |
| RAM | 1–2 GB | 1 GB | huella de coturn: decenas de MB |
| Disco | 20–25 GB NVMe | 10 GB | SO + Docker + logs |
| IPv4 | **1 pública fija** | 1 | obligatoria (los peers se conectan a ella) |
| IPv6 | **desactivada** al inicio | — | simplifica firewall/routing; se puede añadir luego |
| Puerto | 1 Gbps | 100 Mbps | una llamada Opus ≈ 64 kbit/s: sobra |
| Tráfico | 1 TB/mes o "ilimitado" | 1 TB | ver §9: 1.000 llamadas de 5 min ≈ 2,4 GB |
| SO | **Ubuntu 24.04 LTS** | Debian 12 | guía estable, Let's Encrypt y Docker triviales |
| Docker | **sí** | — | imagen oficial `coturn/coturn`, actualizaciones limpias |
| Dominio | `turn.<dominio-de-qbola>` | — | necesario para TLS con certificado válido |

**1 VPS, 1 IPv4, coturn.** Sin clúster, sin balanceador, sin HA en esta fase.

### 3.1 **C8.5a** — Comparativa de proveedores en Miami (datos 2026, a verificar al contratar)

| Proveedor | Plan | Precio | Incluido | Tráfico extra | Notas |
| --- | --- | --- | --- | --- | --- |
| **Vultr** | High Performance 1 GB (Miami) | **$6/mes** | 1 vCPU AMD EPYC/Xeon, 1 GB, 25 GB NVMe, **2 TB** | $0.01/GB | Facturación por horas · *Looking Glass* por región · 32 ubicaciones (mover después) |
| **Kamatera** | Basic 1 GB (Miami) | **$4/mes** | 1 vCPU Type A, 1 GB, 20 GB NVMe, **5 TB** | $0.01/GB | El más barato y el que más tráfico incluye · prueba $100/30 días · CPU Type A es la clase más débil |
| **Akamai (Linode)** | Nanode 1 GB (Miami) | **$5/mes** | 1 vCPU, 1 GB, 25 GB SSD, **1 TB** | **$0.005/GB** (el más bajo) | 40 Gbps de entrada · crédito $100/60 días para nuevos · marca en transición |
| **BuyVM / Frantech** | MIA Ryzen KVM 1 GB | **$3.50/mes** | 1 core Ryzen 3.9 GHz+, 1 GB, 20 GB NVMe, **1 Gbps sin límite** | — (sin límite) | **Suele estar AGOTADO** (el plan de 1 GB figuraba sin stock) · aprovisionado no instantáneo · cambio de dueño · reembolso 3 días |
| **Cloudzy** | Miami 1–2 GB | ~$2.50–3.95/mes | specs menores | según plan | Proveedor pequeño: **riesgo alto** para un servicio en producción |

#### Recomendación C8.5a

**Principal: Vultr — Miami, High Performance 1 GB ($6/mes, 2 TB).**

- Aprovisionado instantáneo y **facturación por horas** → permite desplegar, **medir latencia real** (su *Looking Glass* tiene archivos de prueba por región) y destruir sin coste apreciable. Encaja con el criterio de aceptación de §4.
- 2 TB cubren de sobra la estimación de §9 (1.000 llamadas de 5 min ≈ 2,4 GB) y el extra cuesta $0.01/GB.
- Es el más "aburrido" de operar: snapshot, firewall en panel, 32 ubicaciones si algún día hay que mover el relay.

**Alternativa más barata: Kamatera Miami ($4/mes, 5 TB).** Si el coste manda, es la mejor relación precio/tráfico; a cambio, CPU Type A y un SLA reportado (~99,94 %) algo por debajo del declarado.

**Alternativa conservadora: Akamai/Linode Miami ($5/mes).** El mejor precio de exceso ($0.005/GB) y la red más grande; 1 TB incluido ya es suficiente para el volumen previsto.

**BuyVM** sería la opción ideal por precio/unlimited (1 Gbps sin límite), pero **el stock es el problema**: hay que comprobar disponibilidad real antes de contar con él. **Cloudzy** no lo recomiendo para producción con el panorama actual.

#### Diligencia debida antes de pagar (obligatoria)

1. **Disponibilidad real** del plan exacto en Miami (varios figuran agotados).
2. **UDP y rangos personalizados**: confirmar que el firewall del proveedor permite **UDP 3478 y un rango arbitrario** (50000–50400) sin filtrado. Algunos lo restringen.
3. **AUP / términos**: confirmar que permiten un **servicio de retransmisión (TURN)** y revisar la política sobre **Cuba** (Qbolá presta servicio a usuarios cubanos; los servicios de telecomunicaciones suelen estar autorizados, pero conviene validarlo con cada proveedor).
4. **DDoS**: comprobar que la protección cubre **UDP** (no solo HTTP).
5. **Medir antes de comprometerse**: desplegar en modo horas, lanzar `mtr` desde el VPS a una IP cubana y a una uruguaya, y solo entonces decidir ubicación/proveedor definitivos.

---

## 4. FASE 3 — Ubicación (recomendación final)

| Candidata | Latencia a Cuba | Latencia a Uruguay | Notas |
| --- | --- | --- | --- |
| **Miami** | **la mejor** (~40–80 ms) | ~110–150 ms | Hub de los cables del Caribe/LatAm. Es donde más tránsito cubano aterriza |
| São Paulo | media (~120–160 ms) | buena (~60–90 ms) | Excelente para Uruguay; para Cuba depende de la ruta del día |
| Montevideo | mala (~130–170 ms) | **la mejor** | Solo bueno para un extremo |
| Europa | la peor (+150–200 ms) | +180–220 ms | Descarta para relay de voz |

**Recomendación: Miami.**

Razón: el extremo **restrictivo** es Cuba, y el objetivo del relay es *salvar las
redes difíciles*. Poner el relay cerca del extremo problemático es lo que más
mejora el caso peor; el lado uruguayo aguanta ~120 ms sin problema para voz.
Miami además es el punto de aterrizaje habitual del tráfico cubano, así que la
ruta suele ser "limpia" en los dos sentidos.

**Alternativa (plan B): São Paulo** si aparecen pegas comerciales/operativas de
contratar en EE. UU. (Qbolá es un servicio de telecomunicaciones; conviene
revisar los términos del proveedor antes de contratar).

**Criterio de aceptación:** medir con `mtr`/`ping` desde el VPS a una IP cubana y
a una uruguaya **antes** de fijar la elección definitiva (C8.5a).

---

## 5. FASE 4 + 14 — Coturn (Docker) y TLS

### 5.1 Por qué Docker y con `network_mode: host`

El rango de puertos *relay* es **UDP y dinámico**: con red *bridge* habría que
publicar cientos de puertos y el NAT de Docker añadiría latencia y problemas con
las direcciones anunciadas. Con **`network_mode: host`** coturn ve la interfaz
real y publica los puertos directamente en el firewall del VPS.

### 5.2 `coturn/turnserver.conf` (borrador)

```ini
# --- Escucha ---
listening-port=3478
tls-listening-port=5349
# Si más adelante se quiere esquivar DPI/cortafuegos cubanos:
# alt-tls-listening-port=443

# --- Identidad pública (detrás de NAT de nube hay que fijarla) ---
relay-ip=<IP_PUBLICA_DEL_VPS>
external-ip=<IP_PUBLICA_DEL_VPS>
realm=turn.<DOMINIO>
server-name=turn.<DOMINIO>

# --- TURN REST API (FASE 5) ---
use-auth-secret
static-auth-secret=<TURN_AUTH_SECRET>   # nunca en Git; montado como secreto
stale-nonce=600

# --- Rango de relay (FASE 13) ---
min-port=50000
max-port=50400

# --- TLS (FASE 14) ---
cert=/etc/letsencrypt/live/turn.<DOMINIO>/fullchain.pem
pkey=/etc/letsencrypt/live/turn.<DOMINIO>/privkey.pem

# --- Cuotas y capacidad (FASE 11/12) ---
total-quota=50
max-bps=20000
bps-capacity=2500000

# --- Endurecimiento (FASE 16) ---
fingerprint
no-multicast-peers
no-loopback-peers
denied-peer-ip=0.0.0.0-0.255.255.255
denied-peer-ip=10.0.0.0-10.255.255.255
denied-peer-ip=100.64.0.0-100.127.255.255
denied-peer-ip=127.0.0.0-127.255.255.255
denied-peer-ip=169.254.0.0-169.254.255.255
denied-peer-ip=172.16.0.0-172.31.255.255
denied-peer-ip=192.0.0.0-192.0.0.255
denied-peer-ip=192.168.0.0-192.168.255.255
denied-peer-ip=198.18.0.0-198.19.255.255
denied-peer-ip=224.0.0.0-255.255.255.255
no-cli                      # sin consola de administración expuesta
no-software-cli

# --- Logs (FASE 17) ---
log-file=stdout
simple-log
```

> ⚠️ **A verificar en C8.5b** (no lo doy por sentado): la **unidad** de
> `max-bps`/`bps-capacity` (coturn las documenta como *bytes* por segundo, no
> bits) y el nombre exacto de las opciones según la versión que instalemos.
> Se comprueba con `turnserver --help | grep -E 'max-bps|bps-capacity|quota'`.

### 5.3 `docker-compose.yml` (borrador)

```yaml
services:
  coturn:
    image: coturn/coturn:latest      # fijar la versión exacta al instalar
    container_name: coturn
    restart: unless-stopped
    network_mode: host
    volumes:
      - ./turnserver.conf:/etc/coturn/turnserver.conf:ro
      - /etc/letsencrypt:/etc/letsencrypt:ro
    command: ["-c", "/etc/coturn/turnserver.conf"]
```

*(El `static-auth-secret` no se escribe en el `.conf` versionado: se inyecta por
`env_file`/secreto de Docker y el `.conf` lo referencia, o se genera el `.conf`
final en el servidor. Decisión fina en C8.5b.)*

### 5.4 TLS (FASE 14)

1. DNS: `turn.<DOMINIO>` → **A** a la IP del VPS.
2. `certbot certonly --standalone -d turn.<DOMINIO>` (necesita el 80 libre un
   momento; alternativa: **DNS-01**, que no necesita ningún puerto).
3. Renovación: `certbot renew --deploy-hook "docker restart coturn"`.
   coturn **no recarga el certificado en caliente**: hay que reiniciarlo.
4. Certificados montados **read-only** en el contenedor
   (`/etc/letsencrypt:/etc/letsencrypt:ro`). El contenedor necesita permiso de
   lectura de `privkey.pem` (root o grupo `ssl-cert`).
5. **Nada de certificados autofirmados** en producción. Si algún día se usa
   `alt-tls-listening-port=443`, el mismo certificado sirve.

---

## 6. FASE 5 + 6 + 7 + 8 — Endpoint, secrets y TTL

### 6.1 `TURN_URLS` (FASE 9) — formato exacto que **ya** acepta Flutter

`TurnCredentials.fromJson` acepta `urls` como **lista** o **string único**, y lo
pasa tal cual a `iceServers[].urls` de `flutter_webrtc`. El endpoint parte
`TURN_URLS` por comas. Por tanto:

```text
TURN_URLS=turn:turn.<DOMINIO>:3478?transport=udp,turn:turn.<DOMINIO>:3478?transport=tcp,turns:turn.<DOMINIO>:5349?transport=tcp
```

Compatibilidad verificada contra el código actual: la respuesta de la función
(`urls`, `username`, `credential`, `expiresAt`) **coincide exactamente** con lo
que `TurnCredentials.fromJson` exige. No hace falta tocar nada.

> **Nota de coste/servidor:** cada URL de TURN genera **su propio puerto y su
> propia *allocation*** en libwebrtc. Con 3 URLs, una llamada puede abrir hasta
> 3 allocations por extremo (≈6 por llamada). Se verifica en C8.5j; si molesta,
> la opción de 2 URLs (UDP + TLS) reduce allocations a la mitad.

### 6.2 Secrets en Supabase (FASE 6)

| Secret | Contenido | Notas |
| --- | --- | --- |
| `TURN_URLS` | lista separada por comas (§6.1) | no es secreto, pero viaja junto |
| `TURN_AUTH_SECRET` | el `static-auth-secret` de coturn | **único secreto real** |
| `TURN_TTL_SECONDS` | `1800` | acotado a 60–3600 por la función |

- **`TURN_REALM` no hace falta** en la función: el realm es configuración de
  coturn (`realm=`), no participa en el cálculo del HMAC. Los clientes WebRTC no
  necesitan conocerlo.
- El secreto **no está en Flutter**, **no va a Git**, **no se imprime** en logs.

### 6.3 TTL recomendado (FASE 7): **1800 s (30 min)** — **APROBADO**

Razonamiento (esto es lo importante y tiene una trampa):

- La credencial REST lleva la **expiración en el `username`**; coturn la valida en
  el `Allocate` **y en los `Refresh`** (cada ~10 min renueva la allocation).
- Si el TTL caduca **durante** la llamada, el `Refresh` se rechaza y **la
  allocation se cae**: la llamada se corta. libwebrtc **no** vuelve a pedir
  credenciales a mitad de llamada.
- Por tanto el TTL **no puede ser más corto que la llamada**, y el **600 s por
  defecto de la función rompería llamadas de más de ~10 minutos**.
- 1800 s cubre con holgura las llamadas reales, y sigue siendo temporal: una
  credencial robada sirve, como máximo, 30 min y solo **para retransmitir**
  (no da acceso a datos ni a contenido, que va cifrado E2E).
- Si en las pruebas aparecen llamadas largas, subir a 3600 s sin tocar código
  (solo el secret).

### 6.4 Despliegue de la función (FASE 8)

- **Sin cambios de código.** Se despliega **después** de que coturn funcione:
  `supabase functions deploy turn-credentials --project-ref fuwxnprnfwhwkewbffov`
  (con verificación de JWT activada: la función valida la sesión igualmente).
- Se mantiene la comprobación `devices.auth_user_id` (solo dispositivos
  enrolados).
- **Ninguna migración nueva.** `devices.auth_user_id` ya existe (migración 0011).

---

## 7. FASE 10 — Preferencia de ICE (corrección)

**No hay que implementar nada para "preferir directo": ICE ya lo hace.**

- ICE reúne **todos** los candidatos (`host`, `srflx`, `prflx`, `relay`) y prueba
  **todos los pares**, ordenándolos por prioridad de tipo:
  `host > srflx > prflx > relay`. Se queda con el par de **mayor prioridad que
  funcione**.
- Añadir TURN **no** fuerza el relay: el relay solo se usa si ningún par directo
  pasa las comprobaciones.
- Lo que **sí** lo forzaría es `iceTransportPolicy: 'relay'`. El proyecto **no** lo
  fija (`buildRtcConfiguration` solo define `iceServers` y `sdpSemantics`), así
  que se queda en el valor por defecto **`all`**. Correcto: **no se toca**.
- Matiz técnico: "STUN" **no es una ruta de medios**; STUN solo *descubre* la
  dirección pública (candidatos `srflx`). Los medios van **directo**
  (`host`/`srflx`/`prflx`) o **por TURN** (`relay`).

---

## 8. FASE 11 + 12 + 13 — Cuotas, límites y firewall

### 8.1 Valores iniciales (prudentes, sin sobredimensionar)

| Control | Valor | Sentido |
| --- | --- | --- |
| `total-quota` | **50** | máx. allocations simultáneas en el servidor |
| `max-bps` | **20000** | techo por sesión (holgado para Opus + overhead) |
| `bps-capacity` | **2500000** | techo global del servidor |
| Rango relay | **50000–50400/UDP** (401 puertos) | aprobado **inicialmente**; se recalcula con allocations reales en C8.5j |

> **Aviso no obvio:** con TURN REST API cada llamada usa un `username` **único**
> (`<expiración>:<uid>`), así que **`user-quota` (por usuario) es casi inútil**
> para limitar a una persona: siempre cuenta 1. El control real es
> **`total-quota`** + la comprobación de dispositivo enrolado en la función.

### 8.2 Por qué el rango NO es 49152–65535

- El rango por defecto son **16.384 puertos UDP**. Abrir eso en el firewall (y en
  el del proveedor) es una superficie enorme y muchos proveedores lo rechazan.
- Cada allocation de audio consume **1 puerto** del rango.
- Con `total-quota=50` (y hasta ~6 allocations por llamada en el peor caso),
  **400 puertos** dan margen amplio.
- Si se pide en el firewall del proveedor, 400 puertos UDP es manejable; 16.384
  no.

### 8.3 Firewall (FASE 13)

| Puerto | Proto | Para qué |
| --- | --- | --- |
| 22 | TCP | SSH (idealmente restringido a tus IPs + llave, sin password) |
| 3478 | **UDP** | TURN principal (`turn:`) |
| 3478 | TCP | TURN sobre TCP (redes que bloquean UDP) |
| 5349 | **TCP** | TURN sobre TLS (`turns:`) |
| 50000–50400 | **UDP** | rango de retransmisión (relay) |
| 80 | TCP | solo durante la emisión/renovación del certificado (HTTP-01) |

Abierto **en el firewall del VPS (`ufw`) y en el del proveedor** (si lo tiene):
si falta el segundo, coturn parecerá "caído".

---

## 9. FASE 18 — Coste de tráfico (con hipótesis explícitas)

**Hipótesis:** audio **Opus monofónico ~32 kbit/s por sentido** (VBR con
supresión de silencio; un techo razonable para voz). Relay = el servidor reenvía
en ambos sentidos.

| Escenario (todo el tráfico por TURN) | Egress del relay | Tráfico total (in+out) |
| --- | --- | --- |
| 1 llamada × 1 min | ≈ **0,5 MB** | ≈ 1 MB |
| 1 llamada × 5 min | ≈ **2,4 MB** | ≈ 4,8 MB |
| 1 llamada × 10 min | ≈ **4,8 MB** | ≈ 9,6 MB |
| 1 llamada × 30 min | ≈ **14 MB** | ≈ 29 MB |
| 100 llamadas × 5 min | ≈ **240 MB** | ≈ 480 MB |
| 500 llamadas × 5 min | ≈ **1,2 GB** | ≈ 2,4 GB |
| 1.000 llamadas × 5 min | ≈ **2,4 GB** | ≈ 4,8 GB |

**Conclusiones de coste:**

- Con un plan de **1–2 TB/mes**, 1.000 llamadas relayadas de 5 min caben de sobra.
  El coste del tráfico TURN es, en la práctica, **el precio del VPS**.
- **Llamada directa = 0 bytes en el TURN.** Como TURN es fallback, el consumo real
  será una fracción de estas cifras.
- **Señalización ≠ media.** La señalización (SDP/ICE) **no** pasa por TURN y sus
  bytes son despreciables (~decenas de KB por llamada), pero **sí** consume cuota
  de **Supabase Realtime** (gobernada por el API, no por el VPS).
- **Coste oculto a vigilar:** con TURN configurado, cada llamada crea
  *allocations* aunque acabe directa. No retransmiten medios, pero ocupan un
  puerto/sesión y **consumen `total-quota`**. Es el precio de tener el fallback
  listo; las cuotas lo acotan.

---

## 10. FASE 15 — Dominio

**No existe ningún dominio de Qbolá en el proyecto.** Lo único que aparece es
`turn.qbola.app` como **ejemplo** en `p2-7-turn-coturn.md`. Antes de C8.5d hay
que **crear**:

1. Registrar un dominio (p. ej. `qbola.app` u otro disponible).
2. Crear el registro **A** `turn.<DOMINIO>` → IP del VPS.
3. Emitir el certificado para ese FQDN (§5.4).
4. Usar el mismo FQDN en `realm=` y `server-name=`.

*(Si el usuario ya tiene un dominio para Qbolá, se reutiliza y solo se añade el
subdominio `turn`.)*

---

## 11. FASE 16 — Seguridad (amenazas → mitigaciones)

| Amenaza | Mitigación |
| --- | --- |
| **Relay abierto** (cualquiera retransmite) | `use-auth-secret` obligatorio; **nunca** `no-auth` ni `lt-cred-mech` con usuarios fijos |
| **Credenciales robadas del APK** | No hay credenciales en el APK: son temporales (TTL 1800 s) |
| **Reutilización indefinida** | La expiración va **dentro** del `username`; coturn la rechaza pasada |
| **Cuenta válida abusando** | `total-quota` + `bps-capacity`; (opcional) *rate limiting* en la función |
| **Uso como proxy hacia la red interna** | `denied-peer-ip` para rangos privados/loopback/multicast |
| **Barrido de allocations** | `total-quota` bajo; rango de relay corto |
| **DDoS volumétrico** | Anti-DDoS del proveedor + `bps-capacity`; coturn no expone más que UDP |
| **Logs con datos sensibles** | coturn registra `username` (que es `<expiración>:<uid>`, **sin** password). `simple-log`, sin `-v` en producción. La función **no** loguea `credential` |
| **Exposición de la IP del relay** | Es inevitable y esperable (los peers se conectan a ella). La IP **del usuario** solo la ve coturn (servidor propio): documentarlo |
| **Acceso a la consola** | `no-cli` / `no-software-cli` (o `cli-password` y bind a localhost) |
| **TLS débil** | Certificado Let's Encrypt válido; sin autofirmados; `fingerprint` activo |

---

## 12. FASE 17 — Observabilidad (sin crear nada nuevo)

**Ya existe** y hay que **reutilizarlo**, no duplicarlo:

- `IceCandidateType {host, srflx, prflx, relay}` y `usesRelay` en
  `call_connectivity.dart`.
- `network_indicator.dart` ya muestra **"Directo (P2P)"** / **"Retransmitido (TURN)"**.
- `IceConnectivityReport.selectedPair` ya trae `localType`/`remoteType`.

**Mejora propuesta (opcional, no bloquea):** añadir al log `resumen llamada` una
línea sin datos sensibles:

```
[CALL][ICE] par seleccionado: srflx → srflx      (o relay → relay)
```

**Lado servidor:** `docker logs coturn` / `journalctl` + `turnutils_uclient` para
la prueba independiente (C8.5e). No se registran credenciales.

---

## 13. FASE 19 + 20 — Pruebas (plan físico)

### 13.1 Independientes de Qbolá (C8.5e)

Prueba de coturn "solo" con `turnutils_uclient` (y credenciales REST generadas a
mano) para confirmar: UDP, TCP, TLS y el rango de relay.

### 13.2 Matriz de conectividad

| # | Escenario | Esperado |
| --- | --- | --- |
| 1 | Ambos en la misma Wi-Fi | **Directo (P2P)** |
| 2 | Wi-Fi ↔ datos móviles | Directo si el NAT lo permite |
| 3 | Redes distintas (Uruguay ↔ Cuba) | Directo o relay según NAT |
| 4 | NAT restrictivo | **Retransmitido (TURN)** |
| 5 | **TURN apagado** (contenedor parado) | La llamada **sigue** funcionando si hay ruta directa |
| 6 | Directo/STUN bloqueado + TURN disponible | **relay** |

### 13.3 Prueba crítica: C8.4 **+** TURN (FASE 20)

Repetir **exactamente** el escenario que ya funciona, ahora con TURN activo:

```
Receptor: app cerrada / segundo plano
   → notificación «Llamada entrante» (pantalla completa, tono)
   → Aceptar
   → «Conectando…»
   → llega la offer retransmitida
   → answer automática
   → ICE  (direct si puede, relay si no)
   → connected
```

Y comprobar en la UI/log que el par elegido es el esperado. **No** basta con
llamadas con la app abierta.

### 13.4 Regresión (FASE 21)

Antes y después de cada sub-fase: `flutter analyze` limpio y los **463 tests** en
verde. **Sin regresión.**

---

## 14. FASE 22 — Lo que NO se toca

- **C8.4:** retransmisión de `offer` (2 s), retransmisión de candidatos ICE,
  aceptación pendiente, `Conectando…`, `answer` automática, offers duplicadas
  ignoradas.
- **`callId`**, **TTL de la llamada**, **ventana 30 s / 45 s**, **Outbox**.
- **`iceTransportPolicy`** (se queda en el default `all`).
- **Telemetría existente** (no se crea un sistema paralelo).

TURN es **infraestructura de ICE**, no una señalización nueva.

---

## 15. FASE 23 — Entregable (A–J)

### A. Arquitectura final
Ver §2.

### B. VPS recomendado

| | |
| --- | --- |
| Ubicación | **Miami (US-East)** · plan B: São Paulo |
| Specs | 1–2 vCPU · 1–2 GB RAM · 20–25 GB NVMe · 1 IPv4 · 1 Gbps · ≥1 TB/mes |
| SO | Ubuntu 24.04 LTS + Docker |
| Precio aprox. | **≈ 5–12 USD/mes** (rango de mercado; confirmar al contratar) |
| Ventajas | Baja latencia a Cuba; hub de cables del Caribe; sencillo y barato |
| Riesgos | Ruta internacional cubana variable; revisar términos del proveedor |

### C. Coturn
Ver §5: imagen oficial `coturn/coturn`, `network_mode: host`, config del §5.2,
puertos del §8.3, rango relay **50000–50400/UDP**, TLS Let's Encrypt.

### D. Secrets
Ver §6.2: **`TURN_URLS`, `TURN_AUTH_SECRET`, `TURN_TTL_SECONDS`** (nada más).

### E. Edge Function
**Sin cambios de código.** Solo desplegar (§6.4).

### F. Flutter
**Confirmado: no necesita cambiar para que TURN funcione.** Compatibilidad de la
respuesta verificada contra `TurnCredentials.fromJson`.

**Cambio OBLIGATORIO antes de activar TURN (C8.5i):**

| Archivo | Cambio | Motivo |
| --- | --- | --- |
| `lib/infra/call/turn_credentials.dart` | **timeout ≈2 s** en `_fetch()`; si expira o falla → `null` (STUN) | Que un problema con `turn-credentials` **nunca** añada espera antes de crear el `RTCPeerConnection`. TURN no puede ser punto único de fallo |

**Mejora opcional (no bloquea):**

| Archivo | Cambio | Motivo |
| --- | --- | --- |
| `lib/infra/call/ice_connectivity_monitor.dart` | añadir el par ICE al `resumen llamada` | diagnóstico |

El timeout es *best-effort* como el resto: TURN nunca puede convertirse en un
punto único de fallo. Ninguno de los dos cambios toca C8.4.

### G. Seguridad
Ver §11.

### H. Costos
Ver §9 (tráfico) y §15.B (servidor). En la práctica: **el coste es el VPS**.

### I. Tests
Ver §13 (automáticos + matriz física + prueba C8.4+TURN).

### J. Rollback
Ver §16.

---

## 16. FASE 24 — Orden de implementación y rollback

### 16.1 Orden

| Paso | Qué | Requiere |
| --- | --- | --- |
| **C8.5a** | Contratar/preparar el VPS (Ubuntu, SSH con llave, ufw) | — |
| **C8.5b** | Dominio + DNS `turn.<DOMINIO>` → A | dominio registrado |
| **C8.5c** | Instalar coturn (Docker) con REST API y límites | C8.5a/b |
| **C8.5d** | TLS con Let's Encrypt + renovación | C8.5b/c |
| **C8.5e** | Probar coturn **solo** (`turnutils_uclient`: UDP/TCP/TLS) | C8.5c/d |
| **C8.5f** | Crear los 3 secrets en Supabase | C8.5e |
| **C8.5g** | Desplegar `turn-credentials` | C8.5f |
| **C8.5h** | Probar el endpoint (200 con credenciales, 401 sin sesión) | C8.5g |
| **C8.5i** | **Timeout Flutter ~2 s (obligatorio)** + probar en Flutter | C8.5h |
| **C8.5j** | Matriz ICE real (escenarios 1–6) | C8.5i |
| **C8.5k** | **C8.4 + TURN** (app cerrada → aceptar → conectar) | C8.5j |
| **C8.5l** | Afinar límites/costes y los cambios opcionales de Flutter | C8.5k |

### 16.2 Rollback (sin tocar la app)

TURN es **best-effort** en el cliente, así que se apaga **sin APK nuevo**:

| Nivel | Acción | Efecto |
| --- | --- | --- |
| 1 | `supabase secrets unset TURN_URLS` | La función responde `503 NOT_CONFIGURED` → la app sigue con **solo STUN** |
| 2 | `supabase functions delete turn-credentials` | `404` → mismo efecto (el cliente lo ignora) |
| 3 | Parar el contenedor coturn | ICE intenta el relay, falla y **usa una ruta directa** si existe |

En los tres casos: **las llamadas directas siguen funcionando** y la app no
necesita actualizarse. El nivel 1 es el interruptor inmediato.

---

## 17. Criterios de aceptación (definición de "hecho")

1. `turnutils_uclient` conecta por **UDP, TCP y TLS** y retransmite.
2. `turn-credentials` responde `200` con credenciales válidas a un dispositivo
   enrolado y `401/403` a quien no lo está.
3. La app obtiene credenciales y **añade TURN a `iceServers` sin romper STUN**.
4. `flutter analyze` limpio y **la suite completa en verde** (sin regresión).
5. Escenarios 1–6 de §13.2 verificados, con **evidencia del par elegido**.
6. **C8.4 + TURN** (§13.3) funciona de punta a punta.
7. El rollback (§16.2) devuelve el sistema a STUN-only sin tocar la app.
8. `total-quota`/`bps-capacity` impiden que el servidor se sature en una prueba
   de estrés controlada.

---

## 18. Riesgos abiertos (a vigilar)

| Riesgo | Mitigación |
| --- | --- |
| TTL corto corta llamadas largas | TTL 1800 s; subir a 3600 s si hace falta |
| 3 URLs ⇒ hasta 6 allocations por llamada | Medir en C8.5j; bajar a 2 URLs si molesta |
| Sin timeout al pedir credenciales (H1) | **HECHO en C8.5i** (tope de 2 s → STUN) |
| Bloqueo de UDP en redes cubanas | `turn:` TCP y `turns:` TLS ya están en `TURN_URLS` |
| Bloqueo por DPI del 5349 | Evaluar `alt-tls-listening-port=443` |
| Sin *rate limiting* en la función (H3) | Cuotas de coturn acotan el daño; añadirlo más adelante si hiciera falta |

---

## 19. C8.6 — Demostrar la necesidad **antes** de gastar (gratis)

**Regla de QBolá: primero demostrar la necesidad, después gastar.**

Mientras no haya usuarios/ingresos, TURN se queda como está: **diseñado,
probado a nivel de cliente y apagado**. Lo que sigue no cuesta nada y decide la
inversión.

### 19.1 Qué medir

Con lo hecho en C8.5i no hace falta nada nuevo: el indicador de red
(*Camino*) y el log `resumen llamada` ya dicen el par real.

| Dato | Dónde se ve |
| --- | --- |
| `host → host` | Wi-Fi/LAN o misma red |
| `srflx → srflx` | Internet con NAT normal (lo esperable) |
| `prflx → prflx` | NAT simétrico con descubrimiento por pares |
| `relay → relay` | **necesita TURN** |

### 19.2 Protocolo de pruebas

| # | Escenario | Esperado | ¿Conectó? | Camino observado |
| --- | --- | --- | --- | --- |
| 1 | Wi-Fi ↔ Wi-Fi (misma red) | Directo | ✅ 3/3 | `Directo (P2P)` · `host ↔ prflx` |
| 2 | Wi-Fi ↔ datos móviles | Directo | ✅ 3/3 | `Directo (P2P)` · `srflx → srflx` / `srflx → host` |
| 3 | Redes distintas (Uruguay ↔ Cuba) | Directo o relay | | |
| 4 | NAT restrictivo / móvil estricto | Relay (sin TURN: **falla**) | | |
| 5 | App receptora **cerrada/bloqueada** | Directo (tras C8.4) | | |

Repetir cada escenario **varias veces** (los NAT cambian de comportamiento) y
anotar también las que **no conectan**.

#### Resultados medidos (2026-10-07/08, TURN apagado — sin relay)

| Escenario | # | Duración | Camino | RTT | Jitter | Pérdida | Audio |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 1 · Wi-Fi ↔ Wi-Fi | 1 | 165 s | `prflx → host` | 5–43 ms | 11–26 ms | 0–1.2 % | 2 vías |
| 1 · Wi-Fi ↔ Wi-Fi | 2 | 113 s | `prflx → host` | 9–14 ms | 10–18 ms | 0–1.7 % | 2 vías |
| 1 · Wi-Fi ↔ Wi-Fi | 3 | 72 s | `prflx → host` | 8–43 ms | 16–23 ms | ~1 % | 2 vías |
| 2 · Wi-Fi ↔ móvil | 1 | 118 s | `srflx → srflx` | 94–104 ms | 17 ms | 1.7 % | 2 vías |
| 2 · Wi-Fi ↔ móvil | 2 | 49 s | `srflx → host` | 111–234 ms | 19–22 ms | ~5 % | 2 vías |
| 2 · Wi-Fi ↔ móvil | 3 | 42 s | `srflx → host` | 95–116 ms | 9–10 ms | 1.3 % | 2 vías |

**Lectura:**

- **Todo directo, `relay=false` en las 6 llamadas.** Ni el NAT de la red móvil
  (LTE **IPv6-only + CLAT/NAT64**) forzó relay.
- **Wi-Fi ↔ Wi-Fi:** RTT ~5–40 ms, jitter ~10–26 ms. Prácticamente LAN.
- **Wi-Fi ↔ móvil:** RTT ~95–235 ms (≈10× Wi-Fi), jitter ~9–22 ms, pérdida
  ~1–5 %. Voz utilizable, pero es el escenario con peor calidad de los dos.
- El par elegido por ICE (`host`/`srflx`/`prflx`) varía entre llamadas; ICE
  siempre encontró ruta directa sin ayuda de TURN.
- Efecto colateral medido: el **timeout de 2 s de `turn-credentials`** se
  comportó bien (`no respondió en 2000 ms; se sigue con STUN`) — TURN no
  introduce espera ni dependencia.
- **No se pudo leer el "Camino" del teléfono** en la fase de 3 intentos limpios
  (los toques sintéticos no abrían el HUD durante la llamada); el dato del
  emulador es el fiable y el par es simétrico (el par espejo es el mismo).

### 19.3 Criterio de decisión

| Resultado | Decisión |
| --- | --- |
| Las llamadas conectan en la gran mayoría de escenarios | **No se paga TURN.** Se sigue observando |
| Aparece un porcentaje relevante de llamadas que **solo** conectarían por relay (p. ej. casos con NAT estricto desde Cuba) | **Se activa TURN** (C8.5a→l) |

> Umbral sugerido para revisar: si **≥ 20–25 %** de los intentos en los
> escenarios 3–4 no conectan por ruta directa, TURN empieza a pagarse solo.
> El número exacto lo fija el equipo cuando haya datos.

### 19.4 Qué NO se toca

C8.4 (retransmisión de `offer`/ICE, `acceptPending`, `Conectando…`), `callId`,
TTL, ventanas 30/45 s, Outbox y `iceTransportPolicy`. C8.6 es **solo medir**.

---

## 19.5 Telemetría de latencia de **mensajes** (medición desde Cuba)

> Motivación: *«los mensajes desde Cuba tardan en salir»*. Para poder separar el
> problema en saltos medibles se añadió telemetría **en el servidor**, sin tocar
> ninguna app (ni compilar APKs).

**Migración:** [`0030_relay_latency_telemetry.sql`](../supabase/migrations/0030_relay_latency_telemetry.sql)

- `public.envelopes.received_at timestamptz not null default now()` — hora del
  **servidor** en que el sobre llegó al relay. Antes solo existía `created_at`,
  que lo pone el cliente (hora de composición del emisor).
- `public.relay_telemetry` — una fila por sobre: `envelope_id`, `recipient_hint`,
  `sender_hint`, `sender_created_at`, `relay_received_at`, `acked_at`.
- Dos triggers sobre `envelopes`: `AFTER INSERT` (depósito) y `BEFORE DELETE`
  (ack). La tabla **no tiene acceso de cliente**: la escriben los triggers
  (`security definer`) y la lee `service_role`.

**Los tres saltos:**

| Salto | Fórmula | Qué revela |
| --- | --- | --- |
| Salir del emisor | `relay_received_at − sender_created_at` | Retención en el outbox/red del emisor (el sospechoso "Cuba") |
| Bajar al receptor | `acked_at − relay_received_at` | Poll/push del receptor |
| Total | `acked_at − sender_created_at` | Lo que percibe el usuario |

`acked_at` es la hora del servidor en que el receptor hizo `DELETE` (ack), o sea
cuando ya persistió el mensaje. Todos los sellos son del servidor salvo
`sender_created_at` (reloj del emisor).

**Consulta** (REST con `service_role`, o SQL editor):

```
GET /rest/v1/relay_telemetry?select=*&order=relay_received_at.desc&limit=50
```

**Primera medición (2026-10-08, emulador → teléfono):** `salir = 2,0 s`,
`bajar = 0,9 s`. Los triggers conviven con el del push (`relay_push_on_envelope`).

