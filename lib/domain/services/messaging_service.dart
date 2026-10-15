import 'package:qbola/domain/models/call_wake.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/message.dart';
import 'package:qbola/domain/models/message_receipt.dart';
import 'package:qbola/domain/models/value_types.dart';

/// **Aviso de llamada entrante** (C8.3a): se emite cuando llega un sobre
/// `kind='call'` ya descifrado, para que la app muestre la llamada (suena, con
/// Aceptar/Rechazar) incluso si el proceso acaba de arrancar tras el push.
final class IncomingCallWake {
  const IncomingCallWake({required this.from, required this.wake});

  /// Contacto que llama, ya resuelto por el servicio de mensajería (exista o
  /// sea una solicitud nueva). Se entrega completo para poder señalizar de
  /// vuelta sin una segunda resolución.
  final Contact from;

  /// Descriptor descifrado: `callId` + tipo (`ring`).
  final CallWake wake;
}

/// **Acuse de entrega/lectura entrante** (T8): se emite cuando llega un sobre
/// con `contentType = receipt` ya descifrado.
final class IncomingReceipt {
  const IncomingReceipt({required this.from, required this.receipt});

  /// Contacto que acusa (el destinatario del mensaje original).
  final Contact from;

  /// Descriptor del acuse: tipo (`delivered`/`read`) + mensaje acusado.
  final MessageReceipt receipt;
}

/// Servicio de mensajería.
///
/// Esqueleto de contrato: la implementación llegará en P3. Separa
/// explícitamente identidad, mensaje, envelope, transporte y recibos.
abstract class MessagingService {
  /// Crea un mensaje saliente y lo encola (funciona sin conexión).
  ///
  /// [replyTo] cita (responde) un mensaje previo de la conversación.
  Future<Message> createOutgoing({
    required ContactId recipient,
    required MessageContentType contentType,
    BlobRef? payloadRef,
    MessageId? replyTo,
  });

  /// Procesa un envelope entrante: verificación, descifrado y persistencia.
  ///
  /// Debe ser idempotente por [MessageId] (descarta duplicados).
  Future<void> handleIncoming(Envelope envelope);

  /// Despertares de llamada entrantes ya descifrados (C8.3a).
  ///
  /// Vacío por defecto: quien no maneje llamadas no necesita hacer nada.
  Stream<IncomingCallWake> get incomingCallWakes =>
      const Stream<IncomingCallWake>.empty();

  /// Acuses de entrega/lectura entrantes ya descifrados (T8).
  ///
  /// Vacío por defecto: quien no maneje recibos no necesita hacer nada.
  Stream<IncomingReceipt> get incomingReceipts =>
      const Stream<IncomingReceipt>.empty();
}
