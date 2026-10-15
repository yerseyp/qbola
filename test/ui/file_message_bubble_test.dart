import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/domain/contracts/file_transfer.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/ui/components/chat_bubble.dart';
import 'package:qbola/ui/components/file_message_bubble.dart';

Widget _host(Widget child) => MaterialApp(
  home: Material(color: Colors.white, child: Center(child: child)),
);

FileMessageBubble _bubble({
  required String name,
  required String mime,
  MessageContentType type = MessageContentType.document,
  ChatBubbleDirection direction = ChatBubbleDirection.incoming,
}) => FileMessageBubble(
  direction: direction,
  contentType: type,
  name: name,
  mimeType: mime,
  sizeBytes: 1258291,
  loadBytes: (FileDownloadProgress? _) async => null,
);

void main() {
  testWidgets('PDF: el sello muestra "PDF" y la acción Abrir', (tester) async {
    await tester.pumpWidget(
      _host(_bubble(name: 'presupuesto.pdf', mime: 'application/pdf')),
    );
    expect(find.text('PDF'), findsOneWidget);
    expect(find.textContaining('Abrir'), findsOneWidget);
  });

  testWidgets('Audio: el sello muestra "MP3" y la acción Reproducir', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(_bubble(name: 'cancion.mp3', mime: 'audio/mpeg')),
    );
    expect(find.text('MP3'), findsOneWidget);
    expect(find.textContaining('Reproducir'), findsOneWidget);
  });

  testWidgets('APK: el sello muestra "APK" y la acción Instalar', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        _bubble(
          name: 'qbola-update.apk',
          mime: 'application/vnd.android.package-archive',
        ),
      ),
    );
    expect(find.text('APK'), findsOneWidget);
    expect(find.textContaining('Instalar'), findsOneWidget);
  });

  testWidgets('Vídeo: se ve como sello "MP4", distinto de imagen', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        _bubble(
          name: 'clip.mp4',
          mime: 'video/mp4',
          type: MessageContentType.video,
        ),
      ),
    );
    expect(find.text('MP4'), findsOneWidget);
    expect(find.textContaining('Ver vídeo'), findsOneWidget);
  });

  testWidgets('Imagen: carril lienzo, sin glifo de extensión', (tester) async {
    await tester.pumpWidget(
      _host(
        _bubble(
          name: 'foto.jpg',
          mime: 'image/jpeg',
          type: MessageContentType.image,
        ),
      ),
    );
    await tester.pump();
    expect(find.text('JPG'), findsNothing);
  });

  testWidgets('ZIP en burbuja saliente conserva el sello', (tester) async {
    await tester.pumpWidget(
      _host(
        _bubble(
          name: 'respaldo.zip',
          mime: 'application/zip',
          direction: ChatBubbleDirection.outgoing,
        ),
      ),
    );
    expect(find.text('ZIP'), findsOneWidget);
  });

  testWidgets('muestra el % real de descarga y un anillo determinado', (
    tester,
  ) async {
    final Completer<Uint8List?> pending = Completer<Uint8List?>();
    late FileDownloadProgress onProgress;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: FileMessageBubble(
              direction: ChatBubbleDirection.incoming,
              contentType: MessageContentType.document,
              name: 'qbola-update-arm64.apk',
              mimeType: 'application/vnd.android.package-archive',
              sizeBytes: 51542270,
              loadBytes: (FileDownloadProgress? progress) {
                onProgress = progress!;
                return pending.future;
              },
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('qbola-update-arm64.apk'));
    await tester.pump();
    expect(find.text('Descargando…'), findsOneWidget);

    onProgress(25771135, 51542270);
    await tester.pump();
    expect(find.text('Descargando… 50 %'), findsOneWidget);
    final CircularProgressIndicator ring = tester.widget(
      find.byType(CircularProgressIndicator),
    );
    expect(ring.value, closeTo(0.5, 0.001));

    pending.complete(null);
    await tester.pump();
    expect(find.textContaining('Reintentar'), findsOneWidget);
  });

  testWidgets('archivo propio en subida: «Enviando… X %» y no se puede abrir', (
    tester,
  ) async {
    bool loaded = false;
    await tester.pumpWidget(
      _host(
        FileMessageBubble(
          direction: ChatBubbleDirection.outgoing,
          contentType: MessageContentType.video,
          name: 'VID-20261006-WA0108.mp4',
          mimeType: 'video/mp4',
          sizeBytes: 2936012,
          uploading: true,
          uploadProgress: 0.42,
          loadBytes: (FileDownloadProgress? _) async {
            loaded = true;
            return null;
          },
        ),
      ),
    );

    expect(find.text('Enviando… 42 %'), findsOneWidget);
    final CircularProgressIndicator ring = tester.widget(
      find.byType(CircularProgressIndicator),
    );
    expect(ring.value, closeTo(0.42, 0.001));

    await tester.tap(find.byType(FileMessageBubble));
    await tester.pump();
    expect(loaded, isFalse);
  });

  testWidgets('imagen propia en subida: placeholder con el avance', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        FileMessageBubble(
          direction: ChatBubbleDirection.outgoing,
          contentType: MessageContentType.image,
          name: 'foto.jpg',
          mimeType: 'image/jpeg',
          sizeBytes: 1048576,
          uploading: true,
          uploadProgress: 0.1,
          loadBytes: (FileDownloadProgress? _) async => null,
        ),
      ),
    );

    expect(find.text('Enviando… 10 %'), findsOneWidget);
  });
}
