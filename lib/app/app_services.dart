import 'dart:io' show Platform, Directory;
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:path_provider/path_provider.dart';
import 'package:qbola/app/chat_session.dart';
import 'package:qbola/app/network_monitor.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/domain/contact/contact_registrar.dart';
import 'package:qbola/domain/contact/qr_payload_codec.dart';
import 'package:qbola/domain/contracts/contacts_vault.dart';
import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/contracts/identity_vault.dart';
import 'package:qbola/domain/contracts/key_store.dart';
import 'package:qbola/domain/identity/identity_card_codec.dart';
import 'package:qbola/domain/identity/identity_factory.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/identity.dart';
import 'package:qbola/infra/codec/envelope_codec_v1.dart';
import 'package:qbola/infra/codec/envelope_service.dart';
import 'package:qbola/infra/crypto/libsodium_crypto_provider.dart';
import 'package:qbola/infra/crypto/sodium_loader.dart';
import 'package:qbola/infra/messaging/local_messaging_service.dart';
import 'package:qbola/infra/messaging/outbox_drainer.dart';
import 'package:qbola/infra/messaging/relay_messaging.dart';
import 'package:qbola/infra/platform/method_channel_platform_bridge.dart';
import 'package:qbola/infra/repository/drift_repositories.dart';
import 'package:qbola/infra/storage/contacts_vault.dart';
import 'package:qbola/infra/storage/identity_vault.dart';
import 'package:qbola/infra/storage/in_memory_key_store.dart';
import 'package:qbola/infra/storage/local_blob_store.dart';
import 'package:qbola/infra/storage/local_store.dart';
import 'package:qbola/infra/storage/platform_bridge_key_store.dart';
import 'package:qbola/infra/storage/qbola_database.dart';
import 'package:qbola/infra/transport/relay_transport.dart';
import 'package:qbola/infra/transport/supabase_relay_client.dart';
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

  /// Monitor de red de la app (latencia al relay + tráfico). `null` en tests o
  /// en arranques sin UI; el relay queda entonces sin instrumentar.
  final NetworkMonitor? networkMonitor;

  /// Carga libsodium, resuelve el directorio de datos (DTO-12) y cablea los
  /// vaults sobre el mismo [KeyStore].
  ///
  /// En Android/iOS el [KeyStore] es el respaldado por hardware (P1.6): en
  /// Android, una clave AES-256-GCM no exportable del Keystore envuelve la DMK;
  /// en iOS, el Keychain. En escritorio/tests se usa [InMemoryKeyStore] (la DMK
  /// no persiste, comportamiento DTO-13).
  static Future<AppServices> bootstrap({NetworkMonitor? networkMonitor}) async {
    final sodium = await loadSodiumSumo();
    final crypto = LibsodiumCryptoProvider(sodium);
    const clock = SystemClock();
    final keyStore = _createKeyStore(kDmkAlias);
    final biometricKeyStore = _createKeyStore(kBiometricPinAlias);
    final directory = await getApplicationDocumentsDirectory();
    final identityFactory = IdentityFactory(crypto: crypto, clock: clock);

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
      relaySupabase: buildSupabaseRelayClient(),
      relayStateStore: _createKeyStore(kRelayStateAlias),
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
  }) async {
    await localStore.initialize();
    final QbolaDatabase db = localStore.database;
    final conversations = DriftConversationRepository(db);
    final messages = DriftMessageRepository(db);
    final outbox = DriftOutboxRepository(db);
    final blobs = LocalBlobStore(
      directory: directory,
      keyStore: keyStore,
      crypto: crypto,
    );
    final LocalMessagingService messaging = LocalMessagingService(
      store: localStore,
      localIdentity: localIdentity,
      contacts: contacts,
      conversations: conversations,
      messages: messages,
      outbox: outbox,
      blobs: blobs,
      envelopes: EnvelopeService(crypto: crypto, clock: clock),
      crypto: crypto,
      clock: clock,
      exchangeSecretKey: exchangeSecretKey,
      signingSecretKey: signingSecretKey,
      onPendingContact: onPendingContact,
    );

    final RelayMessaging? relay = _buildRelay(
      localIdentity,
      messaging,
      signingSecretKey,
      contacts,
    );

    // Se captura en local para poder promocionar el tipo dentro del closure.
    final NetworkMonitor? monitor = networkMonitor;

    return ChatSession(
      conversations: conversations,
      messages: messages,
      outbox: outbox,
      blobs: blobs,
      messaging: messaging,
      relay: relay,
      // P2.3: drenador de la cola de salida. Solo hay envío con relay; sin
      // conexión (latencia nula), el drainer no toca la cola.
      drainer: relay == null
          ? null
          : OutboxDrainer(
              outbox: outbox,
              messages: messages,
              send: relay.send,
              clock: clock,
              isOnline: monitor == null
                  ? null
                  : () => monitor.quality != ConnectionQuality.offline,
            ),
    );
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
    );
    final EnvelopeService envelopes = EnvelopeService(
      crypto: crypto,
      clock: clock,
    );
    final NetworkMonitor? monitor = networkMonitor;
    return RelayMessaging(
      transport: RelayTransport(client: client, clock: clock),
      client: client,
      messaging: messaging,
      codec: codec,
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
