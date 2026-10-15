// P0.1 · La política de ACK es una decisión explícita por lista blanca.
//
// Esta suite fija la tabla congelada: qué errores se acusan (permanentes y
// estructurales), cuáles quedan en cuarentena y cuáles NO se acusan nunca
// (almacenamiento, claves, cripto ambiguo, red o desconocidos).

import 'dart:async';

import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/core/errors/envelope_ack_policy.dart';
import 'package:test/test.dart';

void main() {
  group('envelopeAckDecisionFor — lista blanca congelada (P0.1)', () {
    test('ACK: permanente y estructural', () {
      const List<DomainError> ack = <DomainError>[
        NotAddressedToMe('x'),
        EnvelopeExpired('x'),
        DuplicateEnvelope('x'),
        EnvelopeTooLarge('x'),
        ContactBlocked('x'),
        InvalidEnvelope('x'),
        InvalidPayload('x'),
      ];
      for (final DomainError error in ack) {
        expect(
          envelopeAckDecisionFor(error),
          EnvelopeAckDecision.ack,
          reason: '${error.runtimeType} debería acusarse',
        );
      }
    });

    test('Cuarentena: podría volverse entregable (P0.2)', () {
      const List<DomainError> quarantine = <DomainError>[
        SignatureInvalid('x'),
        DecryptionFailed('x'),
        UnsupportedVersion('x'),
        UnsupportedFlags('x'),
        ClockSkewExceeded('x'),
      ];
      for (final DomainError error in quarantine) {
        expect(
          envelopeAckDecisionFor(error),
          EnvelopeAckDecision.quarantine,
          reason: '${error.runtimeType} debería quedar en cuarentena',
        );
      }
    });

    test('NO ACK: almacenamiento, claves, cripto ambiguo y desconocidos', () {
      final List<Object> hold = <Object>[
        // Cripto ambiguo (no claramente estructural).
        const LowOrderKey('x'),
        // Almacenamiento / claves / integridad.
        const StorageFailure('x'),
        const KeyStoreUnavailable('x'),
        const IntegrityFailure('x'),
        const VaultUnlockFailed('x'),
        const PinRequired('x'),
        const TransportUnavailable('x'),
        const PolicyBlocked('x'),
        // Otros errores de protocolo NO incluidos en la lista blanca.
        const UnknownSender('x'),
        const DuplicateMessage('x'),
        const MessageExpired('x'),
        const HopLimitExceeded('x'),
        const InvalidIdentity('x'),
        const InvalidContact('x'),
        const InvalidMessage('x'),
        // Errores que NO son de dominio: DB, red, timeout, proceso muerto.
        Exception('fallo de base de datos'),
        StateError('proceso muerto'),
        TimeoutException('timeout'),
        'error desconocido',
      ];
      for (final Object error in hold) {
        expect(
          envelopeAckDecisionFor(error),
          EnvelopeAckDecision.hold,
          reason: '${error.runtimeType} NO debería acusarse',
        );
      }
    });

    test('el conjunto de clases que acusan es exactamente el congelado', () {
      const List<DomainError> all = <DomainError>[
        InvalidIdentity(''),
        InvalidContact(''),
        InvalidMessage(''),
        InvalidEnvelope(''),
        MessageExpired(''),
        DuplicateMessage(''),
        ContactBlocked(''),
        TransportUnavailable(''),
        PolicyBlocked(''),
        StorageFailure(''),
        KeyStoreUnavailable(''),
        IntegrityFailure(''),
        VaultUnlockFailed(''),
        PinRequired(''),
        UnsupportedVersion(''),
        UnsupportedFlags(''),
        EnvelopeTooLarge(''),
        NotAddressedToMe(''),
        EnvelopeExpired(''),
        ClockSkewExceeded(''),
        HopLimitExceeded(''),
        DuplicateEnvelope(''),
        UnknownSender(''),
        SignatureInvalid(''),
        LowOrderKey(''),
        DecryptionFailed(''),
        InvalidPayload(''),
      ];
      final Set<String> actualAck = all
          .where(
            (DomainError e) =>
                envelopeAckDecisionFor(e) == EnvelopeAckDecision.ack,
          )
          .map((DomainError e) => e.runtimeType.toString())
          .toSet();
      expect(actualAck, <String>{
        'NotAddressedToMe',
        'EnvelopeExpired',
        'DuplicateEnvelope',
        'EnvelopeTooLarge',
        'ContactBlocked',
        'InvalidEnvelope',
        'InvalidPayload',
      });
    });
  });
}
