// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/contracts/discovery_service.dart';
import 'package:qbola/domain/identity/public_identity_id.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/peer_ref.dart';
import 'package:qbola/infra/discovery/datagram_channel.dart';

/// Puerto UDP fijo de descubrimiento en la red local.
const int kLanDiscoveryPort = 45872;

/// Dirección de difusión por defecto (toda la subred local).
const String kLanBroadcastAddress = '255.255.255.255';

/// Firma del anuncio: `QBLD`.
const List<int> kLanAnnounceMagic = <int>[0x51, 0x42, 0x4C, 0x44];

/// Versión del anuncio.
const int kLanAnnounceVersion = 1;

/// Cabecera del anuncio: magic(4) + versión(1) + flags(1) + puerto(2) + idLen(1).
const int kLanAnnounceHeaderBytes = 9;

/// Anuncio de presencia: identidad pública + puerto donde escuchar mensajes.
final class LanAnnounce {
  const LanAnnounce({required this.publicIdentityId, required this.listenPort});

  /// ID público QBola (`qbl1:…`), autocertificado por checksum.
  final String publicIdentityId;

  /// Puerto TCP donde el anunciante aceptará envelopes (transporte LAN, C9.4).
  final int listenPort;
}

/// Códec binario del anuncio: solo **formato de cable**, sin política.
///
/// La validación criptográfica del ID (checksum) la hace [LanDiscoveryService],
/// que sí tiene [CryptoProvider].
final class LanAnnounceCodec {
  const LanAnnounceCodec();

  Uint8List encode(LanAnnounce announce) {
    final Uint8List idBytes = Uint8List.fromList(
      utf8.encode(announce.publicIdentityId),
    );
    if (idBytes.length > 255) {
      throw ArgumentError.value(
        announce.publicIdentityId,
        'publicIdentityId',
        'demasiado largo',
      );
    }
    return (BytesBuilder(copy: false)
          ..add(kLanAnnounceMagic)
          ..addByte(kLanAnnounceVersion)
          ..addByte(0)
          ..addByte((announce.listenPort >> 8) & 0xFF)
          ..addByte(announce.listenPort & 0xFF)
          ..addByte(idBytes.length)
          ..add(idBytes))
        .toBytes();
  }

  /// Decodifica un anuncio, o `null` si no es válido a nivel de formato.
  LanAnnounce? decode(Uint8List data) {
    if (data.length < kLanAnnounceHeaderBytes) {
      return null;
    }
    for (int i = 0; i < kLanAnnounceMagic.length; i++) {
      if (data[i] != kLanAnnounceMagic[i]) {
        return null;
      }
    }
    if (data[4] != kLanAnnounceVersion) {
      return null;
    }
    final int port = (data[6] << 8) | data[7];
    final int idLength = data[8];
    if (data.length != kLanAnnounceHeaderBytes + idLength || port <= 0) {
      return null;
    }
    final String id;
    try {
      id = utf8.decode(data.sublist(kLanAnnounceHeaderBytes));
    } on FormatException {
      return null;
    }
    return LanAnnounce(publicIdentityId: id, listenPort: port);
  }
}

/// Descubrimiento de peers QBola en la **red local**, sin Internet (C9.2).
///
/// Estrategia (coincide con la decisión DEFINITIVA D10 de
/// `docs/fase-0-arquitectura.md`): difunde un anuncio UDP mínimo en
/// [discoveryPort] y escucha los de los demás; cada anuncio válido se emite como
/// [DiscoveredPeer] con expiración [peerTtl].
///
/// Privacidad y alcance:
/// - lo que se difunde es el **ID público** (`qbl1:…`), no el alias ni datos de
///   contacto; el ID es autocertificado por checksum;
/// - C9.2 solo **descubre**: la prueba de posesión de la clave, la autorización
///   explícita y el envío de datos son C9.3/C9.4;
/// - el servicio **no** se arranca solo: difundir la identidad en la LAN es una
///   decisión de producto que debe gobernarse con los ajustes de relay (C9.7).
///
/// El [DatagramChannel] se inyecta (real en producción, falso en tests); este
/// servicio nunca importa `dart:io`.
final class LanDiscoveryService implements DiscoveryService {
  LanDiscoveryService({
    required DatagramChannel channel,
    required CryptoProvider crypto,
    required IdentityId localIdentityId,
    required int listenPort,
    required Clock clock,
    LanAnnounceCodec codec = const LanAnnounceCodec(),
    String broadcastAddress = kLanBroadcastAddress,
    int discoveryPort = kLanDiscoveryPort,
    Duration announceInterval = const Duration(seconds: 5),
    Duration peerTtl = const Duration(seconds: 15),
  }) : _channel = channel,
       _crypto = crypto,
       _localId = localIdentityId,
       _listenPort = listenPort,
       _clock = clock,
       _codec = codec,
       _broadcastAddress = broadcastAddress,
       _discoveryPort = discoveryPort,
       _announceInterval = announceInterval,
       _peerTtl = peerTtl;

  final DatagramChannel _channel;
  final CryptoProvider _crypto;
  final IdentityId _localId;
  final int _listenPort;
  final Clock _clock;
  final LanAnnounceCodec _codec;
  final String _broadcastAddress;
  final int _discoveryPort;
  final Duration _announceInterval;
  final Duration _peerTtl;

  final StreamController<DiscoveredPeer> _discovered =
      StreamController<DiscoveredPeer>.broadcast();

  /// Último avistamiento por identidad, para limpieza de peers caducados.
  final Map<String, DateTime> _seen = <String, DateTime>{};

  StreamSubscription<DatagramPacket>? _subscription;
  Timer? _timer;
  bool _running = false;

  @override
  Stream<DiscoveredPeer> get discovered => _discovered.stream;

  /// `true` si el descubrimiento está activo.
  bool get isRunning => _running;

  @override
  Future<void> start() async {
    if (_running) {
      return;
    }
    _running = true;
    _subscription = _channel.datagrams.listen(_onDatagram);
    await _announce();
    _timer = Timer.periodic(_announceInterval, (Timer _) => unawaited(_tick()));
    _diag('descubrimiento UDP activo (difusión :$_discoveryPort, escucha TCP :$_listenPort)');
  }

  @override
  Future<void> stop() async {
    if (!_running) {
      return;
    }
    _running = false;
    _timer?.cancel();
    _timer = null;
    await _subscription?.cancel();
    _subscription = null;
  }

  /// Detiene y cierra el stream de peers.
  Future<void> dispose() async {
    await stop();
    if (!_discovered.isClosed) {
      await _discovered.close();
    }
  }

  Future<void> _tick() async {
    await _announce();
    _prune();
  }

  Future<void> _announce() async {
    try {
      final Uint8List data = _codec.encode(
        LanAnnounce(publicIdentityId: _localId.value, listenPort: _listenPort),
      );
      await _channel.send(data, host: _broadcastAddress, port: _discoveryPort);
    } catch (_) {
      // Difusión best-effort: un fallo puntual no debe tumbar el servicio.
    }
  }

  void _onDatagram(DatagramPacket packet) {
    final LanAnnounce? announce = _codec.decode(packet.data);
    if (announce == null) {
      return;
    }
    // Eco del propio anuncio (misma máquina): se ignora.
    if (announce.publicIdentityId == _localId.value) {
      return;
    }
    // Política: el ID debe ser un ID público QBola bien formado.
    if (!_isValidId(announce.publicIdentityId)) {
      return;
    }

    final DateTime now = _clock.now();
    _seen[announce.publicIdentityId] = now;
    _diag('peer descubierto: ${announce.publicIdentityId}');

    final String address = '${packet.address}:${announce.listenPort}';
    if (_discovered.isClosed) {
      return;
    }
    _discovered.add(
      DiscoveredPeer(
        peer: PeerRef(
          transportAddress: address,
          identityId: IdentityId(announce.publicIdentityId),
          kind: TransportKind.localNet,
        ),
        transport: TransportKind.localNet,
        seenAt: now,
        expiresAt: now.add(_peerTtl),
        metadata: <String, String>{'host': packet.address},
      ),
    );
  }

  bool _isValidId(String value) {
    try {
      validatePublicIdentityId(id: IdentityId(value), crypto: _crypto);
      return true;
    } on Object {
      return false;
    }
  }

  void _prune() {
    final DateTime now = _clock.now();
    _seen.removeWhere(
      (_, DateTime lastSeen) => now.difference(lastSeen) >= _peerTtl,
    );
  }
}

/// Diagnóstico de Nearby, **solo en debug**. Solo registra la identidad pública
/// (`qbl1:…`, difundida en la LAN) y datos de etapa; nunca claves ni contenido.
void _diag(String message) {
  assert(() {
    debugPrint('[QBOLA-NEARBY] $message');
    return true;
  }());
}
