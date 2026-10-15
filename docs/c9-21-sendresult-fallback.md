# C9.21 · Auditoría de SendResult, clasificación de errores y fallback

Estado: **2 clasificaciones corregidas** por ser demostrablemente incorrectas.
Gateway y mesh siguen **desactivados**. No se cambió `Envelope v1`, E2EE ni la
persistencia por `messageId`.

## 1. Semántica anterior y nueva

| Resultado | Semántica | Cambio |
|-----------|-----------|--------|
| `SendAccepted` | El transporte aceptó el sobre (no implica entrega). **Sin cambios.** | — |
| `SendDelivered` | Entrega al destinatario (hoy no lo produce ningún transporte). **Sin cambios.** | — |
| `SendUnreachable` | El peer no es alcanzable por este transporte (temporal/de ruta). **Sin cambios.** | — |
| `SendError` | Error transitorio del envío. **Sin cambios** en su significado; **sí** cambia la política del manager (ver abajo). | dispatch ahora cae al siguiente transporte |
| `SendRejected` | Rechazo **definitivo** del sobre/la operación (tamaño, formato, autorización). **Sin cambios.** | — |

**Cambio 1 — clasificación de LAN.** `LanTransport.send` devolvía
`SendRejected('dirección de peer inválida')` ante una dirección malformada. Es un
fallo de **ruta** (no del sobre): ahora devuelve **`SendUnreachable`**, lo que
permite el fallback al relay y mantiene el mensaje recuperable en la outbox.

**Cambio 2 — política de fallback de `dispatch`.** Antes solo caía al siguiente
transporte ante `SendUnreachable`. Ahora cae ante **`SendUnreachable` o
`SendError`** (fallo transitorio/de ruta). `SendRejected` **detiene** el despacho
(rechazo definitivo, no se disfraza de indisponibilidad).

Sin cambio en la **semántica pública** de `SendResult`: solo se corrigió *qué
variante emite* un transporte y *cuándo* el manager prueba el siguiente camino.

## 2. Matriz de clasificación

| Situación | Resultado | Temporal/Permanente | ¿Outbox? | ¿Otro transporte? | ¿Reintentar? |
|-----------|-----------|---------------------|----------|-------------------|--------------|
| LAN sin ruta (peer no descubierto) | `null` peer → no aplica | — | queda `queued` | **sí** (relay) | — |
| Dirección de peer inválida | `SendUnreachable` | temporal/ruta | `retryWait` | **sí** | sí |
| Peer LAN no disponible / conexión rechazada | `SendUnreachable` | temporal | `retryWait` | **sí** | sí |
| Timeout antes del envío (connect/handshake) | `SendUnreachable` | temporal | `retryWait` | **sí** | sí |
| Conexión interrumpida **después** del envío (sin ACK) | `SendError`/`SendUnreachable` | ambiguo | `retryWait` | **sí** | sí (idempotente) |
| Rechazo por autorización (gateway) | `notAuthorized` (política) | permanente | — (no aplica) | no | no |
| Sobre malformado / no serializable | `SendRejected` | permanente | `failed` | **no** | no |
| Sobre excede el tamaño | `SendRejected` | permanente | `failed` | **no** | no |
| Relay temporalmente no disponible | `SendUnreachable` | temporal | `retryWait` | (no hay otro) | sí |
| Rechazo definitivo del relay | `SendRejected` | permanente | `failed` | no | no |
| Resultado ambiguo tras enviar | `SendError` | temporal | `retryWait` | sí | sí (idempotente) |

Claves: **no** se declara entregado por `SendAccepted`; un fallo transitorio
**nunca** marca `failed`; un rechazo definitivo **nunca** se convierte en fallo de
disponibilidad.

## 3. Archivos modificados

- `lib/infra/transport/lan_transport.dart` — dirección inválida → `SendUnreachable`.
- `lib/infra/transport/transport_manager.dart` — fallback ante `SendError`; doc.
- `test/infra/transport/lan_transport_test.dart` — expectativa actualizada + doc.
- `test/infra/transport_manager_test.dart` — +2 pruebas nuevas.
- `test/infra/messaging/resilience_test.dart` — +1 prueba (ambiguo → fallback).

## 4. Pruebas nuevas y resultados

| Caso (Fase 4) | Prueba |
|---------------|--------|
| LAN sin ruta → fallback | `resilience_test` (1) + `transport_manager_test` |
| Peer LAN no disponible → fallback | `transport_manager_test` (cae al relay) |
| Timeout LAN antes del envío → fallback | `lan_transport_test` (puerto cerrado) |
| Conexión interrumpida tras el envío → reintento idempotente | `resilience_test` (nueva) |
| Supabase temporal caído → outbox recuperable | `resilience_test` (3) |
| Rechazo de autorización → no elude la política | `forwarding_policy_test` + `nearby_gateway_test` |
| Sobre inválido → no es fallo de ruta | `transport_manager_test` (SendRejected no cae) |
| Reintento tras reinicio | `resilience_test` (5) |
| Doble aceptación del mismo `envelopeId` | `relay_messaging_e2e_test` (dedup) |
| LAN averiado sin afectar al relay | `transport_origin_test` |

Resultados: `flutter analyze` sin incidencias; **982** pruebas en verde
(+3 sobre las 979 previas).

## 5. Impacto en la outbox y los reintentos

- Un fallo de ruta/transitorio de LAN ahora **no** marca `failed`: el mensaje
  pasa a `retryWait` y, en el mismo despacho, se intenta el relay.
- El fallback es **idempotente**: mismo `envelopeId` (el relay deposita de forma
  idempotente) y el receptor deduplica por `messageId`. No hay mensajes lógicos
  duplicados aunque LAN y relay entreguen el mismo sobre.
- Sin cambios en `due()`, el TTL (24 h) ni el backoff: la outbox sigue durable.

## 6. Riesgos que siguen pendientes

1. **`SendAccepted` ≠ entrega**: sigue siendo así (frontera mantenida). La
   confirmación real llega por el recibo E2E.
2. **Metadatos/control de red sin cifrar** en LAN (el contenido sí va E2EE):
   evaluar antes de habilitar forwarding entre dispositivos.
3. **Dedup de forwarding en memoria** (`MeshDedup`): decidir durabilidad antes de
   activar el gateway.
4. **Aprobación interactiva** de peers desconocidos: no existe aún.
5. **Rechazo del relay clasificado como definitivo**: si en el futuro el relay
   puede rechazar de forma transitoria (p. ej. rate-limit), habrá que distinguirlo
   con un nuevo `RelayDepositOutcome` (decisión de producto, no aplicada).

## 7. Confirmación

- **Gateway desactivado** (`NearbyRuntime.gateway == null` sin `relayClient`).
- **Mesh desactivado** (`MeshForwarder` fuera del camino activo).
- No hay forwarding real ni aprobación automática de peers desconocidos.
- `Envelope v1`, E2EE y la deduplicación por `messageId` intactos.

## 8. Siguiente paso

Prueba controlada con dos Android (misma Wi-Fi con y sin Internet; primer/segundo
plano; desconexión de Wi-Fi durante el envío; mismo mensaje por LAN y Supabase;
reabrir con pendientes; dispositivo no autorizado). La prueba **sin Internet** solo
cuenta si LAN funciona de extremo a extremo sin depender de Supabase para
descubrir, autenticar o entregar.
