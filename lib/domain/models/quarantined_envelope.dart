import 'dart:typed_data';

import 'package:qbola/domain/models/identifiers.dart';

/// Elemento de la **cuarentena local** de sobres entrantes (P0.2).
///
/// Custodia el sobre **tal cual llegó** (bytes de `Envelope v1` = ciphertext
/// E2EE) más metadata no sensible. **Nunca** contiene plaintext ni claves: el
/// `payload` es el mismo material opaco que viajó por el relay.
///
/// Vive dentro del SQLite cifrado con SQLCipher, así que también queda cifrado
/// en reposo.
final class QuarantinedEnvelope {
  const QuarantinedEnvelope({
    required this.id,
    required this.payload,
    required this.reason,
    required this.firstSeenAt,
    required this.lastAttemptAt,
    required this.attempts,
    required this.appBuild,
    required this.lastRetryBuild,
    required this.identityFingerprint,
    required this.quarantineExpiresAt,
    this.senderHint,
    this.envelopeExpiresAt,
  });

  /// `envelopeId` del relay (mismo identificador que usa el ACK).
  final EnvelopeId id;

  /// Bytes crudos del sobre (ciphertext E2EE). Nunca plaintext.
  final Uint8List payload;

  /// Clase de error que lo cuarentenó (p. ej. `SignatureInvalid`).
  final String reason;

  /// Hint del remitente (opaco; base del cupo por emisor). `null` si no se pudo
  /// leer (p. ej. versión desconocida).
  final String? senderHint;

  /// `createdAt + ttl` del sobre si es parseable (base del TTL de retención).
  final DateTime? envelopeExpiresAt;

  final DateTime firstSeenAt;
  final DateTime lastAttemptAt;
  final int attempts;

  /// Build de QBolá al cuarentenar.
  final int appBuild;

  /// Build del último intento de revalidación (reintento máximo una vez por
  /// actualización).
  final int lastRetryBuild;

  /// Identidad activa al cuarentenar: aísla la cuarentena por identidad.
  final String identityFingerprint;

  /// Momento en que el elemento deja de custodiarse (purga automática).
  final DateTime quarantineExpiresAt;

  /// Tamaño del sobre en bytes.
  int get sizeBytes => payload.length;

  QuarantinedEnvelope copyWith({
    DateTime? lastAttemptAt,
    int? attempts,
    int? lastRetryBuild,
  }) => QuarantinedEnvelope(
    id: id,
    payload: payload,
    reason: reason,
    senderHint: senderHint,
    envelopeExpiresAt: envelopeExpiresAt,
    firstSeenAt: firstSeenAt,
    lastAttemptAt: lastAttemptAt ?? this.lastAttemptAt,
    attempts: attempts ?? this.attempts,
    appBuild: appBuild,
    lastRetryBuild: lastRetryBuild ?? this.lastRetryBuild,
    identityFingerprint: identityFingerprint,
    quarantineExpiresAt: quarantineExpiresAt,
  );
}
