import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/domain/chat/voice_record_policy.dart';

/// Las cuatro reglas del gesto de grabación estilo WhatsApp: mantener para
/// grabar, soltar para enviar, deslizar a la izquierda para borrar y hacia
/// arriba para bloquear.
void main() {
  group('deslizar a la izquierda (borrar)', () {
    test('lo suficiente cancela', () {
      expect(
        voiceRecordCancels(dx: -kVoiceRecordCancelDx, locked: false),
        isTrue,
      );
      expect(
        voiceRecordCancels(dx: -(kVoiceRecordCancelDx + 30), locked: false),
        isTrue,
      );
    });

    test('un poco no cancela', () {
      expect(voiceRecordCancels(dx: -10, locked: false), isFalse);
      expect(voiceRecordCancels(dx: 40, locked: false), isFalse);
    });

    test('una grabación bloqueada ya no se cancela con el dedo', () {
      expect(voiceRecordCancels(dx: -500, locked: true), isFalse);
    });
  });

  group('deslizar hacia arriba (bloquear)', () {
    test('lo suficiente bloquea', () {
      expect(voiceRecordLocks(dy: -kVoiceRecordLockDy), isTrue);
      expect(voiceRecordLocks(dy: -(kVoiceRecordLockDy + 20)), isTrue);
    });

    test('un poco no bloquea', () {
      expect(voiceRecordLocks(dy: -10), isFalse);
      expect(voiceRecordLocks(dy: 50), isFalse);
    });
  });

  group('soltar el dedo', () {
    test('envía cuando no se canceló ni bloqueó', () {
      expect(
        voiceRecordRelease(
          locked: false,
          cancelling: false,
          elapsed: const Duration(seconds: 3),
        ),
        VoiceRecordRelease.send,
      );
    });

    test('descarta si el gesto canceló', () {
      expect(
        voiceRecordRelease(
          locked: false,
          cancelling: true,
          elapsed: const Duration(seconds: 3),
        ),
        VoiceRecordRelease.discard,
      );
    });

    test('un toque demasiado corto descarta (no manda una nota vacía)', () {
      expect(
        voiceRecordRelease(
          locked: false,
          cancelling: false,
          elapsed: const Duration(milliseconds: 300),
        ),
        VoiceRecordRelease.discard,
      );
    });

    test('con la grabación bloqueada, sigue en curso', () {
      expect(
        voiceRecordRelease(
          locked: true,
          cancelling: false,
          elapsed: const Duration(seconds: 5),
        ),
        VoiceRecordRelease.keep,
      );
    });
  });
}
