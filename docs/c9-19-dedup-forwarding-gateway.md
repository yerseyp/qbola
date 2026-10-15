# C9.19 · Deduplicación de reenvío y preparación del gateway

Estado: **lógica implementada y probada**; el **gateway sigue desactivado** y no
hay forwarding real en producción.

Pregunta que C9.19 responde de forma determinista y auditable:

> «¿Está permitido reenviar este sobre por este transporte, teniendo en cuenta de
> dónde vino, quién lo envió y si ya se reenvió?»

## 1. Auditoría: responsabilidad de cada mecanismo

| Mecanismo | Ámbito | Clave | Qué garantiza |
|-----------|--------|-------|----------------|
| `LocalMessagingService._persistIncoming` (dedup **transaccional**) | Persistencia local | `messageId` | Un mensaje no se guarda dos veces aunque llegue por varios caminos |
| `MeshDedup` (dedup **de forwarding**) | Reenvío | `envelopeId` | Un nodo no reenvía dos veces el mismo sobre (anti-bucle) |
| `RelayMessaging._ack` | Relay | `envelopeId` | Borra del buzón de Supabase solo lo ya aceptado |

**Son mecanismos distintos y no se sustituyen.** `MeshDedup` no persiste mensajes
ni decide la entrega local: solo evita reenviar. `MeshForwarder`/`MeshHop` (mesh
multi-salto) siguen **fuera del camino activo**; `NearbyGateway` también.

## 2. Dedup de persistencia vs dedup de forwarding

- **Persistencia** (inmutable en esta fase): vive en `LocalMessagingService`,
  dentro de la transacción, por `messageId`. Protege contra duplicar un mensaje en
  la base local.
- **Forwarding** (nuevo, aislado): vive en `NearbyGateway` sobre un `MeshDedup`
  propio, por `envelopeId`. Decide si el sobre se reenvía.

Un `MessageId` distinto con el mismo `envelopeId` (o al revés) no se confunde. Un
sobre cuyo **reenvío** ya se procesó **sí** se entrega localmente si es legítimo:
la entrega local nunca depende del estado de forwarding (probado).

## 3. Reglas efectivas de elegibilidad

Política **pura y sin efectos secundarios** (`lib/domain/policy/forwarding_policy.dart`),
evaluada en este orden:

1. **Es para mí** (`recipientHint == ownHint`) → `addressedToMe`.
2. **Expirado** → `expired`.
3. **Ya reenviado** (`alreadyForwarded`) → `duplicate`.
4. **Mismo transporte de entrada y salida** → `loopPrevented` (evita relay → relay).
5. **Origen no LAN** (`origin != localNet`) → `wrongOrigin` (el gateway es LAN → relay).
6. **LAN sin identidad autenticada** (`authenticatedPeerId == null`) →
   `unauthenticatedOrigin`.
7. **Peer autenticado desconocido** → `unknownPeer`.
8. **Audiencia no permite relay** (`RelayAudience` + política de Nearby) →
   `notAuthorized`.
9. **Sin ruta de salida** → `noOutboundRoute`.
10. **Sin presupuesto de saltos** → `hopLimitReached` (para mesh futuro).
11. En otro caso → `forward`.

Decisiones de diseño exigidas:

- La identidad **nunca** se toma de `senderHint`, IP ni del contenido del sobre:
  solo de `ReceivedEnvelope.authenticatedPeerId` (prueba del handshake C9.17).
- **No** se reenvía automáticamente todo lo que llega por LAN (requiere
  autorización) ni todo lo que llega por Supabase (origen no elegible).
- La audiencia del usuario (`RelayAudience`) se respeta vía la política de Nearby
  reutilizada, no reinventada.

## 4. Integración de `MeshDedup` (solo forwarding)

- **Reserva antes de reenviar**: `markSeen(envelopeId)` es **atómico** (Dart
  monohilo): dos eventos concurrentes → solo el primero reserva; el segundo
  recibe `duplicate` sin depositar.
- **Reintento seguro**: si el depósito **no** se acepta (o lanza), se llama
  `forget(envelopeId)` para liberar la reserva. **No se pierde** un mensaje
  legítimo por haber marcado un reenvío que nunca se produjo.
- **Límites**: retención (`kMaxDedupRetention`, 7 días) y tope de entradas
  (`maxEntries`, 4096) con expulsión de las más antiguas → protección frente a
  contaminación de caché.
- Añadido `MeshDedup.forget()` (aditivo; no cambia el comportamiento previo).

## 5. Preparación del gateway

`NearbyGateway` ahora:

- recibe `ReceivedEnvelope` (conoce **origen**, **identidad autenticada** y
  **destino real**);
- usa `ForwardingPolicy` + `MeshDedup` inyectado (conoce **política** y **estado
  de dedup/forwarding**);
- expone `evaluate(received)` → `ForwardingDecision` **verificable y sin efectos
  secundarios**;
- `forward(received)` aplica: elegibilidad → firma del autor → reserva →
  depósito → libera la reserva si falla.

**Sigue desactivado**: `app_services` no inyecta `relayClient`, así que
`NearbyRuntime.gateway` es `null` por defecto (probado). No se crean conexiones ni
suscripciones nuevas; el `RelayClient` (si algún día se inyecta) es el mismo
cliente compartido, y el gateway solo usa `deposit`.

`MeshForwarder` permanece fuera del camino activo de envío.

## 6. Errores y reintentos

| Situación | Comportamiento |
|-----------|----------------|
| Depósito `unavailable` | Libera la reserva; devuelve `unavailable`; reintentable |
| Depósito `rejected` | Libera la reserva; devuelve `invalid` |
| Excepción en `deposit` | Libera la reserva; devuelve `unavailable` |
| Firma de autor inválida | `invalid`; no reserva nada |
| No elegible | `notEligible`/`notAuthorized`/`addressedToMe`; sin efectos |
| Carrera (2 reenvíos) | Uno `forwarded`, otro `duplicate`; un solo depósito |

## 7. Archivos

**Nuevos**

- `lib/domain/policy/forwarding_policy.dart` — política pura de elegibilidad.
- `test/domain/forwarding_policy_test.dart` — 16 pruebas de política.
- `test/infra/messaging/transport_origin_test.dart` — +1 (forwarding no bloquea entrega local).

**Modificados**

- `lib/domain/services/mesh_dedup.dart` — `forget()` (liberar reserva) + docs.
- `lib/infra/messaging/nearby_gateway.dart` — `ReceivedEnvelope`, `evaluate()`,
  reserva/release, `duplicate`/`notEligible`, autorización por identidad autenticada.
- `lib/infra/nearby/nearby_runtime.dart` — inyecta `MeshDedup` en el gateway.
- `test/domain/mesh_dedup_test.dart` — prueba de `forget`.
- `test/infra/messaging/nearby_gateway_test.dart` — adaptado a `ReceivedEnvelope`
  + 6 pruebas de carreras/dedup/origen.
- `test/infra/nearby/nearby_runtime_test.dart` — gateway desactivado por defecto.

## 8. Pruebas (mapeo al spec)

| # | Caso | Dónde |
|---|------|-------|
| 1 | LAN duplicado recibido por Supabase | `forwarding_policy_test` (duplicate) |
| 2 | Mensaje relay que vuelve | `forwarding_policy_test` (loopPrevented) |
| 3 | Dos intentos concurrentes | `nearby_gateway_test` (solo uno reenvía) |
| 4 | Reenvío fallido y reintento seguro | `nearby_gateway_test` |
| 5 | Local legítimo con forwarding ya procesado | `transport_origin_test` |
| 6 | Peer autenticado no autorizado para relay | `forwarding_policy_test` |
| 7 | Audiencias (nobody/contacts/approved/ownDevices) | `forwarding_policy_test` |
| 8 | Destino sin ruta | `forwarding_policy_test` |
| 9 | Expiración de deduplicación | `mesh_dedup_test` |
| 10 | Límites de memoria | `mesh_dedup_test` |
| 11 | Fallo aislado de LAN/relay | `transport_origin_test` (C9.18) |
| 12 | Gateway desactivado por defecto | `nearby_runtime_test` |
| 13 | Sin regresiones | suite completa |

Resultados: `flutter analyze` sin incidencias; **969** pruebas en verde
(+25 sobre las 944 previas).

## 9. Garantías y limitaciones

**Garantías**

- Decisión de forwarding determinista, pura y auditable.
- El origen no se puede falsificar desde el sobre (identidad del handshake).
- Sin bucles relay → relay ni reenvío de sobres ya reenviados.
- Reserva atómica; reintento seguro sin perder mensajes.
- La dedup de persistencia sigue protegiendo la base local, intacta.
- El gateway y el mesh **no** están activos.

**Limitaciones pendientes**

- **Confidencialidad del canal**: sigue dependiendo del sobre E2E (frontera de C9.17).
- La protección anti-bucle de forwarding **caduca** con la retención (7 días); no
  hay dedup durable en disco todavía.
- No hay UI de aprobación interactiva de peers desconocidos.
- El gateway no está probado de extremo a extremo con dos dispositivos reales.

## 10. Verificaciones con dos teléfonos físicos

- Confirmar que el reenvío LAN → relay funciona con un gateway real en Wi-Fi.
- Confirmar que un mensaje ya reenviado **no** se reenvía aunque vuelva por el
  relay (sin bucles) en condiciones reales de latencia/pérdida.
- Confirmar que un depósito fallido libera la reserva y el mensaje se reintenta.
- Medir memoria del registro de dedup con tráfico sostenido.

## 11. Decisión de protocolo pendiente (si se activa el gateway)

Se **detiene** aquí sin inventar campos: activar forwarding real requiere fijar
primero (a) si la reserva de dedup debe ser **durable en disco**, y (b) el flujo
de aprobación interactiva. Hasta entonces el gateway permanece desactivado.
