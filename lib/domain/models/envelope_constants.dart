/// Constantes congeladas del `Provisional E2EE Envelope v1`.
///
/// Fuente de verdad: `docs/p1-1-envelope-v1.md` (Anexo A) y su Adenda P1.2
/// (Anexo G). Cualquier cambio aquí es un cambio de protocolo.
library;

import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/models/enums.dart';

// --- Versión y framing ---
const int kEnvelopeVersionV1 = 1;
const int kEnvelopeHeaderBytesV1 = 124;
const int kEnvelopeFlagsV1 = 0;

// --- Tamaños de campos ---
const int kEnvelopeIdBytes = 16;
const int kHintBytes = 16;
const int kEphemeralPublicKeyBytes = 32;

/// Clave pública X25519 (32 bytes).
const int kX25519PublicKeyBytes = 32;
const int kNonceBytes = 24;
const int kAeadKeyBytes = 32;
const int kAeadTagBytes = 16;
const int kEd25519PublicKeyBytes = 32;
const int kEd25519SignatureBytes = 64;
const int kMessageIdBytes = 16;
const int kConversationIdBytes = 16;
const int kSeqBytes = 8;

// --- Payload interno (MessagePayload v1) ---
const int kPayloadVersionV1 = 1;
const int kPayloadFixedBytesV1 = 126;

// --- Payload interno (MessagePayload v2) ---
//
// v2 añade, para soportar **solicitudes de mensaje** (recibir de un remitente
// que aún no es contacto), la clave de intercambio X25519 del remitente (para
// poder responderle) y su alias (nombre visible de la solicitud).
//
// Layout: version(1) contentType(1) flags(2) envelopeId(16) messageId(16)
//         conversationId(16) senderSigningKey(32) senderExchangeKey(32)
//         seq(8) createdAt(8) expiresAt(8) replyTo(16) aliasLength(1)
//         alias[aliasLength] bodyLength(2) body[bodyLength]
const int kPayloadVersionV2 = 2;
const int kPayloadFixedBytesV2 = 159;

/// Longitud máxima del alias transportado en el sobre (UTF-8, se trunca).
const int kMaxAliasBytes = 32;

/// Máximo cuerpo admitido en v2 (deja sitio para la parte fija y el alias).
const int kMaxPayloadBodyBytesV2 =
    kMaxPlaintextBytes - kPayloadFixedBytesV2 - kMaxAliasBytes;

// --- Límites ---
const int kMaxPlaintextBytes = 65536;
const int kMaxPayloadBodyBytes = kMaxPlaintextBytes - kPayloadFixedBytesV1;
const int kMaxEnvelopeBytes = 65740;
const int kMinEnvelopeBytes = 204;
const int kTtlDefaultSeconds = 86400;
const int kTtlMinSeconds = 60;
const int kTtlMaxSeconds = 604800;
const int kHopLimitDefault = 8;
const int kHopLimitMax = 8;
const int kMaxClockSkewSeconds = 300;
const Duration kMaxDedupRetention = Duration(days: 7);

// --- Separación de dominio del hash (BLAKE2b) ---
const String kHashDomainHint = 'qbl1-hint';
const String kHashDomainEnvelopeId = 'qbl1-envid';
const String kHashDomainConversationId = 'qbl1-convid';

// --- Contextos KDF (libsodium crypto_kdf, 8 bytes) ---
const String kKdfContextIdentity = 'qbl-idn1';
const String kKdfContextMessage = 'qbl-msg1';
const String kKdfContextBackup = 'qbl-bkp1';
const String kKdfContextBlob = 'qbl-blb1';
const String kKdfContextTest = 'qbl-tst1';

/// Contexto KDF de secretos locales (DMK → clave del vault). P1.4.
const String kKdfContextLocalStorage = 'qbl-lcl1';

/// `subKeyId` de la clave de cifrado del payload en `Envelope v1`.
const int kKdfMessagePayloadSubKeyId = 1;

/// Mapa congelado `MessageContentType` → uint8 (Anexo G.1).
///
/// **Prohibido** derivarlo de `MessageContentType.index`.
int messageContentTypeToWire(MessageContentType type) => switch (type) {
  MessageContentType.text => 1,
  MessageContentType.audio => 2,
  MessageContentType.image => 3,
  MessageContentType.video => 4,
  MessageContentType.document => 5,
  MessageContentType.contact => 6,
  MessageContentType.call => 7,
  // T8: acuse de entrega/lectura (extensión de protocolo).
  MessageContentType.receipt => 8,
  // `profilePhoto` es un tipo **solo local**: en el cableado viaja como `image`
  // (el receptor lo reclasifica leyendo el nombre del descriptor). Así no hay
  // que ampliar el mapa congelado ni romper a versiones anteriores.
  MessageContentType.profilePhoto => 3,
};

/// Inverso del mapa congelado. Valores 0 y 9–255 → `InvalidPayload`.
MessageContentType messageContentTypeFromWire(int value) => switch (value) {
  1 => MessageContentType.text,
  2 => MessageContentType.audio,
  3 => MessageContentType.image,
  4 => MessageContentType.video,
  5 => MessageContentType.document,
  6 => MessageContentType.contact,
  7 => MessageContentType.call,
  8 => MessageContentType.receipt,
  _ => throw InvalidPayload('contentType no soportado en v1: $value'),
};
