import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/infra/call/keyed_task_queue.dart';

void main() {
  group('KeyedTaskQueue (C4: orden de envío por callId)', () {
    test('offer → ICE → ICE se ejecutan en orden aunque tarden distinto', () {
      final KeyedTaskQueue queue = KeyedTaskQueue();
      final List<String> log = <String>[];
      // Duraciones invertidas: el orden debe ser el de encolado, no el de coste.
      final Future<void> offer = queue.add('c1', () async {
        await Future<void>.delayed(const Duration(milliseconds: 30));
        log.add('offer');
      });
      final Future<void> ice1 = queue.add('c1', () async {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        log.add('ice1');
      });
      final Future<void> ice2 = queue.add('c1', () async => log.add('ice2'));
      return Future.wait(<Future<void>>[offer, ice1, ice2]).then((_) {
        expect(log, <String>['offer', 'ice1', 'ice2']);
      });
    });

    test('múltiples ICE concurrentes mantienen el orden de encolado', () async {
      final KeyedTaskQueue queue = KeyedTaskQueue();
      final List<int> log = <int>[];
      final List<Future<void>> futures = <Future<void>>[];
      for (int i = 0; i < 50; i++) {
        futures.add(
          queue.add('c1', () async {
            await Future<void>.delayed(Duration(milliseconds: (30 - i) % 4));
            log.add(i);
          }),
        );
      }
      await Future.wait(futures);
      expect(log, List<int>.generate(50, (int i) => i));
    });

    test('señales concurrentes de la misma llamada se serializan', () async {
      final KeyedTaskQueue queue = KeyedTaskQueue();
      int running = 0;
      int maxConcurrent = 0;
      final List<Future<void>> futures = <Future<void>>[];
      for (int i = 0; i < 12; i++) {
        futures.add(
          queue.add('c1', () async {
            running++;
            maxConcurrent = running > maxConcurrent ? running : maxConcurrent;
            await Future<void>.delayed(const Duration(milliseconds: 2));
            running--;
          }),
        );
      }
      await Future.wait(futures);
      expect(maxConcurrent, 1, reason: 'nunca debe haber dos envíos a la vez');
    });

    test('callId distintos no se bloquean entre sí', () async {
      final KeyedTaskQueue queue = KeyedTaskQueue();
      final Completer<void> releaseA = Completer<void>();
      final Completer<void> startedB = Completer<void>();
      final Future<void> a = queue.add('cA', () => releaseA.future);
      final Future<void> b = queue.add('cB', () async => startedB.complete());
      // B arranca sin esperar a que A termine.
      await startedB.future.timeout(const Duration(seconds: 1));
      releaseA.complete();
      await Future.wait(<Future<void>>[a, b]);
    });

    test('un error en una señal no bloquea el resto de la cola', () async {
      final List<Object> errors = <Object>[];
      final KeyedTaskQueue queue = KeyedTaskQueue(
        onError: (Object error) => errors.add(error),
      );
      final List<String> log = <String>[];
      final Future<void> failed = queue.add(
        'c1',
        () async => throw StateError('boom'),
      );
      final Future<void> next = queue.add('c1', () async => log.add('siguiente'));
      await Future.wait(<Future<void>>[failed, next]);
      expect(log, <String>['siguiente']);
      expect(errors.single, isA<StateError>());
    });

    test('un hangup posterior respeta el orden', () async {
      final KeyedTaskQueue queue = KeyedTaskQueue();
      final List<String> log = <String>[];
      final List<Future<void>> futures = <Future<void>>[
        queue.add('c1', () async => log.add('offer')),
        queue.add('c1', () async => log.add('ice')),
        queue.add('c1', () async => log.add('ice')),
        queue.add('c1', () async => log.add('hangup')),
      ];
      await Future.wait(futures);
      expect(log, <String>['offer', 'ice', 'ice', 'hangup']);
    });

    test('remove/clear olvidan las colas sin cancelar lo encolado', () async {
      final KeyedTaskQueue queue = KeyedTaskQueue();
      final List<String> log = <String>[];
      final Future<void> pending = queue.add('c1', () async {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        log.add('terminada');
      });
      queue.remove('c1');
      queue.clear();
      await pending;
      expect(log, <String>['terminada']);
    });
  });
}
