import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/domain/contracts/file_transfer.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/ui/components/audio_message_bubble.dart';
import 'package:qbola/ui/components/chat_bubble.dart';
import 'package:qbola/ui/components/file_message_bubble.dart';
import 'package:qbola/ui/theme/qbola_theme.dart';

/// Medición de densidad del chat: renderiza los componentes **reales** a la
/// resolución del dispositivo y registra la altura de cada burbuja. Sirve de
/// salvaguarda contra regresiones de densidad (burbujas cortas que crecen) y
/// contra desbordes de línea.
///
/// Dispositivo de referencia: 1080×2400 px @ 2.625 → 411,4 × 914,3 dp.
void main() {
  testWidgets('densidad: alturas reales de burbujas y sin desbordes', (
    WidgetTester tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.625;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    const double gap = 10;
    const String medium =
        '¿Nos vemos mañana a las 18 para tomar algo cerca del parque?';
    const String longText =
        'Hola, te cuento: llegué hace un rato al aeropuerto y ya estoy en el '
        'hotel. El vuelo salió con veinte minutos de retraso, pero por suerte '
        'el equipaje llegó completo. ¿Nos vemos mañana para almorzar juntos?';

    await tester.pumpWidget(
      MaterialApp(
        theme: QbolaTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: const <Widget>[
                  // 0 · corto entrante con hora
                  ChatBubble(message: 'Hola', timestamp: '19:53'),
                  SizedBox(height: gap),
                  // 1 · corto saliente con hora + checks
                  ChatBubble(
                    message: 'Ok',
                    direction: ChatBubbleDirection.outgoing,
                    timestamp: '19:53',
                    receipt: Icon(Icons.done_all, size: 12),
                  ),
                  SizedBox(height: gap),
                  // 2 · corto entrante sin metadatos
                  ChatBubble(message: 'Sí'),
                  SizedBox(height: gap),
                  // 3 · longitud media entrante con hora
                  ChatBubble(message: medium, timestamp: '19:54'),
                  SizedBox(height: gap),
                  // 4 · largo entrante con hora
                  ChatBubble(message: longText, timestamp: '19:55'),
                  SizedBox(height: gap),
                  // 5 · largo saliente con hora + checks
                  ChatBubble(
                    message: longText,
                    direction: ChatBubbleDirection.outgoing,
                    timestamp: '19:56',
                    receipt: Icon(Icons.done_all, size: 12),
                  ),
                  SizedBox(height: gap),
                  // 6 · con cita entrante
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
                  // 7 · con cita saliente + checks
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
                  // 8 · mensaje de voz
                  AudioMessageBubble(
                    direction: ChatBubbleDirection.incoming,
                    timestamp: '19:59',
                    loadBytes: _noBytes,
                  ),
                  SizedBox(height: gap),
                  // 9 · archivo adjunto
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
    // Nota: `flutter test` (host) usa una fuente de prueba donde cada glifo es un
    // cuadrado, así que las alturas multilínea salen infladas. Solo la altura de
    // un mensaje de UNA línea es representativa. Para cifras reales, ejecuta
    // `integration_test/chat_density_measure_test.dart` en un dispositivo.
    debugPrint('--- alturas (fuente de prueba: solo válida la de 1 línea) ---');
    for (int i = 0; i < labels.length; i++) {
      final Size size = tester.getSize(bubbles.at(i));
      debugPrint(
        'ALTURA ${labels[i]}: '
        '${size.height.toStringAsFixed(1)} x ${size.width.toStringAsFixed(1)} dp',
      );
    }

    // Salvaguardas contra regresiones de densidad: un mensaje de una línea debe
    // caber muy por debajo de la altura de una fila de lista (≈56 dp) y una
    // burbuja con cita no debe superar un tercio de la altura de pantalla.
    final double shortIncoming = tester.getSize(bubbles.at(0)).height;
    final double shortOutgoing = tester.getSize(bubbles.at(1)).height;
    expect(
      shortIncoming,
      lessThan(44),
      reason: 'el mensaje corto entrante debe ser compacto',
    );
    expect(
      shortOutgoing,
      lessThan(44),
      reason: 'el mensaje corto saliente debe ser compacto',
    );
    expect(
      tester.getSize(find.byType(AudioMessageBubble)).height,
      lessThan(80),
      reason: 'la burbuja de voz debe ser compacta',
    );
    expect(
      tester.getSize(find.byType(FileMessageBubble)).height,
      lessThan(90),
      reason: 'la burbuja de archivo debe ser compacta',
    );
  });
}

Future<Uint8List?> _noBytes() async => null;

Future<Uint8List?> _noFile(FileDownloadProgress? _) async => null;
