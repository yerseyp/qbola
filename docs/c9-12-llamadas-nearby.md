# C9.12 — Llamadas sobre Nearby: estudio de viabilidad y diseño

> **Estado:** estudio de diseño. **NO autoriza implementación** (spec §18: *"No intentar implementar llamadas mesh en la primera versión"*).
> **Versión:** 1.0
> **Relacionado:** [red de nodos.txt](file:///c:/Users/yerse/Desktop/Qbola/red%20de%20nodos.txt) §18, [c9-0-investigacion-nearby-mesh.md](file:///c:/Users/yerse/Desktop/Qbola/docs/c9-0-investigacion-nearby-mesh.md), [p2-6-llamadas-voz.md](file:///c:/Users/yerse/Desktop/Qbola/docs/p2-6-llamadas-voz.md), [matiz de viabilidad tecnica.txt](file:///c:/Users/yerse/Desktop/Qbola/docs/matiz%20de%20viabilidad%20tecnica.txt) §14–§16.

---

## 1. Objetivo del estudio

Determinar **si y cómo** las llamadas de QBola pueden funcionar sin depender de Internet, y en particular **si pueden atravesar peers intermedios** (multi-hop). No se implementa nada en esta fase.

---

## 2. Estado actual (lo que existe hoy)

La llamada 1:1 **ya es P2P en el media**: el audio viaja por WebRTC entre los dos extremos. La dependencia de Internet está en **dos puntos**, no en el media:

1. **Señalización** — [call_signaling.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/infra/call/call_signaling.dart): canal **Supabase Realtime Broadcast** `qbola-call-<conversationId>`, evento `sig`. Transporta `ring/offer/answer/ice/hangup/busy/hold/resume`.
2. **Despertar de llamada** — sobre E2E `kind='call'` (con `CallWake`, TTL 60 s) por el relay de sobres + **FCM**, para cuando la app está cerrada.
3. **Establecimiento ICE** — [ice_config.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/infra/call/ice_config.dart): STUN (por defecto Google) y **TURN opcional** ([turn-credentials](file:///c:/Users/yerse/Desktop/Qbola/supabase/functions/turn-credentials/index.ts)).

Lo que **ya es agnóstico al transporte** (Dart puro, reutilizable tal cual):

| Pieza | Archivo | Por qué se reutiliza |
|---|---|---|
| Sellado/verificación de señales | [call_signal_sealer.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/infra/call/call_signal_sealer.dart) | XChaCha20-Poly1305 + firma Ed25519, **AAD liga conversación/callId/seq/timestamp/identidades** y el fingerprint DTLS va **dentro** del ciphertext |
| Anti-replay | `CallReplayGuard` (mismo archivo) | Ventana deslizante de 64 bits por `(conversación, callId, emisor)` |
| Máquina de estados | [call_state_machine.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/domain/call/call_state_machine.dart) | Independiente del canal |
| Modelos | [call_signal.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/domain/models/call_signal.dart), [call_wake.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/domain/models/call_wake.dart) | Serialización pura |

**Conclusión de §2:** el cifrado, el anti-replay y la lógica de llamada **no** dependen de Supabase. La dependencia es **el canal** (Realtime Broadcast) y **el despertador** (FCM). Eso es exactamente el mismo patrón que C9.1 resolvió para la mensajería: abstraer el canal.

---

## 3. Fase A — Llamada 1:1 en la misma red local (viable)

**Escenario:** A y B están en la misma LAN (o hotspot sin Internet). Hoy la llamada **fallaría** solo porque la señalización no tiene canal.

**Qué haría falta:**

1. **Abstraer el canal de señalización** (`CallSignalChannel`): hoy `CallSignaling` habla directamente con Realtime Broadcast. Introducir un puerto `send(signalBytes)` / `incoming` y dos implementaciones:
   - `SupabaseCallSignalChannel` (el actual, Internet);
   - `NearbyCallSignalChannel` (envía/los sobre sellados por el transporte Nearby/LAN).
   `CallSignalSealer` y `CallReplayGuard` se reutilizan **sin cambios**: ya son agnósticos.
2. **Direccionamiento**: reutilizar `PeerDirectory` (C9.5) para resolver la identidad del otro extremo al `PeerRef` de su transporte Nearby.
3. **ICE sin servidores**: en la misma LAN basta con **candidatos host**. STUN no es necesario; TURN no aplica. Ajuste: si no hay Internet, construir `RTCConfiguration` **sin** servidores STUN/TURN ([ice_config.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/infra/call/ice_config.dart) ya permite esto).
4. **Candidatos mDNS**: Android e iOS publican candidatos `*.local` con mDNS. Para que A↔B se conecten hay que **resolver** esos nombres (o desactivar la ofuscación donde el SO lo permita). En Android puede requerir `NEARBY_WIFI_DEVICES`/resolución mDNS; es un punto a verificar en PoC.
5. **Despertar en LAN**: el `CallWake` puede viajar por el transporte Nearby (sin FCM) cuando la app está en primer plano; con la app cerrada sigue mandando el SO (ver §6).

**Veredicto Fase A:** 🟢/🟡 Viable. El trabajo es **cambiar el canal de señalización**, no la cripto ni la lógica de llamada.

---

## 4. Fase B — Llamada 1:1 por Internet entre redes distintas

Sigue dependiendo de NAT traversal (STUN/TURN) y de un canal de señalización con rendezvous. **No cambia respecto a hoy.** La mensajería Nearby no ayuda aquí.

**Veredicto Fase B:** 🟡 Viable con las piezas actuales (STUN + TURN opcional). Fuera del alcance de "nearby".

---

## 5. Multi-hop (`A → B → C`) con llamada: **no viable como está planteado**

Aquí está la conclusión importante, y coincide con la matriz de viabilidad (§15: videollamada multi-hop 🔴/🟠):

- Las llamadas usan **WebRTC con DTLS-SRTP extremo a extremo**. Los peers intermedios son **relays ciegos**: no pueden descifrar, pero tampoco pueden reescribir SDP/ICE ni reencaminar flujos UDP de media sin convertirse en un **TURN**.
- Un nodo intermedio en un mesh **store-and-forward** (nuestro modelo) guarda y reenvía **paquetes discretos**; el media de una llamada es un **flujo continuo y sensible a latencia**. Reenviarlo por saltos de store-and-forward es inviable en la práctica.
- Para que un intermediario reencaminara media habría que **terminar** el cifrado en él (rompe el E2E) o montar un **relay TURN** (requiere conectividad y capacidad, y ya no es "mesh de teléfonos").

**Veredicto multi-hop:** 🔴 No prometer llamadas a través de peers intermedios. Si se quisiera, el modelo correcto es **relay TURN**, no multi-hop ciego.

---

## 6. Aviso de llamada (app cerrada) sobre Nearby

- Hoy: sobre `kind='call'` por el relay + FCM.
- En LAN con la app **en primer plano**: el aviso puede viajar por el transporte Nearby (mismo `CallWake`, otro camino).
- Con la app **cerrada**: sigue dependiendo del SO (FCM en Android; en iOS, `voip`/push si se habilita). El background es el mayor riesgo del proyecto (C9.0 §8.4) y **no** se resuelve con Nearby.

---

## 7. Decisión propuesta

| # | Decisión | Clasificación |
|---|---|---|
| L1 | **No** implementar llamadas multi-hop ni media por store-and-forward | **DEFINITIVA** |
| L2 | Llamada 1:1 en **misma LAN** (señalización Nearby + WebRTC con candidatos host) como fase futura | **REQUIERE PoC** |
| L3 | Reutilizar `CallSignalSealer` + `CallReplayGuard` sin cambios | **DEFINITIVA** |
| L4 | Abstraer el canal de señalización (`CallSignalChannel`) para no depender de Supabase | **DEFINITIVA (diseño)** |
| L5 | Media sobre Internet (NAT traversal) sigue con STUN y TURN opcional | **DEFINITIVA** |
| L6 | El aviso con app cerrada sigue dependiendo del push del SO | **DEFINITIVA** |

---

## 8. Prerrequisitos y riesgos (si se aborda la Fase A)

1. **Canal de señalización abstraído** (mismo patrón que C9.1). Sin esto, la Fase A no empieza.
2. **ICE sin STUN/TURN** y resolución de **candidatos mDNS** (Android/iOS) — riesgo medio, a verificar en PoC.
3. **Permisos de micrófono** ya declarados (`RECORD_AUDIO`, `NSMicrophoneUsageDescription`); el servicio foreground de llamada ya existe en Android ([CallService.kt](file:///c:/Users/yerse/Desktop/Qbola/android/app/src/main/kotlin/com/qbola/qbola/call/CallService.kt)).
4. **iOS**: la señalización Nearby y el modo `voip` en background requieren entitlements (hoy **no** existen, ver C9.0 §8.2/§8.3).
5. **Consumo**: señalización Nearby es barata (pocos mensajes); el media en LAN no consume datos móviles — alineado con el ahorro.

---

## 9. Criterios de aceptación de una futura PoC (Fase A)

- [ ] A y B en la misma LAN, **sin Internet**, establecen una llamada de voz 1:1.
- [ ] La señalización usa `CallSignalSealer` (AAD v2) y `CallReplayGuard`.
- [ ] ICE conecta con **candidatos host** (sin STUN/TURN).
- [ ] Un tercer nodo en la red **no** puede leer la señalización ni el media.
- [ ] Documentar explícitamente que **no** hay soporte multi-hop para llamadas.

---

## 10. Conclusión

Las llamadas **no** son un problema de cripto ni de lógica: son un problema de **canal de señalización** y de **NAT**. Por eso C9.12 se resuelve, cuando toque, con un cambio acotado (abstraer el canal y reutilizar el sellado/replay ya existentes) para el caso **misma LAN**, y dejando el resto como está. El multi-hop para llamadas queda **descartado por diseño**.

> Este documento cierra el apartado C9.12 de [red de nodos.txt](file:///c:/Users/yerse/Desktop/Qbola/red%20de%20nodos.txt). No implementa código.
