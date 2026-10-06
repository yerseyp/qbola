import 'package:qbola/domain/models/identifiers.dart';
import 'package:test/test.dart';

void main() {
  group('Identificadores tipados', () {
    test('igualdad por tipo y valor', () {
      expect(const MessageId('a'), equals(const MessageId('a')));
      expect(const MessageId('a'), isNot(equals(const MessageId('b'))));
    });

    test('tipos distintos nunca son iguales aunque el valor coincida', () {
      const value = 'mismo-valor';

      final Object messageId = const MessageId(value);
      final Object identityId = const IdentityId(value);
      final Object envelopeId = const EnvelopeId(value);

      expect(messageId == identityId, isFalse);
      expect(messageId == envelopeId, isFalse);
    });

    test('parse rechaza valores vacíos o en blanco', () {
      expect(() => MessageId.parse('   '), throwsArgumentError);
      expect(() => IdentityId.parse(''), throwsArgumentError);
      expect(() => ConversationId.parse('\t'), throwsArgumentError);
    });

    test('parse normaliza espacios alrededor', () {
      expect(MessageId.parse('  abc  ').value, 'abc');
    });

    test('representación estable', () {
      expect(const MessageId('abc').value, 'abc');
      expect(const MessageId('abc').toString(), contains('abc'));
    });

    test('hashCode consistente para valores iguales', () {
      expect(
        const MessageId('a').hashCode,
        equals(const MessageId('a').hashCode),
      );
    });
  });
}
