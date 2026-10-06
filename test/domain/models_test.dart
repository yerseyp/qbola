import 'dart:typed_data';

import 'package:qbola/domain/models/backup.dart';
import 'package:qbola/domain/models/connectivity.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/conversation.dart';
import 'package:qbola/domain/models/data_policy.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/identity.dart';
import 'package:qbola/domain/models/message.dart';
import 'package:qbola/domain/models/outbox_entry.dart';
import 'package:qbola/domain/models/peer_ref.dart';
import 'package:qbola/domain/models/receipts.dart';
import 'package:qbola/domain/models/routing.dart';
import 'package:qbola/domain/models/transport.dart';
import 'package:qbola/domain/models/trust_event.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:test/test.dart';

final DateTime _t0 = DateTime.utc(2026, 1, 1);

PublicSigningKey _signingKey() =>
    PublicSigningKey(Uint8List.fromList(List<int>.filled(32, 1)));

PublicExchangeKey _exchangeKey() =>
    PublicExchangeKey(Uint8List.fromList(List<int>.filled(32, 2)));

Identity _identity() => Identity(
  id: const IdentityId('qbl1:ana'),
  alias: Alias('Ana'),
  signingKey: _signingKey(),
  exchangeKey: _exchangeKey(),
  createdAt: _t0,
  version: IdentityVersion(1),
);

Envelope _envelope({int hopLimit = 8, String to = 'qbl1:bob'}) => Envelope(
  version: 1,
  id: const EnvelopeId('env-1'),
  recipientHint: EnvelopeHint(to),
  senderHint: EnvelopeHint('qbl1:ana'),
  createdAt: _t0,
  ttl: const Duration(hours: 1),
  hopLimit: hopLimit,
  ciphertext: Uint8List.fromList(<int>[1, 2, 3, 4]),
);

void main() {
  group('Identity', () {
    test('construcción y valor obligatorio del alias', () {
      final identity = _identity();
      expect(identity.id.value, 'qbl1:ana');
      expect(identity.alias.value, 'Ana');
      expect(identity.version.value, 1);
      expect(() => Alias(''), throwsArgumentError);
    });

    test('igualdad estructural', () {
      expect(_identity(), equals(_identity()));
    });

    test('copyWith cambia solo el alias', () {
      final updated = _identity().copyWith(alias: Alias('Ana María'));
      expect(updated.alias.value, 'Ana María');
      expect(updated.id, equals(_identity().id));
      expect(updated.signingKey, equals(_identity().signingKey));
    });
  });

  group('Contact', () {
    Contact build({ContactStatus status = ContactStatus.pending}) => Contact(
      id: const ContactId('c-1'),
      alias: Alias('Beto'),
      signingKey: _signingKey(),
      exchangeKey: _exchangeKey(),
      fingerprint: Fingerprint('fp-abc'),
      status: status,
      source: ContactSource.qr,
      addedAt: _t0,
    );

    test('estado inicial y verificación', () {
      final contact = build();
      expect(contact.status, ContactStatus.pending);
      expect(contact.isVerified, isFalse);

      final verified = contact.copyWith(verifiedAt: _t0);
      expect(verified.isVerified, isTrue);
    });

    test('identidad modificada deja de estar verificada', () {
      final verified = build(
        status: ContactStatus.accepted,
      ).copyWith(verifiedAt: _t0);
      expect(verified.isVerified, isTrue);

      final changed = verified.copyWith(
        status: ContactStatus.changed,
        clearVerifiedAt: true,
      );
      expect(changed.status, ContactStatus.changed);
      expect(changed.isVerified, isFalse);
      expect(changed.signingKey, verified.signingKey);
    });
  });

  group('Conversation', () {
    test('invariante: unreadCount no puede ser negativo', () {
      expect(
        () => Conversation(
          id: const ConversationId('conv-1'),
          contactId: const ContactId('c-1'),
          unreadCount: -1,
        ),
        throwsA(isA<AssertionError>()),
      );
    });
  });

  group('Message', () {
    test('invariante: seq no puede ser negativo', () {
      expect(
        () => Message(
          id: const MessageId('m-1'),
          conversationId: const ConversationId('conv-1'),
          senderId: const IdentityId('qbl1:ana'),
          recipientId: const IdentityId('qbl1:bob'),
          seq: -1,
          createdAt: _t0,
          contentType: MessageContentType.text,
        ),
        throwsA(isA<AssertionError>()),
      );
    });

    test('construcción válida e igualdad', () {
      Message build() => Message(
        id: const MessageId('m-1'),
        conversationId: const ConversationId('conv-1'),
        senderId: const IdentityId('qbl1:ana'),
        recipientId: const IdentityId('qbl1:bob'),
        seq: 1,
        createdAt: _t0,
        contentType: MessageContentType.text,
      );

      expect(build(), equals(build()));
    });
  });

  group('Envelope', () {
    test('expiración derivada de createdAt + ttl', () {
      final envelope = _envelope();
      expect(envelope.expiresAt, DateTime.utc(2026, 1, 1, 1));
      expect(envelope.isExpired(_t0), isFalse);
      expect(envelope.isExpired(DateTime.utc(2026, 1, 1, 2)), isTrue);
    });

    test('copyWith decrementa hopLimit sin alterar el contenido', () {
      final envelope = _envelope();
      final forwarded = envelope.copyWith(hopLimit: envelope.hopLimit - 1);

      expect(forwarded.hopLimit, 7);
      expect(forwarded.ciphertext, equals(envelope.ciphertext));
      expect(forwarded.id, equals(envelope.id));
    });

    test('invariante: hopLimit no puede ser negativo', () {
      expect(() => _envelope(hopLimit: -1), throwsA(isA<AssertionError>()));
    });
  });

  group('OutboxEntry', () {
    test('estado inicial y transición por copyWith', () {
      final entry = OutboxEntry(
        messageId: const MessageId('m-1'),
        state: OutboxState.pending,
      );

      expect(entry.attempts, 0);
      expect(entry.nextAttemptAt, isNull);

      final queued = entry.copyWith(state: OutboxState.queued, attempts: 1);
      expect(queued.state, OutboxState.queued);
      expect(queued.attempts, 1);
    });
  });

  group('Routing', () {
    test('RoutingEntry expira según ttl', () {
      final entry = RoutingEntry(
        peerId: const IdentityId('qbl1:bob'),
        nextHop: const PeerRef(transportAddress: 'addr-b'),
        transport: TransportKind.localNet,
        lastSeen: _t0,
        ttl: const Duration(minutes: 5),
      );

      expect(entry.isExpired(DateTime.utc(2026, 1, 1, 0, 4)), isFalse);
      expect(entry.isExpired(DateTime.utc(2026, 1, 1, 0, 6)), isTrue);
    });
  });

  group('TrustEvent', () {
    test('igualdad estructural', () {
      TrustEvent build() => TrustEvent(
        contactId: const ContactId('c-1'),
        type: TrustEventType.identityChange,
        at: _t0,
      );

      expect(build(), equals(build()));
    });
  });

  group('DataPolicy', () {
    test('presupuesto restante nunca es negativo', () {
      final policy = DataPolicy(dailyBudgetBytes: 100, usedTodayBytes: 250);
      expect(policy.remainingBytes, 0);
    });

    test('presupuesto restante correcto', () {
      final policy = DataPolicy(dailyBudgetBytes: 100, usedTodayBytes: 40);
      expect(policy.remainingBytes, 60);
    });
  });

  group('Recibos', () {
    test('entrega y lectura son tipos independientes', () {
      final delivery = DeliveryReceipt(
        receiptId: const ReceiptId('r-1'),
        envelopeId: const EnvelopeId('env-1'),
        at: _t0,
      );
      final read = ReadReceipt(
        receiptId: const ReceiptId('r-2'),
        messageId: const MessageId('m-1'),
        at: _t0,
      );

      expect(delivery.envelopeId, equals(const EnvelopeId('env-1')));
      expect(read.messageId, equals(const MessageId('m-1')));
    });
  });

  group('Transport (modelos)', () {
    test('capacidades declaradas', () {
      final caps = TransportCapabilities(
        maxEnvelopeSizeBytes: 1024,
        requiresInternet: true,
      );

      expect(caps.maxEnvelopeSizeBytes, 1024);
      expect(caps.requiresInternet, isTrue);
    });

    test('SendResult: igualdad de resultados', () {
      expect(const SendAccepted(), equals(const SendAccepted()));
      expect(const SendDelivered(), equals(const SendDelivered()));
      expect(const SendUnreachable(), equals(const SendUnreachable()));
      expect(const SendRejected('x'), equals(const SendRejected('x')));
      expect(const SendError('x'), equals(const SendError('x')));
    });
  });

  group('Connectivity / Backup', () {
    test('estado offline por defecto', () {
      expect(ConnectivityState.offline.kind, ConnectivityKind.none);
      expect(ConnectivityState.offline.hasInternet, isFalse);
    });

    test('BackupBundle no expone su buffer mutable', () {
      final source = Uint8List.fromList(<int>[1, 2, 3]);
      final bundle = BackupBundle(
        formatVersion: 1,
        bytes: source,
        createdAt: _t0,
        scope: BackupScope.identityOnly,
      );

      source[0] = 99;

      expect(bundle.bytes, equals(Uint8List.fromList(<int>[1, 2, 3])));
      expect(bundle.sizeBytes, 3);
    });
  });
}
