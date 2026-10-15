import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/ui/viewer/text_reader.dart';

Uint8List _bytes(String source) => Uint8List.fromList(utf8.encode(source));

Future<void> _pump(WidgetTester tester, String content, {bool wrap = true}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: TextReaderPage(
        name: 'notas.txt',
        decoded: decodeText(_bytes(content)),
        initialWrap: wrap,
      ),
    ),
  );
  await tester.pump();
}

/// Abre la búsqueda y escribe [query].
Future<void> _search(WidgetTester tester, String query) async {
  await tester.tap(find.byTooltip('Buscar'));
  await tester.pump();
  await tester.enterText(find.byType(TextField), query);
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, String tooltip) async {
  await tester.tap(find.byTooltip(tooltip));
  await tester.pumpAndSettle();
}

void main() {
  group('búsqueda (FV4.4)', () {
    testWidgets('encuentra múltiples coincidencias y muestra el contador', (
      WidgetTester tester,
    ) async {
      await _pump(tester, 'alfa\nbeta\nalfa\nalfa');
      await _search(tester, 'alfa');
      expect(find.text('1 de 3'), findsOneWidget);
    });

    testWidgets('«siguiente» recorre circularmente', (WidgetTester tester) async {
      await _pump(tester, 'alfa\nbeta\nalfa\nalfa');
      await _search(tester, 'alfa');

      await _tap(tester, 'Coincidencia siguiente');
      expect(find.text('2 de 3'), findsOneWidget);

      await _tap(tester, 'Coincidencia siguiente');
      expect(find.text('3 de 3'), findsOneWidget);

      // Circular: vuelve a la primera.
      await _tap(tester, 'Coincidencia siguiente');
      expect(find.text('1 de 3'), findsOneWidget);
    });

    testWidgets('«anterior» recorre circularmente', (WidgetTester tester) async {
      await _pump(tester, 'alfa\nbeta\nalfa\nalfa');
      await _search(tester, 'alfa');

      // Desde la primera, retroceder cae en la última.
      await _tap(tester, 'Coincidencia anterior');
      expect(find.text('3 de 3'), findsOneWidget);
    });

    testWidgets('coincidencia inexistente → 0 de 0', (WidgetTester tester) async {
      await _pump(tester, 'alfa\nbeta');
      await _search(tester, 'omega');
      expect(find.text('0 de 0'), findsOneWidget);
    });

    testWidgets('la búsqueda no distingue mayúsculas', (WidgetTester tester) async {
      await _pump(tester, 'Hola\nhola');
      await _search(tester, 'HOLA');
      expect(find.text('1 de 2'), findsOneWidget);
    });

    testWidgets('desplaza hacia la coincidencia seleccionada', (
      WidgetTester tester,
    ) async {
      final String content = List<String>.generate(
        300,
        (int i) => i == 290 ? 'AGUJA' : 'linea $i',
      ).join('\n');
      await _pump(tester, content);
      expect(
        tester.widget<ListView>(find.byType(ListView)).controller!.offset,
        0,
      );

      await _search(tester, 'AGUJA');
      expect(
        tester.widget<ListView>(find.byType(ListView)).controller!.offset,
        greaterThan(0),
      );
    });

    testWidgets('cerrar la búsqueda conserva el documento', (
      WidgetTester tester,
    ) async {
      await _pump(tester, 'alfa\nbeta');
      await _search(tester, 'alfa');
      expect(find.byType(TextField), findsOneWidget);

      await _tap(tester, 'Cerrar búsqueda');
      expect(find.byType(TextField), findsNothing);
      expect(find.text('alfa'), findsOneWidget);
      expect(find.text('beta'), findsOneWidget);
    });

    testWidgets('archivo grande: no busca fuera de la ventana parcial', (
      WidgetTester tester,
    ) async {
      // La aguja vive más allá de la ventana parcial que se conserva.
      final String content = List<String>.generate(
        kTextPartialMaxLines + 500,
        (int i) => i == kTextPartialMaxLines + 400 ? 'AGUJA' : 'x',
      ).join('\n');
      expect(content.contains('AGUJA'), isTrue);

      await _pump(tester, content);
      await _search(tester, 'AGUJA');
      expect(find.text('0 de 0'), findsOneWidget);
    });
  });
}
