# C9.22 · Validación física de Nearby con dos Android

Estado: **preparación completada; ejecución física NO REALIZADA** (no hay
dispositivos Android disponibles en este entorno).

> **Declaración explícita:** no se ha ejecutado ninguna prueba física. Las filas
> A–G están **NOT RUN / BLOCKED**. Los resultados automatizados (loopback) se
> listan por separado y **no** sustituyen la prueba con dos teléfonos.

## 0. Entorno y dispositivos

`flutter devices` en el entorno de trabajo:

```
Windows (desktop) • windows • windows-x64
Chrome  (web)     • chrome  • web-javascript
Edge    (web)     • edge    • web-javascript
```

**No hay dispositivos Android** ni emulador Android conectado. Por tanto la
validación física no puede ejecutarse aquí; se entrega el procedimiento
reproducible (sección 10) listo para ejecutar en dos Android reales.

## 1. Fase 1 — Flujo real (documentado del código)

1. **Activar Nearby**: Ajustes → *Red local (Nearby)* →
   `SettingsController.setNearbyEnabled` (`nearbyEnabledKey`, por defecto
   **false**). `openChat` lo pasa a `_buildNearby`; sin `signingSecretKey` (o si
   el socket no abre) Nearby no se crea (fail-soft: solo Supabase).
2. **Descubrimiento**: `LanDiscoveryService` difunde por UDP a
   `255.255.255.255:45872` un anuncio `QBLD | v1 | puerto | qbl1:<id>` cada 5 s;
   escucha los de otros; TTL de peer 15 s. Solo entran en el `PeerDirectory` las
   identidades **conocidas** (contacto no bloqueado o autorización
   `allowConnect`); un anuncio suelto se ignora.
3. **TCP**: `LanTransport` escucha en `0.0.0.0:45873`
   (`kLanListenPort`), puerto que se anuncia en el datagrama. Framing
   `[u32 len][tipo(1)][carga]`, `tipo` ∈ {handshake, sobre}.
4. **Peer ↔ contacto**: `PeerDirectory` (identidad → `host:puerto`);
   `NearbyRuntime.addressForHint` mapea `recipientHint` → contacto → dirección.
5. **Autenticación mutua**: handshake C9.17 (`LanHandshake`); las claves se
   verifican contra la clave **esperada** del contacto (no contra la que afirme la
   conexión). La identidad autenticada viaja en `ReceivedEnvelope.authenticatedPeerId`.
6. **Suscripción de recepción**: `RelayMessaging.start()` se suscribe a
   `DefaultTransportManager.incoming`, que se suscribe a `incoming` de **cada**
   transporte (LAN y relay) por separado, con `onError` aislado.
7. **Persistencia**: `LocalMessagingService.handleIncoming` (verifica firma,
   descifra) → `_persistIncoming` (transacción: dedup por `messageId`, guardar,
   conversación). El blob se escribe antes y se compensa si la transacción falla.
8. **Fallback**: `DefaultTransportManager.dispatch` ordena LAN primero (sin
   Internet) y cae al relay ante `SendUnreachable`/`SendError` (C9.21);
   `SendRejected` no cae.
9. **Diagnósticos** (existentes): `[QBOLA-RELAY]`, `[QBOLA-OUTBOX]`,
   `[QBOLA-CALL]`, `[QBOLA-RECEIPT]`, `[QBOLA-FILE]`, `[QBOLA-CLEANUP]`. Todos
   dentro de `assert((){…}())` → **eliminados en release**; solo registran
   tipos/ids opacos, nunca claves, texto plano ni tokens. **Nuevo (C9.22):**
   `[QBOLA-NEARBY]` (ver sección 4).

## 2. Fase 2 — Matriz A–G

| Prueba | Descripción | Estado | Motivo | Equivalente automatizado (loopback) |
|--------|-------------|--------|--------|-------------------------------------|
| **A** | Misma Wi-Fi **con** Internet | **NOT RUN** | Sin Android | `lan_dispatch_integration_test`, `lan_transport_auth_test` (PASS) |
| **B** | Misma Wi-Fi **sin** Internet | **NOT RUN** | Sin Android; **es la prueba clave** | `lan_transport_test`/`lan_transport_auth` (loopback TCP+UDP sin red externa) (PASS) |
| **C** | App en segundo plano | **NOT RUN** | Sin Android | — (no automatizable) |
| **D** | Desconexión durante el envío | **NOT RUN** | Sin Android | `resilience_test` (fallo transitorio, ACK perdido) (PASS) |
| **E** | Mismo sobre por LAN y Supabase | **NOT RUN** | Sin Android | `transport_origin_test` (dos órdenes, 1 persistido) (PASS) |
| **F** | Reinicio con pendientes | **NOT RUN** | Sin Android | `resilience_test` (5), `outbox_drainer_test` (PASS) |
| **G** | Dispositivo no autorizado | **NOT RUN** | Sin Android | `lan_handshake_test`, `lan_transport_auth` (PASS) |

`BLOCKED` = bloqueada por ausencia de hardware; **no** se declara PASS/FAIL sin
evidencia física.

## 3. Fase 3 — Diagnósticos y seguridad

- El contenido **nunca** se registra (el transporte no lo ve: va E2EE).
- Los `[QBOLA-NEARBY]` añadidos registran: arranque/parada, descubrimiento
  (identidad pública `qbl1:…`, ya difundida en la LAN), handshake
  aceptado/rechazado (con el estado), identidad autenticada y sobre
  recibido/aceptado. **No** registran claves, secretos, tokens ni contenido.
- Todo va dentro de `assert((){…}())` → sin coste ni fuga en release.
- No se desactivó TLS, verificación de firmas ni autorización.

## 4. Diferencia entre resultados físicos y automatizados

| | Físico (A–G) | Automatizado (982 pruebas) |
|---|---|---|
| Alcance | Android real, Wi-Fi real, suspensión del SO, radio | Procesos/sockets loopback, dobles deterministas |
| Estado | **NOT RUN** | PASS |
| Valor | Descubrimiento/UDP real, permisos, segundo plano, batería | Lógica, clasificación, dedup, fallback |

Las pruebas automatizadas **no** demuestran que Wi-Fi real, permisos de Android ni
la suspensión en segundo plano funcionen.

## 5. Dependencias de Supabase detectadas en el flujo LAN

| Etapa | ¿Usa Supabase? |
|-------|----------------|
| Descubrimiento (UDP broadcast) | **No** |
| Handshake / autorización | **No** (crypto local + contactos) |
| Entrega (TCP) | **No** |
| Persistencia (Drift + blob) | **No** |
| ACK / recibo | **No** (a nivel de transporte) |

**Dependencia estructural (no de red):** el **consumidor** de la recepción
(`RelayMessaging` + `DefaultTransportManager`) se construye solo cuando hay un
cliente Supabase **configurado** (`relaySupabase != null`). Si Supabase no
estuviera configurado en absoluto, el `incoming` de LAN quedaría sin consumidor.
**La alcanzabilidad de Supabase no es necesaria** para LAN: con la app
configurada y sin Internet, la LAN descubre, autentica, entrega y persiste sola.
Esta dependencia **estructural** es un riesgo de diseño a resolver antes de
habilitar forwarding (sección 11).

## 6. Limitaciones de Android en segundo plano

- El servidor TCP de LAN y el bucle de descubrimiento viven en el **proceso de la
  app**. Android puede congelarlo (Doze/App Standby, optimización de batería) o
  matarlo: entonces **no** hay recepción por LAN.
- **No** existe un *foreground service* para Nearby (solo hay uno para llamadas,
  `CallService` con tipo `microphone`). Por tanto **no se garantiza** recepción en
  segundo plano.
- Permisos: `INTERNET` (declarado). Difusión UDP y TCP en la misma LAN no
  requieren permisos Wi-Fi adicionales; el *multicast* sí requeriría
  `MulticastLock` (no se usa multicast).
- Segundo plano: en iOS puede además requerir mantener la app activa; en Android
  dependerá del fabricante y del ahorro de batería.

## 7. Defectos y correcciones

- **Sin defectos de código** detectados en la preparación (C9.21 sigue verde).
- Se añadieron **diagnósticos seguros** `[QBOLA-NEARBY]` (Fase 3), sin cambios de
  arquitectura, protocolo ni comportamiento.

## 8. Estado de verificación

- `flutter analyze`: **sin incidencias**.
- Suite completa: **982 pruebas en verde**.

## 9. Evidencia observable esperada en la prueba física

Con `flutter logs` (build debug) deben verse, sin datos sensibles:

```
[QBOLA-NEARBY] descubrimiento UDP activo (difusión :45872, escucha TCP :45873)
[QBOLA-NEARBY] Nearby iniciado (descubrimiento + transporte LAN)
[QBOLA-NEARBY] peer descubierto: qbl1:…
[QBOLA-NEARBY] conexión LAN autenticada: qbl1:…
[QBOLA-NEARBY] sobre LAN recibido y acusado      ← receptor
[QBOLA-NEARBY] sobre LAN aceptado por el peer    ← emisor
```

Durante la **Prueba B (sin Internet)** la entrega debe completarse con estas
líneas **sin** ninguna línea de `[QBOLA-RELAY]` asociada a ese mensaje.

## 10. Procedimiento reproducible (dos Android)

Requisitos: 2 Android con la app, **contacto mutuo aceptado**, misma Wi-Fi.

**Prueba A — con Internet**
1. En ambos: Ajustes → activar *Red local (Nearby)*. Esperar ≥ 15 s.
2. `flutter logs`: en ambos debe aparecer `peer descubierto: qbl1:<el otro>`.
3. Enviar 3 mensajes A→B y 3 B→A; observar `conexión LAN autenticada`,
   `sobre LAN recibido y acusado`/`aceptado`.
4. Verificar que cada mensaje aparece **una vez**; anotar latencia observada.

**Prueba B — sin Internet (clave)**
5. En el router (o con un AP sin WAN): dejar la Wi-Fi local **sin salida a
   Internet**. Confirmar que ambos conservan IP en la misma subred (ping).
6. Repetir los envíos A→B y B→A.
7. Confirmar en `flutter logs` el ciclo completo `[QBOLA-NEARBY]` y **ausencia**
   de entrega por `[QBOLA-RELAY]` para esos mensajes.
8. Si el descubrimiento no ocurre, **anotar BLOCKED** con la causa (p. ej. AP con
   aislamiento de clientes).

**Prueba C — segundo plano**
9. Receptor en segundo plano; enviar; ver si llega y suena.
10. Emisor en segundo plano; intentar enviar.
11. Registrar comportamiento tras 1–5 min de pantalla apagada y con ahorro de
    batería activado.

**Prueba D — desconexión durante el envío**
12. Empezar un envío y **cortar la Wi-Fi** del emisor inmediatamente.
13. Observar el estado del mensaje (pendiente/reintento) y que **no** se pierde.
14. Restaurar la red y comprobar el reintento; verificar que **no** hay duplicados.

**Prueba E — mismo sobre por dos transportes**
15. Forzar que el mismo mensaje llegue por LAN y por Supabase (p. ej. reenviando
    al reconectar). Confirmar **un solo** mensaje persistido y ACK por transporte.

**Prueba F — reinicio con pendientes**
16. Dejar un mensaje pendiente (Wi-Fi cortada), cerrar la app (no solo minimizar),
    reabrir con conectividad. Confirmar recuperación y ausencia de duplicados.

**Prueba G — dispositivo no autorizado**
17. Con un tercer dispositivo **propio**, sin ser contacto: anunciar en la LAN.
    Confirmar que no completa el handshake, no se aceptan sobres antes de
    autenticar y no suplanta a un contacto.

## 11. Riesgos pendientes antes de habilitar forwarding

1. **Dependencia estructural** del consumidor de recepción respecto a Supabase
   configurado (sección 5).
2. **Dedup de forwarding en memoria** (`MeshDedup`): decidir durabilidad.
3. **Sin aprobación interactiva** de peers desconocidos.
4. **Recepción en segundo plano** no garantizada (sin foreground service de
   Nearby).
5. **Metadatos/control de red sin cifrar** en LAN (contenido sí E2EE).
6. **Nada de lo anterior está validado en dos dispositivos reales.**

## 12. Confirmación

- Gateway y mesh **desactivados**.
- `Envelope v1`, E2EE y dedup por `messageId` intactos.
- **No** se declara Nearby/gateway/mesh listos para producción: la validación
  física queda pendiente y debe ejecutarse en dos Android reales.
