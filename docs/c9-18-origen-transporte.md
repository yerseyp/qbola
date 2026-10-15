# C9.18 · Recepción consciente del origen del transporte

Estado: **implementado y probado en laboratorio**. Prepara C9.19 (dedup de
reenvío + gateway), **sin activar** el gateway ni el *forwarding* mesh.

## 1. Auditoría: dónde se perdía el origen

Flujo de recepción **antes** de C9.18:

```
SupabaseRelayClient.incoming (Stream<Envelope>)
  → RelayTransport.incoming  ──┐
LanTransport._incoming ───────┤→ DefaultTransportManager.incoming (Stream<Envelope>)
                              ┘        └─ funde TODOS los transportes → SE PIERDE EL ORIGEN
  → RelayMessaging._onEnvelope(envelope)
      → LocalMessagingService.handleIncoming (firma, descifrado, dedup, persistencia)
      → client.ack(envelopeId)   ← SIEMPRE al relay, sin importar de dónde vino
```

Conclusión de la auditoría:

- El origen se perdía en `DefaultTransportManager.start()`, que fusionaba varios
  `Stream<Envelope>` en uno solo.
- `RelayMessaging` acusaba **siempre** al relay, incluso sobres recibidos por LAN
  (que ya se acusaron en el framing TCP).
- La identidad autenticada por el handshake LAN (`LanHandshakeResult.peerId`) se
  **descartaba** dentro de `LanTransport._handle`.
- La deduplicación por `messageId` (`LocalMessagingService._persistIncoming`) es
  independiente del transporte: ya protege la persistencia.

## 2. Contrato de recepción nuevo

Nuevo modelo de **dominio** `ReceivedEnvelope` (`lib/domain/models/received_envelope.dart`):

| Campo | Significado |
|-------|-------------|
| `envelope` | El sobre E2E recibido (formato intacto). |
| `origin` (`TransportKind`) | Transporte **real** por el que llegó (`localNet`, `relay`, …). |
| `authenticatedPeerId` (`IdentityId?`) | Identidad **probada por el transporte** (handshake LAN). `null` si el transporte no autentica (relay). |

`hasAuthenticatedPeer` = `authenticatedPeerId != null`. La **ausencia** de
identidad **no** es una autenticación satisfactoria: en el relay nadie prueba
identidad a nivel de transporte (la establece la firma E2E del sobre).

### Contrato modificado (breaking, documentado)

- `Transport.incoming`: `Stream<Envelope>` → **`Stream<ReceivedEnvelope>`**.
- `TransportManager.incoming`: `Stream<Envelope>` → **`Stream<ReceivedEnvelope>`**.

Cada transporte construye su `ReceivedEnvelope`, **nunca** se deriva de campos del
sobre (no se usa `senderHint`, `recipientHint`, IP ni puerto). `RelayClient.incoming`
(hacia Supabase) **no** cambia: el origen se añade en `RelayTransport`.

## 3. Flujo de metadatos (origen) hasta `RelayMessaging`

```
LanTransport._handle:
    handshake (C9.17) → authenticatedPeerId = result.peerId
    → ReceivedEnvelope(origin: localNet, authenticatedPeerId: peer)
RelayTransport.incoming:  client.incoming.map → ReceivedEnvelope(origin: relay, peer: null)
LoopbackTransport:        ReceivedEnvelope(origin: loopback, peer: null)
        │
        ▼
DefaultTransportManager.start(): escucha CADA transporte por separado
        (onError aislado por transporte) → agrega ReceivedEnvelope sin perder el origen
        │
        ▼
RelayMessaging._onEnvelope(received):
    envelope = received.envelope
    handleIncoming(envelope)         ← sin cambios (firma/descifrado/dedup/persistencia)
    _ack(received)                   ← acusa SOLO si received.origin == relay
```

`backfill()` marca explícitamente `origin: relay` (todo lo del buzón es relay).
La ruta de validación, descifrado, dedup y persistencia **no cambia**; el sobre
E2E sigue intacto.

## 4. ACK, errores y deduplicación

- **ACK TCP (LAN)**: confirma solo la recepción de los bytes del framing. El
  `kLanAckByte` no implica entrega lógica. Un sobre LAN **no** se acusa en el relay.
- **ACK del relay**: borra el sobre del buzón (T7) y solo se emite para sobres de
  `origin == relay`, tras la misma decisión por lista blanca
  (`envelopeAckDecisionFor`): persisten → ack; cuarentena durable → ack; hold → sin ack.
- **`SendAccepted`** conserva su semántica: aceptación de transporte ≠ entrega.
- **Duplicados**: el dedup por `messageId` sigue en `LocalMessagingService`; el
  mismo sobre recibido por LAN y por Supabase produce **un único** mensaje
  persistido.
- **Errores aislados**: `DefaultTransportManager` escucha cada transporte con su
  propio `onError`; un error/cierre de uno **no** cancela la recepción del otro.
- `RelayMessaging.received` sigue siendo `Stream<Envelope>` para la UI (se extrae
  el sobre), sin cambios de comportamiento.

## 5. Archivos

**Nuevos**

- `lib/domain/models/received_envelope.dart` — modelo de recepción con origen.
- `test/infra/messaging/transport_origin_test.dart` — 7 pruebas de integración.

**Modificados**

- `lib/domain/contracts/transport.dart` — `incoming` con origen en `Transport` y
  `TransportManager`.
- `lib/infra/transport/transport_manager.dart` — agrega `ReceivedEnvelope`.
- `lib/infra/transport/lan_transport.dart` — origen `localNet` + identidad del handshake.
- `lib/infra/transport/relay_transport.dart` — origen `relay`.
- `lib/infra/transport/loopback_transport.dart` — origen `loopback`.
- `lib/infra/messaging/relay_messaging.dart` — consume `ReceivedEnvelope`; ACK solo relay.
- Pruebas actualizadas por el cambio de tipo: `transport_manager_test`,
  `loopback_transport_test`, `relay_transport_test`, `e2e_local_messaging_test`,
  `lan_transport_test`, `lan_transport_auth_test`, `lan_dispatch_integration_test`.

## 6. Pruebas (mapeo al spec)

| # | Caso | Dónde |
|---|------|-------|
| 1 | Sobre por LAN con origen LAN | `transport_origin_test` |
| 2 | Sobre por Supabase con origen relay | `transport_origin_test` |
| 3 | Identidad LAN = peer del handshake | `lan_transport_auth_test` |
| 4 | Identidad falsificada por datos del sobre | `lan_transport_auth_test` (`senderHint` ajeno ignorado) |
| 5 | Duplicado por ambos transportes | `transport_origin_test` |
| 6 | Error/cierre de LAN sin interrumpir relay | `transport_origin_test` |
| 7 | Cierre de relay sin interrumpir LAN | `transport_origin_test` |
| 8 | Cancelación de suscripciones y cierre | `transport_origin_test`, `lan_transport_test` |
| 9 | Nearby desactivado: relay normal | `transport_origin_test` |
| 10 | Semántica de ACK y outbox | `relay_messaging_ack_policy_test` + `transport_origin_test` |
| 11 | Sin regresiones (llamadas/notificaciones/mensajería) | suite completa |

Resultados: `flutter analyze` sin incidencias; **944** pruebas en verde
(+8 sobre las 936 previas).

## 7. Criterios decisivos (solicitados)

1. **El origen viene del transporte real**, no del mensaje: probado con un
   `senderHint` ajeno que se ignora; `authenticatedPeerId` sale del handshake.
2. **Un fallo de un transporte no derriba el otro**: probado en ambos sentidos.
3. **La deduplicación sigue protegiendo la persistencia**: el mismo sobre por LAN
   y Supabase da un único mensaje.

## 8. Riesgos pendientes y requisitos para C9.19

- **Sin cifrado de canal**: la confidencialidad sigue dependiendo del sobre E2E
  (frontera mantenida desde C9.17).
- **Autorización interactiva**: los peers desconocidos aún no tienen flujo de
  aprobación (solo contactos aceptados/autorizaciones).
- **C9.19 (dedup de reenvío + gateway)** deberá:
  - usar `origin` + `authenticatedPeerId` para decidir **si** reenviar y **por
    dónde**, sin depender nunca de campos del sobre;
  - reutilizar `MeshDedup` para no reenviar un sobre ya visto (evitar bucles
    LAN↔Supabase);
  - mantener el gateway **desactivado** hasta verificar los controles de
    autorización y el comportamiento entre transportes;
  - no cambiar el formato E2E ni las primitivas criptográficas.
- **Verificación física pendiente** (dos teléfonos): el éxito automatizado no
  demuestra que el descubrimiento UDP, el handshake y el fallback funcionen en
  una Wi-Fi real.
