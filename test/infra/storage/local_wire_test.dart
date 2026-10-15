import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/infra/storage/local_wire.dart';

void main() {
  group('código local de MessageContentType', () {
    test('los tipos de chat conservan el valor del cableado', () {
      expect(messageContentTypeToLocal(MessageContentType.text), 1);
      expect(messageContentTypeToLocal(MessageContentType.image), 3);
      expect(messageContentTypeToLocal(MessageContentType.receipt), 8);
      expect(messageContentTypeFromLocal(1), MessageContentType.text);
      expect(messageContentTypeFromLocal(3), MessageContentType.image);
      expect(messageContentTypeFromLocal(8), MessageContentType.receipt);
    });

    test('la foto de perfil tiene su propio valor local (9)', () {
      expect(messageContentTypeToLocal(MessageContentType.profilePhoto), 9);
      expect(messageContentTypeFromLocal(9), MessageContentType.profilePhoto);
    });

    test('un valor fuera del mapa local sigue siendo inválido', () {
      expect(() => messageContentTypeFromLocal(0), throwsA(isA<InvalidPayload>()));
    });
  });
}
