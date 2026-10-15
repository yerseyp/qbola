import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/message_receipt.dart';

Uint8List _bytes(Map<String, Object> json) =>
    Uint8List.fromList(utf8.encode(jsonEncode(json)));

void main() {
  group('MessageReceipt (T8)', () {
    test('round-trip entregado', () {
      final MessageReceipt receipt = MessageReceipt(
        kind: ReceiptKind.delivered,
        messageId: MessageId('ABC123'),
      );
      final MessageReceipt decoded = MessageReceipt.decode(receipt.encode());
      expect(decoded, receipt);
      expect(decoded.wireType, 'delivered');
    });

    test('round-trip leído', () {
      final MessageReceipt receipt = MessageReceipt(
        kind: ReceiptKind.read,
        messageId: MessageId('XYZ'),
      );
      expect(MessageReceipt.decode(receipt.encode()).kind, ReceiptKind.read);
      expect(receipt.wireType, 'read');
    });

    test('tipo desconocido → InvalidPayload', () {
      expect(
        () => MessageReceipt.decode(
          _bytes(<String, Object>{'v': 1, 't': 'otro', 'id': 'A'}),
        ),
        throwsA(isA<InvalidPayload>()),
      );
    });

    test('sin messageId → InvalidPayload', () {
      expect(
        () => MessageReceipt.decode(
          _bytes(<String, Object>{'v': 1, 't': 'read'}),
        ),
        throwsA(isA<InvalidPayload>()),
      );
    });

    test('versión no soportada → UnsupportedVersion', () {
      expect(
        () => MessageReceipt.decode(
          _bytes(<String, Object>{'v': 2, 't': 'read', 'id': 'A'}),
        ),
        throwsA(isA<UnsupportedVersion>()),
      );
    });

    test('no JSON → InvalidPayload', () {
      expect(
        () => MessageReceipt.decode(
          Uint8List.fromList(utf8.encode('{no soy json}')),
        ),
        throwsA(isA<InvalidPayload>()),
      );
    });
  });
}
