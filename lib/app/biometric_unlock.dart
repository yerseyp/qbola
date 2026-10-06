import 'dart:convert';
import 'dart:typed_data';

// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica (no se puede usar
// un formal inicializador para un campo privado en parámetros con nombre).
// ignore_for_file: prefer_initializing_formals

import 'package:local_auth/local_auth.dart';
import 'package:qbola/domain/contracts/key_store.dart';
import 'package:qbola/domain/models/pin.dart';

/// Desbloqueo rápido con biometría (huella/rostro).
///
/// **Cómo funciona y qué garantiza.** El vault de identidad se cifra con una
/// clave derivada del PIN: sin el PIN no se puede abrir. Para poder desbloquear
/// con biometría, Qbolá guarda el PIN **envuelto por la clave AES del
/// Keystore/TEE** del dispositivo (el mismo mecanismo que ya custodia la DMK,
/// bajo el alias `qbola.biometric_pin`) y la biometría actúa como **barrera de
/// acceso**: hasta que el sistema no autentica al usuario, Qbolá no lee el PIN
/// ni lo usa.
///
/// Es el patrón habitual en apps de mensajería. **No** cambia el formato del
/// vault ni sustituye a la criptografía de la identidad: el PIN sigue siendo el
/// secreto que abre el vault, y el hardware protege su copia en reposo.
final class BiometricUnlock {
  BiometricUnlock({required KeyStore keyStore, LocalAuthentication? auth})
    : _keyStore = keyStore,
      _auth = auth ?? LocalAuthentication();

  final KeyStore _keyStore;
  final LocalAuthentication _auth;

  /// Texto que acompaña al aviso del sistema.
  static const String _reason = 'Desbloquea Qbolá con tu huella o rostro';

  /// Indica si el dispositivo tiene biometría utilizable (soporte + enrolada).
  Future<bool> isAvailable() async {
    try {
      if (!await _auth.isDeviceSupported()) {
        return false;
      }
      final List<BiometricType> enrolled = await _auth.getAvailableBiometrics();
      return enrolled.isNotEmpty;
    } on Object {
      return false;
    }
  }

  /// Indica si hay un PIN guardado para el desbloqueo rápido.
  Future<bool> isEnabled() async {
    try {
      return await _keyStore.loadMasterKey() != null;
    } on Object {
      return false;
    }
  }

  /// Pide biometría y, si el usuario acepta, guarda [pin] para el desbloqueo
  /// rápido. Devuelve `false` si cancela, falla la autenticación o el Keystore
  /// no está disponible.
  Future<bool> enable(Pin pin) async {
    if (!await _prompt()) {
      return false;
    }
    return store(pin);
  }

  /// Guarda [pin] **sin** volver a pedir biometría.
  ///
  /// Se usa al cambiar el PIN cuando el desbloqueo rápido ya estaba activo: el
  /// usuario acaba de autenticarse en el diálogo del PIN.
  Future<bool> store(Pin pin) async {
    try {
      await _keyStore.storeMasterKey(pin.bytes);
      return true;
    } on Object {
      return false;
    }
  }

  /// Olvida el PIN guardado.
  Future<void> disable() async {
    try {
      await _keyStore.deleteMasterKey();
    } on Object {
      // Best-effort: si no se puede borrar, no bloqueamos el desactivado.
    }
  }

  /// Autentica con biometría y devuelve el PIN guardado.
  ///
  /// `null` si el usuario cancela, falla la autenticación o no hay PIN.
  Future<Pin?> unlock() async {
    if (!await _prompt()) {
      return null;
    }
    final Uint8List? bytes;
    try {
      bytes = await _keyStore.loadMasterKey();
    } on Object {
      return null;
    }
    if (bytes == null) {
      return null;
    }
    try {
      return Pin(utf8.decode(bytes));
    } on Object {
      return null;
    }
  }

  /// Muestra el aviso biométrico del sistema. `false` si no se autentica.
  Future<bool> _prompt() async {
    try {
      return await _auth.authenticate(
        localizedReason: _reason,
        biometricOnly: true,
        persistAcrossBackgrounding: true,
      );
    } on Object {
      return false;
    }
  }
}
