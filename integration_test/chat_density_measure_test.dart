// Verificación visual/densidad del chat compacto (Fase 5).
//
// Renderiza los componentes **reales** del chat en el dispositivo (fuentes
// reales, resolución real) y registra la altura de cada burbuja. Después deja
// la escena en pantalla unos segundos para poder capturar una imagen real.
//
// Ejecución:
//   flutter test integration_test/chat_density_measure_test.dart -d <device>
//
// No forma parte del runtime de la aplicación.

// ignore_for_file: avoid_print

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:qbola/domain/contracts/file_transfer.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/ui/components/audio_message_bubble.dart';
import 'package:qbola/ui/components/chat_bubble.dart';
import 'package:qbola/ui/components/file_message_bubble.dart';
import 'package:qbola/ui/theme/qbola_theme.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('densidad real: alturas de burbujas y captura', (
    WidgetTester tester,
  ) async {
    const double gap = 10;
    const String medium =
        '¿Nos vemos mañana a las 18 para tomar algo cerca del parque?';
    const String longText =
        'Hola, te cuento: llegué hace un rato al aeropuerto y ya estoy en el '
        'hotel. El vuelo salió con veinte minutos de retraso, pero por suerte '
        'el equipaje llegó completo. ¿Nos vemos mañana para almorzar juntos?';

    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: QbolaTheme.light(),
        home: Scaffold(
          body: SafeArea(
            child: SingleChildScrollView(
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: const <Widget>[
                    ChatBubble(message: 'Hola', timestamp: '19:53'),
                    SizedBox(height: gap),
                    ChatBubble(
                      message: 'Ok',
                      direction: ChatBubbleDirection.outgoing,
                      timestamp: '19:53',
                      receipt: Icon(Icons.done_all, size: 12),
                    ),
                    SizedBox(height: gap),
                    ChatBubble(message: 'Sí'),
                    SizedBox(height: gap),
                    ChatBubble(message: medium, timestamp: '19:54'),
                    SizedBox(height: gap),
                    ChatBubble(message: longText, timestamp: '19:55'),
                    SizedBox(height: gap),
                    ChatBubble(
                      message: longText,
                      direction: ChatBubbleDirection.outgoing,
                      timestamp: '19:56',
                      receipt: Icon(Icons.done_all, size: 12),
                    ),
                    SizedBox(height: gap),
                    ChatBubble(
                      message: 'Perfecto, nos vemos ahí.',
                      timestamp: '19:57',
                      quote: ChatQuote(
                        author: 'Ana',
                        text: '¿Nos vemos mañana a las 18?',
                        outgoing: false,
                      ),
                    ),
                    SizedBox(height: gap),
                    ChatBubble(
                      message: 'Dale, avísame cuando salgas.',
                      direction: ChatBubbleDirection.outgoing,
                      timestamp: '19:58',
                      receipt: Icon(Icons.done_all, size: 12),
                      quote: ChatQuote(
                        author: 'Tú',
                        text: 'Dale, nos vemos mañana.',
                        outgoing: true,
                      ),
                    ),
                    SizedBox(height: gap),
                    AudioMessageBubble(
                      direction: ChatBubbleDirection.incoming,
                      timestamp: '19:59',
                      loadBytes: _noBytes,
                    ),
                    SizedBox(height: gap),
                    FileMessageBubble(
                      direction: ChatBubbleDirection.outgoing,
                      contentType: MessageContentType.document,
                      name: 'presupuesto.pdf',
                      mimeType: 'application/pdf',
                      sizeBytes: 1258291,
                      timestamp: '20:00',
                      receipt: Icon(Icons.done_all, size: 12),
                      loadBytes: _noFile,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    const List<String> labels = <String>[
      'corto entrante + hora',
      'corto saliente + hora + checks',
      'corto entrante sin metadatos',
      'medio entrante + hora',
      'largo entrante + hora',
      'largo saliente + hora + checks',
      'con cita entrante',
      'con cita saliente + checks',
    ];

    final Finder bubbles = find.byType(ChatBubble);
    print('=== MEDICIÓN EN DISPOSITIVO (fuentes reales) ===');
    for (int i = 0; i < labels.length; i++) {
      final Size size = tester.getSize(bubbles.at(i));
      print(
        'ALTURA ${labels[i]}: '
        '${size.height.toStringAsFixed(1)} x ${size.width.toStringAsFixed(1)} dp',
      );
    }
    print(
      'ALTURA audio: '
      '${tester.getSize(find.byType(AudioMessageBubble)).height.toStringAsFixed(1)} dp',
    );
    print(
      'ALTURA archivo: '
      '${tester.getSize(find.byType(FileMessageBubble)).height.toStringAsFixed(1)} dp',
    );

    // Salvaguardas contra regresiones de densidad.
    final double shortIncoming = tester.getSize(bubbles.at(0)).height;
    final double shortOutgoing = tester.getSize(bubbles.at(1)).height;
    expect(shortIncoming, lessThan(44));
    expect(shortOutgoing, lessThan(44));
    expect(
      tester.getSize(find.byType(AudioMessageBubble)).height,
      lessThan(80),
    );
    expect(
      tester.getSize(find.byType(FileMessageBubble)).height,
      lessThan(90),
    );
  });
}

Future<Uint8List?> _noBytes() async => null;

Future<Uint8List?> _noFile(FileDownloadProgress? _) async => null;
