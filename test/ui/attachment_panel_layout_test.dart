import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/domain/models/file_attachment.dart' show MediaThumbnail;
import 'package:qbola/ui/chat/attachment_panel.dart';

/// El panel de adjuntos se abre con **alto fijo** (62 % de la pantalla) y dentro
/// lleva cabecera + contenido + barra de categorías. Este test lo monta en los
/// tamaños (y escalas de texto) realistas para que **no desborde** en ninguno.
void main() {
  Future<void> pumpPanel(
    WidgetTester tester,
    Size size, {
    double textScale = 1.0,
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AttachmentPanel(
            onSend:
                ({
                  required Uint8List bytes,
                  required String name,
                  required String mimeType,
                  MediaThumbnail? thumbnail,
                }) async {},
            onPickDocument: () {},
            onPickContact: () {},
            onScanQr: () {},
            onUseSystemCamera: () {},
          ),
        ),
      ),
    );
    // La cámara no está disponible en el entorno de test: debe caer al
    // *fallback* sin lanzar. No se usa `pumpAndSettle` porque el indicador de
    // carga anima de forma continua y no asentaría nunca.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  // Pantallas pequeñas y medianas son las que aprietan el alto del panel.
  const Map<String, Size> sizes = <String, Size>{
    '320x568 (muy pequeña)': Size(320, 568),
    '360x640 (pequeña)': Size(360, 640),
    '360x780 (gama media)': Size(360, 780),
    '412x732 (estándar)': Size(412, 732),
    '412x915 (alta)': Size(412, 915),
  };

  sizes.forEach((String label, Size size) {
    testWidgets('sin desborde en $label', (WidgetTester tester) async {
      await pumpPanel(tester, size);
      expect(tester.takeException(), isNull);
    });

    testWidgets('sin desborde en $label con texto grande', (
      WidgetTester tester,
    ) async {
      await pumpPanel(tester, size, textScale: 1.3);
      expect(tester.takeException(), isNull);
    });
  });

  // Fuente del sistema muy grande en pantalla estrecha: la cabecera era un
  // `Row` con `Spacer` y el título desbordaba a la derecha (franja
  // amarilla/negra). Debe ceder espacio en vez de desbordar.
  testWidgets('sin desborde en 320x480 con texto ×2.0', (
    WidgetTester tester,
  ) async {
    await pumpPanel(tester, const Size(320, 480), textScale: 2.0);
    expect(tester.takeException(), isNull);
  });
}
