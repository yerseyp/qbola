import 'package:qbola/domain/contracts/blob_store.dart';
import 'package:qbola/domain/contracts/file_transfer.dart';
import 'package:qbola/domain/contracts/repositories.dart';
import 'package:qbola/domain/services/messaging_service.dart';
import 'package:qbola/infra/codec/envelope_service.dart';
import 'package:qbola/infra/messaging/outbox_drainer.dart';
import 'package:qbola/infra/messaging/relay_messaging.dart';
import 'package:qbola/infra/nearby/nearby_runtime.dart';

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
    required this.envelopes,
    this.relay,
    this.drainer,
    this.files,
    this.nearby,
  });

  final ConversationRepository conversations;
  final MessageRepository messages;
  final OutboxRepository outbox;
  final BlobStore blobs;
  final MessagingService messaging;

  /// Servicio de envelope: derivación de hints/ids (p. ej. el hint del
  /// destinatario, que es el primer segmento de la ruta de un adjunto).
  final EnvelopeService envelopes;

  /// Relay de objetos ciego para adjuntos (archivos grandes). `null` si no hay
  /// relay configurado; entonces el envío de archivos no está disponible.
  final FileTransfer? files;

  /// Cableado del relay real (P2.2, 3.4.1). `null` si no hay relay configurado
  /// (p. ej. en escritorio/tests o sin material de identidad desbloqueado).
  final RelayMessaging? relay;

  /// Drenador de la cola de salida (P2.3): envía y reintenta con backoff.
  /// `null` si no hay relay.
  final OutboxDrainer? drainer;

  /// Runtime Nearby/LAN (C9.15). `null` si el usuario lo desactivó, no hay relay
  /// o el socket no se pudo abrir. Su transporte LAN ya está registrado en el
  /// `TransportManager` que usa [relay].
  final NearbyRuntime? nearby;
}
