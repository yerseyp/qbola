# C9.0 — Investigación obligatoria: Conectividad Offline / P2P / Mesh / Relay híbrido

> **Estado:** informe de investigación y arquitectura. **NO autoriza implementación.**
> **Versión del documento:** 1.0
> **Alcance:** ejecuta el apartado 24 de [red de nodos.txt](file:///c:/Users/yerse/Desktop/Qbola/red%20de%20nodos.txt) (18 puntos de investigación) y prepara la matriz de decisiones del apartado 28.
> **Documentos relacionados (fuente canónica):** [fase-0-arquitectura.md](file:///c:/Users/yerse/Desktop/Qbola/docs/fase-0-arquitectura.md), [matiz de viabilidad tecnica.txt](file:///c:/Users/yerse/Desktop/Qbola/docs/matiz%20de%20viabilidad%20tecnica.txt), [p1-1-envelope-v1.md](file:///c:/Users/yerse/Desktop/Qbola/docs/p1-1-envelope-v1.md), [p2-2-transporte-relay.md](file:///c:/Users/yerse/Desktop/Qbola/docs/p2-2-transporte-relay.md), [pe-rendimiento-datos.md](file:///c:/Users/yerse/Desktop/Qbola/docs/pe-rendimiento-datos.md).
>
> **Regla de precedencia:** este documento describe lo que *existe hoy en el código* y lo que *falta*. Donde entre en conflicto con `fase-0-arquitectura.md`, manda `fase-0-arquitectura.md`. Ningún punto marcado **REQUIERE PoC** puede darse por definitivo.

---

## 1. Resumen ejecutivo y veredicto

La investigación confirma una conclusión central: **QBola ya posee el esqueleto conceptual correcto para un rediseño de transporte, pero ese esqueleto está desconectado del camino real de mensajería.**

- El **`Envelope` E2E ya es la unidad de transporte** (apartado 3 de la spec se cumple hoy). Es opaco, lleva `ttl` y `hopLimit`, y no contiene detalles de red.
- El **relay ciego sobre Supabase** funciona y es el único transporte "real".
- Los **contratos** `Transport`, `TransportManager`, `TransportManager.dispatch`, `DiscoveryService`, `RoutingEngine`, `RoutingEntry`/`RouteDecision`, `TransportCapabilities`, `PeerRef`, `DiscoveredPeer`, `TransportLink`, `SendResult` **ya existen** en `lib/domain/…` — pero **no hay implementación real de ninguno** salvo `LoopbackTransport` (tests) y `NoopDiscoveryService`.
- Por tanto, el rediseño **no exige cambiar el formato del cable ni el cifrado**: exige **implementar y cablear** las piezas que ya están diseñadas, y **añadir transporte nativo por plataforma** (BLE / Wi-Fi Aware / Wi-Fi Direct / LAN).

**Veredicto por sub-objetivo:**

| Objetivo de la spec | Veredicto |
|---|---|
| Mensajería local sin Internet (A↔B directo) | 🟢 Viable, reutiliza el 90% del stack |
| Relay autorizado de un peer con Internet | 🟢 Viable (store-and-forward ya existe en outbox) |
| Relay híbrido hacia Internet (gateway) | 🟡 Viable con PoC de background |
| Multi-hop A→B→C→D | 🟠 Requiere PoC; el modelo tiene `hopLimit` pero **nadie lo consume** |
| Mesh de alcance provincial | 🔴 No depende de teléfonos; requiere hardware/nodos fijos (fase tardía) |
| Llamadas sobre mesh | 🔴 Fuera de alcance inicial (apartado 18 de la spec lo pide explícitamente) |

---

## 2. Metodología

Se recorrió el repositorio completo (solo lectura) en cuatro dominios: (a) transporte/mensajería, (b) cripto/identidad/almacenamiento, (c) conectividad/push/llamadas/bridge/nativo, y (d) documentos de arquitectura existentes. Todas las afirmaciones sobre el estado actual se apoyan en archivos concretos citados con enlaces. Las afirmaciones sobre proyectos externos y plataformas se verificaron con fuentes web y se citan en §7 y §8.

---

## 3. Arquitectura actual (mapa)

### 3.1 Capas reales

```text
Presentation (Flutter UI: lib/ui/**)
        │
Application (lib/app/**)  ← AppServices, ChatSession, controladores
        │
Domain (lib/domain/**)    ← Dart puro, contratos + modelos (test/architecture/domain_purity_test.dart lo exige)
        │  puertos: Transport, RelayClient, DiscoveryService, ConnectivityMonitor,
        │           CryptoProvider, KeyStore, LocalStore, BlobStore, FileTransfer,
        │           QuarantineRepository, RoutingEngine, OutboxScheduler…
Infrastructure (lib/infra/**)  ← Supabase, libsodium, Drift/SQLCipher, loops de transporte
```

### 3.2 Cadena real de transporte (lo que de verdad ocurre hoy)

Envío:
`OutboxDrainer.send` → [`RelayMessaging.send`](file:///c:/Users/yerse/Desktop/Qbola/lib/infra/messaging/relay_messaging.dart) → `LocalMessagingService.sealOutgoing` (re-sella el sobre desde el `Message`) → [`RelayTransport.send`](file:///c:/Users/yerse/Desktop/Qbola/lib/infra/transport/relay_transport.dart) → [`SupabaseRelayClient.deposit`](file:///c:/Users/yerse/Desktop/Qbola/lib/infra/transport/supabase_relay_client.dart) (INSERT idempotente en `envelopes`).

Recepción:
`SupabaseRelayClient.incoming` (Realtime Broadcast `qbola-mail` + polling PostgREST) → `RelayTransport.incoming` → [`RelayMessaging._onEnvelope`](file:///c:/Users/yerse/Desktop/Qbola/lib/infra/messaging/relay_messaging.dart) → `LocalMessagingService.handleIncoming` → `client.ack` (DELETE).

**Consecuencia clave:** `RelayMessaging` recibe **un solo** `Transport` en su constructor. No hay `TransportManager` operativo. Cambiar esto es el núcleo de C9.1.

### 3.3 El `Envelope` (unidad de transporte)

[envelope.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/domain/models/envelope.dart) — campos: `version`, `id`, `recipientHint`, `senderHint`, `createdAt`, `ttl`, **`hopLimit`** (con `assert >= 0`), `kind` (`'msg'`/`'call'`), `ciphertext`, `signature`, `ephemeralPublicKey`, `nonce`.

- **El `hopLimit` existe y se serializa** en el header del codec ([envelope_codec_v1.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/infra/codec/envelope_codec_v1.dart) offset 120), pero **ninguna ruta lo decrementa ni lo comprueba**: `EnvelopeService.open` no lo consume y `HopLimitExceeded` está definida en [domain_errors.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/core/errors/domain_errors.dart) pero no se lanza. Es decir: **la spec §13/§14 está a medio construir en el modelo**, falta la lógica.
- Constantes ([envelope_constants.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/domain/models/envelope_constants.dart)): `kHopLimitDefault = 8`, `kHopLimitMax = 8`, `kEnvelopeHeaderBytesV1 = 124`, `kMaxEnvelopeBytes = 65740`, TTL `kCallWakeTtl = 60 s` (llamada) y `kTtlDefaultSeconds = 86400`.
- **El `Envelope` es agnóstico al transporte** y ya está cifrado/firmado: sirve tal cual para Nearby. **No hay que tocar el formato.**

### 3.4 Cripto e identidad

- Puerto único: [crypto_provider.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/domain/contracts/crypto_provider.dart) (Ed25519, X25519, XChaCha20-Poly1305, `crypto_kdf` BLAKE2b, Argon2id). Implementación [libsodium_crypto_provider.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/infra/crypto/libsodium_crypto_provider.dart).
- Identidad determinista desde RootSeed ([identity_factory.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/domain/identity/identity_factory.dart)), ID público `qbl1:…` con checksum ([public_identity_id.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/domain/identity/public_identity_id.dart)), fingerprint de 160 bits, y `IdentityCard` autofirmada ([identity_card_codec.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/domain/identity/identity_card_codec.dart)). **Es una identidad de nodo perfectamente válida sin autoridad central** → base para autenticar peers en mesh.
- Sellado/apertura: [envelope_service.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/infra/codec/envelope_service.dart). Patrón reutilizable para saltos intermedios: selección por `recipientHint` (sin trial-decrypt), verificación de **firma antes de descifrar**, *binding* del remitente por hint (nunca por la clave del propio sobre), e invariante I3 (`payload.envelopeId == envelope.id`).
- **Aviso real:** Envelope v1 **no tiene forward secrecy** (declarado en el propio código). Un mesh con intermediarios agrava este punto → refuerza la necesidad del ratchet v2 previsto.

### 3.5 Contactos y autorización

- Alta/verificación: [contact_registrar.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/domain/contact/contact_registrar.dart); política anti-spam [contact_request_policy.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/domain/contact/contact_request_policy.dart).
- Modelo: [contact.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/domain/models/contact.dart) — `ContactStatus {pending, accepted, blocked, changed, requested}`. `changed` es **estado de seguridad**: si cambian las claves se exige reverificación (no actualización silenciosa).
- **La confianza es binaria por contacto** (binding de claves verificado fuera de banda por fingerprint). **NO existe** hoy ningún atributo de rol/capacidad tipo `relayAllowed`, ni cuotas, ni reputación. La spec §6 pide exactamente eso (`peerId, identityPublicKey, permissions, createdAt, lastSeen, relayAllowed`) → **hay que añadirlo**.

### 3.6 Almacenamiento

- `LocalStore` (contrato) → `SqliteLocalStore` con **SQLCipher** ([local_store.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/infra/storage/local_store.dart)); clave `crypto_kdf(DMK, "qbl-lcl1", 3)`.
- Esquema Drift ([qbola_database.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/infra/storage/qbola_database.dart)): `Conversations`, `Messages`, `Outbox`, `DeliveryReceipts`, `ReadReceipts`, **`RoutingCache`** (peerId, nextHop, transport, lastSeen, ttlMs, pathQuality, confidence), `TrustEvents`, `QuarantineEnvelopes`. Versionado en [local_wire.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/infra/storage/local_wire.dart) (`TransportKind` wire 1..5: loopback, localNet, ble, internet, relay).
- **Los envelopes NO se persisten** (se re-sellan desde el `Message`); el único lugar que custodia bytes crudos de sobre es `quarantine_envelopes.payload`.
- Vaults: `identity.vault`/`contacts.vault` ([vault_container.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/infra/storage/vault_container.dart)), blobs/attachments AEAD ([local_blob_store.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/infra/storage/local_blob_store.dart), [attachment_cache.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/infra/storage/attachment_cache.dart)).

### 3.7 Deduplicación, replay y cuarentena

- `envelopeId` es **determinista**: `BLAKE2b("qbl1-envid" || recipientHint || messageId)`. Re-sellar el mismo mensaje da el mismo id → reintentos idempotentes.
- Dedup real en el receptor: `messageId` con PK en SQLite + `_messages.exists()` transaccional en [local_messaging_service.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/infra/messaging/local_messaging_service.dart).
- [EnvelopeQuarantine](file:///c:/Users/yerse/Desktop/Qbola/lib/domain/services/envelope_quarantine.dart): política **no destructiva** (si no hay cupo el sobre *no* se acusa y permanece en el relay) + [envelope_ack_policy.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/core/errors/envelope_ack_policy.dart) (`ack` / `quarantine` / `hold`, lista blanca explícita). **Es el mejor precedente para custodia store-and-forward por salto.**
- **Hueco para mesh:** no hay *seen-set* durable de `envelopeId` en el cliente (el `_emitted` de `SupabaseRelayClient` es en memoria) → un sobre reenviado por varios nodos podría reprocesarse en cada salto. Hay que persistirlo con TTL (`kMaxDedupRetention = 7 días`).

### 3.8 Conectividad, presencia, push y llamadas

- **Dos sistemas de "red" separados y desconectados:** [PlatformConnectivityMonitor](file:///c:/Users/yerse/Desktop/Qbola/lib/infra/network/connectivity_monitor.dart) (enlace Wi-Fi/móvil vía `connectivity_plus`, usado por política de datos) y [NetworkMonitor](file:///c:/Users/yerse/Desktop/Qbola/lib/app/network_monitor.dart) (latencia al relay, usado por UI y por `OutboxDrainer.isOnline`). **Ninguno detecta "peer cercano".**
- Presencia: [SupabasePresenceService](file:///c:/Users/yerse/Desktop/Qbola/lib/infra/presence/supabase_presence_service.dart) — 100% dependiente del relay.
- Push: FCM ciego ([push_notifications.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/app/push_notifications.dart), Edge Function [relay-push](file:///c:/Users/yerse/Desktop/Qbola/supabase/functions/relay-push/index.ts)) — `kind='call'` va *data-only* para despertar el isolate de background.
- Llamadas: señalización por **Realtime Broadcast** `qbola-call-<convId>` ([call_signaling.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/infra/call/call_signaling.dart)); sellado/AAD/replay-guard en [call_signal_sealer.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/infra/call/call_signal_sealer.dart) son **Dart puro y reutilizables**, pero el canal es exclusivamente Supabase.

### 3.9 Platform bridge y código nativo

- Dos canales MethodChannel: `com.qbola/platform` (Keystore/Keychain + acceso a archivos) y `com.qbola/call` (foreground de llamada). Android: [PlatformBridgeHandler.kt](file:///c:/Users/yerse/Desktop/Qbola/android/app/src/main/kotlin/com/qbola/qbola/PlatformBridgeHandler.kt), [MainActivity.kt](file:///c:/Users/yerse/Desktop/Qbola/android/app/src/main/kotlin/com/qbola/qbola/MainActivity.kt), [call/](file:///c:/Users/yerse/Desktop/Qbola/android/app/src/main/kotlin/com/qbola/qbola/call). iOS: [AppDelegate.swift](file:///c:/Users/yerse/Desktop/Qbola/ios/Runner/AppDelegate.swift) (Keychain; **sin canal de llamada**).
- El docstring de [platform_bridge.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/domain/contracts/platform_bridge.dart) **ya anticipa** que BLE/Wi-Fi Direct/background se expondrán por aquí. El patrón para añadir un canal nuevo está probado (registrar handler en `configureFlutterEngine` / `didInitializeImplicitFlutterEngine`).

### 3.10 Manifests y permisos actuales

**Android** ([AndroidManifest.xml](file:///c:/Users/yerse/Desktop/Qbola/android/app/src/main/AndroidManifest.xml)): `CAMERA`, `READ_MEDIA_*`, `USE_BIOMETRIC`, `RECORD_AUDIO`, `INTERNET`, `WAKE_LOCK`, `FOREGROUND_SERVICE`, `FOREGROUND_SERVICE_MICROPHONE`, `POST_NOTIFICATIONS`, `USE_FULL_SCREEN_INTENT`, `MANAGE_EXTERNAL_STORAGE`, `REQUEST_INSTALL_PACKAGES`. Único servicio foreground: `CallService` (tipo `microphone`).

**No declarado (bloqueante para Nearby):** `BLUETOOTH_SCAN/CONNECT/ADVERTISE`, `ACCESS_FINE_LOCATION`, `ACCESS_BACKGROUND_LOCATION`, `NEARBY_WIFI_DEVICES`, `ACCESS_WIFI_STATE`/`CHANGE_WIFI_STATE`, `ACCESS_NETWORK_STATE`, `FOREGROUND_SERVICE_CONNECTED_DEVICE`, `FOREGROUND_SERVICE_DATA_SYNC`, `RECEIVE_BOOT_COMPLETED`, `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`.

**iOS** ([Info.plist](file:///c:/Users/yerse/Desktop/Qbola/ios/Runner/Info.plist)): solo `NSCamera`, `NSPhotoLibrary*`, `NSFaceID`, `NSMicrophone`. **No hay** `UIBackgroundModes`, `NSBluetoothAlwaysUsageDescription`, `NSLocalNetworkUsageDescription`, `NSBonjourServices`, ni `.entitlements`.

---

## 4. Puntos de integración

Ordenados por dependencia. Todos son aditivos; ninguno requiere tocar el envelope ni el cifrado.

1. **`TransportKind`** ([enums.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/domain/models/enums.dart)): ya tiene `ble` y `localNet`; falta un valor para Wi-Fi Aware/Direct (`nearby`/`wifiDirect`) y verificarlo en el wire de [local_wire.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/infra/storage/local_wire.dart).
2. **Nueva implementación de `Transport`** `NearbyTransport` ([contrato](file:///c:/Users/yerse/Desktop/Qbola/lib/domain/contracts/transport.dart)), imitando [RelayTransport](file:///c:/Users/yerse/Desktop/Qbola/lib/infra/transport/relay_transport.dart): `kind`, `capabilities` (`requiresInternet:false`, `supportsDiscovery:true`), `incoming`, `links`, `send(envelope, peer)`.
3. **`DiscoveryService` real** (hoy [NoopDiscoveryService](file:///c:/Users/yerse/Desktop/Qbola/lib/infra/transport/noop_discovery_service.dart)); `DiscoveredPeer` ya existe.
4. **`TransportManager`** (contrato ya definido, sin implementación): agregar `incoming` de varios transportes y resolver `dispatch(envelope, recipient: IdentityId)`. **Hoy `RelayMessaging` toma un solo `Transport`** → hay que inyectar el manager aquí.
5. **Resolutor `IdentityId`/`recipientHint` → `PeerRef`**: hoy no existe mapeo persistente identidad↔dirección física. `RoutingCache` ya tiene `nextHop`.
6. **`RoutingEngine`** ([contrato](file:///c:/Users/yerse/Desktop/Qbola/lib/domain/routing/routing_engine.dart)): implementar `route()`/`observeLink()`, decremento de `hopLimit` y `HopLimitExceeded`.
7. **Cableado en [app_services.dart](file:///c:/Users/yerse/Desktop/Qbola/lib/app/app_services.dart)**: `_buildRelay` es el único lugar donde se decide el transporte; `OutboxDrainer.send` ya es un callback, así que no cambia.
8. **`isOnline` del `OutboxDrainer`**: hoy sale del `NetworkMonitor` (latencia al relay). Debe pasar a considerar enlaces locales; si no, sin relay **no se drena nada** aunque haya peers cerca.
9. **Canal nativo nuevo** (`com.qbola/nearby`) para BLE/Wi-Fi Aware/Direct y el servicio foreground `connectedDevice`.
10. **`ConnectivityKind.wifiDirect`** existe en el enum pero ninguna implementación lo produce → el monitor debe mapear detección de LAN/Direct.
11. **Persistencia nueva**: seen-set de `envelopeId`, custodia store-and-forward por salto, tabla/campos de autorización de relay (roles/cuotas).
12. **`onTraffic`/telemetría**: `RelayMessaging._recordTraffic` → cualquier transporte nuevo debe reportar por el mismo canal.

---

## 5. Qué puede reutilizarse (sin cambios de formato)

1. **Todo el stack criptográfico e identidad** (§3.4). Puerta limpia y testeable.
2. **El `Envelope` y su codec** — ya opacos, con `ttl`/`hopLimit`. **Cambiar de transporte no cambia el mensaje** (apartado 26 de la spec, cumplido por diseño).
3. **`LocalMessagingService.handleIncoming`** — es agnóstico al transporte de llegada: si llega el mismo `Envelope v1` por BLE se reutilizan apertura E2E, dedup, ACK y outbox.
4. **`OutboxDrainer`** — store-and-forward con backoff exponencial y jitter ya implementado; `envelopeId` determinista = idempotencia.
5. **`EnvelopeQuarantine` + `envelope_ack_policy`** — patrón de custodia no destructiva, ideal como "custodia por salto".
6. **Vocabulario de mesh ya existente como contrato**: `Transport`, `TransportCapabilities`, `PeerRef`, `DiscoveredPeer`, `TransportLink`, `RoutingEntry`/`RouteDecision` (incluye `RouteViaRelay`), `SendResult`, `RoutingCache`.
7. **Contactos verificados** como fuente de autorización (falta solo el rol de relay).
8. **Patrón de attachments** ("descriptor diminuto dentro del sobre + payload direccionable") reutilizable cambiando solo la implementación de `FileTransfer`.
9. **`CallSignalSealer` + `CallReplayGuard`** (Dart puro) para señalización sobre cualquier canal.
10. **Seguridad en reposo** (VaultContainer, SQLCipher, subclaves por dominio) — independiente del transporte.

---

## 6. Qué debe abstraerse o construirse

1. **`RelayClient` está atado a buzón central** (`deposit/fetch/ack` asumen Supabase/RLS/push). Para mesh hay que reencuadrar esas operaciones como **"enviar a un vecino + custodia local + ACK por salto"**.
2. **Implementar `TransportManager`** (contrato sin clase concreta).
3. **Resolutor identidad↔dirección de transporte** (no existe; `PeerRef.identityId` es opcional).
4. **Implementar `RoutingEngine`** (multi-hop limitado, decremento de hop, anti-loop).
5. **`DiscoveryService` real** (BLE/LAN/Direct) con expiración de peers.
6. **Seen-set durable de `envelopeId`** con TTL para multi-hop.
7. **Modelo de autorización de relay** (roles/cuotas/reputación) — persistir en `contacts.vault` (nueva versión de registro) o tabla Drift.
8. **`DataPolicyEngine` solo es contrato** — hay que implementarlo (cuota diaria, batería, metered, horario) para el relay.
9. **`FileTransfer` P2P** (hoy `SupabaseFileStore` usa bucket + URLs firmadas).
10. **Nuevo canal nativo** y servicio foreground `connectedDevice` (Android) / background modes (iOS).
11. **Revisar fuga de metadatos**: `senderHint`/`recipientHint` en claro es una fuga conocida y marcada PROVISIONAL; en multi-hop hay que revisarla **antes de congelar**.
12. **Forward secrecy ausente**: decidir si el mesh exige el ratchet v2 previsto antes de exponer intermediarios.

---

## 7. Comparativa con proyectos de referencia

> Advertencia de licencias: **no copiar código ni arquitectura sin verificar licencia y compatibilidad** (apartado 24 de la spec). Resumen orientativo:

| Proyecto | Tecnología de transporte | Multi-hop | Plataformas | Licencia / modelo | Lección aplicable a QBola |
|---|---|---|---|---|---|
| **Briar** ([how-it-works](https://briarproject.org/how-it-works/)) | Bluetooth (BR/EDR y BLE) + Wi-Fi local + Tor + tarjetas de memoria + **Briar Mailbox** | Sí (sync directo dispositivo-a-dispositivo) | Android (principal); Briar Mailbox aparte | Código abierto (GPLv3) | Es el modelo conceptual más cercano: **sincronización directa por proximidad + relay cuando hay Internet**. Enseña que el transporte Internet (Tor) y el de proximidad **conviven como caminos alternativos**, no como un reemplazo. |
| **Bridgefy** ([bridgefy.me](https://bridgefy.me/), [docs](https://docs.bridgefy.me/sdk/ios/usage)) | **BLE mesh** (SDK cerrado) | Sí, por propagación configurable ("PropagationProfile") | Android + iOS | **SDK comercial** (licencia de pago) | Valida que un **mesh BLE multi-hop en móvil es producto viable**, pero su API es de alto nivel y cerrada: no sirve para nuestro caso E2E ciego, solo como referencia de comportamiento y de perfiles de propagación. |
| **Knit** ([getknit.app](https://getknit.app/), [repo](https://github.com/getknit/knit)) | **Wi-Fi Aware + BLE**, sin servidores ni cuentas; relay entre teléfonos vecinos | Sí | Android (composable) | **GPLv3** (código abierto) | Es la referencia **más directamente aplicable en 2026**: demuestra que Wi-Fi Aware (Android 8+, ahora iOS 26+) + BLE cubren descubrimiento + relay sin infraestructura, y que un app móvil puede hacerlo. Estudiar su enfoque de descubrimiento y de relay es lo más rentable. |
| **Meshtastic** ([overview](https://meshtastic.org/docs/overview/)) | **LoRa** (radio de largo alcance) + enlace BLE/Wi-Fi del teléfono al nodo | Sí (rebroadcast, TTL, dedup, retransmisión hasta 3 veces) | Firmware + app companion | Open source; hardware dedicado | Modelo para la **fase provincial (apartado 20)**: nodos de radio fijos + teléfono como UI/uno de los nodos. Su regla "si ya oí este paquete, lo ignoro" + reintentos acotados es exactamente el patrón de dedup/TTL que necesitaremos. No es un transporte de teléfono-a-teléfono por sí mismo. |

**Conclusión de la comparativa:** el diseño de QBola (envelope E2E + transporte abstraído + store-and-forward) coincide con el consenso de la industria. Las capacidades reales de 2026 permiten **Wi-Fi Aware como transporte primario P2P multiplataforma** (con la novedad de iOS 26), **BLE como descubrimiento/handshake/fallback**, y **LoRa/nodos fijos solo en la fase provincial**.

---

## 8. Limitaciones de plataforma

### 8.1 Android

- **Wi-Fi Aware** (API 26+, data path API 29+, pairing API 34+): descubrimiento y conexión P2P **sin Internet**, alto throughput. Requiere `NEARBY_WIFI_DEVICES` (API 33+) o `ACCESS_FINE_LOCATION` en versiones antiguas. ([Wi-Fi Aware](https://androidsource-dot-devsite-v2-prod.appspot.com/docs/core/connect/wifi-aware))
- **Wi-Fi Direct** (P2P): descubrimiento + conexión sin red, con **aleatorización de MAC/interface** obligatoria. Android↔Android 🟢; Android↔iOS 🟠. ([Wi-Fi Direct](https://androidsource-dot-devsite-v2-prod.appspot.com/docs/core/connect/wifi-direct))
- **BLE**: descubrimiento y mensajes pequeños; `BLUETOOTH_SCAN/CONNECT/ADVERTISE`, y `ACCESS_FINE_LOCATION` en muchos casos. Throughput real bajo (~2 Mbps teóricos, mucho menor en la práctica) y **consumo de batería alto** durante operación activa.
- **Background**: fuertes restricciones; los fabricantes añaden más. Para sostener un transporte hace falta un **servicio en primer plano** (`connectedDevice` y/o `dataSync`) con notificación visible.
- **`ACCESS_FINE_LOCATION`**: en Android 12+ el escaneo BLE puede evitarse con `BLUETOOTH_SCAN neverForLocation`, pero Wi-Fi Direct/Aware siguen condicionados.

### 8.2 iOS

- **Wi-Fi Aware**: **nuevo en iOS 26** (anunciado en WWDC 2025). Apple lo implementa como interfaz concurrente (no se pierde el Wi-Fi) y con **cifrado de data path obligatorio**; soportado desde iPhone 12. Es un cambio de juego: **habilita P2P real multiplataforma**, incluido iPhone↔Android. ([Espressif](https://developer.espressif.com/blog/2026/08/wifi-aware-esp-to-iphone/), [react-native-wifi-aware](https://www.npmjs.com/package/react-native-wifi-aware))
- **AWDL / MultipeerConnectivity**: alternativa iOS-only (no cruza a Android).
- **BLE en background**: solo con `UIBackgroundModes` (`bluetooth-central`/`bluetooth-peripheral`) y sujeto a las reglas de Apple; **iOS suspende la app** fuera de esos modos.
- **Red local**: para descubrimiento LAN/Bonjour hacen falta `NSLocalNetworkUsageDescription` + `NSBonjourServices`, y existe un **prompt de permiso de red local**; hoy no están declarados → el descubrimiento LAN fallaría silenciosamente.
- **Sin `.entitlements`** en el repo: cualquier capacidad (background, Wi-Fi Aware, push APNs) requiere crear ese archivo y firmar con el entitlement correcto.
- Cross-platform: AWDL (iOS) **no es compatible** con Wi-Fi Direct (Android); **Wi-Fi Aware sí es el estándar puente**. ([Ditto FAQ](https://docs.ditto.live/home/faq))

### 8.3 Permisos/entitlements a añadir (checklist)

**Android:** `BLUETOOTH_SCAN` (con `neverForLocation` si aplica), `BLUETOOTH_CONNECT`, `BLUETOOTH_ADVERTISE`, legado `BLUETOOTH`/`BLUETOOTH_ADMIN` (≤ API 30); `ACCESS_FINE_LOCATION` (y `ACCESS_BACKGROUND_LOCATION` si se escanea en background); `NEARBY_WIFI_DEVICES`; `ACCESS_WIFI_STATE`/`CHANGE_WIFI_STATE`; `ACCESS_NETWORK_STATE`/`CHANGE_NETWORK_STATE`; `FOREGROUND_SERVICE_CONNECTED_DEVICE` (+ `FOREGROUND_SERVICE_DATA_SYNC`); `RECEIVE_BOOT_COMPLETED`; `REQUEST_IGNORE_BATTERY_OPTIMIZATIONS`; un `<service>` nuevo `foregroundServiceType="connectedDevice"`.

**iOS:** `UIBackgroundModes` (`bluetooth-central`, `bluetooth-peripheral`, y `fetch`/`processing` según caso); `NSBluetoothAlwaysUsageDescription`, `NSBluetoothPeripheralUsageDescription`; `NSLocalNetworkUsageDescription` + `NSBonjourServices`; `.entitlements`; capacidades Wi-Fi Aware (iOS 26+) y APNs/push si se quiere paridad con Android.

### 8.4 Background execution

Hoy: **Android** solo `CallService` (`microphone`); **iOS** ningún background mode. En `paused` se detienen presencia y `NetworkMonitor`; el único despertar de app cerrada es **FCM**. Conclusión (ya asumida en [matiz de viabilidad tecnica.txt](file:///c:/Users/yerse/Desktop/Qbola/docs/matiz%20de%20viabilidad%20tecnica.txt) §20 y en la spec §5): **no es viable una mesh permanente 24/7 con la app cerrada**. Modelo realista = **relay oportunista mientras el SO lo permita**, con servicio foreground cuando la app está activa y con la pantalla encendida.

### 8.5 Consumo de batería

BLE activo y Wi-Fi Aware son **costosos**. Medidas obligatorias: ciclos de descubrimiento con *duty cycle* bajo, agrupar anuncios, suspender radios cuando no hay nada que entregar, respetar `battery > X%`, no escanear en background sin necesidad, y que el `DataPolicyEngine` considere la batería como variable de decisión (la spec §8 ya lo pide).

### 8.6 Matriz de transports por plataforma

| Transporte | Android | iOS | Cross-platform | Sin Internet | Uso previsto en QBola |
|---|---|---|---|---|---|
| Wi-Fi Aware | 🟢 (API 26+) | 🟢 (iOS 26+, iPhone 12+) | 🟢 (estándar puente) | 🟢 | **Primario P2P** (mensajes, fotos, archivos) |
| Wi-Fi Direct | 🟢 | 🔴 (no existe) | 🟠 (And↔iOS) | 🟢 | Fallback Android |
| BLE | 🟢 | 🟢 | 🟢 | 🟢 | Descubrimiento, handshake, mensajes pequeños, fallback |
| LAN / hotspot (TCP) | 🟢 | 🟢 | 🟢 | 🟢 | Relay local, red comunitaria (apartado 19) |
| Internet (relay Supabase) | 🟢 | 🟢 | 🟢 | 🔴 | Camino actual + gateway híbrido |
| LoRa (Meshtastic) | vía nodo externo | vía nodo externo | 🟢 | 🟢 | Fase provincial (hardware dedicado) |

---

## 9. Seguridad y privacidad

### 9.1 Modelo de amenazas y ataques posibles (apartado 17)

| Ataque | Vector | Mitigación propuesta |
|---|---|---|
| Suplantación de peer | Nombre/dispositivo falsificado | **Autenticación por identidad criptográfica** (fingerprint/`IdentityCard`), nunca por nombre/BT name/IP/MAC (spec §6) |
| Relay no autorizado | Cualquier vecino usando mi Internet | Autorización explícita + lista blanca de peers (§6 de la spec), **denegado por defecto** |
| Replay | Reenvío de un sobre capturado | `envelopeId` determinista + seen-set durable + dedup por `messageId` + `ClockSkewExceeded` |
| Flooding / spam | Ráfaga de sobres | Rate limiting por emisor, cuotas de custodia (patrón `EnvelopeQuarantine`: 64 ítems/4 MiB/16 por hora), backpressure |
| Bucle de enrutamiento | Reenvío infinito | `hopLimit` decrementado + TTL + anti-loop (cache de rutas) — **hoy no implementado** |
| Envelopes malformados | Fuzzing / DoS de parseo | Codec con validación de rangos y reservados (ya existe), límites de tamaño, cuarentena |
| Amplificación de tráfico | Peer malicioso usa mi relay para amplificar | Límites de datos diarios, tamaño, horario, batería (spec §8) |
| Proxy general de Internet | Uso del relay como VPN | **El relay solo transporta envelopes del protocolo QBola** (spec §9); sin sockets arbitrarios |
| Análisis de metadatos | `recipientHint`/`senderHint` en claro | Revisar/rotar hints antes de multi-hop; minimizar cabeceras |
| Compromiso de nodo intermedio | Nodo intermedio curioso | E2E + relay **nunca descifra**; el intermedio solo ve ciphertext y hints |

### 9.2 Privacidad

- El relay/intermedio **no debe conocer**: contenido, SDP, ICE, alias, texto, archivos, claves privadas (spec §16). Esto ya se cumple en el diseño actual del relay ciego.
- Persisten **fugas de metadata** (`hints` en claro; tamaño del sobre) → riesgo a documentar y mitigar antes de congelar el multi-hop.

### 9.3 Impacto sobre la arquitectura E2E (apartado 18)

**El rediseño NO debe tocar el cifrado E2E.** El `Envelope` es opaco y el transporte solo lo mueve. Beneficios confirmados:
- Un nodo intermedio puede **custodiar y reenviar** ciphertext sin claves.
- El *binding* del remitente por hint (nunca por la clave del sobre) permite que un intermediario reenvíe sin poder forjar.
- La verificación de firma **antes** de descifrar y la invariante I3 se mantienen en cada salto.

**Dos tensiones reales:** (a) ausencia de forward secrecy en v1; (b) hints en claro. Ambas deben decidirse **antes** de exponer intermediarios.

---

## 10. Routing, dedup, almacenamiento y TTL (diseño propuesto)

- **Routing:** empezar por **1 salto** (A→B directo, A→relay→Internet). Multi-hop con **límite dinámico** (`multi-hop limitado`, no infinito). `RoutingCache` ya tiene el esquema. Anti-loop por `hopLimit` + cache de ruta + `routeId`.
- **Deduplicación:** dos niveles ya existentes (`envelopeId` en red, `messageId` en receptor) **+** nuevo seen-set durable de `envelopeId` con TTL de 7 días para multi-hop.
- **Almacenamiento (custodia):** patrón `EnvelopeQuarantine` no destructivo, con cuotas por emisor y TTL. **Nunca ack antes de tener custodia confirmada** ("traslado de custodia, no destrucción").
- **TTL:** usar el TTL del envelope existente. `kind='call'` = TTL corto (~45-60 s, hoy `kCallWakeTtl = 60 s`); mensajes normales = TTL de política actual. El nodo **rechaza sobres expirados** (ya lo hace el relay; hay que replicarlo en el camino Nearby).

---

## 11. Matriz de decisiones

| # | Decisión | Clasificación | Justificación |
|---|---|---|---|
| N1 | El `Envelope v1` sigue siendo la unidad de transporte; **no se crea un segundo sistema de mensajes** | **DEFINITIVA** | Spec §3; el envelope ya es opaco y agnóstico |
| N2 | No tocar el cifrado E2E ni el codec para el transporte | **DEFINITIVA** | Spec §16/§26; cambio de transporte ≠ cambio de mensaje |
| N3 | Wi-Fi Aware como transporte P2P primario (Android API 26+ / iOS 26+) | **REQUIERE PoC** | Coincide con Knit; iOS 26 es reciente y su data path está cifrado por el SO |
| N4 | BLE como descubrimiento/handshake/fallback (no primario de datos) | **DEFINITIVA (estrategia)** | Bajo throughput y alto consumo; recomendado por Briar/Bridgefy como control |
| N5 | LAN/hotspot (TCP) como transporte local secundario | **DEFINITIVA** | 🟢 cross-platform, sin Internet, fiable |
| N6 | Relay = store-and-forward **ciego**, autorizado, con cuotas | **DEFINITIVA** | Spec §9/§15; relay nunca descifra |
| N7 | Relay **oportunista**, nunca mesh 24/7 en background | **DEFINITIVA** | Matriz §20 y spec §5; límites reales de SO |
| N8 | Denegar relay por defecto; autorización explícita por peer | **DEFINITIVA** | Spec §6/§7; evita abuso |
| N9 | `TransportManager` como punto único de decisión de camino | **DEFINITIVA (diseño)**; impl. nueva | Contrato ya existe; hoy `RelayMessaging` usa un solo `Transport` |
| N10 | Multi-hop limitado con `hopLimit` + TTL + dedup, no routing dinámico completo | **PROVISIONAL → REQUIERE PoC** | Spec §12/§13; el modelo tiene `hopLimit` pero falta lógica |
| N11 | DHT/Kademlia móvil para routing | **🔴 No prioritario** | Matriz §8; no empezar por aquí |
| N12 | Llamadas sobre mesh | **🔴 Fuera de alcance** | Spec §18 |
| N13 | Red provincial sobre teléfonos | **🔴 No viable**; requiere hardware/nodos fijos | Spec §20; matriz §27 |
| N14 | Implementar `DataPolicyEngine` antes de habilitar cualquier relay | **DEFINITIVA** | Prioridad "ahorro de datos"; spec §10 |
| N15 | Descubrimiento inicial por QR/código/contacto (sin descubrimiento global) | **DEFINITIVA** | Matriz §7 |

---

## 12. Fases propuestas (recalibradas) y PoCs

Se mantiene la numeración C9.x de la spec, con ajustes de orden sugeridos:

| Fase | Contenido | Dependencia crítica |
|---|---|---|
| **C9.0** | **Esta investigación + matriz de decisiones** | — |
| **C9.1** | **Transport abstraction**: implementar `TransportManager` y cablear `RelayMessaging` para aceptar varios transportes (sin cambiar comportamiento) | Mantener tests verdes |
| **C9.2** | **Nearby discovery**: `DiscoveryService` real (Wi-Fi Aware + BLE) + mapeo `ConnectivityKind` | PoC de radios |
| **C9.3** | **Secure pairing/autorización**: reusar identidad + modelo de roles (`relayAllowed`, permisos) | Extender `contacts.vault` |
| **C9.4** | **Local messaging**: `NearbyTransport` entregando el mismo envelope E2E | Reusar `handleIncoming` |
| **C9.5** | **Nearby outbox / store-and-forward**: `isOnline` multi-transporte; custodia por salto | `DataPolicyEngine` |
| **C9.6** | **Internet gateway**: un peer autorizado con Internet reenvía al relay | PoC de background |
| **C9.7** | **Relay permissions** (UI Ajustes → Relay cercano, spec §7) | C9.3 |
| **C9.8** | **Data limits** (spec §8) | `DataPolicyEngine` |
| **C9.9** | **Multi-hop** A→B→C | C9.5 |
| **C9.10** | **Mesh reliability**: TTL/hop/anti-loop/seen-set durable | C9.9 |
| **C9.11** | **Attachments P2P** (mismo descriptor, distinto `FileTransfer`) | C9.4 |
| **C9.12** | **Calls** (estudio de señalización sobre Nearby + WebRTC) | C9.4 |
| **C9.13** | **iOS**: paridad de transporte (Wi-Fi Aware 26+, background modes, entitlements) | C9.2 |
| **C9.14** | **Infraestructura externa**: nodos Wi-Fi/LoRa (Meshtastic-like) | Fase tardía |

**PoCs críticos previos a C9.1 (alineados con la matriz existente):**

1. **PoC A — P2P directo (Wi-Fi Aware):** Android A ↔ Android B **y** Android ↔ iPhone (iOS 26) sin Internet: descubrimiento + establecimiento + transporte de un `Envelope v1`.
2. **PoC B — Relay ciego:** A → B → C, B no puede leer el mensaje, con ACK por salto y custodia no destructiva.
3. **PoC C — Background:** entrega con pantalla apagada / app en background, repetido en Android moderno, Android antiguo e iPhone.
4. **PoC D — Local offline:** A ↔ B sin Internet por Wi-Fi Aware + BLE (fallback).
5. **PoC E — Multi-hop + TTL/dedup:** A→B→C→D con pérdida y recuperación de enlace.

**Criterio:** si el PoC C falla, se rediseña el relay como **oportunista** (ya es la decisión N7), no como permanente.

---

## 13. Riesgos y mitigaciones

| Riesgo | Impacto | Mitigación |
|---|---|---|
| Background en iOS/Android impide mesh continua | Alto | Relay oportunista (N7); servicio foreground en Android; tests por plataforma |
| Wi-Fi Aware en iOS 26 con data path cifrado por el SO → incompatibilidad de framing | Medio | PoC A temprano; abstraer `NearbyTransport` |
| Consumo de batería insostenible | Alto | Duty cycle, suspensión de radios, política de batería |
| Fragmentación de dispositivos (gama baja sin Wi-Fi Aware) | Medio | Modelo "core + capacidades mejora" (matriz §18): BLE/LAN como base |
| Complejidad de multi-hop (loops, duplicados) | Alto | Empezar por 1 salto; TTL/hop/dedup antes de routing dinámico |
| Fuga de metadatos en multi-hop | Medio | Revisar hints/rotación antes de congelar (N10) |
| Sin forward secrecy | Medio | Evaluar ratchet v2 antes de exponer intermediarios |
| Abuso del relay (datos/batería ajenos) | Alto | Denegar por defecto, cuotas, `DataPolicyEngine` antes de C9.6 |
| Romper mensajería actual | Crítico | C9.1 sin cambio de comportamiento; **todos los tests existentes deben seguir verdes** |
| Duplicar esfuerzos ya resueltos | Bajo | Reutilizar contratos existentes (§5) |

---

## 14. Criterios de aceptación de la fase de investigación

- [x] Arquitectura actual mapeada con referencias a archivos.
- [x] Puntos de integración identificados.
- [x] Código reutilizable vs. a abstraer separado.
- [x] Riesgos, limitaciones Android/iOS, permisos y background documentados.
- [x] Seguridad, privacidad, routing, dedup, almacenamiento, TTL y ataques analizados.
- [x] Impacto sobre E2E evaluado (conclusión: no cambia el mensaje).
- [x] Comparativa Briar/Bridgefy/Knit/Meshtastic con licencias.
- [x] Matriz de decisiones con clasificación DEFINITIVA/PROVISIONAL/REQUIERE PoC.
- [x] Fases y PoCs propuestos.
- [ ] Aprobación humana de la matriz (§11) y autorización explícita para C9.1.

---

## 15. Conclusiones y siguiente paso

1. **QBola está mejor preparada de lo que parece**: los contratos de transporte, routing, discovery y peers ya existen; el `Envelope` ya es la unidad agnóstica; el outbox ya es store-and-forward.
2. **El trabajo real es de implementación y cableado, más transporte nativo por plataforma**, no de rediseño del protocolo.
3. **La novedad 2026 de iOS 26 (Wi-Fi Aware) cambia la viabilidad**: por primera vez hay un estándar P2P que cruza iPhone↔Android sin Infraestructura → convierte el PoC A en la validación más importante.
4. **El mayor riesgo sigue siendo el background** (no la cripto ni el formato): refuerza la decisión de relay **oportunista**.
5. **Nada de esto autoriza a programar todavía** (apartado 28 de la spec). El siguiente paso es la **aprobación de la matriz §11** y, después, ejecutar los PoCs A–E antes de iniciar C9.1.

> Este documento cierra la investigación obligatoria del apartado 24 de [red de nodos.txt](file:///c:/Users/yerse/Desktop/Qbola/red%20de%20nodos.txt) y entrega la matriz de decisiones del apartado 28. No implementa código ni modifica funcionalidad existente.
