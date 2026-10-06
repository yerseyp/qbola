import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/app/app.dart';
import 'package:qbola/app/settings_controller.dart';

void main() {
  testWidgets('la aplicación arranca y muestra el estado de carga inicial', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(QbolaApp(settings: SettingsController()));

    // En el primer frame aún no se han resuelto los servicios (carga de
    // libsodium + directorio de datos): se muestra el indicador de carga.
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
  });
}
