// Resolución determinista de llamadas cruzadas (*glare*, C17).
//
// Dart puro: **no** conoce `CallController`, WebRTC ni Supabase. Decide, con las
// claves públicas de firma de ambos extremos, qué llamada sobrevive cuando dos
// pares se llaman a la vez. La decisión es **idéntica en ambos dispositivos y sin
// servidor**.

import 'dart:typed_data';

import 'package:qbola/domain/call/call_state_machine.dart';

/// Resultado del desempate de *glare*.
enum GlareDecision {
  /// No hay *glare*: claves iguales (misma identidad, caso imposible en la
  /// práctica). No se convierte esa anomalía en una decisión arbitraria.
  none,

  /// La clave local es mayor: **gana** y conserva su llamada saliente.
  win,

  /// La clave local es menor: **pierde** y adopta la llamada entrante.
  lose,
}

/// Acción ante una invitación entrante (`ring`/`offer`).
enum InvitationAction {
  /// Adoptarla como llamada entrante (`idle`/terminal → `ringing`).
  adopt,

  /// *Glare* ganado: **ignorar** la invitación; la saliente continúa.
  ///
  /// El ganador **no** responde `busy`: el perdedor cancelará su propio intento.
  ignoreKeepOutgoing,

  /// *Glare* perdido: cancelar la saliente y adoptar esta llamada.
  abandonAndAdopt,

  /// Ya hay una llamada que **no** se puede reemplazar: responder `busy`.
  busy,
}

/// Compara dos claves de firma byte a byte (**sin signo**): 0, <0 o >0.
int compareSigningKeys(Uint8List a, Uint8List b) {
  final int min = a.length < b.length ? a.length : b.length;
  for (int i = 0; i < min; i++) {
    final int diff = a[i] - b[i];
    if (diff != 0) {
      return diff;
    }
  }
  return a.length - b.length;
}

/// Decide el desempate comparando las claves públicas de firma (**mayor gana**).
///
/// Ambos extremos poseen *ambas* claves (la remota, autenticada por la firma
/// Ed25519 de la señal), así que llegan a la **misma** decisión sin coordinarse.
/// Claves iguales → [GlareDecision.none].
GlareDecision resolveGlare({
  required Uint8List localSigningKey,
  required Uint8List remoteSigningKey,
}) {
  final int cmp = compareSigningKeys(localSigningKey, remoteSigningKey);
  if (cmp == 0) {
    return GlareDecision.none;
  }
  return cmp > 0 ? GlareDecision.win : GlareDecision.lose;
}

/// Política completa ante una invitación entrante, según el estado local.
///
/// - `outgoing` con **otro** `callId` → *glare* (gana/ignora o pierde/adopta).
/// - `outgoing` con el **mismo** `callId` → `busy` (eco; **no** es *glare*).
/// - `idle` o terminal → `adopt` (llamada nueva; el mismo `callId` ya lo filtró
///   el anti-replay).
/// - `ringing`/`connecting`/`connected`/`ending` → `busy` (no reemplazable).
InvitationAction resolveInvitation({
  required CallState state,
  required bool sameCallId,
  required Uint8List localSigningKey,
  required Uint8List remoteSigningKey,
}) {
  if (state == CallState.outgoing) {
    if (sameCallId) {
      return InvitationAction.busy;
    }
    return switch (resolveGlare(
      localSigningKey: localSigningKey,
      remoteSigningKey: remoteSigningKey,
    )) {
      GlareDecision.lose => InvitationAction.abandonAndAdopt,
      GlareDecision.win || GlareDecision.none =>
        InvitationAction.ignoreKeepOutgoing,
    };
  }
  if (state == CallState.idle || state.isTerminal) {
    return InvitationAction.adopt;
  }
  return InvitationAction.busy;
}
