import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/message.dart';
import 'package:qbola/domain/models/value_types.dart';

/// Servicio de mensajería.
///
/// Esqueleto de contrato: la implementación llegará en P3. Separa
/// explícitamente identidad, mensaje, envelope, transporte y recibos.
abstract class MessagingService {
  /// Crea un mensaje saliente y lo encola (funciona sin conexión).
  Future<Message> createOutgoing({
    required ContactId recipient,
    required MessageContentType contentType,
    BlobRef? payloadRef,
  });

  /// Procesa un envelope entrante: verificación, descifrado y persistencia.
  ///
  /// Debe ser idempotente por [MessageId] (descarta duplicados).
  Future<void> handleIncoming(Envelope envelope);
}
