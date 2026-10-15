import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/app/conversations_controller.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/ui/components/chat_preview.dart';
import 'package:qbola/ui/components/list_tiles.dart';
import 'package:qbola/ui/components/qbola_avatar.dart';

Widget _host(Widget child) => MaterialApp(
  home: Material(color: Colors.white, child: Center(child: child)),
);

ChatMessage _message(MessageContentType type, String text) => ChatMessage(
  text: text,
  isOutgoing: false,
  sentAt: DateTime(2026, 1, 1, 13, 42),
  state: MessageState.delivered,
  contentType: type,
);

void main() {
  group('chatMessagePreview · lista de conversaciones', () {
    test('texto: recorta y cae a "Mensaje" si está vacío', () {
      expect(
        chatMessagePreview(_message(MessageContentType.text, '  hola  ')),
        'hola',
      );
      expect(
        chatMessagePreview(_message(MessageContentType.text, '   ')),
        'Mensaje',
      );
    });

    test('audio: "Mensaje de voz"', () {
      expect(
        chatMessagePreview(_message(MessageContentType.audio, '🎙️ Audio')),
        '🎤 Mensaje de voz',
      );
    });

    test('imagen y vídeo: icono por tipo', () {
      expect(
        chatMessagePreview(_message(MessageContentType.image, 'foto.jpg')),
        '🖼️ Foto',
      );
      expect(
        chatMessagePreview(_message(MessageContentType.video, 'clip.mp4')),
        '🎬 Vídeo',
      );
    });

    test('contacto: "Contacto"', () {
      expect(
        chatMessagePreview(_message(MessageContentType.contact, '')),
        '👤 Contacto',
      );
    });

    test('documento: icono según la familia del archivo', () {
      expect(
        chatMessagePreview(
          _message(MessageContentType.document, 'presupuesto.pdf'),
        ),
        '📄 presupuesto.pdf',
      );
      expect(
        chatMessagePreview(
          _message(MessageContentType.document, 'proyecto.zip'),
        ),
        '📎 proyecto.zip',
      );
      expect(
        chatMessagePreview(
          _message(MessageContentType.document, 'qbola-update.apk'),
        ),
        '📱 qbola-update.apk',
      );
      expect(
        chatMessagePreview(
          _message(MessageContentType.document, 'cancion.mp3'),
        ),
        '🎵 cancion.mp3',
      );
    });

    test('documento sin nombre: "Documento"', () {
      expect(
        chatMessagePreview(_message(MessageContentType.document, '')),
        '📄 Documento',
      );
    });
  });

  group('QbolaChatTile · énfasis de no leídos', () {
    testWidgets('con no leídos: nombre y vista previa en negrita + badge', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const QbolaChatTile(name: 'Ana', preview: 'hola', unreadCount: 3),
        ),
      );

      final Text name = tester.widget<Text>(find.text('Ana'));
      expect(name.style?.fontWeight, FontWeight.w700);

      final Text preview = tester.widget<Text>(find.text('hola'));
      expect(preview.style?.fontWeight, FontWeight.w600);

      expect(find.text('3'), findsOneWidget);
    });

    testWidgets('sin no leídos: nombre sin el énfasis de no leído', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(const QbolaChatTile(name: 'Ana', preview: 'hola')),
      );

      final Text name = tester.widget<Text>(find.text('Ana'));
      expect(name.style?.fontWeight, isNot(FontWeight.w700));

      expect(find.text('3'), findsNothing);
    });
  });

  group('QbolaChatTile · foto de perfil', () {
    // PNG 1×1 válido: evita que el decodificador asíncrono falle al pintarlo.
    final Uint8List png = base64Decode(
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk'
      'YAAAAAYAAjCB0C8AAAAASUVORK5CYII=',
    );

    testWidgets('con avatarImage: la pasa al avatar', (tester) async {
      await tester.pumpWidget(
        _host(
          QbolaChatTile(
            name: 'Ana',
            preview: 'hola',
            avatarImage: MemoryImage(png),
          ),
        ),
      );

      final QbolaAvatar avatar = tester.widget<QbolaAvatar>(
        find.byType(QbolaAvatar),
      );
      expect(avatar.image, isA<MemoryImage>());

      await tester.pumpAndSettle();
    });

    testWidgets('sin avatarImage: el avatar cae a las iniciales', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(const QbolaChatTile(name: 'Ana', preview: 'hola')),
      );

      final QbolaAvatar avatar = tester.widget<QbolaAvatar>(
        find.byType(QbolaAvatar),
      );
      expect(avatar.image, isNull);
    });
  });
}
