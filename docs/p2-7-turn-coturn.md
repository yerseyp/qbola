# P2.7 — TURN propio (coturn) con credenciales temporales · **capacidad opcional**

> **TURN es opcional, no un requisito de Qbolá.** La app realiza llamadas
> **sin TURN** (STUN-first, WebRTC P2P). Este documento describe el **fallback
> futuro** para redes donde el P2P directo no consigue conectividad.
> Si TURN no está configurado, la llamada **no falla por eso**: intenta P2P.
> La arquitectura de referencia es [p2-6-llamadas-voz.md](./p2-6-llamadas-voz.md).

Estado: **implementado del lado de la app** (la app ya sabe pedir credenciales
temporales y seguir sin ellas); **no montado** coturn. Montarlo es una decisión
**futura y condicionada** a los resultados de las pruebas de conectividad reales
(p2-6 §12), no un paso obligatorio para tener llamadas.

Objetivo: **mejorar** la conectividad donde el P2P directo no basta (NAT
estricto; p. ej. ciertos casos Uruguay ↔ Cuba). Las credenciales TURN **no** se
guardan en el APK: se piden al relay, son **temporales** y caducan solas.

## 1. Arquitectura

```
Teléfono Uruguay            relay (Supabase)                 Teléfono Cuba
      │                            │                               │
      │ 1. pide credenciales ─────►│ Edge Function                 │
      │    (JWT de sesión)         │  turn-credentials             │
      │◄─── username/credential ───│  (HMAC-SHA1 + secreto)        │
      │                            │                               │
      │ 2. WebRTC: intenta P2P directo (STUN) ◄───────────────────►│
      │ 3. si el NAT lo impide: retransmite por coturn ◄──────────►│
```

- **STUN** (público): intenta la conexión **directa** entre los dos pares. Es el
  **camino principal** de Qbolá.
- **TURN** (coturn propio): **retransmite** los medios cuando el NAT/firewall
  impide el P2P. Es un **fallback opcional**: mejora la conectividad en redes
  móviles estrictas, pero **no** es necesario para que la app funcione.
- El **audio sigue cifrado extremo a extremo** (DTLS-SRTP) incluso cuando pasa
  por el TURN: coturn solo ve paquetes cifrados.
- Las señales (SDP/ICE) siguen yendo por el **Broadcast dedicado cifrado** de
  la conversación (ver `p2-6-llamadas-voz.md` §2).

## 2. Credenciales temporales (mecanismo "REST API" de coturn)

```
username   = "<expiración_unix>:<auth.uid()>"
credential = base64( HMAC-SHA1( TURN_AUTH_SECRET, username ) )
```

- El **secreto** (`static-auth-secret` en coturn) solo lo conocen **coturn** y
  la **Edge Function**. Nunca viaja al cliente.
- coturn valida el usuario y la firma **solo con el secreto**, sin consultar a
  nadie, y comprueba que la expiración no haya pasado.
- Vida por defecto: **10 min** (`TURN_TTL_SECONDS`, acotado a 60–3600).
- Solo se emiten credenciales a **usuarios con dispositivo enrolado**
  (`devices`, alta firmada de T4): ser usuario real de Qbolá es el requisito.

### 2.1 Lado relay (ya implementado)

- **Edge Function** `supabase/functions/turn-credentials/index.ts`: valida el
  JWT, comprueba que `auth.uid()` tenga una fila en `devices` y devuelve
  `{ urls, username, credential, ttl, expiresAt }`.
- `urls` se lee del secreto `TURN_URLS` (admite `udp`, `tcp` y `tls`).
- Si no hay configuración, responde `503 NOT_CONFIGURED` y la app sigue con
  **solo STUN** (no rompe la llamada; simplemente no cubre NAT estricto).

### 2.2 Lado app (ya implementado)

- `lib/infra/call/turn_credentials.dart`: pide las credenciales a la Edge
  Function y las **cachea** hasta poco antes de expirar (margen de 60 s).
- `lib/infra/call/ice_config.dart`: arma `iceServers` con el STUN fijo y, si
  hay credenciales vigentes, añade el TURN. **No hay usuario/contraseña en el
  APK.**
- `CallController._openPeer()` pide las credenciales justo antes de crear el
  `RTCPeerConnection`. Si fallan, la llamada continúa por STUN (*best-effort*).

## 3. Montar coturn en un VPS

### 3.1 Qué servidor

- Un VPS pequeño basta para uso familiar: **1 vCPU / 1 GB RAM / tráfico
  holgado** (el audio Opus de una llamada 1:1 ronda ~30–50 kbit/s por sentido).
- **Ubuntu 22.04/24.04 LTS** (o Debian 12). La guía asume Ubuntu.
- **Ubicación**: lo más **cercana a los dos extremos** o al extremo con la red
  más restrictiva. Para Uruguay ↔ Cuba, una región intermedia (p. ej. US-East)
  da buena latencia a ambos; la de Cuba suele ser la más restrictiva, así que
  evita regiones muy lejanas a ella.
- **IP pública fija** y un subdominio DNS, p. ej. `turn.qbola.app` → `A` apunta
  a la IP del VPS (necesario para TLS).

### 3.2 Puertos a abrir (firewall del proveedor **y** ufw)

| Puerto | Protocolo | Para qué |
| --- | --- | --- |
| 3478 | UDP + TCP | TURN sin TLS (`turn:`) |
| 5349 | UDP + TCP | TURN con TLS (`turns:`) |
| 49152–65535 | UDP | Rango de **retransmisión** (relay) |

```bash
sudo ufw allow 3478/udp
sudo ufw allow 3478/tcp
sudo ufw allow 5349/udp
sudo ufw allow 5349/tcp
sudo ufw allow 49152:65535/udp
sudo ufw allow OpenSSH
sudo ufw enable
```

> Muchos proveedores (AWS, Oracle, GCP…) tienen **además** su propio firewall
> de red en el panel: hay que abrir ahí los mismos puertos o el TURN parecerá
> "caído" aunque coturn funcione.

### 3.3 Instalar y configurar coturn

```bash
sudo apt update && sudo apt install -y coturn
```

Habilitar el servicio (Ubuntu lo trae desactivado):

```bash
sudo sed -i 's/^#\?TURNSERVER_ENABLED=.*/TURNSERVER_ENABLED=1/' /etc/default/coturn
```

Generar el **secreto compartido** (guárdalo; se usa también en Supabase):

```bash
openssl rand -hex 32
```

Editar `/etc/turnserver.conf`:

```ini
# --- Escucha ---
listening-port=3478
tls-listening-port=5349
# IP pública del VPS (obligatorio detrás de NAT del proveedor; si la IP del
# interfaz ya es pública, puede omitirse).
external-ip=TU_IP_PUBLICA

# --- Dominio del servicio ---
realm=turn.qbola.app
server-name=turn.qbola.app
fingerprint
no-multicast-peers
no-cli

# --- Autenticación por SECRETO COMPARTIDO (credenciales temporales) ---
use-auth-secret
static-auth-secret=PEGA_AQUI_EL_SECRETO_DE_openssl_rand_hex_32

# --- Rango de retransmisión ---
min-port=49152
max-port=65535

# --- TLS (recomendado: ayuda con firewalls que bloquean UDP) ---
cert=/etc/letsencrypt/live/turn.qbola.app/fullchain.pem
pkey=/etc/letsencrypt/live/turn.qbola.app/privkey.pem
```

> Sin `use-auth-secret`, coturn usaría usuarios estáticos (`lt-cred-mech`), que
> es justo lo que queremos evitar.

### 3.4 Certificado TLS (para `turns:`)

```bash
sudo apt install -y certbot
sudo systemctl stop coturn
sudo certbot certonly --standalone -d turn.qbola.app
sudo systemctl start coturn
```

Certbot programa la renovación; tras renovar hay que **reiniciar coturn** para
que recargue el certificado (añade un *deploy hook* que haga
`systemctl restart coturn`).

### 3.5 Arrancar y comprobar

```bash
sudo systemctl enable --now coturn
sudo systemctl status coturn
sudo ss -lunp | grep -E '3478|5349'   # debe listar coturn
```

## 4. Configurar Supabase (secrets + deploy)

```bash
supabase functions deploy turn-credentials

supabase secrets set TURN_URLS='turn:turn.qbola.app:3478?transport=udp,turns:turn.qbola.app:5349?transport=tcp'
supabase secrets set TURN_AUTH_SECRET='<el mismo secreto de openssl rand -hex 32>'
# opcional: supabase secrets set TURN_TTL_SECONDS=600
```

## 5. Verificación

1. **Credenciales**: con una sesión válida de la app (JWT anónimo ya enrolado),

   ```bash
   curl -sS -X POST 'https://<ref>.supabase.co/functions/v1/turn-credentials' \
     -H "Authorization: Bearer <access_token>" | jq
   ```

   Debe devolver `urls`, `username`, `credential` y `expiresAt`.
2. **TURN responde**: con las credenciales del paso 1,

   ```bash
   turnutils_uclient -T -u '<username>' -w '<credential>' -p 3478 turn.qbola.app
   ```

   Debe cerrar con `success` y no con error de autenticación.
3. **Llamada real (prueba 6 de p2-6 §12)**: teléfono en **Uruguay** (datos
   móviles, Wi-Fi apagada) ↔ otro dispositivo en **otra red**. Con TURN
   configurado, si el P2P directo falla los medios pasan por coturn (se ve en
   `journalctl -u coturn -f`). Esta prueba es **opcional/futura**: solo se
   ejecuta si las pruebas 1–5 (sin TURN) muestran fallos que TURN resolvería.

## 6. Pendiente (opcional — solo si se decide montar TURN)

- **Decisión previa:** confirmar que las pruebas de conectividad reales (p2-6
  §12, pruebas 1–5) justifican el VPS. **Sin VPS, Qbolá ya realiza llamadas.**
- Montar el VPS y ajustar `external-ip`/DNS.
- Elegir la región del VPS según la latencia real Uruguay ↔ Cuba.
- Rotación del secreto: cambiarlo en coturn y en los secrets de Supabase (las
  credenciales vivas siguen siendo válidas hasta expirar).
