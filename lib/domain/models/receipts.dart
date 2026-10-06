import 'dart:typed_data';

import 'package:qbola/core/codec/byte_utils.dart';
import 'package:qbola/domain/models/identifiers.dart';

/// Recibo de entrega: confirma que un envelope llegó al destinatario.
final class DeliveryReceipt {
  DeliveryReceipt({
    required this.receiptId,
    required this.envelopeId,
    required this.at,
    Uint8List? signature,
  }) : _signature = Uint8List.fromList(signature ?? Uint8List(0));

  final ReceiptId receiptId;
  final EnvelopeId envelopeId;
  final DateTime at;
  final Uint8List _signature;

  Uint8List get signature => Uint8List.fromList(_signature);

  @override
  bool operator ==(Object other) =>
      other is DeliveryReceipt &&
      other.receiptId == receiptId &&
      other.envelopeId == envelopeId &&
      other.at == at &&
      bytesEqual(other._signature, _signature);

  @override
  int get hashCode =>
      Object.hash(receiptId, envelopeId, at, bytesHash(_signature));

  @override
  String toString() => 'DeliveryReceipt($receiptId, envelope: $envelopeId)';
}

/// Recibo de lectura: confirma que el destinatario leyó un mensaje.
///
/// Es independiente del recibo de entrega y opcional según la configuración.
final class ReadReceipt {
  ReadReceipt({
    required this.receiptId,
    required this.messageId,
    required this.at,
    Uint8List? signature,
  }) : _signature = Uint8List.fromList(signature ?? Uint8List(0));

  final ReceiptId receiptId;
  final MessageId messageId;
  final DateTime at;
  final Uint8List _signature;

  Uint8List get signature => Uint8List.fromList(_signature);

  @override
  bool operator ==(Object other) =>
      other is ReadReceipt &&
      other.receiptId == receiptId &&
      other.messageId == messageId &&
      other.at == at &&
      bytesEqual(other._signature, _signature);

  @override
  int get hashCode =>
      Object.hash(receiptId, messageId, at, bytesHash(_signature));

  @override
  String toString() => 'ReadReceipt($receiptId, message: $messageId)';
}
