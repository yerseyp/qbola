import 'package:qbola/domain/contracts/blob_store.dart';
import 'package:qbola/domain/contracts/repositories.dart';
import 'package:qbola/domain/services/messaging_service.dart';
import 'package:qbola/infra/messaging/outbox_drainer.dart';
import 'package:qbola/infra/messaging/relay_messaging.dart';

/// Dependencias de la mensajería local, ya sobre el `LocalStore` abierto.
///
/// Agrupa repositorios, `BlobStore` y el [MessagingService] para que la UI no
/// conozca drift, SQLCipher ni libsodium (ver `docs/p2-almacenamiento-local.md`
/// §8 y `docs/p1-5-qr-contacto.md` §12).
final class ChatSession {
  ChatSession({
    required this.conversations,
    required this.messages,
    required this.outbox,
    required this.blobs,
    required this.messaging,
    this.relay,
    this.drainer,
  });

  final ConversationRepository conversations;
  final MessageRepository messages;
  final OutboxRepository outbox;
  final BlobStore blobs;
  final MessagingService messaging;

  /// Cableado del relay real (P2.2, 3.4.1). `null` si no hay relay configurado
  /// (p. ej. en escritorio/tests o sin material de identidad desbloqueado).
  final RelayMessaging? relay;

  /// Drenador de la cola de salida (P2.3): envía y reintenta con backoff.
  /// `null` si no hay relay.
  final OutboxDrainer? drainer;
}
