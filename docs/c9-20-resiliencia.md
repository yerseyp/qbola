# C9.20 · Auditoría de resiliencia de Nearby y reenvío seguro

Estado: **auditoría realizada**; 1 defecto demostrable **corregido**; el gateway y
el mesh siguen **desactivados**. No se cambió `Envelope v1`, el cifrado E2EE ni el
fallback por Supabase.

## 1. Diagrama textual del flujo real

**Salida**

```
UI.sendMessage
  → LocalMessagingService.sendMessage
      [transacción] messages.save · conversations.upsert · outbox.enqueue(queued)
  → OutboxDrainer.kick()  → tick()
      due(now)  →  _attempt(entry)
        messages.findById  →  RelayMessaging.send(message)
          → messaging.sealOutgoing(message)  →  Envelope v1
          → manager.dispatch(envelope, recipient)
              _ordered(): [LAN(localNet), relay]
              LAN.send(payload, peer)   ← si hay dirección en el PeerDirectory
                  connect → handshake C9.17 → frame sobre → espera ACK TCP(0x01)
                  ├─ SendAccepted  → trama aceptada por el receptor
                  └─ SendUnreachable (sin peer / handshake falla / sin ACK)
                          ↓ continue
              relay.send(envelope, peer) → client.deposit(envelope)
                  ├─ SendAccepted (depositado en el buzón)
                  ├─ SendUnreachable / SendRejected
        resultado → estado de la outbox:
          SendAccepted/SendDelivered → waitingAck
          SendRejected               → failed
          SendUnreachable/SendError  → retryWait (backoff + jitter)
```

**Entrada**

```
LAN: LanTransport._handle → handshake → frame sobre → emite ReceivedEnvelope(localNet, peerId)
Relay: SupabaseRelayClient.incoming → RelayTransport → ReceivedEnvelope(relay, null)
        ↓ (agregado por DefaultTransportManager, con onError aislado por transporte)
RelayMessaging._onEnvelope(received)
  → LocalMessagingService.handleIncoming(envelope)
      open (versión/destinatario/expiración/firma) → descifrado → contacto
      → _persistIncoming [transacción: dedup por messageId · save · upsert conv]
  → _ack(received):  solo si origin == relay (client.ack borra del buzón)
  → _received.add(envelope)  (refresco de UI)
```

## 2. Garantías reales de cada ACK / aceptación

| Señal | Qué garantiza | Qué **no** garantiza |
|-------|---------------|----------------------|
| `kLanAckByte` (ACK TCP) | El receptor **autenticó la conexión**, recibió y **decodificó** el sobre, y lo **emitió** a la recepción (con consumidor, ver §5) | Persistencia local ni entrega/lectura por el destinatario |
| `SendAccepted` (LAN) | Equivale al ACK TCP anterior | Entrega lógica al destinatario |
| `SendAccepted` (relay) | El relay **depositó** el sobre en el buzón (idempotente por `envelopeId`) | Que el destinatario haya sincronizado/recibido |
| `SendDelivered` | (No lo produce ningún transporte hoy) | — |
| `client.ack(envelopeId)` | El dispositivo consumió el sobre: **se borra del buzón** | — (es el último paso del receptor) |
| Recibo E2E (T8) | El destinatario **persistió** el mensaje | Lectura |
| `OutboxState.waitingAck` | Se obtuvo aceptación de transporte; se espera el recibo | Entrega confirmada |

Regla transversal: **aceptación de transporte ≠ entrega ≠ lectura**. La outbox
trata `SendAccepted` como "no reintentar", y la confirmación de entrega/lectura
llega por el recibo E2E.

## 3. Estado durable vs en memoria (reinicios)

| Estado | Durabilidad | Clave |
|--------|-------------|-------|
| Mensajes, conversaciones, outbox | **Durable** (SQLite cifrado) | `messageId` |
| Dedup de persistencia | **Durable** (existe el mensaje) | `messageId` |
| Dedup de forwarding (`MeshDedup`) | **En memoria** | `envelopeId` |
| Aceptación de transporte | No se persiste (derivada del estado de la outbox) | — |
| Mailbox del relay | Durable en Supabase | `envelopeId` |

Al reiniciar: `due()` incluye `pending/queued/sending/retryWait` (no terminales),
así que una entrada que quedó en `sending` por un cierre abrupto **se reintenta**.
El buzón del relay se recupera con `backfill()`. La dedup de forwarding en memoria
se pierde al reiniciar (riesgo en §6).

## 4. Resultado de cada prueba de fallos (Fase 4)

| # | Caso | Prueba | Resultado |
|---|------|--------|-----------|
| 1 | LAN falla antes de enviar → relay | `resilience_test` (manager con dobles) | ✅ relay entrega |
| 2 | LAN acepta y la conexión cae después | `resilience_test` (waitingAck) | ✅ documentado: no reintenta |
| 3 | Relay falla temporal → recuperable | `resilience_test` | ✅ retryWait → waitingAck |
| 4 | ACK perdido → reintento sin duplicar | `resilience_test` | ✅ un solo mensaje |
| 5 | Reinicio con pendientes en outbox | `resilience_test` (instancia nueva) | ✅ drena |
| 6 | Mismo mensaje por LAN y relay (2 órdenes) | `transport_origin_test` (5 y 6) | ✅ un solo persistido |
| 7 | Depósito de forwarding falla y reintenta | `nearby_gateway_test` | ✅ reserva liberada |
| 8 | Dos intentos concurrentes | `nearby_gateway_test` | ✅ 1 depósito |
| 9 | Un transporte falla sin cancelar el otro | `transport_origin_test` | ✅ aislado |
| 10 | Mensaje no autorizado nunca se reenvía | `forwarding_policy_test` + `nearby_gateway_test` | ✅ |
| 11 | Mensaje para mí: entrega local aunque no reenviable | `transport_origin_test` (11) | ✅ |
| 12 | Gateway desactivado por defecto | `nearby_runtime_test` | ✅ `gateway == null` |

Fase 5 (límites): tamaño de frame de handshake (640 B) y de sobre, timeouts de
handshake/lectura, tope de **conexiones pendientes** (probado), expiración de
challenges (`peer_authenticator_test`), autorización de peers y entradas
malformadas. Los diagnósticos solo registran tipos/ids opacos, nunca claves ni
texto plano.

## 5. Defecto encontrado y corregido

**«Aceptar y perder» en LAN.** El transporte LAN emitía el sobre y **enviaba el
ACK TCP aunque no hubiera ningún consumidor** de la recepción (`incoming` sin
listeners), p. ej. en la ventana entre `transport.start()` y la suscripción del
`TransportManager`. El sobre se descartaba pero el emisor lo interpretaba como
aceptado (`waitingAck`) → **pérdida silenciosa**.

Corrección mínima ([lan_transport.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/infra/transport/lan_transport.dart)):
no se acusa si `incoming` está cerrado o **no tiene oyentes**; el emisor no
recibe ACK y reintenta por otra ruta (relay). Añadidas dos pruebas: sin
consumidor → sin ACK; con consumidor → ACK.

No se modificó ninguna otra semántica. La ruta del relay **no** tiene este
problema: el sobre permanece en el buzón hasta el ACK explícito del receptor.

## 6. Riesgos que siguen abiertos

1. **Dedup de forwarding en memoria** (`MeshDedup`): se pierde al reiniciar; la
   ventana anti-bucle es la retención (7 días) mientras el proceso viva. Decidir
   si el gateway necesita persistencia durable **antes** de activarlo.
2. **Aprobación de peers desconocidos**: no existe flujo interactivo; solo se
   atiende a contactos aceptados/autorizaciones.
3. **Clasificación de `SendRejected`**: un fallo *de ruta* de un transporte
   (p. ej. dirección LAN malformada) no cae al relay; se documenta como decisión
   de producto pendiente (cambiar la clasificación altera la semántica de
   `SendResult`).
4. **Canal TCP sin cifrar**: la confidencialidad sigue dependiendo del sobre E2E.
5. **Gateway y mesh desactivados**: no hay forwarding real validado.

## 7. Pruebas que requieren dos teléfonos físicos

- Descubrimiento UDP y handshake mutuo sobre Wi-Fi real.
- Envío LAN con ACK, y fallback a Supabase al apagar el Wi-Fi de uno de ellos.
- Duplicado LAN + relay en condiciones reales de latencia y reconexión.
- Reinicio de la app con pendientes en la outbox y reconexión.
- Comportamiento con red inestable (pérdida de ACK, timeouts).

## 8. Archivos

**Revisados (sin cambios)**: `outbox_drainer.dart`, `repositories.dart`,
`local_messaging_service.dart`, `relay_messaging.dart`, `transport_manager.dart`,
`relay_transport.dart`, `nearby_gateway.dart`, `mesh_dedup.dart`,
`drift_repositories.dart` (outbox), `app_services.dart`.

**Modificados**

- `lib/infra/transport/lan_transport.dart` — no acusar sin consumidor.

**Nuevos**

- `test/infra/messaging/resilience_test.dart` — 6 pruebas de fallos/outbox.
- `docs/c9-20-resiliencia.md` — este informe.

**Ampliados**

- `test/infra/transport/lan_transport_test.dart` — +2 (sin consumidor; tope de conexiones).
- `test/infra/messaging/transport_origin_test.dart` — +2 (orden inverso; para mí local).

Resultados: `flutter analyze` sin incidencias; **979** pruebas en verde
(+10 sobre las 969 previas).

> No se declara Nearby, el gateway ni el mesh listos para producción: las pruebas
> automatizadas **no** sustituyen la verificación con dos teléfonos físicos.
