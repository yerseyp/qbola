import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/app/settings_controller.dart';
import 'package:qbola/ui/chat/chat_screen.dart';

/// Monta solo el compositor (sin la pantalla completa) para poder comprobar su
/// disposición: es donde vive el desborde de la cápsula de grabación.
Widget _host({required Widget child, double textScale = 1.0}) => MaterialApp(
  home: SettingsScope(
    controller: SettingsController(),
    child: Builder(
      builder: (BuildContext context) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: Scaffold(
          body: Align(alignment: Alignment.bottomCenter, child: child),
        ),
      ),
    ),
  ),
);

Widget _composer({
  required TextEditingController controller,
  bool recording = false,
  bool locked = false,
  String? replyAuthor,
}) => ChatComposer(
  controller: controller,
  onSend: () {},
  onAttach: () {},
  onRecordStart: recording ? null : () {},
  recording: recording,
  recordLocked: locked,
  recordElapsed: const Duration(seconds: 3),
  recordDrag: const Offset(-120, -90),
  onRecordCancel: () {},
  onRecordSend: () {},
  replyAuthor: replyAuthor,
  replySnippet: 'Un fragmento del mensaje citado',
  onCancelReply: () {},
);

void main() {
  // Tamaños lógicos típicos de teléfono, del más estrecho al más ancho.
  const List<Size> sizes = <Size>[
    Size(320, 640),
    Size(360, 800),
    Size(411, 891),
    Size(480, 1000),
  ];

  for (final Size size in sizes) {
    for (final double scale in <double>[1.0, 1.3]) {
      testWidgets(
        'el compositor no desborda en ${size.width.toInt()}×${size.height.toInt()}'
        ' (texto ×$scale)',
        (WidgetTester tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          final TextEditingController controller = TextEditingController();
          addTearDown(controller.dispose);

          await tester.pumpWidget(
            _host(
              textScale: scale,
              child: _composer(controller: controller),
            ),
          );
          await tester.pump();

          expect(tester.takeException(), isNull);
        },
      );

      testWidgets('la cápsula de grabación no desborda en '
          '${size.width.toInt()}×${size.height.toInt()} (texto ×$scale)', (
        WidgetTester tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final TextEditingController controller = TextEditingController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          _host(
            textScale: scale,
            child: _composer(
              controller: controller,
              recording: true,
              replyAuthor: 'Tú',
            ),
          ),
        );
        // Deja terminar la entrada deslizada de la grabación.
        await tester.pump(const Duration(milliseconds: 300));

        expect(tester.takeException(), isNull);
      });

      testWidgets('la cápsula de grabación bloqueada no desborda en '
          '${size.width.toInt()}×${size.height.toInt()} (texto ×$scale)', (
        WidgetTester tester,
      ) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final TextEditingController controller = TextEditingController();
        addTearDown(controller.dispose);

        await tester.pumpWidget(
          _host(
            textScale: scale,
            child: _composer(
              controller: controller,
              recording: true,
              locked: true,
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 300));

        expect(tester.takeException(), isNull);
      });
    }
  }

  testWidgets(
    'la cápsula de grabación oculta no se asoma alrededor del botón de grabar',
    (WidgetTester tester) async {
      tester.view.physicalSize = const Size(411, 891);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final TextEditingController controller = TextEditingController();
      addTearDown(controller.dispose);

      // Sin grabar, la cápsula sigue montada (para poder deslizarse al pulsar)
      // pero desplazada a la derecha, fuera del input: por eso tiene que ir
      // **recortada**. Si no, se dibuja alrededor del botón de grabar.
      await tester.pumpWidget(_host(child: _composer(controller: controller)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      final Finder overlayClip = find.ancestor(
        of: find.text('0:03'),
        matching: find.byType(ClipRRect),
      );
      expect(overlayClip, findsOneWidget);
      expect(
        tester
            .getRect(overlayClip)
            .overlaps(tester.getRect(find.byIcon(Icons.mic))),
        isFalse,
        reason: 'el recorte no debe alcanzar el botón de grabar',
      );
    },
  );
}
