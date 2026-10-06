import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/receipts.dart';
import 'package:qbola/domain/models/trust_event.dart';

/// Persistencia de recibos (entrega y lectura).
///
/// Los recibos son entidades propias del dominio, no campos de [Message].
abstract class ReceiptRepository {
  Future<void> saveDeliveryReceipt(DeliveryReceipt receipt);

  Future<void> saveReadReceipt(ReadReceipt receipt);

  Future<DeliveryReceipt?> findDeliveryReceipt(EnvelopeId envelopeId);
}

/// Auditoría local de eventos de confianza.
abstract class TrustEventRepository {
  Future<void> append(TrustEvent event);

  Future<List<TrustEvent>> byContact(ContactId contactId);
}
