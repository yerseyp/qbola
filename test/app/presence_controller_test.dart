import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/app/presence_controller.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/domain/contracts/presence_service.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/codec/envelope_service.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';

import '../support/crypto_test_support.dart';

/// [PresenceService] falso: responde por hint y registra los latidos.
final class _FakePresence implements PresenceService {
  final Map<String, PresenceSnapshot> byHint = <String, PresenceSnapshot>{};
  final List<String> pings = <String>[];

  /// Número de consultas en lote recibidas (para verificar que N contactos se
  /// piden en **una** sola llamada).
  int batchCalls = 0;

  @override
  Future<void> ping({required String visibility}) async {
    pings.add(visibility);
  }

  @override
  Future<List<PresenceSnapshot?>> ofMany(List<Uint8List> hints) async {
    batchCalls++;
    return hints.map((Uint8List h) => byHint[bytesToHex(h)]).toList();
  }
}

Contact _contact(String id, int seed) => Contact(
  id: ContactId(id),
  alias: Alias('Contacto $id'),
  signingKey: PublicSigningKey(Uint8List.fromList(List<int>.filled(32, seed))),
  exchangeKey: PublicExchangeKey(Uint8List.fromList(List<int>.filled(32, 9))),
  fingerprint: Fingerprint('fp-$id'),
  status: ContactStatus.accepted,
  source: ContactSource.qr,
  addedAt: DateTime.utc(2026, 1, 1),
);

void main() {
  late EnvelopeService envelopes;

  setUpAll(() async {
    final sodium = await loadSodiumSumo(libraryPath: resolveLibsodiumPath());
    envelopes = EnvelopeService(
      crypto: LibsodiumCryptoProvider(sodium),
      clock: FakeClock(DateTime.utc(2026, 1, 1)),
    );
  });

  test('isOnline: solo con presencia compartida y latido reciente', () async {
    final FakeClock clock = FakeClock(DateTime.utc(2026, 1, 1, 12));
    final _FakePresence service = _FakePresence();
    final Contact contact = _contact('c-1', 7);
    final String hint = bytesToHex(envelopes.deriveHint(contact.signingKey));
    service.byHint[hint] = PresenceSnapshot(
      shares: true,
      lastSeenAt: clock.now().toUtc().subtract(const Duration(seconds: 10)),
    );

    final PresenceController controller = PresenceController(
      service: service,
      envelopes: envelopes,
      contacts: () => <Contact>[contact],
      visibility: () => 'contacts',
      clock: clock,
    );

    await controller.refreshNow();
    expect(controller.shares(contact), isTrue);
    expect(controller.isOnline(contact), isTrue);

    // Fuera de la ventana: sigue habiendo «última vez», pero ya no está en línea.
    clock.advance(const Duration(minutes: 3));
    expect(controller.isOnline(contact), isFalse);
    expect(controller.lastSeen(contact), isNotNull);

    controller.dispose();
  });

  test('consulta la presencia de N contactos en una sola llamada', () async {
    final FakeClock clock = FakeClock(DateTime.utc(2026, 1, 1, 12));
    final _FakePresence service = _FakePresence();
    final List<Contact> contacts = <Contact>[
      _contact('c-a', 11),
      _contact('c-b', 12),
      _contact('c-c', 13),
    ];
    for (final Contact contact in contacts) {
      service.byHint[bytesToHex(envelopes.deriveHint(contact.signingKey))] =
          PresenceSnapshot(
            shares: true,
            lastSeenAt: clock.now().toUtc(),
          );
    }

    final PresenceController controller = PresenceController(
      service: service,
      envelopes: envelopes,
      contacts: () => contacts,
      visibility: () => 'contacts',
      clock: clock,
    );

    await controller.refreshNow();
    for (final Contact contact in contacts) {
      expect(controller.shares(contact), isTrue);
      expect(controller.isOnline(contact), isTrue);
    }
    // Tres contactos, una sola consulta.
    expect(service.batchCalls, 1);

    controller.dispose();
  });

  test('visibilidad «nobody»: sin datos de presencia', () async {
    final FakeClock clock = FakeClock(DateTime.utc(2026, 1, 1, 12));
    final _FakePresence service = _FakePresence();
    final Contact contact = _contact('c-2', 8);
    final String hint = bytesToHex(envelopes.deriveHint(contact.signingKey));
    service.byHint[hint] = const PresenceSnapshot(shares: false);

    final PresenceController controller = PresenceController(
      service: service,
      envelopes: envelopes,
      contacts: () => <Contact>[contact],
      visibility: () => 'nobody',
      clock: clock,
    );

    await controller.refreshNow();
    expect(controller.shares(contact), isFalse);
    expect(controller.isOnline(contact), isFalse);
    expect(controller.lastSeen(contact), isNull);

    controller.dispose();
  });

  test('start/stop/pause: latidos con la visibilidad correcta', () async {
    final FakeClock clock = FakeClock(DateTime.utc(2026, 1, 1, 12));
    final _FakePresence service = _FakePresence();
    final PresenceController controller = PresenceController(
      service: service,
      envelopes: envelopes,
      contacts: () => const <Contact>[],
      visibility: () => 'everyone',
      clock: clock,
    );

    controller.start();
    await Future<void>.delayed(Duration.zero);
    expect(service.pings, contains('everyone'));

    await controller.pause();
    expect(service.pings.last, 'everyone');

    controller.start();
    await controller.stop();
    expect(service.pings.last, 'nobody');

    controller.dispose();
  });
}
