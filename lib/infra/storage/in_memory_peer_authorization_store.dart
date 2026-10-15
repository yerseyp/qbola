import 'package:qbola/domain/contracts/peer_authorization_store.dart';
import 'package:qbola/domain/models/nearby_authorization.dart';
import 'package:qbola/domain/models/pin.dart';

/// [PeerAuthorizationStore] en memoria (tests y escritorio).
///
/// No persiste entre sesiones ni cifra: la custodia cifrada real es
/// `FilePeerAuthorizationStore`.
final class InMemoryPeerAuthorizationStore implements PeerAuthorizationStore {
  List<NearbyPeerAuthorization>? _items;

  @override
  Future<bool> exists() async => _items != null;

  @override
  Future<bool> requiresPin() async => false;

  @override
  Future<void> save(
    List<NearbyPeerAuthorization> authorizations, {
    Pin? pin,
  }) async {
    _items = List<NearbyPeerAuthorization>.unmodifiable(authorizations);
  }

  @override
  Future<List<NearbyPeerAuthorization>?> load({Pin? pin}) async => _items;

  @override
  Future<void> delete() async {
    _items = null;
  }
}
