import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/app/call_log_controller.dart';
import 'package:qbola/domain/models/call_log.dart';
import 'package:qbola/infra/storage/call_log_store.dart';

void main() {
  late Directory dir;
  late CallLogController controller;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('qbola-calllogctl-');
    controller = CallLogController(store: CallLogStore(dir));
  });

  tearDown(() {
    controller.dispose();
    if (dir.existsSync()) {
      dir.deleteSync(recursive: true);
    }
  });

  CallLogEntry entry({
    String id = 'c1',
    String contactId = 'c1',
    CallOutcome outcome = CallOutcome.completed,
    DateTime? at,
  }) => CallLogEntry(
    id: id,
    contactId: contactId,
    alias: 'Ana',
    direction: CallDirection.outgoing,
    outcome: outcome,
    at: at ?? DateTime.utc(2026, 5, 1, 10),
  );

  test('load() lee lo persistido y notifica', () async {
    await CallLogStore(dir).append(entry(id: 'a'));
    int notifications = 0;
    controller.addListener(() => notifications++);

    await controller.load();

    expect(controller.entries.map((CallLogEntry e) => e.id), <String>['a']);
    expect(controller.isEmpty, isFalse);
    expect(notifications, 1);
  });

  test('record() antepone en memoria y persiste', () async {
    await controller.record(entry(id: 'a'));
    await controller.record(entry(id: 'b'));

    expect(controller.entries.map((CallLogEntry e) => e.id), <String>[
      'b',
      'a',
    ]);

    final CallLogController reloaded = CallLogController(
      store: CallLogStore(dir),
    );
    await reloaded.load();
    expect(reloaded.entries.map((CallLogEntry e) => e.id), <String>['b', 'a']);
    reloaded.dispose();
  });

  test('record() es idempotente por id', () async {
    await controller.record(entry(id: 'a'));
    await controller.record(entry(id: 'a'));

    expect(controller.entries.length, 1);
  });

  test('forContact() filtra por contacto', () async {
    await controller.record(entry(id: 'a', contactId: 'x'));
    await controller.record(entry(id: 'b', contactId: 'y'));
    await controller.record(entry(id: 'c', contactId: 'x'));

    expect(
      controller.forContact('x').map((CallLogEntry e) => e.id),
      <String>['c', 'a'],
    );
  });

  test('clear() vacía y persiste', () async {
    await controller.record(entry(id: 'a'));
    await controller.clear();

    expect(controller.isEmpty, isTrue);
    expect(await CallLogStore(dir).readAll(), isEmpty);
  });
}
