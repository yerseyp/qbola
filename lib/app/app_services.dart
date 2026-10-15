import 'dart:async';
import 'dart:io' show Platform, Directory;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:path_provider/path_provider.dart';
import 'package:qbola/app/app_build.dart';
import 'package:qbola/app/chat_session.dart';
import 'package:qbola/app/network_monitor.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/core/logging/startup_trace.dart';
import 'package:qbola/domain/contact/contact_registrar.dart';
import 'package:qbola/domain/contact/qr_payload_codec.dart';
import 'package:qbola/domain/contracts/connectivity_monitor.dart';
import 'package:qbola/domain/contracts/contacts_vault.dart';
import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/contracts/file_transfer.dart';
import 'package:qbola/domain/contracts/identity_vault.dart';
import 'package:qbola/domain/contracts/key_store.dart';
import 'package:qbola/domain/contracts/presence_service.dart';
import 'package:qbola/domain/contracts/release_service.dart';
import 'package:qbola/domain/contracts/transport.dart';
import 'package:qbola/domain/contracts/username_service.dart';
import 'package:qbola/domain/identity/identity_card_codec.dart';
import 'package:qbola/domain/identity/identity_factory.dart';
import 'package:qbola/domain/identity/identity_fingerprint.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/identity.dart';
import 'package:qbola/domain/models/nearby_authorization.dart';
import 'package:qbola/domain/services/envelope_quarantine.dart';
import 'package:qbola/infra/codec/envelope_codec_v1.dart';
import 'package:qbola/infra/codec/envelope_service.dart';
import 'package:qbola/infra/crypto/crypto_worker.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';
import 'package:qbola/infra/messaging/local_messaging_service.dart';
import 'package:qbola/infra/messaging/outbox_drainer.dart';
import 'package:qbola/infra/messaging/relay_messaging.dart';
import 'package:qbola/infra/nearby/nearby_runtime.dart';
import 'package:qbola/infra/network/connectivity_monitor.dart';
import 'package:qbola/infra/platform/method_channel_platform_bridge.dart';
import 'package:qbola/infra/presence/supabase_presence_service.dart';
import 'package:qbola/infra/releases/supabase_release_service.dart';
import 'package:qbola/infra/repository/drift_repositories.dart';
import 'package:qbola/infra/storage/attachment_cache.dart';
import 'package:qbola/infra/storage/contacts_vault.dart';
import 'package:qbola/infra/storage/identity_vault.dart';
import 'package:qbola/infra/storage/in_memory_key_store.dart';
import 'package:qbola/infra/storage/local_blob_store.dart';
import 'package:qbola/infra/storage/local_store.dart';
import 'package:qbola/infra/storage/peer_authorization_vault.dart';
import 'package:qbola/infra/storage/platform_bridge_key_store.dart';
import 'package:qbola/infra/storage/qbola_database.dart';
import 'package:qbola/infra/storage/qbola_downloads.dart';
import 'package:qbola/infra/storage/supabase_file_store.dart';
import 'package:qbola/infra/transport/relay_transport.dart';
import 'package:qbola/infra/transport/supabase_relay_client.dart';
import 'package:qbola/infra/transport/transport_manager.dart';
import 'package:qbola/infra/username/supabase_username_service.dart';
import 'package:qbola/infra/username/username_cache.dart';
import 'package:supabase/supabase.dart';

/// Servicios ya construidos que consume la UI de onboarding.
///
/// La UI no conoce libsodium, ficheros ni códecs internos: recibe este
/// contenedor y usa puertos/servicios de dominio. Ver
/// `docs/p1-5-qr-contacto.md` §12.
final class AppServices {
  AppServices({
    required this.crypto,
    required this.clock,
    required this.keyStore,
    required this.biometricKeyStore,
    required this.identityFactory,
    required this.identityVault,
    required this.contactsVault,
    required this.cardCodec,
    required this.qrCodec,
    required this.contactRegistrar,
    required this.localStore,
    required this.directory,
    required this.relaySupabase,
    required this.relayStateStore,
    required this.usernameService,
    required this.usernameCache,
    required this.presenceService,
    required this.attachmentCache,
    required this.cryptoWorker,
    required this.connectivity,
    required this.downloads,
    this.releaseService,
    this.networkMonitor,
  });

  final CryptoProvider crypto;
  final Clock clock;
  final KeyStore keyStore;

  /// Custodia el PIN del **desbloqueo rápido con biometría**, bajo el alias
  /// [kBiometricPinAlias] (distinto del de la DMK). Ver
  /// `lib/app/biometric_unlock.dart`.
  final KeyStore biometricKeyStore;

  final IdentityFactory identityFactory;
  final IdentityVault identityVault;
  final ContactsVault contactsVault;
  final IdentityCardCodec cardCodec;
  final QrPayloadCodec qrCodec;
  final ContactRegistrar contactRegistrar;

  /// Base de datos local cifrada (P2). Se construye aquí pero **no se abre**:
  /// la clave deriva de la DMK (M2) y en el arranque puede no existir todavía
  /// (instalación nueva). El consumidor (P3) llama a `initialize()` cuando la
  /// identidad ya está disponible. Sin DMK no hay apertura silenciosa.
  final SqliteLocalStore localStore;

  /// Directorio de datos de la app (DTO-12). Es la raíz de los vaults, de la
  /// base de datos cifrada (M6) y de los blobs de mensajes.
  final Directory directory;

  /// Cliente Supabase del relay (P2.2, 3.4). Se construye una vez; `null` si la
  /// configuración del proyecto no está disponible.
  final SupabaseClient? relaySupabase;

  /// [KeyStore] del **estado del relay** (sesión anónima + `deviceId`), con
  /// alias propio ([kRelayStateAlias]). Hardware-backed en móvil; en memoria en
  /// escritorio/tests.
  final KeyStore relayStateStore;

  /// Servicio de `@username` (descubrimiento por nombre **exacto**).
  ///
  /// Comparte el **mismo** `SupabaseClient` que el relay: la sesión anónima y el
  /// dispositivo enrolado (T4) son los que autorizan publicar/liberar.
  /// Ver `docs/username-discovery.md`.
  final UsernameService usernameService;

  /// Caché local `@username → tarjeta` (TTL 24 h; ahorro de datos).
  final UsernameCache usernameCache;

  /// Presencia (en línea / última vez) sobre el relay.
  ///
  /// Ver `supabase/migrations/0035_relay_presence.sql` y `docs/presence.md`.
  final PresenceService presenceService;

  /// Monitor de red de la app (latencia al relay + tráfico). `null` en tests o
  /// en arranques sin UI; el relay queda entonces sin instrumentar.
  final NetworkMonitor? networkMonitor;

  /// **Caché persistente de adjuntos** descargados (ahorro de datos): un archivo
  /// bajado una vez no se vuelve a descargar. Su clave deriva de la DMK, así que
  /// se inicializa al abrir la sesión.
  final AttachmentCache attachmentCache;

  /// Isolate trabajador para la criptografía **pesada** de adjuntos (PE3). Se
  /// crea una vez y se comparte con la caché y el almacén de archivos.
  final CryptoWorker cryptoWorker;

  /// Conectividad del sistema (Wi-Fi vs datos móviles) para la política de
  /// datos: decide qué se puede descargar sin intervención del usuario.
  final ConnectivityMonitor connectivity;

  /// Carpeta pública **«Qbola Descargas»** donde se guardan los archivos que el
  /// usuario descarga. Ver `docs/qbola-descargas.md`.
  final QbolaDownloads downloads;

  /// Novedades y versiones publicadas de Qbolá (lectura pública del relay).
  /// `null` si el proyecto no tiene relay configurado.
  final ReleaseService? releaseService;

  /// Carga libsodium, resuelve el directorio de datos (DTO-12) y cablea los
  /// vaults sobre el mismo [KeyStore].
  ///
  /// En Android/iOS el [KeyStore] es el respaldado por hardware (P1.6): en
  /// Android, una clave AES-256-GCM no exportable del Keystore envuelve la DMK;
  /// en iOS, el Keychain. En escritorio/tests se usa [InMemoryKeyStore] (la DMK
  /// no persiste, comportamiento DTO-13).
  static Future<AppServices> bootstrap({NetworkMonitor? networkMonitor}) async {
    StartupTrace.mark('bootstrap: inicio');
    final sodium = await StartupTrace.measure('libsodium', loadSodiumSumo);
    final crypto = LibsodiumCryptoProvider(sodium);
    // PE3: isolate para la criptografía pesada de adjuntos (arranque perezoso).
    final cryptoWorker = CryptoWorker();
    const clock = SystemClock();
    final keyStore = _createKeyStore(kDmkAlias);
    final biometricKeyStore = _createKeyStore(kBiometricPinAlias);
    final directory = await StartupTrace.measure(
      'getApplicationDocumentsDirectory',
      getApplicationDocumentsDirectory,
    );
    final identityFactory = IdentityFactory(crypto: crypto, clock: clock);
    // Un único cliente de Supabase para el relay y el descubrimiento por
    // @username: comparten sesión anónima y dispositivo enrolado (T4).
    final SupabaseClient relaySupabase = buildSupabaseRelayClient();
    StartupTrace.mark('bootstrap: fin');

    return AppServices(
      crypto: crypto,
      clock: clock,
      keyStore: keyStore,
      biometricKeyStore: biometricKeyStore,
      identityFactory: identityFactory,
      identityVault: FileIdentityVault(
        directory: directory,
        keyStore: keyStore,
        crypto: crypto,
        identityFactory: identityFactory,
      ),
      contactsVault: FileContactsVault(
        directory: directory,
        keyStore: keyStore,
        crypto: crypto,
      ),
      cardCodec: const IdentityCardCodec(),
      qrCodec: QrPayloadCodec(),
      contactRegistrar: const ContactRegistrar(),
      localStore: SqliteLocalStore(
        directory: directory,
        keyStore: keyStore,
        crypto: crypto,
      ),
      directory: directory,
      relaySupabase: relaySupabase,
      relayStateStore: _createKeyStore(kRelayStateAlias),
      usernameService: SupabaseUsernameService(
        supabase: relaySupabase,
        crypto: crypto,
      ),
      usernameCache: UsernameCache(directory: directory),
      presenceService: SupabasePresenceService(supabase: relaySupabase),
      attachmentCache: AttachmentCache(
        directory: directory,
        keyStore: keyStore,
        crypto: crypto,
        worker: cryptoWorker,
      ),
      cryptoWorker: cryptoWorker,
      connectivity: PlatformConnectivityMonitor(),
      downloads: QbolaDownloads(bridge: MethodChannelPlatformBridge()),
      releaseService: SupabaseReleaseService(relaySupabase),
      networkMonitor: networkMonitor,
    );
  }

  /// Abre el almacén local (P2) y construye las dependencias de mensajería.
  ///
  /// Debe invocarse cuando la identidad ya está desbloqueada (existe la DMK):
  /// `localStore.initialize()` deriva la clave de la BD de la DMK (M2). Devuelve
  /// repositorios, `BlobStore` y el [MessagingService] local listos para P2.1.
  ///
  /// [exchangeSecretKey] aporta el material secreto para **abrir** sobres
  /// entrantes; [signingSecretKey] para **sellar** los salientes y para el alta
  /// del dispositivo en el relay (T4). Si no se indican, la recepción/el envío
  /// quedan sin cablear y las operaciones fallan explícitamente. Se conectan con
  /// la identidad desbloqueada (P2.2 Paso 3).
  ///
  /// Con relay configurado y [signingSecretKey] presente, el [ChatSession]
  /// incluye el cableado real (`RelayMessaging`) sobre `SupabaseRelayClient`.
  Future<ChatSession> openChat({
    required Identity localIdentity,
    required List<Contact> Function() contacts,
    Uint8List Function()? exchangeSecretKey,
    Uint8List Function()? signingSecretKey,
    Future<void> Function(Contact contact)? onPendingContact,
    bool Function()? isNearbyEnabled,
    RelayAudience Function()? relayAudience,
  }) async {
    // Estas tres inicializaciones son **independientes**: se abren en paralelo
    // para no sumar sus tiempos al arranque (y, con él, a la llegada de la
    // primera llamada). La caché cifra con una subclave de la DMK, así que solo
    // puede abrirse con la identidad ya desbloqueada (lo está al llegar aquí).
    // Cada paso se mide por separado: el que domina marca dónde optimizar.
    final Future<void> initStore = StartupTrace.measure(
      '  openChat·almacén',
      localStore.initialize,
    );
    final Future<void> initCache = StartupTrace.measure(
      '  openChat·caché',
      attachmentCache.initialize,
    );
    final Future<void> initConn = StartupTrace.measure(
      '  openChat·conectividad',
      connectivity.start,
    );
    await StartupTrace.measure(
      'openChat: almacén+caché+conectividad',
      () => Future.wait(<Future<void>>[initStore, initCache, initConn]),
    );
    final QbolaDatabase db = localStore.database;
    final conversations = DriftConversationRepository(db);
    final messages = DriftMessageRepository(db);
    final outbox = DriftOutboxRepository(db);
    final LocalBlobStore blobs = LocalBlobStore(
      directory: directory,
      keyStore: keyStore,
      crypto: crypto,
    );
    final EnvelopeService envelopes = EnvelopeService(
      crypto: crypto,
      clock: clock,
    );
    final LocalMessagingService messaging = LocalMessagingService(
      store: localStore,
      localIdentity: localIdentity,
      contacts: contacts,
      conversations: conversations,
      messages: messages,
      outbox: outbox,
      blobs: blobs,
      envelopes: envelopes,
      crypto: crypto,
      clock: clock,
      exchangeSecretKey: exchangeSecretKey,
      signingSecretKey: signingSecretKey,
      onPendingContact: onPendingContact,
    );

    // Cuarentena local (P0.2): custodia cifrada de sobres que el relay ya no debe
    // reentregar pero que podrían volverse entregables (firma/descifrado/versión).
    final int appBuild = await readAppBuild();
    final String identityFingerprint = computeIdentityFingerprint(
      signingKey: localIdentity.signingKey,
      crypto: crypto,
    ).value;
    final EnvelopeQuarantine quarantine = EnvelopeQuarantine(
      repository: DriftQuarantineRepository(db),
      clock: clock,
      appBuild: appBuild,
      identityFingerprint: identityFingerprint,
    );

    // C9.15: red local (Nearby). Fail-soft: si el usuario lo desactivó o el
    // socket no se puede abrir, se sigue solo con Supabase.
    final NearbyRuntime? nearby = await _buildNearby(
      localIdentity: localIdentity,
      signingSecretKey: signingSecretKey,
      contacts: contacts,
      envelopes: envelopes,
      isEnabled: isNearbyEnabled?.call() ?? false,
      relayAudience: relayAudience?.call() ?? RelayAudience.nobody,
    );

    final RelayMessaging? relay = _buildRelay(
      localIdentity,
      messaging,
      signingSecretKey,
      contacts,
      quarantine,
      nearby,
    );
    if (relay != null) {
      // P0.2: revalidación **explícita y acotada** al arrancar. El propio motor
      // decide elegibilidad (una vez por actualización de la app).
      unawaited(relay.revalidateQuarantine());
    }

    // Relay de objetos ciego (adjuntos): solo existe con relay, porque la
    // subida/descarga usa la sesión anónima ya establecida por él.
    final SupabaseClient? storageSupabase = relaySupabase;
    final FileTransfer? files = relay == null || storageSupabase == null
        ? null
        : SupabaseFileStore(
            supabase: storageSupabase,
            crypto: crypto,
            worker: cryptoWorker,
          );

    // Se captura en local para poder promocionar el tipo dentro del closure.
    final NetworkMonitor? monitor = networkMonitor;

    // C9.1: la entrega no depende solo de Internet. Si hay un transporte sin
    // Internet registrado (Nearby/BLE/LAN), el outbox debe drenar aunque la
    // latencia al relay sea nula; el propio transporte devuelve
    // `SendUnreachable` si no hay ningún peer cerca y el backoff se encarga.
    // Sin transporte offline se conserva el gate por Internet (y sin monitor,
    // siempre online, como hasta ahora).
    bool Function()? outboxOnline;
    if (relay != null) {
      final RelayMessaging session = relay;
      outboxOnline = () =>
          session.manager.hasOfflineTransport ||
          monitor == null ||
          monitor.quality != ConnectionQuality.offline;
    }

    return ChatSession(
      conversations: conversations,
      messages: messages,
      outbox: outbox,
      blobs: blobs,
      messaging: messaging,
      envelopes: envelopes,
      files: files,
      relay: relay,
      nearby: nearby,
      // P2.3: drenador de la cola de salida. Solo hay envío con relay; sin
      // conexión (latencia nula), el drainer no toca la cola.
      drainer: relay == null
          ? null
          : OutboxDrainer(
              outbox: outbox,
              messages: messages,
              send: relay.send,
              clock: clock,
              isOnline: outboxOnline,
            ),
    );
  }

  /// Construye el runtime Nearby/LAN si el usuario lo activó (C9.15).
  ///
  /// **Fail-soft**: cualquier fallo (permisos, puerto ocupado) devuelve `null` y
  /// la mensajería sigue funcionando por Supabase. Requiere [signingSecretKey]
  /// (C9.17): sin la clave privada no se puede autenticar el handshake LAN, así
  /// que no se crea el runtime (no se acepta tráfico LAN sin autenticar).
  Future<NearbyRuntime?> _buildNearby({
    required Identity localIdentity,
    required Uint8List Function()? signingSecretKey,
    required List<Contact> Function() contacts,
    required EnvelopeService envelopes,
    required bool isEnabled,
    required RelayAudience relayAudience,
  }) async {
    if (!isEnabled || signingSecretKey == null) {
      return null;
    }
    try {
      return await NearbyRuntime.create(
        crypto: crypto,
        clock: clock,
        envelopes: envelopes,
        codec: EnvelopeCodecV1(),
        localIdentity: localIdentity,
        signingSecretKey: signingSecretKey,
        contacts: contacts,
        relayAudience: relayAudience,
        authorizationStore: FilePeerAuthorizationStore(
          directory: directory,
          keyStore: keyStore,
          crypto: crypto,
        ),
      );
    } catch (_) {
      return null;
    }
  }

  /// Cablea el relay real si hay proyecto Supabase y material de firma.
  ///
  /// Instrumenta el tráfico (bytes) en el [NetworkMonitor], en total y por
  /// contacto: los salientes se atribuyen por `recipientId` y los entrantes
  /// resolviendo el `senderHint` contra las claves públicas de los contactos.
  RelayMessaging? _buildRelay(
    Identity localIdentity,
    LocalMessagingService messaging,
    Uint8List Function()? signingSecretKey,
    List<Contact> Function() contacts,
    EnvelopeQuarantine quarantine,
    NearbyRuntime? nearby,
  ) {
    final SupabaseClient? supabase = relaySupabase;
    if (supabase == null || signingSecretKey == null) {
      return null;
    }
    final EnvelopeCodecV1 codec = EnvelopeCodecV1();
    final SupabaseRelayClient client = SupabaseRelayClient(
      supabase: supabase,
      crypto: crypto,
      codec: codec,
      stateStore: relayStateStore,
      signingKey: localIdentity.signingKey,
      signingSecretKey: signingSecretKey,
      clock: clock,
      quarantine: quarantine,
    );
    final EnvelopeService envelopes = EnvelopeService(
      crypto: crypto,
      clock: clock,
    );
    final NetworkMonitor? monitor = networkMonitor;
    // C9.1/C9.15: el relay y, si está activo, el transporte LAN se registran en
    // el mismo manager. El envío pasa por `TransportManager.dispatch`, que
    // prefiere el camino sin Internet cuando conoce la dirección del peer y cae
    // al relay como alternativa.
    final RelayTransport relayTransport = RelayTransport(
      client: client,
      clock: clock,
    );
    final List<Transport> transports = <Transport>[
      relayTransport,
      if (nearby != null) nearby.transport,
    ];
    return RelayMessaging(
      transport: relayTransport,
      manager: DefaultTransportManager(
        transports: transports,
        directory: nearby?.directory,
      ),
      client: client,
      messaging: messaging,
      codec: codec,
      quarantine: quarantine,
      resolveContactId: (Envelope envelope) {
        for (final Contact contact in contacts()) {
          if (envelopes.hintFor(contact.signingKey).value ==
              envelope.senderHint.value) {
            return contact.id.value;
          }
        }
        return null;
      },
      onTraffic: monitor == null
          ? null
          : (int bytes, String? contactId, bool outgoing) => monitor
                .recordTraffic(bytes, contactId: contactId, outgoing: outgoing),
    );
  }

  /// [KeyStore] hardware en móvil; en memoria en escritorio/tests (P1.6).
  ///
  /// El [alias] permite custodiar secretos distintos (la DMK y el PIN del
  /// desbloqueo rápido) con claves del Keystore independientes.
  ///
  /// K11 (override de desarrollo): `--dart-define=QBOLA_ALLOW_SOFTWARE_KEYSTORE=true`
  /// permite usar el Keystore sin TEE **solo en debug** (p. ej. emulador). En
  /// release se ignora siempre.
  static KeyStore _createKeyStore(String alias) {
    if (Platform.isAndroid || Platform.isIOS) {
      return PlatformBridgeKeyStore(
        bridge: MethodChannelPlatformBridge(),
        alias: alias,
        allowSoftwareKeyStore: kDebugMode && _allowSoftwareKeyStore,
      );
    }
    return InMemoryKeyStore();
  }

  static const bool _allowSoftwareKeyStore = bool.fromEnvironment(
    'QBOLA_ALLOW_SOFTWARE_KEYSTORE',
  );
}
