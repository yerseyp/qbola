// Vectores para 0031/0032 (descubrimiento por @username): tarjetas de identidad
// firmadas y firmas Ed25519 de las operaciones `username_publish` /
// `username_release`. Reutiliza las MISMAS identidades de prueba que T4
// (`tool/generate_relay_t4_vectors.dart`: semillas 1 = alice, 100 = bob) para
// poder verificar en SQL que pgsodium coincide con la criptografía del protocolo.
//
// Uso: dart run tool/generate_username_vectors.dart
//
// ignore_for_file: avoid_print

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/domain/identity/identity_card_codec.dart';
import 'package:qbola/domain/identity/identity_factory.dart';
import 'package:qbola/domain/identity/identity_material.dart';
import 'package:qbola/domain/models/identity.dart';
import 'package:qbola/domain/models/value_types.dart';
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

/// `publish = "qbl1-username|v1|" ‖ normalized ‖ "|" ‖ hex(pub) ‖ "|" ‖ uid`
Uint8List _publishMsg(String normalized, Uint8List pub, String uid) =>
    Uint8List.fromList(
      utf8.encode(
        'qbl1-username|v1|$normalized|${_hex(pub)}|$uid',
      ),
    );

/// `release = "qbl1-username-release|v1|" ‖ normalized ‖ "|" ‖ hex(pub) ‖ "|" ‖ uid`
Uint8List _releaseMsg(String normalized, Uint8List pub, String uid) =>
    Uint8List.fromList(
      utf8.encode(
        'qbl1-username-release|v1|$normalized|${_hex(pub)}|$uid',
      ),
    );

Future<void> main() async {
  final crypto = LibsodiumCryptoProvider(
    await loadSodiumSumo(libraryPath: _resolveLibsodium()),
  );
  final factory = IdentityFactory(crypto: crypto, clock: const SystemClock());
  const cards = IdentityCardCodec();

  final IdentityMaterial a = factory.fromRootSeed(
    rootSeed: _seed(1),
    alias: Alias('alice'),
  );
  final IdentityMaterial b = factory.fromRootSeed(
    rootSeed: _seed(100),
    alias: Alias('bob'),
  );

  const String uidA1 = '11111111-1111-1111-1111-111111111111';
  const String uidB1 = '22222222-2222-2222-2222-222222222222';

  final Uint8List pubA = a.identity.signingKey.bytes;
  final Uint8List pubB = b.identity.signingKey.bytes;

  final IdentityCard cardA = cards.buildCard(
    signingKey: a.identity.signingKey,
    exchangeKey: a.identity.exchangeKey,
    alias: a.identity.alias,
    signingSecretKey: a.signingSecretKey,
    crypto: crypto,
  );
  final IdentityCard cardB = cards.buildCard(
    signingKey: b.identity.signingKey,
    exchangeKey: b.identity.exchangeKey,
    alias: b.identity.alias,
    signingSecretKey: b.signingSecretKey,
    crypto: crypto,
  );

  String signPub(IdentityMaterial m, String norm, String uid) => _hex(
    crypto.sign(message: _publishMsg(norm, pubOf(m), uid), secretKey: m.signingSecretKey),
  );
  String signRel(IdentityMaterial m, String norm, String uid) => _hex(
    crypto.sign(message: _releaseMsg(norm, pubOf(m), uid), secretKey: m.signingSecretKey),
  );

  void out(String label, Object value) => print('$label=$value');

  print('----- IDENTIDADES (mismas que T4) -----');
  out('pub_a', _hex(pubA));
  out('pub_b', _hex(pubB));
  out('card_a', _hex(cards.encode(cardA)));
  out('card_b', _hex(cards.encode(cardB)));

  print('----- FIRMAS publish -----');
  out('sig_a_yersey', signPub(a, 'yersey', uidA1));
  out('sig_b_yersey', signPub(b, 'yersey', uidB1));
  out('sig_a_admin', signPub(a, 'admin', uidA1));
  out('sig_a_ab', signPub(a, 'ab', uidA1));
  out('sig_a_12345', signPub(a, '12345', uidA1));
  out('sig_b_bobito', signPub(b, 'bobito', uidB1));
  out('sig_b_bobby', signPub(b, 'bobby', uidB1));
  out('sig_b_bobby2', signPub(b, 'bobby2', uidB1));
  out('sig_b_bobby3', signPub(b, 'bobby3', uidB1));

  print('----- FIRMAS release -----');
  out('sig_a_rel_yersey', signRel(a, 'yersey', uidA1));
  out('sig_b_rel_bobby2', signRel(b, 'bobby2', uidB1));

  print('----- FIRMA INVÁLIDA (otro mensaje) -----');
  out('sig_a_wrong', signPub(a, 'otracosa', uidA1));
}

Uint8List pubOf(IdentityMaterial m) => m.identity.signingKey.bytes;
