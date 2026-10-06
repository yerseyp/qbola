import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';

/// Sonda de viabilidad (P2, M7): confirma que el binario nativo que carga el
/// build hook es **SQLCipher** (no SQLite estándar) y que el cifrado real
/// funciona en el host de tests.
void main() {
  test('el binario cargado expone SQLCipher (PRAGMA cipher_version)', () {
    final db = sqlite3.openInMemory();
    addTearDown(db.close);
    // SQLCipher expone `cipher_version`; `cipher` es propio de
    // SQLite3MultipleCiphers.
    final rows = db.select('PRAGMA cipher_version;');
    final cipher = rows.isEmpty ? null : rows.first.values.first;
    expect(cipher, isNotNull, reason: 'cipher_version vacío: build sin cifrado');
    // ignore: avoid_print
    print('SQLCipher ===> $cipher');
  });

  test('una BD con clave no es legible como SQLite estándar', () {
    final dir = Directory.systemTemp.createTempSync('qbola_cipher_probe');
    addTearDown(() => dir.deleteSync(recursive: true));
    final file = File('${dir.path}${Platform.pathSeparator}probe.db');

    final key = Uint8List.fromList(List<int>.generate(32, (i) => i + 1));
    final hex = key.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

    final db = sqlite3.open(file.path);
    db.execute("PRAGMA key = \"x'$hex'\";");
    db.execute('CREATE TABLE t (a INTEGER);');
    db.execute('INSERT INTO t (a) VALUES (42);');
    db.close();

    final header = file.readAsBytesSync().sublist(0, 16);
    expect(
      String.fromCharCodes(header),
      isNot(startsWith('SQLite format 3')),
      reason: 'el fichero conserva la cabecera SQLite: no está cifrado',
    );

    // Reabrir con la clave correcta recupera los datos.
    final reopened = sqlite3.open(file.path);
    reopened.execute("PRAGMA key = \"x'$hex'\";");
    final value = reopened.select('SELECT a FROM t;').first['a'];
    reopened.close();
    expect(value, 42);

    // Con otra clave debe fallar.
    final wrong = Uint8List.fromList(List<int>.generate(32, (i) => 255 - i));
    final wrongHex = wrong
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    final bad = sqlite3.open(file.path);
    bad.execute("PRAGMA key = \"x'$wrongHex'\";");
    expect(() => bad.select('SELECT a FROM t;'), throwsA(anything));
    bad.close();
  });
}
