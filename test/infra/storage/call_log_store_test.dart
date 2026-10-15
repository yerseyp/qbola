import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/domain/models/call_log.dart';
import 'package:qbola/infra/storage/call_log_store.dart';

void main() {
  late Directory dir;
  late CallLogStore store;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('qbola-calllog-');
    store = CallLogStore(dir);
  });

  tearDown(() {
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
  });

  CallLogEntry entry({
    String id = 'c1',
    String contactId = 'c1',
    String alias = 'Ana',
    CallDirection direction = CallDirection.outgoing,
    CallOutcome outcome = CallOutcome.completed,
    DateTime? at,
    Duration duration = Duration.zero,
  }) => CallLogEntry(
    id: id,
    contactId: contactId,
    alias: alias,
    direction: direction,
    outcome: outcome,
    at: at ?? DateTime.utc(2026, 5, 1, 10),
    duration: duration,
  );

  test('sin archivo, el registro está vacío', () async {
    expect(await store.readAll(), isEmpty);
  });

  test('append → readAll round-trip (más reciente primero)', () async {
    await store.append(entry(id: 'a', at: DateTime.utc(2026, 5, 1, 10)));
    await store.append(entry(id: 'b', at: DateTime.utc(2026, 5, 1, 11)));

    final List<CallLogEntry> all = await store.readAll();

    expect(all.map((CallLogEntry e) => e.id), <String>['b', 'a']);
  });

  test('round-trip conserva todos los campos', () async {
    final DateTime at = DateTime.utc(2026, 6, 3, 14, 30);
    await store.append(
      entry(
        id: 'x',
        contactId: 'cid-9',
        alias: 'Beto',
        direction: CallDirection.incoming,
        outcome: CallOutcome.missed,
        at: at,
        duration: const Duration(minutes: 2, seconds: 5),
      ),
    );

    final CallLogEntry e = (await store.readAll()).single;

    expect(e.id, 'x');
    expect(e.contactId, 'cid-9');
    expect(e.alias, 'Beto');
    expect(e.direction, CallDirection.incoming);
    expect(e.outcome, CallOutcome.missed);
    expect(e.at, at);
    expect(e.duration, const Duration(minutes: 2, seconds: 5));
  });

  test('recorta a maxEntries', () async {
    // Siembra el archivo con el máximo de entradas; al añadir una más, la más
    // antigua se descarta. (Sembrar evita 500 reescrituras completas.)
    final List<Map<String, Object?>> seed = <Map<String, Object?>>[
      for (int i = 0; i < CallLogStore.maxEntries; i++)
        <String, Object?>{
          'id': 'e$i',
          'cid': 'c1',
          'alias': 'Ana',
          'dir': 'outgoing',
          'out': 'completed',
          'at': DateTime.utc(2026, 5, 1).millisecondsSinceEpoch,
          'dur': 0,
        },
    ];
    await File(
      '${dir.path}${Platform.pathSeparator}${CallLogStore.fileName}',
    ).writeAsString(jsonEncode(seed));

    await store.append(entry(id: 'nuevo'));

    final List<CallLogEntry> all = await store.readAll();
    expect(all.length, CallLogStore.maxEntries);
    expect(all.first.id, 'nuevo');
  });

  test('un archivo corrupto se trata como vacío', () async {
    await File(
      '${dir.path}${Platform.pathSeparator}${CallLogStore.fileName}',
    ).writeAsString('{ no es json');

    expect(await store.readAll(), isEmpty);
  });

  test('clear() olvida las llamadas', () async {
    await store.append(entry());
    await store.clear();

    expect(await store.readAll(), isEmpty);
  });
}
