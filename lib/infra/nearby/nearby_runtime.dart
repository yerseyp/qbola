// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/core/codec/byte_utils.dart';
import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/contracts/peer_auth_provider.dart';
import 'package:qbola/domain/contracts/peer_authorization_store.dart';
import 'package:qbola/domain/contracts/relay_client.dart';
import 'package:qbola/domain/contracts/transport.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/identity.dart';
import 'package:qbola/domain/models/nearby_authorization.dart';
import 'package:qbola/domain/models/peer_ref.dart';
import 'package:qbola/domain/policy/nearby_authorization_policy.dart';
import 'package:qbola/domain/routing/peer_directory.dart';
import 'package:qbola/domain/services/mesh_dedup.dart';
import 'package:qbola/infra/codec/envelope_codec_v1.dart';
import 'package:qbola/infra/codec/envelope_service.dart';
import 'package:qbola/infra/discovery/datagram_channel.dart';
import 'package:qbola/infra/discovery/lan_discovery_service.dart';
import 'package:qbola/infra/messaging/nearby_gateway.dart';
import 'package:qbola/infra/nearby/contacts_peer_auth_provider.dart';
import 'package:qbola/infra/transport/lan_handshake.dart';
import 'package:qbola/infra/transport/lan_transport.dart';

/// Puerto TCP fijo en el que el transporte LAN escucha (C9.15).
const int kLanListenPort = 45873;

/// Runtime del camino **Nearby/LAN** (C9.15): agrupa el descubrimiento, el
/// directorio de peers, el transporte LAN y el gateway ciego, y mantiene su
/// ciclo de vida.
///
/// Responsabilidades:
/// - **Descubrir** peers y alimentar el [PeerDirectory] (C9.5), aceptando solo
///   identidades **conocidas** (contactos no bloqueados) o explícitamente
///   autorizadas; un anuncio UDP sin relación con un contacto se ignora.
/// - Exponer el [transport] LAN para registrarlo en el `TransportManager`.
/// - Ofrecer [addressForHint] para dirigir un envío a un contacto cercano.
///
/// El transporte LAN se **arranca/para** con el `TransportManager`; este runtime
/// arranca/para el **descubrimiento** y libera todo en [dispose].
///
/// **Fail-soft:** el llamador debe tratar cualquier excepción en [create]/[start]
/// como "Nearby no disponible" sin afectar a la mensajería por Supabase.
final class NearbyRuntime {
  NearbyRuntime._({
    required EnvelopeService envelopes,
    required List<Contact> Function() contacts,
    required PeerAuthorizationStore authorizationStore,
    required DatagramChannel channel,
    required Transport transport,
    required LanDiscoveryService discovery,
    required PeerDirectory directory,
    required List<NearbyPeerAuthorization> authorizationHolder,
    required NearbyGateway? gateway,
  }) : _envelopes = envelopes,
       _contacts = contacts,
       _authorizationStore = authorizationStore,
       _channel = channel,
       _transport = transport,
       _discovery = discovery,
       _directory = directory,
       _authorizationHolder = authorizationHolder,
       _gateway = gateway;

  /// Construye el runtime. Si [channel] es `null`, abre el socket UDP real.
  ///
  /// Puede lanzar si el socket no se puede abrir (permisos, puerto ocupado);
  /// el llamador debe capturarlo y degradar a solo-Supabase.
  ///
  /// [signingSecretKey] aporta la clave privada Ed25519 local para el handshake
  /// de autenticación (C9.17): **sin ella no se construye** el runtime, porque
  /// no se acepta tráfico LAN sin autenticar.
  static Future<NearbyRuntime> create({
    required CryptoProvider crypto,
    required Clock clock,
    required EnvelopeService envelopes,
    required EnvelopeCodecV1 codec,
    required Identity localIdentity,
    required Uint8List Function() signingSecretKey,
    required List<Contact> Function() contacts,
    required PeerAuthorizationStore authorizationStore,
    RelayAudience relayAudience = RelayAudience.nobody,
    RelayClient? relayClient,
    DatagramChannel? channel,
    int listenPort = kLanListenPort,
    Duration announceInterval = const Duration(seconds: 5),
    Duration peerTtl = const Duration(seconds: 15),
  }) async {
    final DatagramChannel resolved =
        channel ?? await UdpDatagramChannel.bind(port: kLanDiscoveryPort);
    // La política efectiva refleja el ajuste real del usuario (C9.16-C); ya no
    // hay un `nobody` fijo.
    final NearbyAuthorizationPolicy policy = NearbyAuthorizationPolicy(
      relayAudience: relayAudience,
    );
    // Caja de autorizaciones compartida con el provider: el runtime la rellena
    // en `start()` y el handshake la consulta al autenticar.
    final List<NearbyPeerAuthorization> authorizationHolder =
        <NearbyPeerAuthorization>[];
    final PeerAuthProvider authProvider = ContactsPeerAuthProvider(
      localIdentityId: localIdentity.id,
      localSigningSecretKey: signingSecretKey,
      contacts: contacts,
      authorizations: () => authorizationHolder,
    );
    final PeerDirectory directory = PeerDirectory(clock: clock);
    final LanDiscoveryService discovery = LanDiscoveryService(
      channel: resolved,
      crypto: crypto,
      localIdentityId: localIdentity.id,
      listenPort: listenPort,
      clock: clock,
      announceInterval: announceInterval,
      peerTtl: peerTtl,
    );
    final Transport transport = LanTransport(
      codec: codec,
      clock: clock,
      listenPort: listenPort,
      // C9.17: toda conexión LAN debe autenticarse antes de aceptar sobres.
      handshakeFactory: () => LanHandshake(
        crypto: crypto,
        clock: clock,
        auth: authProvider,
      ),
    );
    final NearbyGateway? gateway = relayClient == null
        ? null
        : NearbyGateway(
            crypto: crypto,
            codec: codec,
            envelopes: envelopes,
            localSigningKey: localIdentity.signingKey,
            relay: relayClient,
            contacts: contacts,
            authorizations: () => authorizationHolder,
            policy: policy,
            clock: clock,
            // Dedup **de forwarding** (C9.19), aislada de la dedup de persistencia.
            dedup: MeshDedup(clock: clock),
          );
    return NearbyRuntime._(
      envelopes: envelopes,
      contacts: contacts,
      authorizationStore: authorizationStore,
      channel: resolved,
      transport: transport,
      discovery: discovery,
      directory: directory,
      authorizationHolder: authorizationHolder,
      gateway: gateway,
    );
  }

  final EnvelopeService _envelopes;
  final List<Contact> Function() _contacts;
  final PeerAuthorizationStore _authorizationStore;
  final DatagramChannel _channel;
  final Transport _transport;
  final LanDiscoveryService _discovery;
  final PeerDirectory _directory;
  final NearbyGateway? _gateway;

  /// Autorizaciones cargadas; caja **compartida** con el [ContactsPeerAuthProvider]
  /// del handshake (misma referencia).
  final List<NearbyPeerAuthorization> _authorizationHolder;
  StreamSubscription<DiscoveredPeer>? _subscription;
  bool _running = false;

  /// Transporte LAN a registrar en el `TransportManager`.
  Transport get transport => _transport;

  /// Directorio de peers descubiertos (identidad → dirección).
  PeerDirectory get directory => _directory;

  /// Gateway ciego hacia Internet (C9.6), si hay relay; `null` en otro caso.
  NearbyGateway? get gateway => _gateway;

  /// `true` si el descubrimiento está activo.
  bool get isRunning => _running;

  /// Arranca el descubrimiento y carga las autorizaciones guardadas.
  Future<void> start() async {
    if (_running) {
      return;
    }
    _running = true;
    try {
      final List<NearbyPeerAuthorization> loaded =
          await _authorizationStore.load() ??
          const <NearbyPeerAuthorization>[];
      _authorizationHolder
        ..clear()
        ..addAll(loaded);
    } catch (_) {
      _authorizationHolder.clear();
    }
    _subscription = _discovery.discovered.listen(_onDiscovered);
    await _discovery.start();
    _diag('Nearby iniciado (descubrimiento + transporte LAN)');
  }

  /// Detiene el descubrimiento sin liberar recursos.
  Future<void> stop() async {
    if (!_running) {
      return;
    }
    _running = false;
    await _subscription?.cancel();
    _subscription = null;
    await _discovery.stop();
    _diag('Nearby detenido');
  }

  /// Detiene todo y libera sockets y streams.
  Future<void> dispose() async {
    await stop();
    await _discovery.dispose();
    await _transport.dispose();
    await _channel.close();
  }

  /// Dirección del peer cercano que corresponde a [recipientHint] (16 B), o
  /// `null` si no es un contacto o no está cerca.
  String? addressForHint(Uint8List recipientHint) {
    for (final Contact contact in _contacts()) {
      if (contact.status == ContactStatus.blocked) {
        continue;
      }
      if (bytesEqual(_envelopes.deriveHint(contact.signingKey), recipientHint)) {
        return _directory.resolve(IdentityId(contact.id.value))?.transportAddress;
      }
    }
    return null;
  }

  void _onDiscovered(DiscoveredPeer peer) {
    final IdentityId? id = peer.peer.identityId;
    if (id == null) {
      return;
    }
    // Solo se confía en identidades conocidas (contacto no bloqueado) o
    // explícitamente autorizadas. Un anuncio suelto no basta (C9.15-B).
    if (!_isTrusted(id)) {
      _diag('descubrimiento ignorado (identidad no confiable): ${id.value}');
      return;
    }
    _directory.observe(peer);
  }

  bool _isTrusted(IdentityId id) {
    for (final Contact contact in _contacts()) {
      if (contact.id.value == id.value &&
          contact.status != ContactStatus.blocked) {
        return true;
      }
    }
    for (final NearbyPeerAuthorization grant in _authorizationHolder) {
      if (grant.peerId.value == id.value && grant.allowConnect) {
        return true;
      }
    }
    return false;
  }
}

/// Diagnóstico de Nearby, **solo en debug**. Registra etapa e identidad pública
/// (`qbl1:…`, ya difundida en la LAN); nunca claves, secretos ni contenido.
void _diag(String message) {
  assert(() {
    debugPrint('[QBOLA-NEARBY] $message');
    return true;
  }());
}
