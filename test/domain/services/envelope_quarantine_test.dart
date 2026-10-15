// P0.2 · Motor de cuarentena local de sobres (políticas, sin cripto).
//
// Fija las decisiones aprobadas: sin evicción destructiva (si no hay cupo → no
// se guarda), rate limit 16/hora, cupos global y por emisor, TTL, aislamiento
// por identidad y revalidación acotada (una vez por build).

import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/contracts/quarantine_repository.dart';
import 'package:qbola/domain/models/envelope_constants.dart' show kMaxEnvelopeBytes;
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/quarantined_envelope.dart';
import 'package:qbola/domain/services/envelope_quarantine.dart';

/// Repositorio en memoria con fallos inyectables.
final class _FakeRepo implements QuarantineRepository {
  final Map<String, QuarantinedEnvelope> items = <String, QuarantinedEnvelope>{};
  bool failAll = false;

  void _guard() {
    if (failAll) {
      throw const StorageFailure('repositorio no disponible');
    }
  }

  @override
  Future<void> save(QuarantinedEnvelope item) async {
    _guard();
    items[item.id.value] = item;
  }

  @override
  Future<void> update(QuarantinedEnvelope item) async {
    _guard();
    items[item.id.value] = item;
  }

  @override
  Future<List<QuarantinedEnvelope>> all() async {
    _guard();
    return items.values.toList(growable: false);
  }

  @override
  Future<void> delete(EnvelopeId id) async => items.remove(id.value);

  @override
  Future<void> deleteExpired(DateTime now) async {
    items.removeWhere(
      (_, QuarantinedEnvelope i) => !i.quarantineExpiresAt.isAfter(now),
    );
  }

  @override
  Future<void> clear() async => items.clear();
}

void main() {
  late FakeClock clock;
  late _FakeRepo repo;

  final Uint8List payload = Uint8List.fromList(List<int>.filled(128, 7));

  QuarantinedEnvelope item({
    required String id,
    int size = 128,
    String? sender,
    DateTime? firstSeenAt,
    DateTime? quarantineExpiresAt,
    String identity = 'me',
    int lastRetryBuild = 0,
    int appBuild = 0,
    String reason = 'SignatureInvalid',
  }) => QuarantinedEnvelope(
    id: EnvelopeId(id),
    payload: Uint8List.fromList(List<int>.filled(size, 1)),
    reason: reason,
    senderHint: sender,
    envelopeExpiresAt: null,
    firstSeenAt: firstSeenAt ?? clock.now(),
    lastAttemptAt: firstSeenAt ?? clock.now(),
    attempts: 0,
    appBuild: appBuild,
    lastRetryBuild: lastRetryBuild,
    identityFingerprint: identity,
    quarantineExpiresAt:
        quarantineExpiresAt ?? clock.now().add(const Duration(days: 1)),
  );

  EnvelopeQuarantine engine({int appBuild = 0, String identity = 'me'}) =>
      EnvelopeQuarantine(
        repository: repo,
        clock: clock,
        appBuild: appBuild,
        identityFingerprint: identity,
      );

  setUp(() {
    clock = FakeClock(DateTime.utc(2026, 1, 1, 12));
    repo = _FakeRepo();
  });

  group('put — custodia', () {
    test('guarda el sobre y confirma la custodia (→ habilita ACK)', () async {
      final bool stored = await engine().put(
        id: const EnvelopeId('env-1'),
        payload: payload,
        reason: 'SignatureInvalid',
        senderHint: 'peer-a',
        envelopeExpiresAt: clock.now().add(const Duration(hours: 2)),
      );
      expect(stored, isTrue);
      expect(repo.items, hasLength(1));
      final QuarantinedEnvelope saved = repo.items['env-1']!;
      expect(saved.sizeBytes, payload.length);
      expect(saved.reason, 'SignatureInvalid');
    });

    test('payload vacío o fuera de protocolo → no custodia', () async {
      expect(
        await engine().put(
          id: const EnvelopeId('e'),
          payload: Uint8List(0),
          reason: 'x',
        ),
        isFalse,
      );
      expect(
        await engine().put(
          id: const EnvelopeId('e'),
          payload: Uint8List(kMaxEnvelopeBytes + 1),
          reason: 'x',
        ),
        isFalse,
      );
      expect(repo.items, isEmpty);
    });

    test('fallo de almacenamiento → no custodia (false)', () async {
      repo.failAll = true;
      expect(
        await engine().put(
          id: const EnvelopeId('e'),
          payload: payload,
          reason: 'x',
        ),
        isFalse,
      );
    });
  });

  group('límites — SIN evicción destructiva', () {
    test('cupo global de cantidad: no guarda y NO borra lo existente', () async {
      for (var i = 0; i < kQuarantineMaxItems; i++) {
        repo.items['old-$i'] = item(
          id: 'old-$i',
          firstSeenAt: clock.now().subtract(const Duration(hours: 2)),
        );
      }
      final bool stored = await engine().put(
        id: const EnvelopeId('new'),
        payload: payload,
        reason: 'x',
      );
      expect(stored, isFalse);
      expect(repo.items, hasLength(kQuarantineMaxItems));
      expect(repo.items.containsKey('old-0'), isTrue); // nada se evicta
      expect(repo.items.containsKey('new'), isFalse);
    });

    test('cupo global de bytes: no guarda', () async {
      repo.items['big'] = item(
        id: 'big',
        size: kQuarantineMaxBytes,
        firstSeenAt: clock.now().subtract(const Duration(hours: 2)),
      );
      expect(
        await engine().put(
          id: const EnvelopeId('new'),
          payload: payload,
          reason: 'x',
        ),
        isFalse,
      );
      expect(repo.items.containsKey('big'), isTrue);
    });

    test('cupo por emisor (cantidad) contiene a un remitente abusivo', () async {
      for (var i = 0; i < kQuarantineMaxItemsPerSender; i++) {
        repo.items['s-$i'] = item(id: 's-$i', sender: 'abuser');
      }
      expect(
        await engine().put(
          id: const EnvelopeId('new'),
          payload: payload,
          reason: 'x',
          senderHint: 'abuser',
        ),
        isFalse,
      );
      // Otro emisor distinto todavía entra.
      expect(
        await engine().put(
          id: const EnvelopeId('ok'),
          payload: payload,
          reason: 'x',
          senderHint: 'otro',
        ),
        isTrue,
      );
    });

    test('rate limit: 16 entradas nuevas por hora', () async {
      final EnvelopeQuarantine q = engine();
      for (var i = 0; i < kQuarantineMaxNewPerHour; i++) {
        expect(
          await q.put(
            id: EnvelopeId('r-$i'),
            payload: payload,
            reason: 'x',
          ),
          isTrue,
          reason: 'la entrada #$i entra',
        );
      }
      // La #17 en la misma hora se rechaza (no se guarda).
      expect(
        await q.put(id: const EnvelopeId('r-17'), payload: payload, reason: 'x'),
        isFalse,
      );
      expect(q.rateLimited, 1);
      expect(repo.items, hasLength(kQuarantineMaxNewPerHour));
    });
  });

  group('TTL y purga', () {
    test('retención = min(TTL del sobre, 7 días)', () async {
      Future<QuarantinedEnvelope> putAndRead(DateTime? envelopeExpiresAt) async {
        final EnvelopeQuarantine q = engine();
        await q.put(
          id: const EnvelopeId('ret'),
          payload: payload,
          reason: 'x',
          envelopeExpiresAt: envelopeExpiresAt,
        );
        return (await q.list()).single;
      }

      final QuarantinedEnvelope short = await putAndRead(
        clock.now().add(const Duration(hours: 2)),
      );
      expect(short.quarantineExpiresAt, clock.now().add(const Duration(hours: 2)));

      final QuarantinedEnvelope far = await putAndRead(
        clock.now().add(const Duration(days: 30)),
      );
      expect(
        far.quarantineExpiresAt,
        clock.now().add(kQuarantineMaxRetention),
      );

      final QuarantinedEnvelope unknown = await putAndRead(null);
      expect(
        unknown.quarantineExpiresAt,
        clock.now().add(kQuarantineMaxRetention),
      );
    });

    test('purgeExpired elimina lo expirado', () async {
      repo.items['old'] = item(
        id: 'old',
        quarantineExpiresAt: clock.now().subtract(const Duration(minutes: 1)),
      );
      repo.items['live'] = item(
        id: 'live',
        quarantineExpiresAt: clock.now().add(const Duration(hours: 1)),
      );
      await engine().purgeExpired();
      expect(repo.items.keys, <String>['live']);
    });
  });

  group('revalidate — explícito y acotado', () {
    test(
      'reintenta solo lo elegible (identidad actual y build anterior)',
      () async {
        repo.items['mine'] = item(id: 'mine', identity: 'me', lastRetryBuild: 0);
        repo.items['same-build'] = item(
          id: 'same-build',
          identity: 'me',
          lastRetryBuild: 5,
        );
        repo.items['other-identity'] = item(
          id: 'other-identity',
          identity: 'otra',
          lastRetryBuild: 0,
        );

        final List<String> seen = <String>[];
        final QuarantineRevalidationReport report = await engine(appBuild: 5)
            .revalidate((QuarantinedEnvelope i) async {
              seen.add(i.id.value);
              return QuarantineRetryOutcome.keep;
            });

        expect(seen, <String>['mine']);
        expect(report.attempted, 1);
        expect(report.kept, 1);
        // El de otra identidad queda aislado: ni reintentado ni borrado.
        expect(repo.items.containsKey('other-identity'), isTrue);
        // El reintentado actualiza su marca de build (no se repite hasta la próxima).
        expect(repo.items['mine']!.lastRetryBuild, 5);
        expect(repo.items['mine']!.attempts, 1);
      },
    );

    test('recovered y dead se borran; keep se conserva', () async {
      repo.items['rec'] = item(id: 'rec', lastRetryBuild: 0);
      repo.items['dead'] = item(id: 'dead', lastRetryBuild: 0);
      repo.items['keep'] = item(id: 'keep', lastRetryBuild: 0);

      final QuarantineRevalidationReport report = await engine(appBuild: 9)
          .revalidate(
            (QuarantinedEnvelope i) async => switch (i.id.value) {
              'rec' => QuarantineRetryOutcome.recovered,
              'dead' => QuarantineRetryOutcome.dead,
              _ => QuarantineRetryOutcome.keep,
            },
          );
      expect(report.recovered, 1);
      expect(report.dead, 1);
      expect(report.kept, 1);
      expect(repo.items.keys, <String>['keep']);
    });

    test('si el reproceso lanza, se conserva (keep)', () async {
      repo.items['boom'] = item(id: 'boom', lastRetryBuild: 0);
      final QuarantineRevalidationReport report = await engine(appBuild: 3)
          .revalidate((QuarantinedEnvelope i) async => throw StateError('boom'));
      expect(report.kept, 1);
      expect(repo.items.containsKey('boom'), isTrue);
    });
  });

  group('ráfagas — atomicidad de los límites', () {
    test('17 put concurrentes: exactamente 16 se custodian y 1 se rechaza',
        () async {
      final EnvelopeQuarantine q = engine();
      final List<bool> results = await Future.wait(
        List<Future<bool>>.generate(
          17,
          (int i) => q.put(
            id: EnvelopeId('burst-$i'),
            payload: payload,
            reason: 'x',
          ),
        ),
      );
      expect(results.where((bool ok) => ok).length, kQuarantineMaxNewPerHour);
      expect(repo.items, hasLength(kQuarantineMaxNewPerHour));
      expect(q.rateLimited, 1);
    });

    test('ráfaga contra el cupo global: no supera el máximo', () async {
      // 63 elementos antiguos (no cuentan para el rate limit).
      for (var i = 0; i < kQuarantineMaxItems - 1; i++) {
        repo.items['old-$i'] = item(
          id: 'old-$i',
          firstSeenAt: clock.now().subtract(const Duration(hours: 2)),
        );
      }
      final EnvelopeQuarantine q = engine();
      final List<bool> results = await Future.wait(
        List<Future<bool>>.generate(
          5,
          (int i) => q.put(
            id: EnvelopeId('burst-$i'),
            payload: payload,
            reason: 'x',
          ),
        ),
      );
      // Exactamente uno entra (llega al cupo); el resto se rechaza.
      expect(results.where((bool ok) => ok).length, 1);
      expect(repo.items, hasLength(kQuarantineMaxItems));
    });
  });
}
