import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/ui/viewer/sheet_reader.dart';

Uint8List _xlsx(Map<String, String> files) {
  final Archive archive = Archive();
  files.forEach((String path, String xml) {
    archive.add(ArchiveFile.string(path, xml));
  });
  return ZipEncoder().encodeBytes(archive);
}

void main() {
  group('parseWorkbook · CSV', () {
    test('separa por coma y por punto y coma (detección)', () {
      final SheetWorkbook a = parseWorkbook(
        Uint8List.fromList('a,b,c\n1,2,3'.codeUnits),
        fileName: 'datos.csv',
      )!;
      expect(a.sheets.single.rows, <List<String>>[
        <String>['a', 'b', 'c'],
        <String>['1', '2', '3'],
      ]);

      final SheetWorkbook b = parseWorkbook(
        Uint8List.fromList('a;b\n1;2'.codeUnits),
        fileName: 'datos.csv',
      )!;
      expect(b.sheets.single.rows.first, <String>['a', 'b']);
    });

    test('respeta comillas y comas dentro de comillas', () {
      final SheetWorkbook wb = parseWorkbook(
        Uint8List.fromList('x,"hola, mundo",z'.codeUnits),
        fileName: 'datos.csv',
      )!;
      expect(wb.sheets.single.rows.first, <String>['x', 'hola, mundo', 'z']);
    });

    test('respeta maxRows', () {
      final String csv = List<String>.generate(10, (int i) => 'f$i').join('\n');
      final SheetWorkbook wb = parseWorkbook(
        Uint8List.fromList(csv.codeUnits),
        fileName: 'datos.csv',
        limits: const SheetLimits(maxRows: 3),
      )!;
      expect(wb.sheets.single.rows.length, 3);
      expect(wb.truncated, isTrue);
    });
  });

  group('parseWorkbook · XLSX', () {
    final Uint8List fixture = _xlsx(<String, String>{
      'xl/workbook.xml':
          '<workbook xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
              '<sheets>'
              '<sheet name="Hoja1" sheetId="1" r:id="rId1"/>'
              '<sheet name="Hoja2" sheetId="2" r:id="rId2"/>'
              '</sheets></workbook>',
      'xl/_rels/workbook.xml.rels':
          '<Relationships>'
              '<Relationship Id="rId1" Target="worksheets/sheet1.xml"/>'
              '<Relationship Id="rId2" Target="worksheets/sheet2.xml"/>'
              '</Relationships>',
      'xl/sharedStrings.xml':
          '<sst><si><t>Hola</t></si><si><t>Mundo</t></si></sst>',
      'xl/worksheets/sheet1.xml':
          '<worksheet><sheetData>'
              '<row r="1"><c r="A1" t="s"><v>0</v></c><c r="B1" t="s"><v>1</v></c></row>'
              '<row r="2"><c r="A2"><v>42</v></c>'
              '<c r="C2" t="inlineStr"><is><t>Nota</t></is></c></row>'
              '</sheetData></worksheet>',
      'xl/worksheets/sheet2.xml':
          '<worksheet><sheetData>'
              '<row r="1"><c r="A1" t="b"><v>1</v></c></row>'
              '</sheetData></worksheet>',
    });

    test('lee cadenas compartidas, números, inline y posición por referencia', () {
      final SheetWorkbook wb = parseWorkbook(fixture, fileName: 'libro.xlsx')!;
      expect(wb.sheets.length, 2);
      expect(wb.sheets[0].name, 'Hoja1');
      expect(wb.sheets[0].rows[0], <String>['Hola', 'Mundo']);
      expect(wb.sheets[0].rows[1], <String>['42', '', 'Nota']);
    });

    test('booleano → VERDADERO/FALSO', () {
      final SheetWorkbook wb = parseWorkbook(fixture, fileName: 'libro.xlsx')!;
      expect(wb.sheets[1].rows.first, <String>['VERDADERO']);
    });

    test('respeta maxRows por hoja', () {
      final SheetWorkbook wb = parseWorkbook(
        fixture,
        fileName: 'libro.xlsx',
        limits: const SheetLimits(maxRows: 1),
      )!;
      expect(wb.sheets[0].rows.length, 1);
      expect(wb.sheets[0].truncated, isTrue);
    });

    test('bytes que no son ZIP → null', () {
      expect(
        parseWorkbook(Uint8List.fromList(<int>[1, 2, 3]), fileName: 'x.xlsx'),
        isNull,
      );
    });

    test('ZIP sin xl/workbook.xml → null', () {
      final Uint8List bad = _xlsx(<String, String>{'otro.txt': 'hola'});
      expect(parseWorkbook(bad, fileName: 'x.xlsx'), isNull);
    });
  });

  group('SheetPage · presentación', () {
    const SheetWorkbook workbook = SheetWorkbook(
      sheets: <SheetData>[
        SheetData(
          name: 'Hoja1',
          rows: <List<String>>[
            <String>['Hola', 'Mundo'],
            <String>['42', ''],
          ],
          truncated: false,
        ),
      ],
      truncated: false,
    );

    testWidgets('renderiza celdas y cabecera de columnas', (
      WidgetTester tester,
    ) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: SheetPage(name: 'libro.xlsx', workbook: workbook, sizeBytes: 2048),
        ),
      );

      expect(find.text('Hola'), findsOneWidget);
      expect(find.text('Mundo'), findsOneWidget);
      expect(find.text('42'), findsOneWidget);
      // Cabecera de columnas (A/B) y números de fila (1/2).
      expect(find.text('A'), findsOneWidget);
      expect(find.text('B'), findsOneWidget);
      expect(find.text('1'), findsOneWidget);
      expect(find.text('2'), findsOneWidget);
    });
  });
}
