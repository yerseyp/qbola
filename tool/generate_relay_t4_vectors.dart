// Vectores para T4 (P2.2 Paso 3.3): claves, hints, identityId y firmas Ed25519
// sobre el mensaje canónico. Se usan para verificar que pgsodium (SQL) coincide
// con la criptografía del protocolo (libsodium/Dart).
//
// Uso: dart run tool/generate_relay_t4_vectors.dart
//
// ignore_for_file: avoid_print

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/core/codec/base32.dart';
import 'package:qbola/domain/identity/identity_factory.dart';
import 'package:qbola/domain/identity/identity_material.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/codec/envelope_service.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';

String? _resolveLibsodium() {
  if (!Platform.isWindows) {
    return null;
  }
  for (final String p in <String>[
    'tool/libsodium/windows/Release/v143/libsodium.dll',
    'tool/libsodium/windows/Release/v142/libsodium.dll',
  ]) {
    if (File(p).existsSync()) {
      return p;
    }
  }
  return null;
}

Uint8List _seed(int base) => Uint8List.fromList(
  List<int>.generate(kIdentityRootSeedBytes, (int i) => (base + i) & 0xFF),
);

String _hex(List<int> bytes) =>
    bytes.map((int b) => b.toRadixString(16).padLeft(2, '0')).join();

Uint8List _repeat(int byte, int length) =>
    Uint8List.fromList(List<int>.filled(length, byte));

/// `msg = "qbl1-relay-reg|v1|" ‖ nonce ‖ "|" ‖ deviceId ‖ "|" ‖ uid`
Uint8List _canonical(Uint8List nonce, String deviceId, String uid) =>
    Uint8List.fromList(<int>[
      ...utf8.encode('qbl1-relay-reg|v1|'),
      ...nonce,
      ...utf8.encode('|'),
      ...utf8.encode(deviceId),
      ...utf8.encode('|'),
      ...utf8.encode(uid),
    ]);

Future<void> main() async {
  final crypto = LibsodiumCryptoProvider(
    await loadSodiumSumo(libraryPath: _resolveLibsodium()),
  );
  final factory = IdentityFactory(
    crypto: crypto,
    clock: const SystemClock(),
  );
  final envelopes = EnvelopeService(
    crypto: crypto,
    clock: const SystemClock(),
  );

  final IdentityMaterial a = factory.fromRootSeed(
    rootSeed: _seed(1),
    alias: Alias('alice'),
  );
  final IdentityMaterial b = factory.fromRootSeed(
    rootSeed: _seed(100),
    alias: Alias('bob'),
  );

  final String deviceA1 = crockfordBase32Encode(_repeat(0xA1, 16));
  final String deviceA2 = crockfordBase32Encode(_repeat(0xA2, 16));
  final String deviceA3 = crockfordBase32Encode(_repeat(0xA3, 16));
  final String deviceB1 = crockfordBase32Encode(_repeat(0xB1, 16));

  const String uidA1 = '11111111-1111-1111-1111-111111111111';
  const String uidA2 = '11111111-1111-1111-1111-111111111112';
  const String uidB1 = '22222222-2222-2222-2222-222222222222';
  const String uidWrong = '99999999-9999-9999-9999-999999999999';

  final Uint8List n1 = _repeat(0x11, 32);
  final Uint8List n2 = _repeat(0x22, 32);
  final Uint8List n3 = _repeat(0x33, 32);
  final Uint8List n4 = _repeat(0x44, 32);
  final Uint8List n5 = _repeat(0x55, 32);
  final Uint8List n6 = _repeat(0x66, 32);

  Uint8List sign(
    IdentityMaterial m,
    Uint8List nonce,
    String device,
    String uid,
  ) => crypto.sign(
    message: _canonical(nonce, device, uid),
    secretKey: m.signingSecretKey,
  );

  void out(String label, Object value) => print('$label=$value');

  print('----- IDENTIDADES -----');
  out('pub_a', _hex(a.identity.signingKey.bytes));
  out('pub_b', _hex(b.identity.signingKey.bytes));
  // clave privada SOLO para el smoke test de T4 (identidad de prueba, semilla pública)
  out('sk_a', _hex(a.signingSecretKey));
  out('id_a', a.identity.id.value);
  out('id_b', b.identity.id.value);
  out('hint_a', _hex(envelopes.deriveHint(a.identity.signingKey)));
  out('hint_b', _hex(envelopes.deriveHint(b.identity.signingKey)));

  print('----- DEVICE IDS -----');
  out('dev_a1', deviceA1);
  out('dev_a2', deviceA2);
  out('dev_a3', deviceA3);
  out('dev_b1', deviceB1);

  print('----- NONCES -----');
  out('n1', _hex(n1));
  out('n2', _hex(n2));
  out('n3', _hex(n3));
  out('n4', _hex(n4));
  out('n5', _hex(n5));
  out('n6', _hex(n6));

  print('----- FIRMAS -----');
  out('sig_a1_ok', _hex(sign(a, n1, deviceA1, uidA1)));
  out('sig_a2_ok', _hex(sign(a, n2, deviceA2, uidA2)));
  out('sig_b1_ok', _hex(sign(b, n3, deviceB1, uidB1)));
  out('sig_a1_wrong_uid', _hex(sign(a, n1, deviceA1, uidWrong)));
  out('sig_b1_dev_conflict', _hex(sign(b, n4, deviceA1, uidB1)));
  out('sig_a1_idem', _hex(sign(a, n5, deviceA1, uidA1)));
  out('sig_a3_session_conflict', _hex(sign(a, n6, deviceA3, uidA1)));
}
