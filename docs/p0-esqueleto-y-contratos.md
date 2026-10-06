# P0 — Esqueleto y Contratos

> Estado: **P0 COMPLETADO** (pendiente de aprobación explícita antes de P1).
> Este documento describe exclusivamente el andamiaje arquitectónico de P0.
> No incluye ni describe funcionalidad de producto.

---

## 1. Objetivo

Construir el esqueleto arquitectónico de Qbola: una base **compilable, testeable
y limpia** sobre la que implementar P1 sin rehacerla. P0 demuestra:

1. El proyecto Flutter compila y arranca.
2. El dominio (`lib/core`, `lib/domain`) compila y se testea **sin Flutter**.
3. Las capas están separadas con una dirección de dependencias controlada.
4. Existen los modelos de dominio.
5. Existen los puertos/contratos.
6. La infraestructura puede implementar esos puertos posteriormente.
7. Existe un sistema de errores/resultados.
8. `Clock` está abstraído.
9. `RandomSource` está abstraído.
10. `LoopbackTransport` existe como base del E2E en CI.
11. `dart test` ejecuta el núcleo sin emulador.

---

## 2. Estructura

```text
qbola/
├── docs/
│   ├── especificacion maestra v1.0.txt
│   ├── matiz de viabilidad tecnica.txt
│   ├── fase-0-arquitectura.md
│   └── p0-esqueleto-y-contratos.md
├── lib/
│   ├── main.dart
│   ├── app/app.dart
│   ├── ui/home/home_screen.dart
│   ├── core/
│   │   ├── clock/clock.dart
│   │   ├── random/random_source.dart
│   │   ├── errors/{app_error,domain_errors}.dart
│   │   ├── result/result.dart
│   │   ├── codec/byte_utils.dart
│   │   └── logging/logger.dart
│   ├── domain/
│   │   ├── models/            (entidades y tipos de valor)
│   │   ├── contracts/         (puertos)
│   │   ├── services/          (esqueletos de casos de uso)
│   │   ├── policy/            (DataPolicyEngine)
│   │   └── routing/           (RoutingEngine)
│   └── infra/
│       ├── transport/{loopback_transport,noop_discovery_service}.dart
│       ├── platform/unsupported_platform_bridge.dart
│       ├── crypto/            (reservado — P1)
│       ├── storage/           (reservado — P2)
│       └── connectivity/      (reservado — P4)
├── test/
│   ├── core/                  (clock, random, result)
│   ├── domain/                (identifiers, value_types, models)
│   ├── infra/                 (loopback)
│   ├── architecture/          (pureza del dominio)
│   └── ui/                    (arranque)
├── integration_test/          (reservado)
├── android/
└── ios/
```

Las carpetas marcadas como *reservado* existen con su responsabilidad definida,
pero sin contenido en P0.

---

## 3. Reglas de dependencias

Dirección permitida:

```text
UI  →  Application/Domain  →  Contracts  ←  Infrastructure
                     ↓
                   Core
```

`lib/core` y `lib/domain` **no pueden** importar:

- `package:flutter/*`;
- `package:flutter_test/*`;
- plugins;
- `dart:io`;
- `dart:ffi`;
- `dart:isolate`;
- SQLite, sockets, APIs de Android/iOS.

Esto se verifica automáticamente en `test/architecture/domain_purity_test.dart`,
que recorre los archivos de `lib/core` y `lib/domain` y falla si encuentra una
importación prohibida. Si el análisis estático o este test detectan una
violación, debe corregirse antes de continuar.

---

## 4. Contratos creados

Puertos en `lib/domain/contracts` (+ `policy/`, `routing/`):

`CryptoProvider`, `KeyStore`, `IdentityRepository`, `ContactRepository`,
`ConversationRepository`, `MessageRepository`, `OutboxRepository`,
`RoutingRepository`, `ReceiptRepository`, `TrustEventRepository`, `LocalStore`,
`BlobStore`, `EnvelopeCodec`, `Transport`, `TransportManager`,
`DiscoveryService`, `ConnectivityMonitor`, `DataPolicyEngine`, `BackupService`,
`PlatformBridge`, `RoutingEngine`.

Esqueletos de servicios en `lib/domain/services`: `IdentityService`,
`ContactService`, `MessagingService`, `OutboxScheduler`, `TrustEvaluator`.

Todos contienen **solo contratos**: ninguna implementación real.

---

## 5. Modelos creados

- Identificadores tipados: `IdentityId`, `MessageId`, `EnvelopeId`,
  `ConversationId`, `ContactId`, `ReceiptId` (base `TypedId`). Distintos tipos
  nunca son iguales, aunque su valor coincida.
- Tipos de valor: `Alias`, `Fingerprint`, `IdentityVersion`,
  `PublicSigningKey`, `PublicExchangeKey`, `BlobRef`, `SealedPayload`,
  `EnvelopeHint`.
- Entidades: `Identity`, `IdentityCard`, `Contact`, `Conversation`, `Message`,
  `Envelope`, `OutboxEntry`, `RoutingEntry`, `RouteDecision`, `TrustEvent`,
  `DataPolicy`, `DeliveryReceipt`, `ReadReceipt`.
- Transporte (dominio): `PeerRef`, `DiscoveredPeer`, `TransportCapabilities`,
  `TransportLink`, `SendResult`.
- Conectividad/backup: `ConnectivityState`, `BackupScope`, `BackupBundle`,
  `BackupValidation`.
- Enumeraciones: `ContactStatus`, `ContactSource`, `MessageContentType`,
  `MessageState`, `OutboxState`, `TransportKind`, `ConnectivityKind`,
  `BatteryLevel`, `PolicyDecision`, `TrustEventType`.

Separación mantenida: **Identidad ≠ Contacto ≠ Mensaje ≠ Envelope ≠ Transporte
≠ Recibos**. Ningún detalle de transporte entra en `Message`.

---

## 6. Decisiones nuevas surgidas en P0

| # | Decisión | Motivo |
|---|---|---|
| P0-1 | Unificar `PublicIdentityId` (brief §5) en un único tipo `IdentityId` | Evitar dos tipos que significan lo mismo y fuentes de confusión |
| P0-2 | `AppError` es `abstract` (no `sealed`); `DomainError` sí es `sealed` | `sealed` impide extender fuera de la librería; el vocabulario se define en `domain_errors.dart` |
| P0-3 | El vocabulario de errores vive en `lib/core/errors` | Es compartido entre dominio e infraestructura; evita crear una carpeta extra no aprobada |
| P0-4 | Se añade la dependencia de desarrollo `test` | Permite `dart test` del núcleo sin Flutter, requisito de P0 |
| P0-5 | `LoopbackNetwork` con direccionamiento por `recipientHint` | Permite A → B en memoria sin sockets; base del E2E en CI |
| P0-6 | `lib/core/codec` contiene utilidades de bytes (`byte_utils`) | Da responsabilidad real a la carpeta sin implementar el formato de transporte |

---

## 7. Qué NO está implementado en P0

- Criptografía real (ni libsodium ni ninguna primitiva).
- Almacenamiento real (ni SQLCipher, ni Drift, ni SQLite).
- Transporte real: ni TCP, ni Wi-Fi, ni BLE, ni Internet, ni Relay.
- Descubrimiento real (solo `NoopDiscoveryService`).
- `PlatformBridge` real (stub que falla explícitamente).
- Serialización de envelopes (formato binario real).
- UI de producto: sin chat, onboarding, QR, contactos ni backup.
- Backend de ningún tipo. Sin claves reales. Sin lógica de mensajería.

---

## 8. Cómo ejecutar

```bash
flutter pub get
flutter analyze
dart test test/core test/domain test/infra test/architecture   # núcleo, sin emulador
flutter test test/ui                                           # test de arranque
```

---

## 9. Criterios de salida de P0

| Criterio | Estado |
|---|---|
| Flutter arranca | ✅ |
| Proyecto compila | ✅ |
| `flutter analyze` pasa sin issues | ✅ |
| Tests pasan | ✅ (54 núcleo + 1 UI) |
| El dominio no depende de Flutter | ✅ (verificado por test) |
| Todos los modelos principales existen | ✅ |
| Todos los puertos principales existen | ✅ |
| `Clock` abstraído | ✅ |
| `RandomSource` abstraído | ✅ |
| `Result`/Error existe | ✅ |
| `Transport` existe | ✅ |
| `LoopbackTransport` existe como infraestructura de test | ✅ |
| `DiscoveryService` desacoplado | ✅ |
| La UI no accede directamente a infraestructura | ✅ |
| Sin backend | ✅ |
| Sin criptografía real | ✅ |
| Sin SQLCipher | ✅ |
| Sin BLE | ✅ |
| Sin TCP real | ✅ |
| Sin almacenamiento real | ✅ |
| Sin claves reales | ✅ |
| Sin dependencias innecesarias | ✅ |
