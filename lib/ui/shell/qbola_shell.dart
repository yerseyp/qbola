import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:qbola/app/active_chat.dart';
import 'package:qbola/app/app_services.dart';
import 'package:qbola/app/call_controller.dart';
import 'package:qbola/app/call_scope.dart';
import 'package:qbola/app/conversations_controller.dart';
import 'package:qbola/app/notification_sound.dart';
import 'package:qbola/app/notifications.dart';
import 'package:qbola/app/onboarding_controller.dart';
import 'package:qbola/app/presence_controller.dart';
import 'package:qbola/app/profile_photo_controller.dart';
import 'package:qbola/app/release_controller.dart';
import 'package:qbola/app/settings_controller.dart';
import 'package:qbola/core/logging/startup_trace.dart';
import 'package:qbola/domain/call/call_notification_action.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/identity.dart';
import 'package:qbola/domain/models/nearby_authorization.dart';
import 'package:qbola/domain/models/profile_photo.dart';
import 'package:qbola/infra/call/call_foreground.dart';
import 'package:qbola/infra/call/call_signaling.dart';
import 'package:qbola/infra/call/turn_credentials.dart';
import 'package:qbola/infra/codec/envelope_service.dart';
import 'package:qbola/ui/chat/call_screen.dart';
import 'package:qbola/ui/navigation/qbola_page_transitions.dart';
import 'package:qbola/ui/shell/calls_groups_screens.dart';
import 'package:qbola/ui/shell/chats_screen.dart';
import 'package:qbola/ui/shell/contacts_screen.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';
import 'package:supabase/supabase.dart';

/// Shell de navegación de Qbolá 1.0: Chats · Contactos · Llamadas · Grupos.
///
/// Las pestañas se mantienen montadas en un [IndexedStack] para conservar su
/// estado (búsqueda, scroll) al cambiar de pestaña. El perfil ("Yo") ya no es
/// una pestaña: se abre desde el menú de tres puntos (⋮) de la barra superior.
class QbolaShell extends StatefulWidget {
  const QbolaShell({
    super.key,
    required this.controller,
    required this.services,
  });

  final OnboardingController controller;
  final AppServices services;

  @override
  State<QbolaShell> createState() => _QbolaShellState();
}

class _QbolaShellState extends State<QbolaShell> with WidgetsBindingObserver {
  int _index = 0;

  /// Conversaciones respaldadas por el almacén local cifrado (P2.1).
  late final ConversationsController _conversations;

  /// Novedades/versiones publicadas de Qbolá (conversación oficial «Qbolá»).
  late final ReleaseController _releases;

  /// Sonido de "mensaje nuevo".
  final NotificationSound _sound = NotificationSound();

  /// Servicio de llamadas (Fase 7.1). `null` si no hay relay o material de firma.
  CallController? _calls;
  StreamSubscription<Contact>? _ringSub;
  CallHost? _callHost;
  bool _callsAttached = false;

  /// Presencia (en línea / última vez). `null` si no hay relay.
  PresenceController? _presence;
  PresenceHost? _presenceHost;
  bool _presenceAttached = false;

  /// `true` mientras la pantalla de llamada está empujada (C7.1): evita abrirla
  /// dos veces. **No** afecta a la llamada (la sesión vive aparte).
  bool _callRouteOpen = false;

  /// `true` cuando ya se pidió el permiso de notificaciones (C7.3).
  bool _askedNotificationPermission = false;

  /// `true` mientras la app está en **primer plano**. Se usa para no retirar la
  /// notificación de llamada entrante cuando el usuario aún podría pulsarla
  /// (app en segundo plano).
  bool _appResumed = true;

  /// `true` mientras se reparte la foto de perfil (evita envíos solapados).
  bool _sharingProfilePhoto = false;

  /// Preferencias (silencio por chat, sonido, avisos): se leen en [callbacks].
  SettingsController? _settings;

  /// Conversación abierta (la publica la pantalla de chat): si el mensaje llega
  /// al chat que se está mirando, no se muestra aviso del sistema.
  ActiveChatController? _activeChat;

  @override
  void initState() {
    super.initState();
    // En `ready` la identidad ya está desbloqueada y por tanto existe la DMK.
    StartupTrace.mark('shell: initState');
    final Identity identity = widget.controller.identity!;
    _conversations = ConversationsController(
      services: widget.services,
      localIdentity: identity,
      contacts: () => widget.controller.contacts,
      signingSecretKey: widget.controller.signingSecretKeyProvider,
      exchangeSecretKey: widget.controller.exchangeSecretKeyProvider,
      onPendingContact: widget.controller.addPendingContact,
      onIncomingMessage: _onIncomingMessage,
      onProfilePhoto: _onProfilePhoto,
      onConversationRead: _onConversationRead,
      onIncomingCallWake: _onIncomingCallWake,
      readReceiptsEnabled: () => _settings?.readReceipts ?? true,
      nearbyEnabled: () => _settings?.nearbyEnabled ?? false,
      relayAudience: () =>
          _settings?.nearbyRelayAudience ?? RelayAudience.nobody,
      networkMonitor: widget.services.networkMonitor,
    );
    // Foto de perfil (FASE B): reparto **automático** por E2E a los contactos
    // que marca la visibilidad. Se reintenta al cargar y cuando cambian la
    // foto, la visibilidad o los contactos.
    unawaited(_conversations.load().then((_) => _shareProfilePhoto()));
    // Novedades publicadas (conversación oficial «Qbolá»): consulta best-effort.
    _releases = ReleaseController(widget.services.releaseService);
    unawaited(_releases.refresh());
    widget.controller.profilePhoto.addListener(_onProfilePhotoChanged);
    // Presencia (en línea / última vez): latido propio + consulta de contactos.
    WidgetsBinding.instance.addObserver(this);
    _presence = _buildPresence();
    _presence?.start();
    // Publicación **automática** del `@usuario` (FASE A §22): si al arrancar el
    // nombre todavía no está publicado (p. ej. el alta falló sin red), se
    // reintenta solo. El interruptor de visibilidad manda; aquí no se cambia.
    unawaited(widget.controller.ensureUsernamePublished());
    // Arranca la medición de red (latencia al relay) al entrar al shell.
    widget.services.networkMonitor?.start();
    // Llamadas (Fase 7.1): señalización + entrada de llamadas.
    _calls = _buildCalls(identity);
    final CallController? calls = _calls;
    if (calls != null) {
      unawaited(calls.start());
      _ringSub = calls.ringing.listen(_onIncomingCall);
      calls.addListener(_onCallsChanged);
      // FASE 2: las acciones Aceptar/Rechazar de la notificación de llamada se
      // ejecutan en el controlador (no dependen de que esta pantalla esté
      // montada ni de una segunda pulsación).
      AppNotifications.callActions.attachHandler(_onCallNotificationAction);
    }
    // Si se empareja un contacto con la app abierta, hay que suscribir su canal
    // de llamada para poder recibir (y llamar) sin reiniciar (bug C18).
    widget.controller.addListener(_onContactsMaybeChanged);
  }

  /// Suscribe los canales de llamada de contactos nuevos (idempotente) y
  /// reintenta repartir la foto de perfil a los contactos nuevos.
  void _onContactsMaybeChanged() {
    unawaited(_calls?.refreshContacts());
    unawaited(_shareProfilePhoto());
  }

  void _onProfilePhotoChanged() => unawaited(_shareProfilePhoto());

  /// Reparte mi **foto de perfil** por E2E a los contactos que correspondan
  /// según la visibilidad elegida (FASE B).
  ///
  /// Automático e **idempotente**: el controlador recuerda a quién ya se envió
  /// la versión actual, así que repetir la llamada no reenvía nada. Best-effort:
  /// si no hay relay todavía, no hace nada (se reintenta al cargar).
  Future<void> _shareProfilePhoto() async {
    if (_sharingProfilePhoto || !_conversations.isPersistent) {
      return;
    }
    final ProfilePhotoController photo = widget.controller.profilePhoto;
    final Uint8List? bytes = photo.photo;
    if (bytes == null) {
      return;
    }
    final List<Contact> contacts = widget.controller.contacts;
    final Set<String> targets = photo
        .recipientsAmong(contacts.map((Contact c) => c.id.value))
        .where((String id) => !photo.wasSentTo(id))
        .toSet();
    if (targets.isEmpty) {
      return;
    }
    _sharingProfilePhoto = true;
    try {
      final List<String> sent = <String>[];
      for (final Contact contact in contacts) {
        if (!targets.contains(contact.id.value)) {
          continue;
        }
        final bool ok = await _conversations.sendFile(
          contact,
          bytes: bytes,
          name: kProfilePhotoFileName,
          mimeType: kProfilePhotoMime,
          silent: true,
        );
        if (ok) {
          sent.add(contact.id.value);
        }
      }
      if (sent.isNotEmpty) {
        await photo.markSent(sent);
      }
    } finally {
      _sharingProfilePhoto = false;
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _settings = SettingsScope.of(context);
    _activeChat = ActiveChatScope.maybeOf(context);
    final CallController? calls = _calls;
    if (!_callsAttached && calls != null) {
      _callsAttached = true;
      _callHost = CallScope.maybeHost(context);
      _callHost?.attach(calls);
    }
    final PresenceController? presence = _presence;
    if (!_presenceAttached && presence != null) {
      _presenceAttached = true;
      _presenceHost = PresenceScope.maybeHost(context);
      _presenceHost?.attach(presence);
    }
  }

  /// Construye el controlador de presencia (solo con relay configurado).
  PresenceController? _buildPresence() {
    if (widget.services.relaySupabase == null) {
      return null;
    }
    return PresenceController(
      service: widget.services.presenceService,
      envelopes: EnvelopeService(
        crypto: widget.services.crypto,
        clock: widget.services.clock,
      ),
      contacts: () => widget.controller.contacts,
      visibility: () =>
          _settings?.onlineVisibility.name ?? OnlineVisibility.contacts.name,
      clock: widget.services.clock,
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    _appResumed = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.resumed) {
      _presence?.start();
      // El sondeo de latencia solo tiene sentido con el indicador a la vista.
      widget.services.networkMonitor?.start();
      // Al volver al frente con una llamada viva, el aviso del sistema ya no
      // hace falta (la pantalla de llamada está a la vista).
      if (_calls?.hasCall == true) {
        unawaited(AppNotifications.cancelIncomingCall());
      }
    } else if (state == AppLifecycleState.paused) {
      final PresenceController? presence = _presence;
      if (presence != null) {
        unawaited(presence.pause());
      }
      // En segundo plano el sondeo es gasto de datos puro (Cuba): se detiene.
      widget.services.networkMonitor?.stop();
    }
  }

  /// Construye el servicio de llamadas si hay relay y material de firma.
  CallController? _buildCalls(Identity identity) {
    final SupabaseClient? supabase = widget.services.relaySupabase;
    final Uint8List Function()? signing =
        widget.controller.signingSecretKeyProvider;
    final Uint8List Function()? exchange =
        widget.controller.exchangeSecretKeyProvider;
    if (supabase == null || signing == null || exchange == null) {
      return null;
    }
    return CallController(
      signaling: CallSignaling(
        supabase: supabase,
        crypto: widget.services.crypto,
        envelopes: EnvelopeService(
          crypto: widget.services.crypto,
          clock: widget.services.clock,
        ),
        localIdentity: identity,
        contacts: () => widget.controller.contacts,
        signingSecretKey: signing,
        exchangeSecretKey: exchange,
        clock: widget.services.clock,
      ),
      crypto: widget.services.crypto,
      networkMonitor: widget.services.networkMonitor,
      turnCredentials: RelayTurnCredentials(supabase: supabase),
      // Notificación persistente de la llamada (C7.3): real en Android, no-op
      // en el resto de plataformas.
      foreground: CallForeground.forPlatform(),
      // El tono se lee al iniciar/sonar la llamada (los ajustes ya están
      // cargados en ese momento, aunque aquí todavía no).
      ringtoneAsset: () =>
          _settings?.callRingtone.asset ?? CallRingtone.clasico.asset,
      // C8.2: al iniciar una llamada, avisa al destinatario depositando un sobre
      // `kind='call'` (push aunque tenga la app cerrada).
      onOutgoingCall: (Contact contact, String callId) =>
          _conversations.sendCallWake(contact, callId: callId),
      // Registro de llamadas: cada llamada terminada se guarda en la bitácora
      // local y se refleja en la pestaña Llamadas y en la conversación.
      onCallLog: widget.controller.callLog.record,
      clock: widget.services.clock,
    );
  }

  /// Muestra la pantalla de llamada entrante.
  void _onIncomingCall(Contact contact) {
    _refreshIncomingCallNotification(contact);
    _pushCallScreen(contact: contact);
  }

  /// Pone el **nombre de quien llama** (y los colores) en la notificación del
  /// sistema cuando la app ya identifica el contacto y **no** está en primer
  /// plano (en primer plano no hay aviso del sistema que actualizar).
  void _refreshIncomingCallNotification(Contact contact) {
    if (_appResumed) {
      return;
    }
    unawaited(
      AppNotifications.updateIncomingCall(alias: contact.alias.value),
    );
  }

  /// **Despertar de llamada** (C8.3a): llegó un sobre `kind='call'` — típicamente
  /// al abrir la app desde el aviso, con el proceso recién arrancado y sin SDP
  /// por el canal Broadcast. Muestra la llamada entrante (suena, Aceptar/
  /// Rechazar); la conexión se recupera en C8.4.
  void _onIncomingCallWake(Contact contact, String callId) {
    _refreshIncomingCallNotification(contact);
    final CallController? calls = _calls;
    if (calls == null) {
      return;
    }
    unawaited(calls.onIncomingWake(contact, callId));
  }

  /// Ejecuta una acción pulsada en la **notificación de llamada** (FASE 2).
  ///
  /// Aceptar responde la llamada (una sola vez) y Rechazar la rechaza de verdad;
  /// ninguna de las dos exige repetir la acción en la pantalla.
  void _onCallNotificationAction(CallNotificationAction action) {
    final CallController? calls = _calls;
    if (calls == null) {
      return;
    }
    switch (action) {
      case CallNotificationAction.accept:
        unawaited(calls.acceptFromNotification());
      case CallNotificationAction.reject:
        unawaited(_rejectFromNotification(calls));
    }
  }

  /// Rechaza desde la notificación y retira el aviso entrante.
  Future<void> _rejectFromNotification(CallController calls) async {
    await calls.rejectFromNotification();
    await AppNotifications.cancelIncomingCall();
  }

  /// Permiso de notificaciones (C7.3): se pide **una sola vez**, al empezar la
  /// primera llamada, que es cuando la notificación persistente hace falta.
  void _onCallsChanged() {
    if (_calls?.hasCall == true && _appResumed) {
      // La llamada ya vive en la app **y está a la vista**: la notificación de
      // llamada entrante del sistema (C8.3b) ya cumplió su función y se retira.
      // En segundo plano se conserva: es la única forma de aceptar/rechazar.
      unawaited(AppNotifications.cancelIncomingCall());
    }
    if (_askedNotificationPermission || _calls?.hasCall != true) {
      return;
    }
    _askedNotificationPermission = true;
    unawaited(AppNotifications.instance?.requestPermission());
  }

  /// Empuja la pantalla de llamada **una sola vez**.
  void _pushCallScreen({required Contact? contact}) {
    if (!mounted || _callRouteOpen) {
      return;
    }
    _callRouteOpen = true;
    Navigator.of(context)
        .push<void>(
          CallPageRoute<void>(builder: (_) => CallScreen(contact: contact)),
        )
        .whenComplete(() => _callRouteOpen = false);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    // Deja de enrutar las acciones de la notificación al controlador que se va.
    AppNotifications.callActions.attachHandler(null);
    widget.controller.removeListener(_onContactsMaybeChanged);
    widget.controller.profilePhoto.removeListener(_onProfilePhotoChanged);
    widget.services.networkMonitor?.stop();
    _ringSub?.cancel();
    final PresenceController? presence = _presence;
    if (presence != null) {
      _presenceHost?.detach(presence);
      unawaited(presence.stop());
    }
    final CallController? calls = _calls;
    if (calls != null) {
      _callHost?.detach(calls);
      calls.removeListener(_onCallsChanged);
      unawaited(calls.dispose());
    }
    unawaited(_sound.dispose());
    _conversations.dispose();
    super.dispose();
  }

  /// Avisa de un mensaje entrante: sonido (si está activado) + aviso del
  /// sistema, respetando el interruptor general y el silencio por chat.
  ///
  /// Si la conversación está abierta no se muestra el aviso: el usuario ya lo
  /// está viendo y, además, así el globo del icono no se queda colgado.
  void _onIncomingMessage(Contact contact) {
    final SettingsController? settings = _settings;
    if (settings == null || !settings.notifyMessages) {
      return;
    }
    final String contactId = contact.id.value;
    if (settings.isMuted(contactId)) {
      return;
    }
    if (settings.notifySound) {
      unawaited(_sound.play());
    }
    if (_activeChat?.value == contactId) {
      return;
    }
    unawaited(
      AppNotifications.instance?.showMessage(
        contactId: contactId,
        title: contact.alias.value,
        count: _conversations.conversationWith(contact).unread,
      ),
    );
  }

  /// Al leer una conversación, se retira su aviso del sistema: el globo del
  /// icono de la app vuelve a su estado inicial.
  void _onConversationRead(Contact contact) {
    unawaited(AppNotifications.instance?.cancelConversation(contact.id.value));
  }

  /// FASE B: guarda la **foto de perfil** recibida como avatar de [contact].
  void _onProfilePhoto(Contact contact, Uint8List bytes) {
    unawaited(
      widget.controller.profilePhoto.absorbContactPhoto(
        contact.id.value,
        bytes,
      ),
    );
  }

  void _select(int index) => setState(() => _index = index);

  /// Abre la pestaña Contactos cerrando lo que esté apilado encima (perfil o
  /// Ajustes, abiertos desde el menú de tres puntos).
  void _openContacts() {
    Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
    _select(1);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: <Widget>[
          ChatsScreen(
            controller: widget.controller,
            conversations: _conversations,
            releases: _releases,
            onOpenContacts: _openContacts,
          ),
          ContactsScreen(
            controller: widget.controller,
            conversations: _conversations,
            onOpenContacts: _openContacts,
          ),
          CallsScreen(
            controller: widget.controller,
            conversations: _conversations,
            onOpenContacts: _openContacts,
          ),
          GroupsScreen(
            controller: widget.controller,
            conversations: _conversations,
            onOpenContacts: _openContacts,
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(
          QbolaSpacing.lg,
          0,
          QbolaSpacing.lg,
          QbolaSpacing.xxl,
        ),
        child: Material(
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          elevation: 6,
          shadowColor: const Color(0x1F000000),
          borderRadius: BorderRadius.circular(QbolaRadius.pill),
          clipBehavior: Clip.antiAlias,
          child: NavigationBar(
            selectedIndex: _index,
            onDestinationSelected: _select,
            destinations: const <NavigationDestination>[
              NavigationDestination(
                icon: Icon(Icons.chat_bubble_outline),
                selectedIcon: Icon(Icons.chat_bubble),
                label: 'Chats',
              ),
              NavigationDestination(
                icon: Icon(Icons.people_outline),
                selectedIcon: Icon(Icons.people),
                label: 'Contactos',
              ),
              NavigationDestination(
                icon: Icon(Icons.call_outlined),
                selectedIcon: Icon(Icons.call),
                label: 'Llamadas',
              ),
              NavigationDestination(
                icon: Icon(Icons.groups_outlined),
                selectedIcon: Icon(Icons.groups),
                label: 'Grupos',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
