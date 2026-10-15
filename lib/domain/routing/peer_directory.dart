// El parámetro de inyección usa nombre público y el campo se mantiene privado;
// el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/peer_ref.dart';

/// Directorio de peers cercanos descubiertos, con vigencia (C9.5).
///
/// Traduce una **identidad** a la **dirección de transporte** por la que se la
/// vio por última vez. Lo alimenta `DiscoveryService.discovered` (C9.2) y lo
/// consulta el `TransportManager` para dirigir un envío por el transporte
/// Nearby (LAN/BLE): sin una dirección conocida, un transporte que necesita
/// direccionamiento no puede usarse.
///
/// Lógica **pura**: no descubre ni envía; solo recuerda, refresca y expira.
final class PeerDirectory {
  PeerDirectory({required Clock clock}) : _clock = clock;

  final Clock _clock;
  final Map<String, DiscoveredPeer> _byIdentity = <String, DiscoveredPeer>{};

  /// Número de peers vigentes (poda antes de contar).
  int get length {
    prune();
    return _byIdentity.length;
  }

  /// Registra (o refresca) un [peer] descubierto.
  ///
  /// Ignora peers sin identidad o ya expirados, y no retrocede a un avistamiento
  /// más antiguo que el guardado.
  void observe(DiscoveredPeer peer) {
    final IdentityId? id = peer.peer.identityId;
    if (id == null) {
      return;
    }
    final DateTime now = _clock.now();
    if (peer.isExpired(now)) {
      return;
    }
    final DiscoveredPeer? current = _byIdentity[id.value];
    if (current == null || !peer.seenAt.isBefore(current.seenAt)) {
      _byIdentity[id.value] = peer;
    }
  }

  /// Dirección vigente de [identity], o `null` si no se conoce o expiró.
  PeerRef? resolve(IdentityId identity) {
    final DiscoveredPeer? peer = _byIdentity[identity.value];
    if (peer == null) {
      return null;
    }
    if (peer.isExpired(_clock.now())) {
      _byIdentity.remove(identity.value);
      return null;
    }
    return peer.peer;
  }

  /// Elimina los peers caducados.
  void prune() {
    final DateTime now = _clock.now();
    _byIdentity.removeWhere((_, DiscoveredPeer peer) => peer.isExpired(now));
  }

  /// Vacía el directorio.
  void clear() => _byIdentity.clear();
}
