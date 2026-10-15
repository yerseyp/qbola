import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/ui/chat/call_screen.dart';

/// Control deslizante de la llamada: debe rearmarse al **cambiar de modo** y en
/// **cada gesto**. El fallo reportado era quedar trabado tras aceptar una
/// llamada entrante (el botón no volvía al centro y no se podía colgar).
void main() {
  Future<void> pump(
    WidgetTester tester, {
    required bool allowAccept,
    required String hangupLabel,
    required VoidCallback onAccept,
    required VoidCallback onHangup,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 400,
              child: CallSlideControl(
                allowAccept: allowAccept,
                hangupLabel: hangupLabel,
                onAccept: onAccept,
                onHangup: onHangup,
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('entrante: deslizar a la derecha acepta', (
    WidgetTester tester,
  ) async {
    int accepts = 0;
    int hangups = 0;
    await pump(
      tester,
      allowAccept: true,
      hangupLabel: 'Rechazar',
      onAccept: () => accepts++,
      onHangup: () => hangups++,
    );

    await tester.drag(find.byType(CallSlideControl), const Offset(220, 0));
    await tester.pumpAndSettle();

    expect(accepts, 1);
    expect(hangups, 0);
  });

  testWidgets('entrante: deslizar a la izquierda rechaza', (
    WidgetTester tester,
  ) async {
    int accepts = 0;
    int hangups = 0;
    await pump(
      tester,
      allowAccept: true,
      hangupLabel: 'Rechazar',
      onAccept: () => accepts++,
      onHangup: () => hangups++,
    );

    await tester.drag(find.byType(CallSlideControl), const Offset(-220, 0));
    await tester.pumpAndSettle();

    expect(hangups, 1);
    expect(accepts, 0);
  });

  testWidgets('tras aceptar, el control sigue respondiendo (colgar)', (
    WidgetTester tester,
  ) async {
    int accepts = 0;
    int hangups = 0;
    void onAccept() => accepts++;
    void onHangup() => hangups++;

    await pump(
      tester,
      allowAccept: true,
      hangupLabel: 'Rechazar',
      onAccept: onAccept,
      onHangup: onHangup,
    );
    await tester.drag(find.byType(CallSlideControl), const Offset(220, 0));
    await tester.pumpAndSettle();
    expect(accepts, 1);

    // Al aceptar, la llamada pasa a "en curso": el control cambia de modo
    // ("Rechazar" → "Colgar") sin cambiar de posición en el árbol, así que
    // **reutiliza el mismo State**.
    await pump(
      tester,
      allowAccept: false,
      hangupLabel: 'Colgar',
      onAccept: onAccept,
      onHangup: onHangup,
    );
    await tester.pumpAndSettle();

    await tester.drag(find.byType(CallSlideControl), const Offset(-220, 0));
    await tester.pumpAndSettle();

    expect(hangups, 1, reason: 'el botón de colgar no puede quedar trabado');
  });

  testWidgets('varios gestos seguidos: cada uno vuelve al centro', (
    WidgetTester tester,
  ) async {
    int hangups = 0;
    await pump(
      tester,
      allowAccept: false,
      hangupLabel: 'Colgar',
      onAccept: () {},
      onHangup: () => hangups++,
    );

    // Un gesto corto (sin llegar al extremo) y otro completo: el segundo debe
    // disparar igualmente.
    await tester.drag(find.byType(CallSlideControl), const Offset(-40, 0));
    await tester.pumpAndSettle();
    expect(hangups, 0);

    await tester.drag(find.byType(CallSlideControl), const Offset(-220, 0));
    await tester.pumpAndSettle();
    expect(hangups, 1);
  });
}
