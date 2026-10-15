// Los parámetros de inyección usan nombres públicos (`crypto`, `clock`) y los
// campos se mantienen privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals
import 'dart:convert';
import 'dart:typed_data';

import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/core/codec/base32.dart';
import 'package:qbola/core/codec/byte_utils.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/envelope_constants.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/message_payload.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/codec/envelope_codec_v1.dart';
import 'package:qbola/infra/codec/message_payload_codec_v1.dart';

/// Implementación del `Provisional E2EE Envelope v1`.
///
/// Sigue `docs/p1-1-envelope-v1.md` §11 (orden de cifrado/firma) y §12 (validaciones
/// antes de descifrar). **No** modifica `CryptoProvider`: solo usa sus primitivas.
///
/// ⚠️ Envelope v1 **no** ofrece Forward Secrecy ni Post-Compromise Security.
/// Es un protocolo **provisional** para el Vertical Slice; la sustitución por un
/// ratchet de sesión (v2) está prevista y versionada.
final class EnvelopeService {
  EnvelopeService({
    required CryptoProvider crypto,
    required Clock clock,
    EnvelopeHeaderCodecV1? headerCodec,
    MessagePayloadCodecV1? payloadCodec,
  }) : _crypto = crypto,
       _clock = clock,
       _headerCodec = headerCodec ?? const EnvelopeHeaderCodecV1(),
       _payloadCodec = payloadCodec ?? const MessagePayloadCodecV1();

  final CryptoProvider _crypto;
  final Clock _clock;
  final EnvelopeHeaderCodecV1 _headerCodec;
  final MessagePayloadCodecV1 _payloadCodec;

  // ---------------------------------------------------------------------------
  // Derivaciones (hash con separación de dominio)
  // ---------------------------------------------------------------------------

  /// `hint(P) = BLAKE2b256("qbl1-hint" || ed25519Pub)[0..15]` (§4).
  Uint8List deriveHint(PublicSigningKey key) {
    if (key.length != kEd25519PublicKeyBytes) {
      throw InvalidEnvelope(
        'PublicSigningKey debe tener $kEd25519PublicKeyBytes bytes',
      );
    }
    final digest = _crypto.genericHash(
      message: _concat(<List<int>>[utf8.encode(kHashDomainHint), key.bytes]),
      outputLength: 32,
    );
    return Uint8List.sublistView(Uint8List.fromList(digest), 0, kHintBytes);
  }

  /// Hint en su representación canónica (Crockford Base32).
  EnvelopeHint hintFor(PublicSigningKey key) =>
      EnvelopeHint(crockfordBase32Encode(deriveHint(key)));

  /// `envelopeId = BLAKE2b256("qbl1-envid" || recipientIdHint || messageId)[0..15]` (§3).
  Uint8List deriveEnvelopeId(
    Uint8List recipientIdHint,
    Uint8List messageId,
  ) {
    if (recipientIdHint.length != kHintBytes) {
      throw InvalidEnvelope('recipientIdHint debe tener $kHintBytes bytes');
    }
    if (messageId.length != kMessageIdBytes) {
      throw InvalidEnvelope('messageId debe tener $kMessageIdBytes bytes');
    }
    final digest = _crypto.genericHash(
      message: _concat(<List<int>>[
        utf8.encode(kHashDomainEnvelopeId),
        recipientIdHint,
        messageId,
      ]),
      outputLength: 32,
    );
    return Uint8List.sublistView(
      Uint8List.fromList(digest),
      0,
      kEnvelopeIdBytes,
    );
  }

  /// `conversationId = BLAKE2b256("qbl1-convid" || edPubMenor || edPubMayor)[0..15]` (§2.3).
  ConversationId deriveConversationId(
    PublicSigningKey a,
    PublicSigningKey b,
  ) {
    final abytes = a.bytes;
    final bbytes = b.bytes;
    if (abytes.length != kEd25519PublicKeyBytes ||
        bbytes.length != kEd25519PublicKeyBytes) {
      throw InvalidEnvelope(
        'las claves Ed25519 deben tener $kEd25519PublicKeyBytes bytes',
      );
    }
    final aFirst = _compareBytes(abytes, bbytes) <= 0;
    final digest = _crypto.genericHash(
      message: _concat(<List<int>>[
        utf8.encode(kHashDomainConversationId),
        aFirst ? abytes : bbytes,
        aFirst ? bbytes : abytes,
      ]),
      outputLength: 32,
    );
    return ConversationId(
      crockfordBase32Encode(
        Uint8List.sublistView(
          Uint8List.fromList(digest),
          0,
          kConversationIdBytes,
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Sellado (§11)
  // ---------------------------------------------------------------------------

  /// Construye y sella un envelope de [senderSigningKey] a [recipientSigningKey].
  ///
  /// [ephemeralSecretKey] y [nonce] solo deben usarse para **tests** (vectores
  /// deterministas); en producción se generan con el CSPRNG.
  Envelope seal({
    required PublicSigningKey senderSigningKey,
    required Uint8List senderSigningSecretKey,
    required PublicSigningKey recipientSigningKey,
    required PublicExchangeKey recipientExchangeKey,
    required MessageId messageId,
    required ConversationId conversationId,
    required MessageContentType contentType,
    required Uint8List body,
    required int seq,
    PublicExchangeKey? senderExchangeKey,
    String? senderAlias,
    DateTime? createdAt,
    Duration? ttl,
    int? hopLimit,
    DateTime? expiresAt,
    MessageId? replyTo,
    Uint8List? ephemeralSecretKey,
    Uint8List? nonce,
    String envelopeKind = kEnvelopeKindMessage,
  }) {
    final created = (createdAt ?? _clock.now()).toUtc();
    final effectiveTtl = ttl ?? const Duration(seconds: kTtlDefaultSeconds);
    final effectiveHopLimit = hopLimit ?? kHopLimitDefault;

    final recipientIdHint = deriveHint(recipientSigningKey);
    final senderIdHint = deriveHint(senderSigningKey);
    final messageIdBytes = _idToBytes(messageId.value, kMessageIdBytes, 'messageId');
    final envelopeIdBytes = deriveEnvelopeId(recipientIdHint, messageIdBytes);

    final ephemeral = ephemeralSecretKey == null
        ? _crypto.generateExchangeKeyPair()
        : _crypto.exchangeKeyPairFromSeed(ephemeralSecretKey);
    final effectiveNonce = nonce == null
        ? _crypto.secureRandomBytes(kNonceBytes)
        : Uint8List.fromList(nonce);
    if (effectiveNonce.length != kNonceBytes) {
      throw InvalidEnvelope('nonce debe tener $kNonceBytes bytes');
    }

    // v2 cuando se aporta la clave X25519 del remitente (producción): permite
    // que un receptor que no lo conozca verifique la firma y pueda responder.
    // Sin ella se mantiene el formato v1 (compatibilidad y vectores fijos).
    final bool useV2 = senderExchangeKey != null;
    final payload = MessagePayload(
      payloadVersion: useV2 ? kPayloadVersionV2 : kPayloadVersionV1,
      contentType: contentType,
      envelopeId: EnvelopeId(crockfordBase32Encode(envelopeIdBytes)),
      messageId: messageId,
      conversationId: conversationId,
      senderSigningKey: senderSigningKey,
      senderExchangeKey: senderExchangeKey,
      alias: useV2 ? senderAlias : null,
      seq: seq,
      createdAt: created,
      expiresAt: expiresAt?.toUtc(),
      replyTo: replyTo,
      body: body,
    );
    final payloadBytes = _payloadCodec.encode(payload);

    final header = _headerCodec.encode(
      envelopeId: envelopeIdBytes,
      recipientIdHint: recipientIdHint,
      senderIdHint: senderIdHint,
      ephemeralPublicKey: ephemeral.publicKey,
      nonce: effectiveNonce,
      createdAtMs: created.millisecondsSinceEpoch,
      ttlSeconds: effectiveTtl.inSeconds,
      hopLimit: effectiveHopLimit,
    );

    final encKey = _deriveEncKey(
      ephemeral.secretKey,
      recipientExchangeKey,
    );
    final ciphertext = _crypto.aeadEncrypt(
      plaintext: payloadBytes,
      key: encKey,
      nonce: effectiveNonce,
      aad: header,
    );
    final signature = _crypto.sign(
      message: _concat(<List<int>>[header, ciphertext]),
      secretKey: senderSigningSecretKey,
    );

    return Envelope(
      version: kEnvelopeVersionV1,
      id: EnvelopeId(crockfordBase32Encode(envelopeIdBytes)),
      recipientHint: EnvelopeHint(crockfordBase32Encode(recipientIdHint)),
      senderHint: EnvelopeHint(crockfordBase32Encode(senderIdHint)),
      ephemeralPublicKey: ephemeral.publicKey,
      nonce: effectiveNonce,
      createdAt: created,
      ttl: effectiveTtl,
      hopLimit: effectiveHopLimit,
      ciphertext: ciphertext,
      signature: signature,
      kind: envelopeKind,
    );
  }

  // ---------------------------------------------------------------------------
  // Apertura (§12, validaciones antes de descifrar)
  // ---------------------------------------------------------------------------

  /// Valida y descifra [envelope] para la identidad receptora.
  ///
  /// [resolveSenderSigningKey] debe devolver la clave Ed25519 de un **binding
  /// previo y confiable** a partir de `senderIdHint`; **nunca** una clave tomada
  /// del propio envelope. Devuelve `null` si no hay binding → `UnknownSender`.
  MessagePayload open({
    required Envelope envelope,
    required PublicSigningKey ownSigningKey,
    required Uint8List ownExchangeSecretKey,
    required Uint8List? Function(Uint8List senderIdHint) resolveSenderSigningKey,
    bool allowUnknownSender = false,
    bool Function(Uint8List envelopeId)? isEnvelopeSeen,
    bool Function(MessageId messageId)? isMessageSeen,
  }) {
    // Paso 2 (la estructura 1–5 la valida el codec al decodificar).
    if (envelope.version != kEnvelopeVersionV1) {
      throw UnsupportedVersion('version ${envelope.version} no soportada');
    }

    // Paso 6: el hint selecciona la identidad receptora (sin trial-decrypt).
    final recipientIdHint = _idToBytes(
      envelope.recipientHint.value,
      kHintBytes,
      'recipientIdHint',
    );
    if (!bytesEqual(recipientIdHint, deriveHint(ownSigningKey))) {
      throw const NotAddressedToMe(
        'recipientIdHint no corresponde a esta identidad',
      );
    }

    // Pasos 7–8: expiración y skew.
    final now = _clock.now().toUtc();
    if (envelope.isExpired(now)) {
      throw const EnvelopeExpired('el envelope expiró');
    }
    final skew = Duration(seconds: kMaxClockSkewSeconds);
    if (envelope.createdAt.toUtc().isAfter(now.add(skew))) {
      throw const ClockSkewExceeded('createdAt está en el futuro');
    }

    // Paso 9: deduplicación de envelope.
    final envelopeId = _idToBytes(
      envelope.id.value,
      kEnvelopeIdBytes,
      'envelopeId',
    );
    if (isEnvelopeSeen != null && isEnvelopeSeen(envelopeId)) {
      throw const DuplicateEnvelope('envelopeId ya visto');
    }

    // Paso 10: binding del remitente (nunca una clave del envelope).
    final senderIdHint = _idToBytes(
      envelope.senderHint.value,
      kHintBytes,
      'senderIdHint',
    );
    final Uint8List? resolvedSender = resolveSenderSigningKey(senderIdHint);
    final bool knownSender =
        resolvedSender != null && resolvedSender.length == kEd25519PublicKeyBytes;
    if (!knownSender && !allowUnknownSender) {
      throw const UnknownSender('no hay binding confiable para senderIdHint');
    }
    final PublicSigningKey? boundSender =
        knownSender ? PublicSigningKey(resolvedSender) : null;

    // Paso 11: firma sobre Header || Ciphertext.
    if (envelope.ephemeralPublicKey.length != kEphemeralPublicKeyBytes) {
      throw const InvalidEnvelope('ephemeralPublicKey debe tener 32 bytes');
    }
    if (envelope.nonce.length != kNonceBytes) {
      throw const InvalidEnvelope('nonce debe tener 24 bytes');
    }
    final header = _headerCodec.encode(
      envelopeId: envelopeId,
      recipientIdHint: recipientIdHint,
      senderIdHint: senderIdHint,
      ephemeralPublicKey: envelope.ephemeralPublicKey,
      nonce: envelope.nonce,
      createdAtMs: envelope.createdAt.toUtc().millisecondsSinceEpoch,
      ttlSeconds: envelope.ttl.inSeconds,
      hopLimit: envelope.hopLimit,
    );
    final ciphertext = envelope.ciphertext;
    final Uint8List signedData = _concat(<List<int>>[header, ciphertext]);

    // Con remitente conocido se verifica la firma **antes** de descifrar.
    if (boundSender != null) {
      final signatureOk = _crypto.verify(
        message: signedData,
        signature: envelope.signature,
        publicKey: boundSender,
      );
      if (!signatureOk) {
        throw const SignatureInvalid('la firma Ed25519 no es válida');
      }
    }

    // Paso 12–13: DH y descifrado.
    final encKey = _deriveEncKey(
      ownExchangeSecretKey,
      PublicExchangeKey(envelope.ephemeralPublicKey),
    );
    final Uint8List plaintext;
    try {
      plaintext = _crypto.aeadDecrypt(
        ciphertext: ciphertext,
        key: encKey,
        nonce: envelope.nonce,
        aad: header,
      );
    } catch (_) {
      throw const DecryptionFailed('el tag AEAD o el AAD no coinciden');
    }

    // Paso 14: coherencia del payload (invariante I3).
    final payload = _payloadCodec.decode(plaintext);
    if (payload.envelopeId != envelope.id) {
      throw const InvalidPayload(
        'payload.envelopeId no coincide con el header (I3)',
      );
    }

    // Paso 15: consistencia del remitente.
    if (boundSender != null) {
      // Contacto conocido: la clave del payload debe coincidir con el binding.
      if (!bytesEqual(payload.senderSigningKey.bytes, boundSender.bytes)) {
        throw const InvalidPayload(
          'senderEd25519PublicKey no corresponde al senderIdHint',
        );
      }
    } else {
      // **Solicitud de mensaje** (remitente desconocido, TOFU): la identidad la
      // afirma el propio payload. Se exige que su hint sea el del header, que
      // venga la clave de intercambio (v2, para poder responder) y que la firma
      // corresponda a ESA clave. El AEAD ya autenticó el ciphertext.
      if (!bytesEqual(deriveHint(payload.senderSigningKey), senderIdHint)) {
        throw const InvalidPayload(
          'senderSigningKey no corresponde al senderIdHint',
        );
      }
      if (payload.senderExchangeKey == null) {
        throw const InvalidPayload(
          'remitente desconocido sin senderExchangeKey (requiere v2)',
        );
      }
      final signatureOk = _crypto.verify(
        message: signedData,
        signature: envelope.signature,
        publicKey: payload.senderSigningKey,
      );
      if (!signatureOk) {
        throw const SignatureInvalid(
          'la firma no corresponde al remitente declarado',
        );
      }
    }

    // Paso 16: deduplicación de mensaje.
    if (isMessageSeen != null && isMessageSeen(payload.messageId)) {
      throw const DuplicateMessage('messageId ya almacenado');
    }
    return payload;
  }

  // ---------------------------------------------------------------------------
  // Interno
  // ---------------------------------------------------------------------------

  Uint8List _deriveEncKey(
    Uint8List ownExchangeSecretKey,
    PublicExchangeKey peerExchangePublicKey,
  ) {
    final Uint8List sharedSecret;
    try {
      sharedSecret = _crypto.x25519SharedSecret(
        secretKey: ownExchangeSecretKey,
        publicKey: peerExchangePublicKey,
      );
    } catch (_) {
      throw const LowOrderKey(
        'X25519 produjo un secreto de orden bajo o clave inválida',
      );
    }
    return _crypto.deriveSubKey(
      masterKey: sharedSecret,
      context: kKdfContextMessage,
      subKeyId: kKdfMessagePayloadSubKeyId,
      length: _crypto.aeadKeyBytes,
    );
  }

  static Uint8List _idToBytes(String value, int expected, String field) {
    try {
      return crockfordBase32Decode(value, expectedBytes: expected);
    } on FormatException catch (e) {
      throw InvalidEnvelope('$field no es Crockford canónico: ${e.message}');
    }
  }

  static Uint8List _concat(List<List<int>> parts) {
    final total = parts.fold<int>(0, (sum, part) => sum + part.length);
    final out = Uint8List(total);
    var offset = 0;
    for (final part in parts) {
      out.setRange(offset, offset + part.length, part);
      offset += part.length;
    }
    return out;
  }

  static int _compareBytes(Uint8List a, Uint8List b) {
    final length = a.length < b.length ? a.length : b.length;
    for (var i = 0; i < length; i++) {
      if (a[i] != b[i]) {
        return a[i] - b[i];
      }
    }
    return a.length - b.length;
  }
}
