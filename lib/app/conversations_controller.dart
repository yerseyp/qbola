// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals
import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:qbola/app/app_services.dart';
import 'package:qbola/app/attachment_loader.dart';
import 'package:qbola/app/chat_session.dart';
import 'package:qbola/app/network_monitor.dart';
import 'package:qbola/app/push_notifications.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/core/logging/startup_trace.dart';
import 'package:qbola/domain/contracts/file_transfer.dart';
import 'package:qbola/domain/models/call_wake.dart';
import 'package:qbola/domain/models/connectivity.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/conversation.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/envelope.dart';
import 'package:qbola/domain/models/envelope_constants.dart'
    show kMaxPayloadBodyBytesV2;
import 'package:qbola/domain/models/file_attachment.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/identity.dart';
import 'package:qbola/domain/models/media_category.dart';
import 'package:qbola/domain/models/message.dart';
import 'package:qbola/domain/models/message_receipt.dart';
import 'package:qbola/domain/models/nearby_authorization.dart';
import 'package:qbola/domain/models/outbox_entry.dart';
import 'package:qbola/domain/models/profile_photo.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/domain/policy/attachment_download_policy.dart';
import 'package:qbola/domain/services/messaging_service.dart';
import 'package:qbola/infra/audio/voice_recorder.dart' show kVoiceMimeType;
import 'package:qbola/infra/codec/file_attachment_codec_v1.dart';
import 'package:qbola/infra/messaging/outbox_drainer.dart';
import 'package:qbola/infra/messaging/relay_messaging.dart';
import 'package:qbola/infra/storage/qbola_downloads.dart';

/// Mensaje tal como lo muestra la interfaz.
final class ChatMessage {
  const ChatMessage({
    required this.text,
    required this.isOutgoing,
    required this.sentAt,
    required this.state,
    this.id = '',
    this.contentType = MessageContentType.text,
    this.payloadRef,
    this.fileSizeBytes,
    this.replyToId,
  });

  /// Contenido en claro del mensaje (para audio, un placeholder; para
  /// adjuntos, el nombre del archivo).
  final String text;

  /// `true` si lo escribió la identidad local.
  final bool isOutgoing;

  /// Momento local de composición/recepción.
  final DateTime sentAt;

  /// Estado lógico del mensaje (ver [MessageState]).
  final MessageState state;

  /// Identificador canónico del mensaje (`MessageId`); vacío en memoria pura.
  final String id;

  /// Tipo de contenido (texto, audio…).
  final MessageContentType contentType;

  /// Referencia al blob local que respalda el contenido, si aplica.
  final BlobRef? payloadRef;

  /// Tamaño del adjunto en claro (bytes). `null` para mensajes sin adjunto.
  final int? fileSizeBytes;

  /// `MessageId` del mensaje citado (responder), o `null` si no es una cita.
  final String? replyToId;
}

/// Conversación local con un contacto.
final class ContactConversation {
  ContactConversation({required this.contact});

  /// Contacto con el que se mantiene la conversación.
  final Contact contact;

  /// Mensajes en orden cronológico.
  final List<ChatMessage> messages = <ChatMessage>[];

  /// Mensajes recibidos sin leer (contador de la lista de chats).
  int unread = 0;

  /// Instante del último mensaje, o `null` si aún no hay ninguno.
  DateTime? get lastMessageAt => messages.isEmpty ? null : messages.last.sentAt;

  /// Texto de vista previa para la lista de chats.
  String get preview =>
      messages.isEmpty ? 'Sin mensajes todavía' : messages.last.text;
}

/// Mensajes visibles de una conversación y cuántos mensajes se ocultaron por
/// ser **fotos de perfil** entrantes (no cuentan como no leídos).
typedef _LoadedMessages = ({List<ChatMessage> messages, int hiddenIncoming});

/// Conversaciones respaldadas por el almacén local cifrado (P2).
///
/// Carga conversaciones y mensajes desde la base SQLCipher y persiste los
/// envíos. El cuerpo de cada mensaje vive **cifrado** en el [ChatSession.blobs]
/// y `messages.payloadRef` lo referencia. El sellado y el transporte llegan en
/// P2.2: hasta entonces los salientes quedan en [MessageState.queued].
///
/// Si el almacén no puede abrirse (p. ej. sin DMK), degrada a memoria con
/// [warning] fijado, sin romper la UI.
final class ConversationsController extends ChangeNotifier {
  ConversationsController({
    required AppServices services,
    required Identity localIdentity,
    required List<Contact> Function() contacts,
    Uint8List Function()? signingSecretKey,
    Uint8List Function()? exchangeSecretKey,
    Future<void> Function(Contact contact)? onPendingContact,
    void Function(Contact contact)? onIncomingMessage,
    void Function(Contact contact, Uint8List bytes)? onProfilePhoto,
    void Function(Contact contact)? onConversationRead,
    void Function(Contact contact, String callId)? onIncomingCallWake,
    bool Function()? readReceiptsEnabled,
    NetworkMonitor? networkMonitor,
    Clock clock = const SystemClock(),
    bool Function()? nearbyEnabled,
    RelayAudience Function()? relayAudience,
  }) : _services = services,
       _localIdentity = localIdentity,
       _contacts = contacts,
       _signingSecretKey = signingSecretKey,
       _exchangeSecretKey = exchangeSecretKey,
       _onPendingContact = onPendingContact,
       _onIncomingMessage = onIncomingMessage,
       _onProfilePhoto = onProfilePhoto,
       _onConversationRead = onConversationRead,
       _onIncomingCallWake = onIncomingCallWake,
       _readReceiptsEnabled = readReceiptsEnabled,
       _monitor = networkMonitor,
       _clock = clock,
       _nearbyEnabled = nearbyEnabled,
       _relayAudience = relayAudience;

  /// Número máximo de mensajes cargados por conversación.
  static const int _pageSize = 200;

  /// Hasta dónde retrocede el camino **ligero** de la lista para corregir el
  /// contador de no leídos por fotos de perfil (ver [_buildLazyPreview]).
  static const int _lightUnreadScan = 12;

  /// Tope al recorrer una conversación para medir o vaciar descargas.
  static const int _mediaScanLimit = 50000;

  final AppServices _services;
  final Identity _localIdentity;
  final List<Contact> Function() _contacts;
  final Uint8List Function()? _signingSecretKey;
  final Uint8List Function()? _exchangeSecretKey;

  /// Callback de solicitudes de mensaje: registra el contacto `pending` de un
  /// remitente desconocido antes de que se persista su mensaje.
  final Future<void> Function(Contact contact)? _onPendingContact;

  /// Callback de **mensaje entrante nuevo**: la UI lo usa para sonar y mostrar
  /// el aviso del sistema (respetando silencio por chat y ajustes).
  final void Function(Contact contact)? _onIncomingMessage;

  /// Callback de **foto de perfil recibida** (FASE B): el adjunto entrante lleva
  /// el nombre reservado [kProfilePhotoFileName]; la UI lo guarda como avatar del
  /// contacto.
  final void Function(Contact contact, Uint8List bytes)? _onProfilePhoto;

  /// Ids de los mensajes de foto de perfil ya convertidos en avatar (FASE B).
  final Set<String> _absorbedProfilePhotos = <String>{};

  /// Callback de **conversación leída**: la UI retira el aviso del sistema de
  /// ese chat, para que el globo del icono no se quede colgado.
  final void Function(Contact contact)? _onConversationRead;

  /// Callback de **despertar de llamada** entrante (C8.3a): la UI muestra la
  /// llamada (suena, con Aceptar/Rechazar) aunque haya llegado con la app
  /// cerrada y solo se conozca el `callId` (sin SDP).
  final void Function(Contact contact, String callId)? _onIncomingCallWake;

  /// `true` si el usuario acepta enviar **acuses de lectura** (T8). Por defecto
  /// (sin proveedor) se consideran activados.
  final bool Function()? _readReceiptsEnabled;
  final Clock _clock;

  /// `true` si el usuario activó la red local (Nearby). Se consulta al abrir la
  /// sesión; un cambio requiere reabrirla (C9.15).
  final bool Function()? _nearbyEnabled;

  /// Audiencia efectiva del relay cercano (C9.16-C). Se consulta al abrir la
  /// sesión; un cambio requiere reabrirla.
  final RelayAudience Function()? _relayAudience;

  /// Codec del descriptor de adjunto: lo único que viaja dentro del sobre.
  static const FileAttachmentCodecV1 _fileCodec = FileAttachmentCodecV1();

  /// Caché en memoria de adjuntos listos para mostrar: la copia local del
  /// emisor y lo ya descargado por el receptor, por `messageId`.
  final Map<String, Uint8List> _fileCache = <String, Uint8List>{};

  /// Caché de **miniaturas** ya extraídas del descriptor, por `messageId`
  /// (`null` = el descriptor no traía miniatura). Evita volver a descifrar el
  /// descriptor al hacer scroll y da el aspecto real de forma **síncrona**.
  final Map<String, MediaThumbnail?> _thumbnailCache =
      <String, MediaThumbnail?>{};

  /// Suscripción a los sobres entrantes ya persistidos por el relay.
  StreamSubscription<Envelope>? _relaySub;

  /// Suscripción a los **despertares de llamada** entrantes (C8.3a).
  StreamSubscription<IncomingCallWake>? _callWakeSub;

  /// Suscripción a los **acuses de entrega/lectura** entrantes (T8).
  StreamSubscription<IncomingReceipt>? _receiptSub;

  /// Suscripción a los cambios de la cola de salida (P2.3): refleja en la UI el
  /// estado real de envío (enviando, esperando acuse, reintentando, fallido…).
  StreamSubscription<OutboxEntry>? _outboxSub;

  /// Refresco del token de avisos push: hay que volver a registrarlo en el relay
  /// cada vez que Firebase lo renueva.
  StreamSubscription<String>? _pushSub;

  /// Monitor de red: al recuperar la conexión se reanudan los reintentos
  /// pendientes de la cola (P2.3) sin esperar al backoff.
  NetworkMonitor? _monitor;
  bool _wasOffline = false;

  final Map<String, ContactConversation> _byContactId =
      <String, ContactConversation>{};

  ChatSession? _session;

  /// `true` si la persistencia local está activa.
  bool get isPersistent => _session != null;

  String? _warning;

  /// Aviso de degradación (almacén no disponible), o `null` si todo va bien.
  String? get warning => _warning;

  /// Caché de [conversations] (PE2): evita reconstruir y reordenar la lista en
  /// cada acceso desde los builds. Se invalida en cada notificación.
  List<ContactConversation>? _conversationsCache;

  /// PE5: contactos cuyo **historial completo** está cargado. El resto solo tiene
  /// el **último** mensaje (suficiente para pintar la lista). Se limpia al recargar.
  final Set<String> _fullyLoadedContacts = <String>{};

  /// PE5: `conversationId` por contacto, para cargar el historial bajo demanda.
  final Map<String, ConversationId> _conversationIdByContact =
      <String, ConversationId>{};

  /// Avance (0..1) de la **subida** del saliente provisional, por mensaje.
  ///
  /// Mientras un archivo se está subiendo existe una burbuja **provisional**
  /// (id `upload-N`) que se pinta con este porcentaje, igual que la descarga
  /// muestra el suyo. Al terminar, la provisional se sustituye por el mensaje
  /// real y la entrada se borra.
  final Map<String, double> _uploadProgress = <String, double>{};

  /// Secuencia para los identificadores de las burbujas provisionales de subida.
  int _uploadSeq = 0;

  /// Avance (0..1) de la subida del mensaje [messageId], o `null` si no aplica.
  double? uploadProgressFor(String messageId) => _uploadProgress[messageId];

  /// Conversaciones con al menos un mensaje, ordenadas por actividad reciente.
  List<ContactConversation> get conversations {
    final List<ContactConversation>? cached = _conversationsCache;
    if (cached != null) {
      return cached;
    }
    final List<ContactConversation> all = _byContactId.values
        .where(
          (ContactConversation conversation) =>
              conversation.messages.isNotEmpty,
        )
        .toList();
    all.sort((ContactConversation a, ContactConversation b) {
      final DateTime? left = a.lastMessageAt;
      final DateTime? right = b.lastMessageAt;
      if (left == null || right == null) {
        return 0;
      }
      return right.compareTo(left);
    });
    _conversationsCache = all;
    return all;
  }

  /// `true` si ya hay un aviso programado para este turno del bucle de eventos.
  bool _notifyScheduled = false;

  /// `true` tras `dispose()` (no se avisa a un listenable destruido).
  bool _disposed = false;

  @override
  void notifyListeners() {
    // PE2: cualquier cambio invalida la caché de la lista de chat.
    _conversationsCache = null;
    // Coalesce: varios cambios dentro del mismo turno del bucle de eventos
    // producen **una sola** reconstrucción (p. ej. una ráfaga de acuses de
    // entrega/lectura o de estados de outbox), en lugar de reconstruir la
    // pantalla de chat completa una vez por evento.
    if (_notifyScheduled || _disposed) {
      return;
    }
    _notifyScheduled = true;
    scheduleMicrotask(() {
      _notifyScheduled = false;
      if (_disposed) {
        return;
      }
      super.notifyListeners();
    });
  }

  /// Devuelve (creando si hace falta) la conversación con [contact].
  ContactConversation conversationWith(Contact contact) =>
      _byContactId.putIfAbsent(
        contact.id.value,
        () => ContactConversation(contact: contact),
      );

  /// Abre el almacén local, carga las conversaciones y arranca el relay.
  ///
  /// Si el almacén no está disponible, deja el controlador en modo memoria. Si
  /// el relay no arranca (p. ej. sin red), la mensajería local sigue operativa y
  /// los salientes quedan en cola; se avisa por [warning].
  Future<void> load() async {
    StartupTrace.mark('load: inicio');
    await _disposeRelay();
    _byContactId.clear();
    // PE5: reinicia el estado de carga perezosa (el historial se pedirá al abrir).
    _fullyLoadedContacts.clear();
    _conversationIdByContact.clear();
    try {
      final ChatSession session = await StartupTrace.measure(
        'openChat',
        () => _services.openChat(
          localIdentity: _localIdentity,
          contacts: _contacts,
          signingSecretKey: _signingSecretKey,
          exchangeSecretKey: _exchangeSecretKey,
          onPendingContact: _onPendingContact,
          isNearbyEnabled: _nearbyEnabled,
          relayAudience: _relayAudience,
        ),
      );
      _session = session;
      _warning = null;
      // Los canales de **llamada** necesitan el JWT de Realtime: adelanta la
      // sesión anónima del relay (sin abrir el buzón) para que puedan
      // suscribirse sin esperar al arranque completo. Medido: esperaban
      // 500–780 ms al token, así que el teléfono tardaba en poder **recibir**
      // una llamada tras abrir la app.
      final RelayMessaging? earlyRelay = session.relay;
      if (earlyRelay != null) {
        unawaited(earlyRelay.prepareSession());
      }
      await StartupTrace.measure('_loadPersisted', _loadPersisted);

      // C8.3a: escucha los despertares de llamada del servicio de mensajería
      // (sobre `kind='call'` ya descifrado) para mostrar la llamada entrante.
      _callWakeSub = session.messaging.incomingCallWakes.listen(_onCallWake);

      // T8: escucha los acuses de entrega/lectura entrantes para marcar el
      // mensaje original como entregado/leído (✓✓ gris → ✓✓ morado).
      _receiptSub = session.messaging.incomingReceipts.listen(_onReceipt);

      final RelayMessaging? relay = session.relay;
      if (relay != null) {
        _relaySub = relay.received.listen(
          (Envelope _) => unawaited(_reloadIncoming()),
        );
        try {
          await StartupTrace.measure('relay.start', relay.start);
          // Avisos push (app cerrada): el relay guarda el token para poder
          // avisar sin que haya un proceso propio consultando el buzón.
          unawaited(_registerPushToken(relay));
          _pushSub ??= PushNotifications.onTokenRefresh.listen(
            (String token) => unawaited(relay.registerPushToken(token)),
          );
        } catch (error) {
          _warning =
              'Relay no disponible (${_describe(error)}); los mensajes '
              'quedarán en cola.';
        }
      }

      // P2.3: drena la cola de salida (envía y reintenta con backoff).
      final OutboxDrainer? drainer = session.drainer;
      if (drainer != null) {
        _outboxSub = drainer.updates.listen(_onOutboxUpdate);
        await StartupTrace.measure('drainer.start', drainer.start);
      }

      // C9.15: arranca el descubrimiento Nearby si el usuario lo activó. El
      // transporte LAN ya quedó registrado en el manager del relay; aquí solo se
      // enciende el descubrimiento. Fail-soft: si falla, seguimos con Supabase.
      final nearby = session.nearby;
      if (nearby != null) {
        try {
          await StartupTrace.measure('nearby.start', nearby.start);
        } catch (_) {
          // Sin Nearby seguimos por el relay.
        }
      }
    } catch (error) {
      _session = null;
      _warning =
          'No se pudo abrir el almacén local; los mensajes no se '
          'conservarán entre reinicios: $error';
    }
    StartupTrace.mark('load: fin');
    notifyListeners();
  }

  /// Registra en el relay el token de avisos push de este dispositivo.
  ///
  /// Best-effort: sin Firebase (o sin red) el relay se queda sin token y no
  /// manda avisos; la mensajería no se ve afectada.
  Future<void> _registerPushToken(RelayMessaging relay) async {
    final String? token = await PushNotifications.token();
    if (token != null) {
      await relay.registerPushToken(token);
    }
  }

  /// Añade un mensaje saliente y lo persiste (o queda solo en memoria si el
  /// almacén no está disponible).
  ///
  /// [replyToId] cita (responde) otro mensaje de la conversación.
  Future<void> sendText(Contact contact, String text, {String? replyToId}) async {
    final String body = text.trim();
    if (body.isEmpty) {
      return;
    }
    final ChatSession? session = _session;
    if (session == null) {
      _append(
        contact,
        body,
        state: MessageState.local,
        sentAt: _clock.now(),
        replyToId: replyToId,
      );
      return;
    }
    try {
      final Uint8List bytes = Uint8List.fromList(utf8.encode(body));
      final BlobRef ref = await session.blobs.put(
        bytes,
        contentType: 'text/plain',
      );
      final Message message = await session.messaging.createOutgoing(
        recipient: contact.id,
        contentType: MessageContentType.text,
        payloadRef: ref,
        replyTo: _messageIdOrNull(replyToId),
      );
      _append(
        contact,
        body,
        state: MessageState.queued,
        sentAt: message.createdAt.toLocal(),
        id: message.id.value,
        replyToId: replyToId,
      );

      // P2.3: el envío lo hace el drainer (con reintentos y backoff); aquí solo
      // se le avisa para que intente ya.
      session.drainer?.kick();
    } catch (error) {
      _warning = 'No se pudo guardar el mensaje: $error';
      _append(
        contact,
        body,
        state: MessageState.failed,
        sentAt: _clock.now(),
        replyToId: replyToId,
      );
    }
  }

  /// Añade una **ficha de contacto** saliente (otro contacto de Qbolá).
  ///
  /// Viaja como mensaje de contenido `contact` con la ficha en el cuerpo: no se
  /// añade ningún tipo nuevo al protocolo ni se reimplementa el envío.
  Future<void> sendContact(
    Contact contact,
    String card, {
    String? replyToId,
  }) async {
    final String body = card.trim();
    if (body.isEmpty) {
      return;
    }
    final ChatSession? session = _session;
    if (session == null) {
      _append(
        contact,
        body,
        state: MessageState.local,
        sentAt: _clock.now(),
        contentType: MessageContentType.contact,
        replyToId: replyToId,
      );
      return;
    }
    try {
      final Uint8List bytes = Uint8List.fromList(utf8.encode(body));
      final BlobRef ref = await session.blobs.put(
        bytes,
        contentType: 'text/plain',
      );
      final Message message = await session.messaging.createOutgoing(
        recipient: contact.id,
        contentType: MessageContentType.contact,
        payloadRef: ref,
        replyTo: _messageIdOrNull(replyToId),
      );
      _append(
        contact,
        body,
        state: MessageState.queued,
        sentAt: message.createdAt.toLocal(),
        id: message.id.value,
        contentType: MessageContentType.contact,
        replyToId: replyToId,
      );
      session.drainer?.kick();
    } catch (error) {
      _warning = 'No se pudo guardar el mensaje: $error';
      _append(
        contact,
        body,
        state: MessageState.failed,
        sentAt: _clock.now(),
        contentType: MessageContentType.contact,
        replyToId: replyToId,
      );
    }
  }

  /// Añade un **mensaje de voz** saliente y lo persiste/transmite (P2.4).
  ///
  /// Reutiliza el mismo camino que [sendText]: el audio se guarda cifrado en el
  /// [ChatSession.blobs] y viaja **inline** dentro del `Envelope v1`. Si supera
  /// el tope del sobre, se rechaza sin sellar nada. Ver `docs/p2-4-audio.md`.
  Future<void> sendAudio(Contact contact, Uint8List bytes, {String? replyToId}) async {
    if (bytes.isEmpty) {
      return;
    }
    if (bytes.length > kMaxPayloadBodyBytesV2) {
      _warning = 'El mensaje de voz es demasiado largo para enviarlo.';
      notifyListeners();
      return;
    }
    final ChatSession? session = _session;
    if (session == null) {
      _append(
        contact,
        _audioPlaceholder,
        state: MessageState.local,
        sentAt: _clock.now(),
        contentType: MessageContentType.audio,
        replyToId: replyToId,
      );
      return;
    }
    try {
      final BlobRef ref = await session.blobs.put(
        bytes,
        contentType: kVoiceMimeType,
      );
      final Message message = await session.messaging.createOutgoing(
        recipient: contact.id,
        contentType: MessageContentType.audio,
        payloadRef: ref,
        replyTo: _messageIdOrNull(replyToId),
      );
      _append(
        contact,
        _audioPlaceholder,
        state: MessageState.queued,
        sentAt: message.createdAt.toLocal(),
        id: message.id.value,
        contentType: MessageContentType.audio,
        payloadRef: ref,
        replyToId: replyToId,
      );

      // P2.3: el envío lo hace el drainer (con reintentos y backoff).
      session.drainer?.kick();
    } catch (error) {
      _warning = 'No se pudo guardar el mensaje: $error';
      _append(
        contact,
        _audioPlaceholder,
        state: MessageState.failed,
        sentAt: _clock.now(),
        contentType: MessageContentType.audio,
        replyToId: replyToId,
      );
    }
  }

  /// Deposita un **despertar de llamada** (C8.2).
  ///
  /// Es un mensaje de control `kind='call'` que avisa al destinatario con la app
  /// cerrada. Lleva solo `{v, id, t, ts}` (el `callId` y el tipo): **nada** de
  /// SDP/ICE. Viaja por el outbox (con reintentos; se sella como sobre de vida
  /// corta) y **no** crea burbuja en el chat.
  Future<void> sendCallWake(Contact contact, {required String callId}) async {
    final ChatSession? session = _session;
    if (session == null || callId.isEmpty) {
      debugPrint(
        '[QBOLA-CALL] wake omitido (session=${session != null} call=$callId)',
      );
      return;
    }
    try {
      final CallWake wake = CallWake(
        callId: callId,
        timestampMs: _clock.now().toUtc().millisecondsSinceEpoch,
      );
      final BlobRef ref = await session.blobs.put(
        wake.encode(),
        contentType: 'application/json',
      );
      await session.messaging.createOutgoing(
        recipient: contact.id,
        contentType: MessageContentType.call,
        payloadRef: ref,
      );
      // P2.3: el envío lo hace el drainer (con reintentos y backoff).
      session.drainer?.kick();
      debugPrint('[QBOLA-CALL] wake encolado call=$callId');
    } catch (error) {
      debugPrint('[QBOLA-CALL] wake falló: $error');
      _warning = 'No se pudo avisar de la llamada: $error';
      notifyListeners();
    }
  }

  /// Añade un **archivo adjunto** saliente (documento, imagen o vídeo).
  ///
  /// El archivo se cifra y se deposita en el relay de objetos ciego; por el
  /// relay de sobres viaja solo el descriptor (clave + nonce + id), que cabe de
  /// sobra en el `Envelope v1`. Devuelve `true` si se encoló.
  ///
  /// Con [silent] no se fija [warning] si falla: lo usan los envíos automáticos
  /// (p. ej. la foto de perfil) para no avisar por un intento en segundo plano.
  Future<bool> sendFile(
    Contact contact, {
    required Uint8List bytes,
    required String name,
    required String mimeType,
    MediaThumbnail? thumbnail,
    String? replyToId,
    bool silent = false,
  }) async {
    if (bytes.isEmpty) {
      return false;
    }
    if (bytes.length > kMaxAttachmentBytes) {
      if (!silent) {
        _warning = 'El archivo supera el tamaño máximo permitido.';
        notifyListeners();
      }
      return false;
    }
    final ChatSession? session = _session;
    final FileTransfer? files = session?.files;
    if (session == null || files == null) {
      if (!silent) {
        _warning =
            'El envío de archivos necesita el relay; revisa la conexión.';
        notifyListeners();
      }
      return false;
    }
    final MessageContentType kind = _contentTypeFor(mimeType);
    // La foto de perfil viaja como archivo pero **no** es un mensaje de chat: no
    // se dibuja (ni provisional ni definitivo). El receptor la usa como avatar
    // (FASE B, §23).
    final bool isProfilePhoto = name == kProfilePhotoFileName;

    // Burbuja **provisional**: el archivo aparece al instante y muestra el
    // avance de la subida (como la descarga); al terminar se sustituye por el
    // mensaje real, que ya lleva el descriptor del adjunto.
    final String pendingId = 'upload-${++_uploadSeq}';
    _uploadProgress[pendingId] = 0;
    if (!isProfilePhoto) {
      _append(
        contact,
        name,
        state: MessageState.sending,
        sentAt: _clock.now().toLocal(),
        id: pendingId,
        contentType: kind,
        fileSizeBytes: bytes.length,
        replyToId: replyToId,
      );
    }

    // Solo se avisa cuando cambia el **porcentaje entero**: evita reconstruir la
    // lista en cada fragmento de 64 KiB.
    int lastPercent = 0;
    void onProgress(int sent, int? total) {
      if (total == null || total <= 0) {
        return;
      }
      final int percent = (sent * 100 ~/ total).clamp(0, 100);
      if (percent == lastPercent) {
        return;
      }
      lastPercent = percent;
      _uploadProgress[pendingId] = percent / 100;
      notifyListeners();
    }

    try {
      final Stopwatch uploadWatch = Stopwatch()..start();
      final FileAttachment uploaded = await files.upload(
        bytes: bytes,
        name: name,
        mimeType: mimeType,
        recipientHint: _hintFor(session, contact),
        onProgress: onProgress,
      );
      uploadWatch.stop();
      // La miniatura (si la hay) viaja **dentro** del descriptor: la vista
      // previa se ve al instante en ambos extremos sin descargar el archivo.
      final FileAttachment attachment =
          (thumbnail == null || thumbnail.bytes.isEmpty)
          ? uploaded
          : FileAttachment(
              fileKey: uploaded.fileKey,
              nonce: uploaded.nonce,
              objectId: uploaded.objectId,
              recipientHint: uploaded.recipientHint,
              sizeBytes: uploaded.sizeBytes,
              mimeType: uploaded.mimeType,
              name: uploaded.name,
              thumbnail: thumbnail,
            );
      _removeMessage(contact, pendingId);
      _uploadProgress.remove(pendingId);
      // Medición: bytes realmente subidos y tiempo (velocidad efectiva).
      _recordData(
        TransferKind.attachment,
        uploaded.sizeBytes,
        outgoing: true,
        elapsed: uploadWatch.elapsed,
        contactId: contact.id.value,
      );

      final BlobRef ref = await session.blobs.put(
        _fileCodec.encode(attachment),
        contentType: kFileDescriptorContentType,
      );
      final Message message = await session.messaging.createOutgoing(
        recipient: contact.id,
        // La foto de perfil se guarda con su propio tipo local (viaja como
        // `image` en el sobre): la lista la salta sin descifrar su blob.
        contentType: isProfilePhoto
            ? MessageContentType.profilePhoto
            : kind,
        payloadRef: ref,
        replyTo: _messageIdOrNull(replyToId),
      );
      // El emisor conserva su copia en memoria para la vista previa y adelanta
      // la miniatura: así su propia burbuja ya nace con la forma correcta.
      _fileCache[message.id.value] = bytes;
      if (thumbnail != null && thumbnail.bytes.isNotEmpty) {
        _thumbnailCache[message.id.value] = thumbnail;
      }
      if (!isProfilePhoto) {
        _append(
          contact,
          attachment.name,
          state: MessageState.queued,
          sentAt: message.createdAt.toLocal(),
          id: message.id.value,
          contentType: kind,
          payloadRef: ref,
          fileSizeBytes: attachment.sizeBytes,
          replyToId: replyToId,
        );
      }
      session.drainer?.kick();
      return true;
    } catch (error) {
      _removeMessage(contact, pendingId);
      _uploadProgress.remove(pendingId);
      if (!silent) {
        _warning = 'No se pudo enviar el archivo: ${_describe(error)}';
        notifyListeners();
      }
      return false;
    }
  }

  /// Quita de la vista el mensaje [id] de [contact] (p. ej. la burbuja
  /// provisional de una subida). No toca el almacén: nunca se persistió.
  void _removeMessage(Contact contact, String id) {
    final ContactConversation? conversation = _byContactId[contact.id.value];
    conversation?.messages.removeWhere((ChatMessage m) => m.id == id);
  }

  /// Descriptor del adjunto de [message], o `null` si no es un adjunto legible.
  Future<FileAttachment?> attachmentOf(ChatMessage message) async {
    final ChatSession? session = _session;
    if (session == null) {
      return null;
    }
    return _decodeAttachment(session, message.payloadRef);
  }

  /// Registra tráfico de datos en el monitor de red (medición), si está wireado.
  void _recordData(
    TransferKind kind,
    int bytes, {
    required bool outgoing,
    Duration? elapsed,
    String? contactId,
  }) {
    _monitor?.recordTransfer(
      kind: kind,
      outgoing: outgoing,
      bytes: bytes,
      elapsed: elapsed,
      contactId: contactId,
    );
  }

  /// Conectividad observada (Wi-Fi vs datos móviles) para la política de datos.
  ConnectivityState get connectivityState => _services.connectivity.current;

  /// `true` si el adjunto de [message] puede cargarse solo: porque la política
  /// de datos lo permite (imagen pequeña en la red actual) **o** porque ya hay
  /// copia local (p. ej. el emisor, que conserva sus bytes para la vista previa).
  bool shouldAutoDownloadAttachment(ChatMessage message) {
    final AttachmentFetch fetch = decideAttachmentFetch(
      contentType: message.contentType,
      sizeBytes: message.fileSizeBytes ?? 0,
      hasLocalCopy: _fileCache[message.id] != null,
      connectivity: connectivityState,
    );
    return fetch == AttachmentFetch.auto || fetch == AttachmentFetch.cached;
  }

  /// Miniatura incrustada en el descriptor de [message], o `null` si no la hay.
  ///
  /// Es una lectura **local** del descriptor (nunca toca la red): permite que la
  /// burbuja muestre la vista previa al instante, en ambos extremos.
  Future<MediaThumbnail?> thumbnailOf(ChatMessage message) async {
    if (_thumbnailCache.containsKey(message.id)) {
      return _thumbnailCache[message.id];
    }
    final FileAttachment? attachment = await attachmentOf(message);
    final MediaThumbnail? thumbnail = attachment?.thumbnail;
    _thumbnailCache[message.id] = thumbnail;
    return thumbnail;
  }

  /// Relación de aspecto (ancho / alto) del adjunto de [message] si **ya se
  /// conoce**, sin tocar disco ni red.
  ///
  /// La burbuja la usa para reservar la forma correcta desde el primer fotograma
  /// (así no se deforma ni salta el scroll). Mientras el descriptor no se haya
  /// leído devuelve `null` y la burbuja cae en su tamaño por defecto.
  double? aspectOf(ChatMessage message) => _thumbnailCache[message.id]?.aspect;

  /// Bytes ocupados por la caché persistente de adjuntos.
  int get attachmentCacheBytes => _services.attachmentCache.usedBytes;

  /// Cuántos adjuntos guarda la caché persistente.
  int get attachmentCacheCount => _services.attachmentCache.length;

  /// Límite configurado de la caché persistente de adjuntos (bytes).
  int get attachmentCacheMaxBytes => _services.attachmentCache.maxBytes;

  /// Cambia el límite de la caché de adjuntos (desaloja lo que sobre, LRU).
  Future<void> setAttachmentCacheMaxBytes(int value) async {
    await _services.attachmentCache.setMaxBytes(value);
    notifyListeners();
  }

  /// Vacía la caché persistente de adjuntos descargados.
  Future<void> clearAttachmentCache() async {
    await _services.attachmentCache.clear();
    notifyListeners();
  }

  /// Bytes ya descifrados y en memoria para [message], o `null` si no están.
  ///
  /// Permite reutilizar un adjunto (compartir, reenviar) sin volver a bajarlo.
  Uint8List? cachedAttachment(ChatMessage message) => _fileCache[message.id];

  /// Bytes **descifrados** del adjunto de [message].
  ///
  /// Orden de búsqueda (ahorro de datos):
  ///   1. memoria de la sesión;
  ///   2. **caché persistente** en disco → no se toca la red;
  ///   3. descarga del relay y **se guarda** para no volver a gastar datos.
  ///
  /// `null` si no hay relay, si la descarga falla o si el objeto ya no existe.
  /// [onProgress] deja que la interfaz muestre el avance real.
  Future<Uint8List?> loadAttachment(
    ChatMessage message, {
    FileDownloadProgress? onProgress,
  }) async {
    final Uint8List? inMemory = _fileCache[message.id];
    if (inMemory != null) {
      return inMemory;
    }
    final ChatSession? session = _session;
    final FileTransfer? files = session?.files;
    if (session == null || files == null) {
      return null;
    }
    final FileAttachment? attachment = await attachmentOf(message);
    if (attachment == null) {
      return null;
    }

    final AttachmentLoader loader = AttachmentLoader(
      cache: _services.attachmentCache,
      files: files,
    );
    final Stopwatch downloadWatch = Stopwatch()..start();
    bool fromCache = false;
    try {
      final Uint8List bytes = await loader.load(
        attachment,
        messageId: message.id,
        onProgress: onProgress,
        onSource: (bool cached) => fromCache = cached,
      );
      downloadWatch.stop();
      if (!fromCache) {
        // Medición: bytes realmente descargados (los de caché no gastan datos).
        _recordData(
          TransferKind.attachment,
          bytes.length,
          outgoing: false,
          elapsed: downloadWatch.elapsed,
        );
      }
      _fileCache[message.id] = bytes;
      notifyListeners();
      return bytes;
    } catch (error) {
      debugPrint('[QBOLA-FILE] no se pudo descargar: $error');
      _warning = 'No se pudo descargar el archivo: ${_describe(error)}';
      notifyListeners();
      return null;
    }
  }

  /// Hint (16 B) del buzzón de [contact]: primer segmento de la ruta del objeto.
  Uint8List _hintFor(ChatSession session, Contact contact) =>
      session.envelopes.deriveHint(contact.signingKey);

  /// Carpeta pública **«Qbola Descargas»** (guardar adjuntos en un lugar
  /// visible del teléfono).
  QbolaDownloads get downloads => _services.downloads;

  /// Descarga el adjunto de [message] y lo guarda en
  /// `«Qbola Descargas»/<category>/`. Devuelve la **ruta** guardada, o `null`
  /// si no se pudieron obtener los bytes (sin conexión, borrado…).
  Future<String?> saveAttachmentToDownloads(
    ChatMessage message, {
    required MediaCategory category,
  }) async {
    final Uint8List? bytes = await loadAttachment(message);
    if (bytes == null) {
      return null;
    }
    final file = await _services.downloads.save(
      bytes,
      name: _fileNameFor(message),
      category: category,
    );
    return file.path;
  }

  /// Nombre de archivo con el que guardar [message] en «Qbola Descargas».
  String _fileNameFor(ChatMessage message) {
    final String name = message.text.trim();
    if (name.isNotEmpty && name.contains('.')) {
      return name;
    }
    // Las notas de voz viajan con un texto sin extensión: se guardan como M4A.
    if (message.contentType == MessageContentType.audio) {
      return '${name.isEmpty ? 'nota-de-voz' : name}.m4a';
    }
    return name.isEmpty ? 'archivo' : name;
  }

  /// Tipo de contenido del adjunto según su MIME.
  MessageContentType _contentTypeFor(String mimeType) {
    final String mime = mimeType.toLowerCase();
    if (mime.startsWith('image/')) {
      return MessageContentType.image;
    }
    if (mime.startsWith('video/')) {
      return MessageContentType.video;
    }
    return MessageContentType.document;
  }

  /// Bytes **descifrados** del contenido de [message] desde el almacén local.
  ///
  /// `null` si no hay almacén, si el mensaje no tiene blob o si no se puede
  /// leer. Lo usa la burbuja de audio para reproducir.
  Future<Uint8List?> readPayload(ChatMessage message) async {
    final ChatSession? session = _session;
    final BlobRef? ref = message.payloadRef;
    if (session == null || ref == null) {
      return null;
    }
    try {
      return await session.blobs.read(ref);
    } catch (_) {
      return null;
    }
  }

  /// Descarta la conversación local con [contact] (p. ej. al eliminarlo).
  void removeConversationFor(Contact contact) {
    if (_byContactId.remove(contact.id.value) != null) {
      notifyListeners();
    }
  }

  /// **Vacía** la conversación con [contact]: borra sus mensajes y sus blobs,
  /// pero conserva el contacto. Devuelve `true` si se pudo aplicar.
  Future<bool> clearConversation(Contact contact) async {
    final ChatSession? session = _session;
    if (session == null) {
      conversationWith(contact).messages.clear();
      notifyListeners();
      return true;
    }
    try {
      final ConversationId? id = await _conversationIdFor(session, contact);
      if (id != null) {
        await _purgeMessages(session, id);
        await session.messages.deleteByConversation(id);
      }
      conversationWith(contact).messages.clear();
      notifyListeners();
      return true;
    } catch (error) {
      _warning = 'No se pudo vaciar la conversación: ${_describe(error)}';
      notifyListeners();
      return false;
    }
  }

  /// **Elimina** la conversación con [contact]: borra mensajes, blobs y la
  /// propia conversación. Devuelve `true` si se pudo aplicar.
  Future<bool> deleteConversation(Contact contact) async {
    final ChatSession? session = _session;
    if (session == null) {
      removeConversationFor(contact);
      return true;
    }
    try {
      final ConversationId? id = await _conversationIdFor(session, contact);
      if (id != null) {
        await _purgeMessages(session, id);
        await session.messages.deleteByConversation(id);
        await session.conversations.delete(id);
      }
      removeConversationFor(contact);
      return true;
    } catch (error) {
      _warning = 'No se pudo eliminar la conversación: ${_describe(error)}';
      notifyListeners();
      return false;
    }
  }

  /// ID de la conversación almacenada con [contact], o `null` si no hay fila.
  Future<ConversationId?> _conversationIdFor(
    ChatSession session,
    Contact contact,
  ) async {
    final List<Conversation> stored = await session.conversations.all();
    for (final Conversation conversation in stored) {
      if (conversation.contactId.value == contact.id.value) {
        return conversation.id;
      }
    }
    return null;
  }

  /// Borra los blobs de los mensajes de [conversationId] (libera su cuerpo).
  Future<void> _purgeMessages(
    ChatSession session,
    ConversationId conversationId,
  ) async {
    final List<Message> rows = await session.messages.byConversation(
      conversationId,
      limit: _mediaScanLimit,
    );
    for (final Message row in rows) {
      final BlobRef? ref = row.payloadRef;
      if (ref == null) {
        continue;
      }
      try {
        await session.blobs.delete(ref);
      } on Object {
        // El blob ya no estaba: no hay nada que liberar.
      }
    }
  }

  /// Bytes de la multimedia descargada (no cuenta los cuerpos de texto).
  ///
  /// El texto también vive en el almacén de blobs cifrado; aquí solo se suman
  /// los mensajes que no son de texto.
  Future<int> downloadedMediaBytes() async {
    final ChatSession? session = _session;
    if (session == null) {
      return 0;
    }
    int total = 0;
    for (final Message row in await _mediaMessages(session)) {
      total += row.payloadRef?.sizeBytes ?? 0;
    }
    return total;
  }

  /// Borra la multimedia descargada y devuelve los bytes liberados.
  ///
  /// Solo toca los blobs de mensajes que no son de texto, así que los cuerpos
  /// de texto se conservan. El mensaje permanece sin su copia descargada y
  /// podrá recuperarse cuando llegue el transporte.
  Future<int> clearDownloadedMedia() async {
    final ChatSession? session = _session;
    if (session == null) {
      return 0;
    }
    int freed = 0;
    for (final Message row in await _mediaMessages(session)) {
      final BlobRef? ref = row.payloadRef;
      if (ref == null) {
        continue;
      }
      try {
        await session.blobs.delete(ref);
        freed += ref.sizeBytes;
      } on Object {
        // El blob ya no estaba: no hay nada que liberar.
      }
    }
    return freed;
  }

  /// Mensajes con multimedia descargada, recorriendo todas las conversaciones.
  Future<List<Message>> _mediaMessages(ChatSession session) async {
    final List<Message> media = <Message>[];
    final List<Conversation> conversations = await session.conversations.all();
    for (final Conversation conversation in conversations) {
      final List<Message> rows = await session.messages.byConversation(
        conversation.id,
        limit: _mediaScanLimit,
      );
      for (final Message row in rows) {
        if (row.contentType != MessageContentType.text &&
            row.payloadRef != null) {
          media.add(row);
        }
      }
    }
    return media;
  }

  // ---------------------------------------------------------------------------

  /// Reanuda los reintentos en espera cuando la conexión vuelve (offline→online).
  void _onConnectivityChanged() {
    final NetworkMonitor? monitor = _monitor;
    if (monitor == null) {
      return;
    }
    final bool offline = monitor.quality == ConnectionQuality.offline;
    if (_wasOffline && !offline) {
      unawaited(_session?.drainer?.resumeNow());
    }
    _wasOffline = offline;
  }

  /// Cancela las suscripciones y libera el relay y el drainer de la sesión.
  Future<void> _disposeRelay() async {
    final NetworkMonitor? monitor = _monitor;
    _monitor = null;
    monitor?.removeListener(_onConnectivityChanged);
    final StreamSubscription<Envelope>? sub = _relaySub;
    _relaySub = null;
    await sub?.cancel();
    final StreamSubscription<IncomingCallWake>? wakeSub = _callWakeSub;
    _callWakeSub = null;
    await wakeSub?.cancel();
    final StreamSubscription<IncomingReceipt>? receiptSub = _receiptSub;
    _receiptSub = null;
    await receiptSub?.cancel();
    final StreamSubscription<OutboxEntry>? outboxSub = _outboxSub;
    _outboxSub = null;
    await outboxSub?.cancel();
    final ChatSession? session = _session;
    _session = null;
    await session?.drainer?.dispose();
    await session?.relay?.dispose();
    await session?.nearby?.dispose();
  }

  @override
  void dispose() {
    _disposed = true;
    final StreamSubscription<String>? pushSub = _pushSub;
    _pushSub = null;
    unawaited(pushSub?.cancel() ?? Future<void>.value());
    unawaited(_disposeRelay());
    super.dispose();
  }

  /// Reenvía a la UI un despertar de llamada entrante (C8.3a).
  void _onCallWake(IncomingCallWake wake) {
    _onIncomingCallWake?.call(wake.from, wake.wake.callId);
  }

  /// Marca el mensaje acusado como entregado/leído (T8).
  void _onReceipt(IncomingReceipt incoming) =>
      unawaited(_applyReceipt(incoming));

  Future<void> _applyReceipt(IncomingReceipt incoming) async {
    final MessageId messageId = incoming.receipt.messageId;
    final bool read = incoming.receipt.kind == ReceiptKind.read;
    final MessageState state = read ? MessageState.read : MessageState.delivered;

    // Persiste el estado en la cola de salida (sin degradar: `read` gana).
    final ChatSession? session = _session;
    if (session != null) {
      try {
        final OutboxEntry? entry = await session.outbox.findByMessageId(
          messageId,
        );
        if (entry != null && entry.state != OutboxState.read) {
          await session.outbox.update(
            entry.copyWith(
              state: read ? OutboxState.read : OutboxState.delivered,
            ),
          );
        }
      } catch (error) {
        debugPrint('[QBOLA-RECEIPT] no se pudo persistir el acuse: $error');
      }
    }

    // Refleja el nuevo estado en la UI (solo avanza, nunca retrocede).
    for (final ContactConversation conversation in _byContactId.values) {
      final List<ChatMessage> messages = conversation.messages;
      for (int i = 0; i < messages.length; i++) {
        final ChatMessage message = messages[i];
        if (!message.isOutgoing || message.id != messageId.value) {
          continue;
        }
        if (message.state == MessageState.read) {
          return; // Ya está en el estado máximo.
        }
        if (state == MessageState.delivered &&
            message.state == MessageState.delivered) {
          continue;
        }
        messages[i] = ChatMessage(
          text: message.text,
          isOutgoing: true,
          sentAt: message.sentAt,
          state: state,
          id: message.id,
          contentType: message.contentType,
          payloadRef: message.payloadRef,
          fileSizeBytes: message.fileSizeBytes,
          replyToId: message.replyToId,
        );
        notifyListeners();
        return;
      }
    }
  }

  /// Construye y encola un acuse de entrega/lectura hacia [contact] (T8).
  Future<void> _sendReceipt(
    Contact contact,
    String messageId,
    ReceiptKind kind,
  ) async {
    final ChatSession? session = _session;
    if (session == null || messageId.isEmpty) {
      return;
    }
    final MessageReceipt receipt = MessageReceipt(
      kind: kind,
      messageId: MessageId(messageId),
    );
    try {
      final BlobRef ref = await session.blobs.put(
        receipt.encode(),
        contentType: 'application/json',
      );
      await session.messaging.createOutgoing(
        recipient: contact.id,
        contentType: MessageContentType.receipt,
        payloadRef: ref,
      );
      session.drainer?.kick();
    } catch (error) {
      debugPrint('[QBOLA-RECEIPT] no se pudo enviar el acuse: $error');
    }
  }

  /// Refresca las conversaciones cuando llega un mensaje entrante ya persistido.
  Future<void> _reloadIncoming() async {
    if (_session == null) {
      return;
    }
    // Conteo previo: lo que crezca es un mensaje entrante nuevo.
    final Map<String, int> before = <String, int>{
      for (final MapEntry<String, ContactConversation> entry
          in _byContactId.entries)
        entry.key: entry.value.messages.length,
    };
    try {
      await _loadPersisted();
    } catch (_) {
      // Se reintentará con el siguiente entrante; no rompe la UI.
    }
    _notifyIncoming(before);
    _sendDeliveryReceipts(before);
    notifyListeners();
  }

  /// Acusa **entrega** (T8) de los mensajes entrantes nuevos detectados en
  /// [_reloadIncoming]. No acusa los propios (salientes) ni los de control.
  void _sendDeliveryReceipts(Map<String, int> before) {
    for (final ContactConversation conversation in _byContactId.values) {
      final int previous = before[conversation.contact.id.value] ?? 0;
      final List<ChatMessage> messages = conversation.messages;
      for (int i = previous; i < messages.length; i++) {
        final ChatMessage message = messages[i];
        if (!message.isOutgoing && message.id.isNotEmpty) {
          unawaited(
            _sendReceipt(
              conversation.contact,
              message.id,
              ReceiptKind.delivered,
            ),
          );
        }
      }
    }
  }

  /// Avisa (una vez por conversación) de los entrantes nuevos.
  void _notifyIncoming(Map<String, int> before) {
    final void Function(Contact)? notify = _onIncomingMessage;
    if (notify == null) {
      return;
    }
    for (final ContactConversation conversation in _byContactId.values) {
      final int previous = before[conversation.contact.id.value] ?? 0;
      if (conversation.messages.length > previous) {
        notify(conversation.contact);
      }
    }
  }

  /// Marca como leída la conversación con [contact] (se abrió su chat).
  ///
  /// Deja el contador de la lista en cero y lo persiste. Avisa siempre a la UI
  /// ([_onConversationRead]) para que retire el aviso del sistema: así el globo
  /// del icono de la app vuelve a su estado inicial aunque el contador ya
  /// estuviera en cero.
  Future<void> markRead(Contact contact) async {
    _onConversationRead?.call(contact);
    final ContactConversation? conversation = _byContactId[contact.id.value];
    if (conversation == null || conversation.unread == 0) {
      return;
    }
    conversation.unread = 0;
    notifyListeners();
    // T8: acusa **lectura** de los mensajes entrantes de esta conversación (si
    // el usuario acepta enviar recibos de lectura).
    if (_readReceiptsEnabled?.call() ?? true) {
      for (final ChatMessage message
          in List<ChatMessage>.of(conversation.messages)) {
        if (!message.isOutgoing && message.id.isNotEmpty) {
          unawaited(_sendReceipt(contact, message.id, ReceiptKind.read));
        }
      }
    }
    final ChatSession? session = _session;
    if (session == null) {
      return;
    }
    try {
      final ConversationId? id = await _conversationIdFor(session, contact);
      if (id == null) {
        return;
      }
      final Conversation? stored = await session.conversations.findById(id);
      if (stored != null && stored.unreadCount != 0) {
        await session.conversations.upsert(stored.copyWith(unreadCount: 0));
      }
    } catch (_) {
      // El contador en memoria ya quedó en cero; se reintentará más tarde.
    }
  }

  /// Estado de la vista para el estado de la cola de salida (P2.3).
  MessageState _stateForOutbox(OutboxState state) => switch (state) {
    OutboxState.pending ||
    OutboxState.queued ||
    OutboxState.retryWait => MessageState.queued,
    OutboxState.sending => MessageState.sending,
    OutboxState.waitingAck => MessageState.waitingAck,
    OutboxState.delivered => MessageState.delivered,
    OutboxState.read => MessageState.read,
    OutboxState.expired => MessageState.expired,
    OutboxState.failed => MessageState.failed,
  };

  /// Refleja en la UI el estado de envío que reporta el drainer (P2.3).
  void _onOutboxUpdate(OutboxEntry entry) {
    final MessageState state = _stateForOutbox(entry.state);
    for (final ContactConversation conversation in _byContactId.values) {
      final List<ChatMessage> messages = conversation.messages;
      for (int i = 0; i < messages.length; i++) {
        final ChatMessage message = messages[i];
        if (!message.isOutgoing || message.id != entry.messageId.value) {
          continue;
        }
        if (message.state == state) {
          return;
        }
        messages[i] = ChatMessage(
          text: message.text,
          isOutgoing: true,
          sentAt: message.sentAt,
          state: state,
          id: message.id,
          contentType: message.contentType,
          payloadRef: message.payloadRef,
          fileSizeBytes: message.fileSizeBytes,
          replyToId: message.replyToId,
        );
        notifyListeners();
        return;
      }
    }
  }

  String _describe(Object error) =>
      error is DomainError ? error.message : error.toString();

  void _append(
    Contact contact,
    String text, {
    required MessageState state,
    required DateTime sentAt,
    String id = '',
    MessageContentType contentType = MessageContentType.text,
    BlobRef? payloadRef,
    int? fileSizeBytes,
    String? replyToId,
  }) {
    conversationWith(contact).messages.add(
      ChatMessage(
        text: text,
        isOutgoing: true,
        sentAt: sentAt,
        state: state,
        id: id,
        contentType: contentType,
        payloadRef: payloadRef,
        fileSizeBytes: fileSizeBytes,
        replyToId: replyToId,
      ),
    );
    notifyListeners();
  }

  /// `MessageId` a partir del texto de una cita, o `null` si no aplica.
  MessageId? _messageIdOrNull(String? id) =>
      id == null || id.isEmpty ? null : MessageId(id);

  /// Reconstruye las conversaciones desde el almacén local.
  Future<void> _loadPersisted() async {
    final ChatSession session = _session!;
    final List<Conversation> stored = await StartupTrace.measure(
      'db: conversations.all()',
      session.conversations.all,
    );
    final List<Contact> contacts = _contacts();
    final Map<String, Contact> byId = <String, Contact>{
      for (final Contact contact in contacts) contact.id.value: contact,
    };
    // PE4: el outbox se resuelve **una sola vez** (antes: una consulta por
    // mensaje saliente → N+1).
    final List<OutboxEntry> outboxEntries = await StartupTrace.measure(
      'db: outbox.all()',
      session.outbox.all,
    );
    final Map<String, OutboxEntry> outboxByMessage = <String, OutboxEntry>{
      for (final OutboxEntry entry in outboxEntries)
        entry.messageId.value: entry,
    };

    StartupTrace.mark('lista: ${stored.length} conversaciones, arranca el bucle');
    final Stopwatch listWatch = Stopwatch()..start();
    // Desglose del bucle: consulta de BD vs armado del mensaje (blob cifrado).
    int dbMs = 0;
    int buildMs = 0;
    final Stopwatch stepWatch = Stopwatch()..start();
    for (final Conversation conversation in stored) {
      final Contact? contact = byId[conversation.contactId.value];
      if (contact == null) {
        // La conversación pertenece a un contacto ya no registrado.
        continue;
      }
      final ContactConversation view = ContactConversation(contact: contact);
      _conversationIdByContact[contact.id.value] = conversation.id;
      // PE5: el historial completo solo para conversaciones ya abiertas; el resto
      // carga únicamente el **último** mensaje (basta para la lista y el preview).
      final bool full = _fullyLoadedContacts.contains(contact.id.value);
      stepWatch.reset();
      final _LoadedMessages built;
      if (full) {
        final List<Message> rows = await session.messages.byConversation(
          conversation.id,
          limit: _pageSize,
        );
        dbMs += stepWatch.elapsedMilliseconds;
        stepWatch.reset();
        built = await _buildViewMessages(
          session,
          rows,
          outboxByMessage,
          contact,
        );
      } else {
        // PE7: camino ligero perezoso (ver [_buildLazyPreview]).
        final List<Message> rows = await session.messages.byConversation(
          conversation.id,
          limit: _pageSize,
        );
        dbMs += stepWatch.elapsedMilliseconds;
        stepWatch.reset();
        built = await _buildLazyPreview(
          session,
          rows,
          outboxByMessage,
          contact,
          conversation.unreadCount,
        );
      }
      buildMs += stepWatch.elapsedMilliseconds;
      // En modo ligero el armado ya devuelve solo el último mensaje visible.
      final List<ChatMessage> visible = built.messages;
      view.messages
        ..clear()
        ..addAll(visible);
      final int unread = built.hiddenIncoming >= conversation.unreadCount
          ? 0
          : conversation.unreadCount - built.hiddenIncoming;
      view.unread = unread;
      if (unread != conversation.unreadCount) {
        // Corrige el almacén: una foto de perfil no deja el chat «no leído».
        unawaited(
          session.conversations.upsert(
            conversation.copyWith(unreadCount: unread),
          ),
        );
      }
      _byContactId[contact.id.value] = view;
      if (StartupTrace.enabled && _byContactId.length == 1) {
        StartupTrace.mark('lista: 1ª conversación lista');
      }
    }
    // PE7: **un solo** aviso al terminar: la lista aparece completa de golpe, sin
    // crecer conversación a conversación (aviso por conversación de PE5). La
    // carga en sí ya es barata con el camino ligero perezoso.
    notifyListeners();
    if (StartupTrace.enabled) {
      final int n = stored.length;
      final int total = listWatch.elapsedMilliseconds;
      StartupTrace.mark(
        'lista: fin en $total ms'
        ' (${n == 0 ? 0 : total ~/ n} ms/conversación)'
        ' · BD $dbMs ms · armado $buildMs ms · resto ${total - dbMs - buildMs} ms',
      );
    }
  }

  /// Vista **ligera** de una conversación para la lista: solo el último mensaje
  /// visible (el preview).
  ///
  /// Retrocede desde el mensaje más nuevo de [rows] y **arma solo lo necesario**:
  /// hasta dar con ese último mensaje visible y hasta cubrir la ventana de no
  /// leídos, que es lo único que puede corregir el contador (una foto de perfil
  /// entrante no debe dejar el chat «no leído»).
  ///
  /// Antes, si el último mensaje guardado era una **foto de perfil** (oculta) se
  /// armaban las 200 filas de la página por conversación solo para encontrar el
  /// último visible: medido en dispositivo, 5 de 7 conversaciones y ~0,6 s de la
  /// carga de la lista.
  Future<_LoadedMessages> _buildLazyPreview(
    ChatSession session,
    List<Message> rows,
    Map<String, OutboxEntry> outboxByMessage,
    Contact contact,
    int unreadCount,
  ) async {
    List<ChatMessage> preview = const <ChatMessage>[];
    int hiddenIncoming = 0;
    int incoming = 0;
    int examined = 0;
    int avatars = 0;
    bool absorbedAvatar = false;
    for (int i = rows.length - 1; i >= 0; i--) {
      final Message row = rows[i];
      // Foto de perfil: se salta **sin descifrar** su blob (su propio tipo local
      // lo permite). Solo se descifra la **más nueva** para refrescar el avatar.
      if (row.contentType == MessageContentType.profilePhoto) {
        if (!absorbedAvatar &&
            row.senderId != _localIdentity.id &&
            !_absorbedProfilePhotos.contains(row.id.value)) {
          absorbedAvatar = true;
          await _toViewMessage(session, row, outboxByMessage, contact);
        }
        continue;
      }
      // Los mensajes de control (despertar de llamada, acuse) no son de chat.
      if (row.contentType == MessageContentType.call ||
          row.contentType == MessageContentType.receipt) {
        continue;
      }
      final bool incomingRow = row.senderId != _localIdentity.id;
      examined++;
      final ChatMessage? message = await _toViewMessage(
        session,
        row,
        outboxByMessage,
        contact,
      );
      if (message == null) {
        // Foto de perfil (oculta): una entrante no cuenta como no leída.
        avatars++;
        if (incomingRow) {
          hiddenIncoming++;
        }
      } else if (preview.isEmpty) {
        preview = <ChatMessage>[message];
      }
      if (incomingRow) {
        incoming++;
      }
      // Basta con el último visible y con haber cubierto los no leídos. La
      // corrección del contador solo mira los últimos [_lightUnreadScan]
      // mensajes: ahí es donde caen los reenvíos de la foto de perfil, y así un
      // chat con muchos pendientes no hace escanear (ni armar) todo el historial.
      if (preview.isNotEmpty &&
          (incoming >= unreadCount || examined >= _lightUnreadScan)) {
        break;
      }
    }
    if (StartupTrace.enabled) {
      StartupTrace.mark(
        '  ligera: ${rows.length} filas, $examined armadas, $avatars avatares',
      );
    }
    return (messages: preview, hiddenIncoming: hiddenIncoming);
  }

  /// PE5: carga el **historial completo** de [contact] bajo demanda (al abrir el
  /// chat). El arranque solo trae el último mensaje por conversación, así la lista
  /// aparece enseguida.
  Future<void> ensureHistoryLoaded(Contact contact) async {
    final String key = contact.id.value;
    if (_fullyLoadedContacts.contains(key)) {
      return;
    }
    final ChatSession? session = _session;
    final ConversationId? conversationId = _conversationIdByContact[key];
    final ContactConversation? view = _byContactId[key];
    if (session == null || conversationId == null || view == null) {
      return;
    }
    _fullyLoadedContacts.add(key);
    try {
      final List<Message> rows = await session.messages.byConversation(
        conversationId,
        limit: _pageSize,
      );
      final List<OutboxEntry> outboxEntries = await session.outbox.all();
      final Map<String, OutboxEntry> outboxByMessage = <String, OutboxEntry>{
        for (final OutboxEntry entry in outboxEntries)
          entry.messageId.value: entry,
      };
      final _LoadedMessages built = await _buildViewMessages(
        session,
        rows,
        outboxByMessage,
        contact,
      );
      view.messages
        ..clear()
        ..addAll(built.messages);
      notifyListeners();
    } catch (_) {
      // Si falla, permitir reintentar la próxima vez que se abra.
      _fullyLoadedContacts.remove(key);
    }
  }

  /// Convierte una lista de filas del almacén en los **mensajes visibles** de
  /// una conversación.
  ///
  /// Omite los mensajes de control y las **fotos de perfil** (que no son
  /// mensajes de chat). Devuelve también cuántas fotos de perfil **entrantes**
  /// se ocultaron, para no contarlas como no leídas.
  Future<_LoadedMessages> _buildViewMessages(
    ChatSession session,
    List<Message> rows,
    Map<String, OutboxEntry> outboxByMessage,
    Contact contact,
  ) async {
    // PE6: el cuerpo de cada mensaje vive en un blob (lectura de fichero +
    // descifrado). Antes se resolvían **en serie** (hasta 200 awaits seguidos),
    // que es lo que hacía lenta la primera apertura de una conversación. Ahora se
    // resuelven en paralelo y se conserva el orden (`Future.wait` respeta el orden
    // de la lista).
    final List<ChatMessage?> converted = await Future.wait(
      rows.map((Message row) async {
        // Los mensajes de **control** (despertar de llamada C8.2 y acuse de
        // entrega/lectura T8) no son mensajes de chat: se ocultan de la lista.
        // La **foto de perfil** (tipo local) tampoco: se salta sin descifrar.
        if (row.contentType == MessageContentType.call ||
            row.contentType == MessageContentType.receipt ||
            row.contentType == MessageContentType.profilePhoto) {
          return null;
        }
        return _toViewMessage(session, row, outboxByMessage, contact);
      }),
    );

    final List<ChatMessage> messages = <ChatMessage>[];
    int hiddenIncoming = 0;
    for (int i = 0; i < rows.length; i++) {
      final ChatMessage? message = converted[i];
      if (message != null) {
        messages.add(message);
        continue;
      }
      final Message row = rows[i];
      final bool control =
          row.contentType == MessageContentType.call ||
          row.contentType == MessageContentType.receipt ||
          row.contentType == MessageContentType.profilePhoto;
      if (!control && row.senderId != _localIdentity.id) {
        hiddenIncoming++;
      }
    }
    return (messages: messages, hiddenIncoming: hiddenIncoming);
  }

  /// Convierte una fila del almacén en un mensaje de vista.
  ///
  /// Devuelve `null` para las **fotos de perfil** (no son mensajes de chat): si
  /// son entrantes, además se guardan como avatar del contacto (FASE B, §23).
  Future<ChatMessage?> _toViewMessage(
    ChatSession session,
    Message row,
    Map<String, OutboxEntry> outboxByMessage,
    Contact contact,
  ) async {
    final bool outgoing = row.senderId == _localIdentity.id;
    // El estado de un saliente vive en la cola de salida (P2.3); el entrante
    // almacenado ya está recibido.
    MessageState state = MessageState.delivered;
    if (outgoing) {
      final OutboxEntry? entry = outboxByMessage[row.id.value];
      state = entry == null
          ? MessageState.queued
          : _stateForOutbox(entry.state);
    }
    final String text;
    int? fileSizeBytes;
    switch (row.contentType) {
      case MessageContentType.text:
        text = await _textBody(session, row.payloadRef);
      case MessageContentType.document:
      case MessageContentType.image:
      case MessageContentType.video:
      // La foto de perfil lleva el mismo descriptor de adjunto que una imagen.
      case MessageContentType.profilePhoto:
        final FileAttachment? attachment = await _decodeAttachment(
          session,
          row.payloadRef,
        );
        text = attachment?.name ?? _placeholderFor(row.contentType);
        fileSizeBytes = attachment?.sizeBytes;
      case MessageContentType.audio:
      case MessageContentType.contact:
        text = _placeholderFor(row.contentType);
      case MessageContentType.call:
      case MessageContentType.receipt:
        // No deberían llegar aquí (se filtran al cargar la conversación), pero
        // el switch debe ser exhaustivo con los tipos de control.
        text = '';
    }
    final ChatMessage message = ChatMessage(
      text: text,
      isOutgoing: outgoing,
      sentAt: row.createdAt.toLocal(),
      state: state,
      id: row.id.value,
      contentType: row.contentType,
      payloadRef: row.payloadRef,
      fileSizeBytes: fileSizeBytes,
      replyToId: row.replyTo?.value,
    );
    // FASE B: la foto de perfil no es un mensaje de chat. Si es entrante, se
    // guarda como avatar del contacto y se oculta de la conversación.
    final bool isAvatar =
        message.contentType == MessageContentType.profilePhoto ||
        (message.contentType == MessageContentType.image &&
            message.text == kProfilePhotoFileName);
    if (isAvatar) {
      if (!outgoing) {
        unawaited(_absorbProfilePhotoMessage(contact, message));
      }
      // Foto de perfil **antigua** guardada como `image` (de antes de tener su
      // propio tipo local). No es un mensaje de chat:
      //  - si sigue en la cola de salida (no se puede borrar sin perder el
      //    envío), se **reclasifica** al tipo local `profilePhoto` para que la
      //    lista la salte **sin descifrar** en los próximos arranques;
      //  - si ya no está pendiente, se **borra** con su blob.
      // Medido en dispositivo: ~50 fotos antiguas por conversación se
      // descifraban en cada arranque (~340 ms de la carga de la lista).
      if (message.contentType == MessageContentType.image) {
        if (_pendingOutbox(outboxByMessage[row.id.value])) {
          unawaited(_reclassifyAvatarMessage(session, row));
        } else {
          unawaited(_deleteAvatarMessage(session, row));
        }
      }
      return null;
    }
    return message;
  }

  /// `true` si [entry] es un saliente que todavía no terminó y no conviene
  /// borrar (seguirá en la cola de salida).
  static bool _pendingOutbox(OutboxEntry? entry) {
    if (entry == null) {
      return false;
    }
    return switch (entry.state) {
      OutboxState.pending ||
      OutboxState.queued ||
      OutboxState.sending ||
      OutboxState.waitingAck ||
      OutboxState.retryWait => true,
      OutboxState.delivered ||
      OutboxState.read ||
      OutboxState.expired ||
      OutboxState.failed => false,
    };
  }

  /// Elimina del almacén una foto de perfil antigua (fila + blob).
  Future<void> _deleteAvatarMessage(ChatSession session, Message row) async {
    try {
      final BlobRef? ref = row.payloadRef;
      await session.messages.deleteById(row.id);
      if (ref != null) {
        await session.blobs.delete(ref);
      }
    } catch (error) {
      debugPrint('[QBOLA-CLEANUP] no se pudo borrar la foto de perfil: $error');
    }
  }

  /// Reclasifica en el almacén una foto de perfil antigua (guardada como
  /// `image`) a su **tipo local** `profilePhoto`.
  ///
  /// Solo cambia el tipo local de la fila (para que la lista la salte sin
  /// descifrar); **no** toca el sobre ni la entrega, que viven en la cola de
  /// salida. Se usa cuando la fila no se puede borrar porque sigue pendiente de
  /// envío.
  Future<void> _reclassifyAvatarMessage(ChatSession session, Message row) async {
    try {
      await session.messages.save(
        Message(
          id: row.id,
          conversationId: row.conversationId,
          senderId: row.senderId,
          recipientId: row.recipientId,
          seq: row.seq,
          createdAt: row.createdAt,
          contentType: MessageContentType.profilePhoto,
          expiresAt: row.expiresAt,
          payloadRef: row.payloadRef,
          replyTo: row.replyTo,
        ),
      );
    } catch (error) {
      debugPrint(
        '[QBOLA-CLEANUP] no se pudo reclasificar la foto de perfil: $error',
      );
    }
  }

  /// Convierte en **avatar del contacto** una foto de perfil entrante. Se
  /// procesa una sola vez por mensaje; si no se puede descargar, se reintenta en
  /// la próxima carga.
  Future<void> _absorbProfilePhotoMessage(
    Contact contact,
    ChatMessage message,
  ) async {
    final void Function(Contact, Uint8List)? absorb = _onProfilePhoto;
    if (absorb == null || message.id.isEmpty) {
      return;
    }
    if (_absorbedProfilePhotos.contains(message.id)) {
      return;
    }
    final Uint8List? bytes = await loadAttachment(message);
    if (bytes == null) {
      return;
    }
    _absorbedProfilePhotos.add(message.id);
    absorb(contact, bytes);
  }

  /// Cuerpo en claro de un mensaje de texto, o un aviso si no se puede leer.
  Future<String> _textBody(ChatSession session, BlobRef? ref) async {
    if (ref == null) {
      return '';
    }
    try {
      return utf8.decode(await session.blobs.read(ref));
    } catch (_) {
      return '[mensaje ilegible]';
    }
  }

  /// Descriptor del adjunto guardado en [ref], o `null` si no es legible.
  Future<FileAttachment?> _decodeAttachment(
    ChatSession session,
    BlobRef? ref,
  ) async {
    if (ref == null) {
      return null;
    }
    try {
      return _fileCodec.decode(await session.blobs.read(ref));
    } catch (_) {
      return null;
    }
  }

  String _placeholderFor(MessageContentType type) => switch (type) {
    MessageContentType.text => '',
    MessageContentType.audio => _audioPlaceholder,
    MessageContentType.image => '🖼️ Imagen',
    MessageContentType.video => '🎬 Video',
    MessageContentType.document => '📄 Documento',
    MessageContentType.contact => '👤 Contacto',
    MessageContentType.call ||
    MessageContentType.receipt ||
    MessageContentType.profilePhoto => '',
  };
}

/// Texto de vista previa de un mensaje de voz. La burbuja de audio no usa el
/// texto: lo reproduce desde el blob (ver `docs/p2-4-audio.md`).
const String _audioPlaceholder = '🎙️ Audio';
