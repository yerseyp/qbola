# C9.14 — Infraestructura externa: cobertura más allá de los teléfonos

> **Estado:** estudio de diseño. **NO autoriza implementación.**
> **Versión:** 1.0
> **Relacionado:** [red de nodos.txt](file:///c:/Users/yerse/Desktop/Qbola/red%20de%20nodos.txt) §19–§20, [c9-0-investigacion-nearby-mesh.md](file:///c:/Users/yerse/Desktop/Qbola/docs/c9-0-investigacion-nearby-mesh.md), [matiz de viabilidad tecnica.txt](file:///c:/Users/yerse/Desktop/Qbola/docs/matiz%20de%20viabilidad%20tecnica.txt) §27.

---

## 1. Objetivo

Evaluar cómo QBola podría ampliar la cobertura **más allá de la suma de teléfonos cercanos**: nodos fijos, routers, gateways comunitarios y, eventualmente, hardware de radio. Cierra el apartado C9.14 (spec §20).

## 2. Principio rector

> **Una red de alcance provincial no debe depender exclusivamente de teléfonos.**
> El teléfono es **uno más de los nodos**, no el sustrato de la red (spec §20).

Además, esta fase **no promete** cobertura tipo provincia a partir de un mesh móvil: el alcance real depende de densidad, distancia, obstáculos, radio, energía, permanencia de nodos y capacidad de retransmisión (spec §19).

## 3. Por qué QBola ya está preparada para esto

La arquitectura de transporte abstraído (C9.1) hace que añadir un nodo fijo o una radio sea **registrar otro `Transport`**, sin tocar el sobre ni el cifrado:

| Pieza ya existente | Rol en esta fase |
|---|---|
| Contrato `Transport` + `TransportManager.dispatch` (C9.1) | Un nodo fijo o una radio se integran como un transporte más |
| `Envelope v1` opaco + `MeshHop`/`MeshHopCodec` fuera del sobre (C9.9) | El conteo de saltos ya viaja como metadata de transporte |
| `MeshDedup` (C9.10) | Anti-bucle para cualquier topología con rebroadcast |
| `NearbyGateway` (C9.6) | Un nodo con Internet ya puede hacer de **gateway comunitario** ciego |
| `TableRoutingEngine` (C9.10) | Ruta por tabla, apta para nodos fijos con rutas estables |

**Conclusión de §3:** la extensión es principalmente **infraestructura y despliegue**, no rediseño del protocolo.

## 4. Opciones tecnológicas

| Opción | Alcance / tasa | Rol propuesto | Veredicto |
|---|---|---|---|
| **Wi-Fi mesh** (nodos fijos / routers) | Decenas–cientos de m; Mbps | Enlace troncal comunitario entre nodos con energía | 🟡 Requiere infraestructura, energía y mantenimiento |
| **Wi-Fi HaLow** (802.11ah, sub-1 GHz) | ~1 km; cientos de kbps–Mbps | Enlace de largo alcance y bajo consumo entre nodos fijos | 🟠 Requiere PoC (hardware escaso, región/regulación) |
| **LoRa / Meshtastic** | Km; **decenas–cientos de bps**, cargas muy pequeñas | **Transporte auxiliar** de texto/control/ACK, no media | 🟢 Concepto sólido como auxiliar; integración vía nodo + BLE |
| **Gateways comunitarios** | Depende del enlace | Un nodo con Internet ofrece relay (ya soportado, C9.6) | 🟢 Concepto viable |
| **Dispositivos dedicados** | — | Hardware propio optimizado | 🟠 Fuera del alcance actual; diseño de producto/hardware |

**Nota sobre LoRa/Meshtastic** ([overview](https://meshtastic.org/docs/overview/)): es un mesh de radios que rebroadcastan con **deduplicación y un límite de reintentos**, sobre espectro **sin licencia por región**. Su ancho de banda es de **decenas de bytes por mensaje**, así que sirve para **texto corto, ACK y control**, no para adjuntos ni media. Encaja como **transporte auxiliar** de QBola, no como reemplazo del enlace LAN.

## 5. Arquitectura propuesta (conceptual)

```text
        Teléfono (QBola)          Teléfono (QBola)
              │                         │
           Wi-Fi LAN                 BLE / LoRa
              │                         │
        ┌─────┴─────────────────────────┴─────┐
        │        Nodos fijos / gateways        │  ← hardware permanente
        │  (Wi-Fi mesh / HaLow / LoRa)         │
        └─────────────────┬───────────────────┘
                          │  algún nodo con Internet
                          ▼
                     relay / destino externo
```

El teléfono habla con los nodos fijos con el **mismo protocolo de sobres**; un nodo con Internet actúa como gateway (C9.6). El `TransportManager` sigue eligiendo el mejor camino disponible.

## 6. Restricciones reales (a considerar antes de cualquier inversión)

- **Energía y permanencia**: los nodos fijos necesitan alimentación continua; sin ella, la ruta desaparece y el `TTL` purga lo pendiente.
- **Espectro y regulación**: cada radio (LoRa/HaLow/Wi-Fi) tiene reglas por país; hay que validarlas para Cuba.
- **Densidad y obstáculos**: el alcance teórico no se cumple en ciudad; sin nodos intermedios no hay salto.
- **Coste y mantenimiento**: hardware, instalación, actualizaciones y responsabilidad operativa.
- **No prometer**: cobertura provincial ni "llenar una provincia con teléfonos" (matriz §19/§27).

## 7. Decisiones propuestas

| # | Decisión | Clasificación |
|---|---|---|
| X1 | La extensión se hace **añadiendo transportes**, no cambiando el protocolo | **DEFINITIVA** |
| X2 | El teléfono es **un nodo más**, no la base de la red | **DEFINITIVA** |
| X3 | **No** prometer cobertura provincial basada solo en teléfonos | **DEFINITIVA** |
| X4 | LoRa/Meshtastic como transporte **auxiliar de baja tasa** (texto/control) | **REQUIERE PoC** |
| X5 | Wi-Fi HaLow como enlace de largo alcance entre nodos fijos | **REQUIERE PoC** |
| X6 | Gateways comunitarios sobre el relay ciego ya existente | **DEFINITIVA (diseño)** |
| X7 | Hardware dedicado propio | **Fuera de alcance** (producto/hardware) |

## 8. Criterios de aceptación de una futura PoC

- [ ] Un **nodo fijo** (mini-PC/router) participa como `Transport` y reenvía sobres con `MeshHop`/`MeshDedup`.
- [ ] Un **gateway** con Internet transporta sobres de terceros (reutiliza C9.6).
- [ ] Un enlace **LoRa** transporta texto corto entre dos teléfonos vía nodo, con texto legible solo en los extremos.
- [ ] Documentar que **no** hay soporte de adjuntos ni media por LoRa.
- [ ] Verificar espectro/regulación de la región objetivo antes de cualquier despliegue.

## 9. Conclusión

C9.14 **no es una fase de producto inmediata**: es una hoja de ruta de infraestructura. La buena noticia es que **QBola ya está lista en lo arquitectónico** (transporte intercambiable, gateway ciego, hop/dedup, routing por tabla). El trabajo futuro es de **despliegue y hardware** —empezando por un nodo fijo y un enlace LoRa auxiliar— no de rediseño del protocolo.

> Este documento cierra el apartado C9.14 de [red de nodos.txt](file:///c:/Users/yerse/Desktop/Qbola/red%20de%20nodos.txt). No implementa código.
