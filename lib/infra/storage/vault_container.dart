import 'dart:typed_data';

import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/models/envelope_constants.dart'
    show kKdfContextLocalStorage;
import 'package:qbola/domain/models/pin.dart';

/// Contenedor cifrado compartido por los vaults locales (identidad y contactos).
///
/// Formato: **cabecera autenticada de 80 B** + capa externa cifrada con la clave
/// derivada de la DMK. Opcionalmente, una **capa interna** derivada del PIN
/// (Argon2id). Ver `docs/p1-4-persistencia.md`.
///
/// **PIN opcional (contenedor v2).** Sin PIN, la protección en reposo es la del
/// [KeyStore] respaldado por hardware (Android Keystore / iOS Keychain) y se
/// omite la capa interna. Con PIN, se mantiene la doble envoltura DMK + PIN.
///
/// Compatibilidad: se **leen** contenedores v1 (siempre con PIN) y v2; se
/// **escribe** siempre v2.
final class VaultContainer {
  const VaultContainer(this._crypto);

  final CryptoProvider _crypto;

  /// Longitud de la cabecera autenticada (AAD).
  static const int headerLength = 80;

  /// Versión del contenedor que se escribe.
  static const int currentVersion = 2;

  /// Versión histórica: siempre con PIN.
  static const int legacyVersion = 1;

  static const int _flagPinEnabled = 0x01;
  static const int _saltBytes = 16;
  static const int _aeadTagBytes = 16;
  static const List<int> _magic = <int>[0x51, 0x42, 0x4C, 0x56]; // QBLV

  /// Indica si el contenedor exige PIN para descifrar (valida la cabecera).
  bool requiresPin(Uint8List bytes) => _readHeader(bytes).pinRequired;

  /// Cifra [record] en un contenedor nuevo (v2).
  ///
  /// Con [pin] `null` no se añade capa interna: solo protege la DMK.
  Uint8List seal({
    required Uint8List record,
    required Uint8List dmk,
    required int vaultKeySubKeyId,
    Pin? pin,
  }) {
    final bool pinEnabled = pin != null;
    final Uint8List salt = pinEnabled
        ? _crypto.secureRandomBytes(_saltBytes)
        : Uint8List(_saltBytes);
    final int argonOps = pinEnabled ? _crypto.defaultPasswordOpsLimit : 0;
    final int argonMem = pinEnabled ? _crypto.defaultPasswordMemLimit : 0;
    final Uint8List innerNonce = pinEnabled
        ? _crypto.secureRandomBytes(_crypto.aeadNonceBytes)
        : Uint8List(_crypto.aeadNonceBytes);
    final Uint8List outerNonce = _crypto.secureRandomBytes(
      _crypto.aeadNonceBytes,
    );

    final Uint8List header = _encodeHeader(
      pinEnabled: pinEnabled,
      argonOps: argonOps,
      argonMem: argonMem,
      salt: salt,
      innerNonce: innerNonce,
      outerNonce: outerNonce,
    );

    final Uint8List innerLayer;
    if (pinEnabled) {
      final Uint8List kekPin = _crypto.passwordDeriveKey(
        password: pin.bytes,
        salt: salt,
        opsLimit: argonOps,
        memLimit: argonMem,
        outputLength: 32,
      );
      innerLayer = _crypto.aeadEncrypt(
        plaintext: record,
        key: kekPin,
        nonce: innerNonce,
        aad: header,
      );
    } else {
      innerLayer = record;
    }

    final Uint8List outer = _crypto.aeadEncrypt(
      plaintext: innerLayer,
      key: _vaultKey(dmk, vaultKeySubKeyId),
      nonce: outerNonce,
      aad: header,
    );

    final Uint8List out = Uint8List(header.length + outer.length);
    out.setRange(0, header.length, header);
    out.setRange(header.length, out.length, outer);
    return out;
  }

  /// Descifra el contenedor y devuelve el registro en claro.
  ///
  /// Lanza [PinRequired] si el contenedor exige PIN y [pin] es `null`,
  /// [IntegrityFailure] si la capa DMK no descifra y [VaultUnlockFailed] si el
  /// PIN es incorrecto o el registro está alterado.
  Uint8List open({
    required Uint8List bytes,
    required Uint8List dmk,
    required int vaultKeySubKeyId,
    Pin? pin,
  }) {
    final _Header header = _readHeader(bytes);
    final Uint8List outer = Uint8List.sublistView(bytes, headerLength);

    final Uint8List inner;
    try {
      inner = _crypto.aeadDecrypt(
        ciphertext: outer,
        key: _vaultKey(dmk, vaultKeySubKeyId),
        nonce: header.outerNonce,
        aad: header.bytes,
      );
    } catch (_) {
      throw const IntegrityFailure(
        'la capa DMK no descifra (contenedor corrupto o DMK distinta)',
      );
    }

    if (!header.pinRequired) {
      return inner;
    }
    if (pin == null) {
      throw const PinRequired('el contenedor requiere PIN');
    }
    final Uint8List kekPin = _crypto.passwordDeriveKey(
      password: pin.bytes,
      salt: header.salt,
      opsLimit: header.argonOps,
      memLimit: header.argonMem,
      outputLength: 32,
    );
    try {
      return _crypto.aeadDecrypt(
        ciphertext: inner,
        key: kekPin,
        nonce: header.innerNonce,
        aad: header.bytes,
      );
    } catch (_) {
      throw const VaultUnlockFailed('PIN incorrecto o registro alterado');
    }
  }

  // ---------------------------------------------------------------------------

  Uint8List _vaultKey(Uint8List dmk, int subKeyId) => _crypto.deriveSubKey(
    masterKey: dmk,
    context: kKdfContextLocalStorage,
    subKeyId: subKeyId,
    length: 32,
  );

  Uint8List _encodeHeader({
    required bool pinEnabled,
    required int argonOps,
    required int argonMem,
    required Uint8List salt,
    required Uint8List innerNonce,
    required Uint8List outerNonce,
  }) {
    final Uint8List out = Uint8List(headerLength);
    final ByteData view = ByteData.sublistView(out);
    out.setRange(0, 4, _magic);
    out[4] = currentVersion;
    out[5] = pinEnabled ? _flagPinEnabled : 0;
    // bytes 6..7 (reserved) quedan a cero.
    view.setUint32(8, argonOps, Endian.big);
    view.setUint32(12, argonMem, Endian.big);
    out.setRange(16, 32, salt);
    out.setRange(32, 56, innerNonce);
    out.setRange(56, 80, outerNonce);
    return out;
  }

  _Header _readHeader(Uint8List bytes) {
    if (bytes.length < headerLength + _aeadTagBytes) {
      throw const StorageFailure('contenedor truncado');
    }
    if (bytes[0] != _magic[0] ||
        bytes[1] != _magic[1] ||
        bytes[2] != _magic[2] ||
        bytes[3] != _magic[3]) {
      throw const IntegrityFailure('magic del contenedor no válido');
    }

    final int version = bytes[4];
    final bool pinRequired;
    if (version == legacyVersion) {
      if (bytes[5] != 0 || bytes[6] != 0 || bytes[7] != 0) {
        throw const IntegrityFailure('reserved debe ser 0');
      }
      pinRequired = true;
    } else if (version == currentVersion) {
      final int flags = bytes[5];
      if ((flags & ~_flagPinEnabled) != 0) {
        throw const IntegrityFailure('flags de contenedor no soportados');
      }
      if (bytes[6] != 0 || bytes[7] != 0) {
        throw const IntegrityFailure('reserved debe ser 0');
      }
      pinRequired = (flags & _flagPinEnabled) != 0;
    } else {
      throw StorageFailure('versión de contenedor no soportada: $version');
    }

    final ByteData view = ByteData.sublistView(bytes, 0, headerLength);
    return (
      bytes: Uint8List.sublistView(bytes, 0, headerLength),
      pinRequired: pinRequired,
      argonOps: view.getUint32(8, Endian.big),
      argonMem: view.getUint32(12, Endian.big),
      salt: Uint8List.sublistView(bytes, 16, 32),
      innerNonce: Uint8List.sublistView(bytes, 32, 56),
      outerNonce: Uint8List.sublistView(bytes, 56, 80),
    );
  }
}

/// Cabecera decodificada de un contenedor.
typedef _Header = ({
  Uint8List bytes,
  bool pinRequired,
  int argonOps,
  int argonMem,
  Uint8List salt,
  Uint8List innerNonce,
  Uint8List outerNonce,
});
