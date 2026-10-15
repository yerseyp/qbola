// C9.3 · Persistencia en memoria de las autorizaciones de peers.

import 'dart:typed_data';

import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/nearby_authorization.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/storage/in_memory_peer_authorization_store.dart';
import 'package:test/test.dart';

Uint8List _key(int seed) =>
    Uint8List.fromList(List<int>.generate(32, (int i) => (seed + i) & 0xFF));

NearbyPeerAuthorization _grant(String id, int seed, {bool allowRelay = false}) =>
    NearbyPeerAuthorization(
      peerId: IdentityId(id),
      signingKey: PublicSigningKey(_key(seed)),
      allowRelay: allowRelay,
      createdAt: DateTime.utc(2026, 1, 1),
    );

void main() {
  test('load es null antes del primer save', () async {
    final store = InMemoryPeerAuthorizationStore();
    expect(await store.exists(), isFalse);
    expect(await store.load(), isNull);
  });

  test('save → load preserva las autorizaciones', () async {
    final store = InMemoryPeerAuthorizationStore();
    final grants = <NearbyPeerAuthorization>[
      _grant('qbl1:a', 1, allowRelay: true),
      _grant('qbl1:b', 2),
    ];
    await store.save(grants);

    expect(await store.exists(), isTrue);
    final loaded = await store.load();
    expect(loaded, grants);
  });

  test('save reemplaza la lista completa', () async {
    final store = InMemoryPeerAuthorizationStore();
    await store.save(<NearbyPeerAuthorization>[_grant('qbl1:a', 1)]);
    await store.save(<NearbyPeerAuthorization>[_grant('qbl1:b', 2)]);

    final loaded = await store.load();
    expect(loaded, hasLength(1));
    expect(loaded!.single.peerId.value, 'qbl1:b');
  });

  test('delete borra el contenedor', () async {
    final store = InMemoryPeerAuthorizationStore();
    await store.save(<NearbyPeerAuthorization>[_grant('qbl1:a', 1)]);
    await store.delete();

    expect(await store.exists(), isFalse);
    expect(await store.load(), isNull);
  });
}
