import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/app/conversations_controller.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/media_category.dart';
import 'package:qbola/domain/models/profile_photo.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/ui/media/media_catalog.dart';

final DateTime _t0 = DateTime.utc(2026, 5, 1, 10);

Contact _contact() => Contact(
  id: const ContactId('c-1'),
  alias: Alias('Beto'),
  signingKey: PublicSigningKey(Uint8List.fromList(List<int>.filled(32, 1))),
  exchangeKey: PublicExchangeKey(Uint8List.fromList(List<int>.filled(32, 2))),
  fingerprint: Fingerprint('fp-abc'),
  status: ContactStatus.accepted,
  source: ContactSource.qr,
  addedAt: _t0,
);

ChatMessage _message(
  String text, {
  MessageContentType contentType = MessageContentType.document,
  DateTime? at,
  bool outgoing = false,
  String id = '',
}) => ChatMessage(
  text: text,
  isOutgoing: outgoing,
  sentAt: at ?? _t0,
  state: MessageState.delivered,
  id: id,
  contentType: contentType,
);

void main() {
  group('mediaCategoryOf', () {
    test('por tipo de contenido', () {
      expect(
        mediaCategoryOf(
          contentType: MessageContentType.image,
          fileName: 'x',
        ),
        MediaCategory.fotos,
      );
      expect(
        mediaCategoryOf(
          contentType: MessageContentType.video,
          fileName: 'x',
        ),
        MediaCategory.videos,
      );
      expect(
        mediaCategoryOf(
          contentType: MessageContentType.audio,
          fileName: 'Nota de voz',
        ),
        MediaCategory.audio,
      );
    });

    test('documentos por extensión', () {
      MediaCategory of(String name) => mediaCategoryOf(
        contentType: MessageContentType.document,
        fileName: name,
      );
      expect(of('foto.jpg'), MediaCategory.fotos);
      expect(of('clip.mp4'), MediaCategory.videos);
      expect(of('cancion.mp3'), MediaCategory.audio);
      expect(of('app.apk'), MediaCategory.apps);
      expect(of('informe.pdf'), MediaCategory.documentos);
      expect(of('datos.zip'), MediaCategory.documentos);
      expect(of('notas.txt'), MediaCategory.documentos);
      expect(of('sin-extension'), MediaCategory.documentos);
    });
  });

  group('isMediaMessage', () {
    test('adjuntos visibles', () {
      expect(
        isMediaMessage(
          _message('foto.jpg', contentType: MessageContentType.image),
        ),
        isTrue,
      );
      expect(
        isMediaMessage(
          _message('clip.mp4', contentType: MessageContentType.video),
        ),
        isTrue,
      );
    });

    test('la foto de perfil no es multimedia', () {
      expect(
        isMediaMessage(
          _message(
            kProfilePhotoFileName,
            contentType: MessageContentType.image,
          ),
        ),
        isFalse,
      );
    });

    test('texto y contacto no son multimedia', () {
      expect(
        isMediaMessage(_message('hola', contentType: MessageContentType.text)),
        isFalse,
      );
      expect(
        isMediaMessage(
          _message('X', contentType: MessageContentType.contact),
        ),
        isFalse,
      );
    });
  });

  group('mediaByCategory', () {
    test('agrupa por tipo, ordena del más reciente y excluye no-multimedia', () {
      final ContactConversation conversation = ContactConversation(
        contact: _contact(),
      );
      conversation.messages.addAll(<ChatMessage>[
        _message('hola', contentType: MessageContentType.text, id: 'm1'),
        _message(
          'vieja.jpg',
          contentType: MessageContentType.image,
          id: 'm2',
          at: _t0,
        ),
        _message(
          'nueva.jpg',
          contentType: MessageContentType.image,
          id: 'm3',
          at: _t0.add(const Duration(minutes: 5)),
        ),
        _message('doc.pdf', id: 'm4'),
        _message(
          kProfilePhotoFileName,
          contentType: MessageContentType.image,
          id: 'm5',
        ),
      ]);

      final Map<MediaCategory, List<ChatMessage>> grouped = mediaByCategory(
        conversation,
      );

      expect(grouped.keys, containsAll(<MediaCategory>[
        MediaCategory.fotos,
        MediaCategory.documentos,
      ]));
      expect(grouped[MediaCategory.documentos]!.length, 1);
      expect(
        grouped[MediaCategory.fotos]!.map((ChatMessage m) => m.id),
        <String>['m3', 'm2'],
        reason: 'más reciente primero y sin la foto de perfil',
      );
    });

    test('sin adjuntos, no hay categorías', () {
      final ContactConversation conversation = ContactConversation(
        contact: _contact(),
      );
      conversation.messages.add(
        _message('hola', contentType: MessageContentType.text),
      );
      expect(mediaByCategory(conversation), isEmpty);
    });
  });
}
