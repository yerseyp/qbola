import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qbola/app/active_chat.dart';
import 'package:qbola/app/conversations_controller.dart';
import 'package:qbola/app/onboarding_controller.dart';
import 'package:qbola/app/settings_controller.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/infra/audio/voice_recorder.dart';
import 'package:qbola/ui/chat/call_screen.dart';
import 'package:qbola/ui/chat/chat_media_screen.dart';
import 'package:qbola/ui/components/audio_message_bubble.dart';
import 'package:qbola/ui/components/chat_bubble.dart';
import 'package:qbola/ui/components/identity_status_badge.dart';
import 'package:qbola/ui/components/list_tiles.dart';
import 'package:qbola/ui/components/qbola_avatar.dart';
import 'package:qbola/ui/components/qbola_empty_state.dart';
import 'package:qbola/ui/components/qbola_section.dart';
import 'package:qbola/ui/navigation/qbola_page_transitions.dart';
import 'package:qbola/ui/onboarding/add_contact_options_screen.dart';
import 'package:qbola/ui/onboarding/notice_banner.dart';
import 'package:qbola/ui/settings/personalize_screen.dart';
import 'package:qbola/ui/shell/contact_identity_screen.dart';
import 'package:qbola/ui/shell/contact_verification.dart';
import 'package:qbola/ui/theme/qbola_colors.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Conversación con un contacto: cabecera con estado de identidad, mensajes y
/// composer.
///
/// Si el contacto tiene la **identidad modificada** (§7), el composer queda
/// bloqueado y se ofrece "Volver a verificar": nunca se acepta el cambio en
/// silencio.
class ChatScreen extends StatefulWidget {
  const ChatScreen({
    super.key,
    required this.contact,
    required this.conversations,
    this.onboarding,
  });

  final Contact contact;
  final ConversationsController conversations;

  /// Controlador de contactos. Cuando se provee, el chat refleja el estado
  /// **vivo** del contacto (se relee por ID, así al volver a verificarlo la
  /// cabecera se actualiza) y puede lanzar el flujo de re-verificación.
  final OnboardingController? onboarding;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();

  /// Búsqueda dentro de la conversación (menú ⋮ → Más → Buscar).
  final TextEditingController _search = TextEditingController();
  bool _searching = false;

  // --- Mensajes de voz (P2.4): grabación push-to-talk ---

  /// Grabadora de audio; produce un M4A temporal que se envía o descarta.
  final VoiceRecorder _recorder = VoiceRecorder();

  /// `true` mientras se está grabando (el composer se sustituye por la barra).
  bool _recording = false;

  /// `true` mientras arranca/termina la grabación: evita dobles pulsaciones.
  bool _recordBusy = false;

  /// Tiempo transcurrido de la grabación en curso.
  Duration _recordElapsed = Duration.zero;

  Timer? _recordTicker;
  DateTime? _recordStartedAt;

  /// Mensajes ya presentes al abrir la pantalla: esos no se animan, solo los
  /// que llegan después (§5.7).
  late final int _initialMessageCount = widget.conversations
      .conversationWith(widget.contact)
      .messages
      .length;

  /// Publica aquí la conversación abierta; el indicador de red flotante la lee
  /// para medir los MB de **este** chat en vez del total.
  ActiveChatController? _activeChat;

  @override
  void initState() {
    super.initState();
    // Al abrir la conversación, sus mensajes quedan leídos y el indicador de red
    // flotante pasa a medir esta conversación.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        widget.conversations.markRead(widget.contact);
        _activeChat?.value = _contact.id.value;
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _activeChat = ActiveChatScope.maybeOf(context);
  }

  /// Estado vivo del contacto: si hay controlador, se relee por ID para no
  /// quedarnos con un snapshot obsoleto (p. ej. tras volver a verificar).
  Contact get _contact {
    final OnboardingController? onboarding = widget.onboarding;
    if (onboarding == null) {
      return widget.contact;
    }
    for (final Contact candidate in onboarding.contacts) {
      if (candidate.id == widget.contact.id) {
        return candidate;
      }
    }
    return widget.contact;
  }

  /// Abre el flujo para volver a verificar la identidad del contacto.
  Future<void> _onReverify() async {
    final OnboardingController? onboarding = widget.onboarding;
    if (onboarding == null) {
      return;
    }
    await openAddContactOptions(context, onboarding);
  }

  /// Acepta una solicitud de mensaje: el contacto pasa a `accepted` y el
  /// composer queda disponible.
  Future<void> _onAcceptRequest() async {
    final OnboardingController? onboarding = widget.onboarding;
    if (onboarding == null) {
      return;
    }
    await onboarding.acceptContact(_contact);
  }

  /// Bloquea una solicitud de mensaje y cierra el chat.
  Future<void> _onBlockRequest() async {
    final OnboardingController? onboarding = widget.onboarding;
    if (onboarding == null) {
      return;
    }
    final bool blocked = await onboarding.blockContact(_contact);
    if (blocked && mounted) {
      Navigator.of(context).maybePop();
    }
  }

  /// Fondo de la conversación según el ajuste (Ajustes → Personalizar).
  ///
  /// `null` cuando no hay fondo: se deja el del tema.
  Decoration? _chatBackgroundDecoration(SettingsController settings) {
    final String? asset = settings.chatBackground.asset;
    if (asset != null) {
      return BoxDecoration(
        image: DecorationImage(image: AssetImage(asset), fit: BoxFit.cover),
      );
    }
    if (settings.chatBackground == ChatBackground.custom) {
      final String path = settings.chatBackgroundPath;
      if (path.isNotEmpty && File(path).existsSync()) {
        return BoxDecoration(
          image: DecorationImage(
            image: FileImage(File(path)),
            fit: BoxFit.cover,
          ),
        );
      }
    }
    return null;
  }

  @override
  void dispose() {
    // Al cerrar el chat, el indicador flotante vuelve a mostrar el total. Se
    // difiere al siguiente frame para no notificar durante el desmontaje.
    final ActiveChatController? active = _activeChat;
    final String id = widget.contact.id.value;
    if (active != null && active.value == id) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (active.value == id) {
          active.value = null;
        }
      });
    }
    _recordTicker?.cancel();
    unawaited(_recorder.dispose());
    _input.dispose();
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  /// Muestra un aviso breve al usuario.
  void _showSnack(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  /// Empieza a grabar un mensaje de voz (pide permiso de micrófono si hace
  /// falta). El composer se sustituye por la barra de grabación.
  Future<void> _startRecording() async {
    if (_recording || _recordBusy) {
      return;
    }
    if (identityStateOf(_contact) == IdentityVerificationState.changed) {
      return;
    }
    setState(() => _recordBusy = true);
    try {
      if (!await _recorder.ensurePermission()) {
        _showSnack(
          'Qbolá necesita el micrófono para grabar mensajes de voz.',
        );
        return;
      }
      final Directory dir = await getTemporaryDirectory();
      final String path =
          '${dir.path}/qbola-voice-rec-'
          '${DateTime.now().microsecondsSinceEpoch}.$kVoiceFileExtension';
      await _recorder.start(path);
      _recordStartedAt = DateTime.now();
      _recordTicker = Timer.periodic(const Duration(milliseconds: 200), (
        Timer _,
      ) {
        final DateTime? start = _recordStartedAt;
        if (start == null || !mounted) {
          return;
        }
        final Duration elapsed = DateTime.now().difference(start);
        setState(() => _recordElapsed = elapsed);
        // Tope de duración inline (ver docs/p2-4-audio.md §2).
        if (elapsed >= kMaxVoiceDuration) {
          unawaited(_finishRecording(send: true));
        }
      });
      if (mounted) {
        setState(() => _recording = true);
      } else {
        _recording = true;
      }
    } catch (_) {
      _showSnack('No se pudo iniciar la grabación.');
    } finally {
      if (mounted) {
        setState(() => _recordBusy = false);
      }
    }
  }

  /// Termina la grabación: [send] `true` la envía; `false` la descarta.
  Future<void> _finishRecording({required bool send}) async {
    if (!_recording) {
      return;
    }
    _recordTicker?.cancel();
    _recordTicker = null;
    _recordStartedAt = null;
    setState(() {
      _recording = false;
      _recordBusy = true;
      _recordElapsed = Duration.zero;
    });

    String? path;
    try {
      if (send) {
        path = await _recorder.stop();
      } else {
        await _recorder.cancel();
      }
    } catch (_) {
      path = null;
    } finally {
      if (mounted) {
        setState(() => _recordBusy = false);
      }
    }

    if (!send) {
      return;
    }
    if (path == null) {
      _showSnack('No se pudo guardar el audio.');
      return;
    }
    try {
      final Uint8List bytes = await File(path).readAsBytes();
      if (!mounted) {
        return;
      }
      await widget.conversations.sendAudio(_contact, bytes);
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
    } catch (_) {
      _showSnack('No se pudo enviar el audio.');
    } finally {
      unawaited(File(path).delete().then((_) {}, onError: (Object _) {}));
    }
  }

  void _send() {
    // Con la identidad modificada no se envía nada hasta re-verificar (§7).
    if (identityStateOf(_contact) == IdentityVerificationState.changed) {
      return;
    }
    final String text = _input.text;
    if (text.trim().isEmpty) {
      return;
    }
    widget.conversations.sendText(_contact, text);
    _input.clear();
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
  }

  void _scrollToBottom() {
    if (!_scroll.hasClients) {
      return;
    }
    _scroll.animateTo(
      _scroll.position.maxScrollExtent,
      duration: QbolaDurations.normal,
      curve: QbolaCurves.standard,
    );
  }

  Future<void> _openAttachments() => showModalBottomSheet<void>(
    context: context,
    builder: (BuildContext sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              QbolaSpacing.lg,
              0,
              QbolaSpacing.lg,
              QbolaSpacing.sm,
            ),
            child: Text(
              'Adjuntar',
              style: Theme.of(sheetContext).textTheme.titleLarge,
            ),
          ),
          for (final _AttachmentKind kind in _AttachmentKind.values)
            QbolaSettingsTile(
              icon: kind.icon,
              title: kind.label,
              onTap: () {
                Navigator.of(sheetContext).pop();
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      '${kind.label} estará disponible próximamente.',
                    ),
                  ),
                );
              },
            ),
          const SizedBox(height: QbolaSpacing.sm),
        ],
      ),
    ),
  );

  /// Abre el menú ⋮ de la conversación.
  Future<void> _openChatMenu() async {
    final SettingsController settings = SettingsScope.of(context);
    final bool muted = settings.isMuted(_contact.id.value);
    final _ChatMenuAction? action = await showModalBottomSheet<_ChatMenuAction>(
      context: context,
      builder: (BuildContext sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _sheetTitle(sheetContext, 'Opciones del chat'),
            QbolaSettingsTile(
              icon: Icons.wallpaper_outlined,
              title: 'Estilos del chat',
              subtitle: 'Elige el fondo de la conversación',
              onTap: () =>
                  Navigator.of(sheetContext).pop(_ChatMenuAction.styles),
            ),
            QbolaSettingsTile(
              icon: Icons.perm_media_outlined,
              title: 'Ver la multimedia',
              onTap: () =>
                  Navigator.of(sheetContext).pop(_ChatMenuAction.media),
            ),
            QbolaSettingsTile(
              icon: muted
                  ? Icons.notifications_active_outlined
                  : Icons.notifications_off_outlined,
              title: muted
                  ? 'Reactivar notificaciones'
                  : 'Silenciar notificaciones',
              onTap: () => Navigator.of(sheetContext).pop(_ChatMenuAction.mute),
            ),
            QbolaSettingsTile(
              icon: Icons.person_outline,
              title: 'Ver contacto',
              onTap: () =>
                  Navigator.of(sheetContext).pop(_ChatMenuAction.contact),
            ),
            QbolaSettingsTile(
              icon: Icons.more_horiz,
              title: 'Más',
              onTap: () => Navigator.of(sheetContext).pop(_ChatMenuAction.more),
            ),
            const SizedBox(height: QbolaSpacing.sm),
          ],
        ),
      ),
    );
    if (!mounted || action == null) {
      return;
    }
    switch (action) {
      case _ChatMenuAction.styles:
        await _openChatStyles();
      case _ChatMenuAction.media:
        await _openMedia();
      case _ChatMenuAction.mute:
        await _toggleMute(settings, muted);
      case _ChatMenuAction.contact:
        await _openContact();
      case _ChatMenuAction.more:
        await _openMoreMenu();
    }
  }

  /// Abre el submenú "Más" con las acciones destructivas y de búsqueda.
  Future<void> _openMoreMenu() async {
    final _MoreMenuAction? action = await showModalBottomSheet<_MoreMenuAction>(
      context: context,
      builder: (BuildContext sheetContext) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            _sheetTitle(sheetContext, 'Más'),
            QbolaSettingsTile(
              icon: Icons.flag_outlined,
              title: 'Reportar',
              onTap: () =>
                  Navigator.of(sheetContext).pop(_MoreMenuAction.report),
            ),
            QbolaSettingsTile(
              icon: Icons.block,
              title: 'Bloquear',
              destructive: true,
              onTap: () =>
                  Navigator.of(sheetContext).pop(_MoreMenuAction.block),
            ),
            QbolaSettingsTile(
              icon: Icons.cleaning_services_outlined,
              title: 'Vaciar chat',
              subtitle: 'Borra los mensajes y conserva el contacto',
              onTap: () =>
                  Navigator.of(sheetContext).pop(_MoreMenuAction.clear),
            ),
            QbolaSettingsTile(
              icon: Icons.add_to_home_screen_outlined,
              title: 'Crear acceso directo',
              onTap: () =>
                  Navigator.of(sheetContext).pop(_MoreMenuAction.shortcut),
            ),
            QbolaSettingsTile(
              icon: Icons.delete_outline,
              title: 'Eliminar chat',
              subtitle: 'Borra la conversación de este dispositivo',
              destructive: true,
              onTap: () =>
                  Navigator.of(sheetContext).pop(_MoreMenuAction.delete),
            ),
            QbolaSettingsTile(
              icon: Icons.search,
              title: 'Buscar',
              subtitle: 'Buscar en la conversación',
              onTap: () =>
                  Navigator.of(sheetContext).pop(_MoreMenuAction.search),
            ),
            const SizedBox(height: QbolaSpacing.sm),
          ],
        ),
      ),
    );
    if (!mounted || action == null) {
      return;
    }
    switch (action) {
      case _MoreMenuAction.report:
        _onReport();
      case _MoreMenuAction.block:
        await _onBlockFromMenu();
      case _MoreMenuAction.clear:
        await _onClearChat();
      case _MoreMenuAction.shortcut:
        _onShortcut();
      case _MoreMenuAction.delete:
        await _onDeleteChat();
      case _MoreMenuAction.search:
        _startSearch();
    }
  }

  /// Encabezado de una hoja inferior.
  Widget _sheetTitle(BuildContext context, String title) => Padding(
    padding: const EdgeInsets.fromLTRB(
      QbolaSpacing.lg,
      QbolaSpacing.lg,
      QbolaSpacing.lg,
      QbolaSpacing.sm,
    ),
    child: Text(title, style: Theme.of(context).textTheme.titleLarge),
  );

  /// Campo de búsqueda que sustituye al título mientras se busca.
  Widget _searchField(ThemeData theme) => TextField(
    controller: _search,
    autofocus: true,
    textInputAction: TextInputAction.search,
    style: theme.textTheme.titleMedium,
    decoration: const InputDecoration(
      hintText: 'Buscar en la conversación',
      border: InputBorder.none,
    ),
    onChanged: (_) => setState(() {}),
  );

  /// Abre la pantalla de fondo de chat (Ajustes → Personalizar).
  Future<void> _openChatStyles() => Navigator.of(
    context,
  ).push<void>(QbolaPageRoute<void>(builder: (_) => const PersonalizeScreen()));

  /// Abre la multimedia de la conversación.
  Future<void> _openMedia() => Navigator.of(context).push<void>(
    QbolaPageRoute<void>(builder: (_) => ChatMediaScreen(contact: _contact)),
  );

  /// Abre el detalle del contacto.
  ///
  /// Si desde ahí se elimina el contacto, el chat se cierra solo (ya no tiene
  /// sentido mantenerlo abierto).
  Future<void> _openContact() async {
    final OnboardingController? onboarding = widget.onboarding;
    await Navigator.of(context).push<void>(
      QbolaPageRoute<void>(
        builder: (_) => ContactIdentityScreen(
          contact: _contact,
          onDelete: onboarding == null ? null : _deleteContact,
          onReverify:
              identityStateOf(_contact) == IdentityVerificationState.changed &&
                  onboarding != null
              ? _onReverify
              : null,
        ),
      ),
    );
    if (!mounted || onboarding == null) {
      return;
    }
    final bool exists = onboarding.contacts.any(
      (Contact candidate) => candidate.id == _contact.id,
    );
    if (!exists) {
      Navigator.of(context).maybePop();
    }
  }

  /// Elimina el contacto actual y descarta su conversación local.
  Future<bool> _deleteContact() async {
    final OnboardingController? onboarding = widget.onboarding;
    if (onboarding == null) {
      return false;
    }
    final bool removed = await onboarding.removeContact(_contact);
    if (removed) {
      widget.conversations.removeConversationFor(_contact);
    }
    return removed;
  }

  /// Abre la pantalla de llamada.
  Future<void> _openCall() => Navigator.of(context).push<void>(
    QbolaPageRoute<void>(builder: (_) => CallScreen(contact: _contact)),
  );

  /// Silencia o reactiva las notificaciones de esta conversación.
  Future<void> _toggleMute(SettingsController settings, bool muted) async {
    await settings.setMuted(_contact.id.value, !muted);
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          muted ? 'Notificaciones reactivadas.' : 'Notificaciones silenciadas.',
        ),
      ),
    );
  }

  void _onReport() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Reportar estará disponible próximamente.')),
    );
  }

  void _onShortcut() {
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Los accesos directos estarán disponibles próximamente.'),
      ),
    );
  }

  Future<void> _onBlockFromMenu() async {
    final OnboardingController? onboarding = widget.onboarding;
    if (onboarding == null) {
      return;
    }
    final bool confirmed = await _confirm(
      title: 'Bloquear contacto',
      message:
          '¿Bloquear a ${_contact.alias.value}? No podrá enviarte mensajes ni '
          'ver tu información.',
      confirmLabel: 'Bloquear',
      destructive: true,
    );
    if (!confirmed || !mounted) {
      return;
    }
    final bool blocked = await onboarding.blockContact(_contact);
    if (blocked && mounted) {
      Navigator.of(context).maybePop();
    }
  }

  Future<void> _onClearChat() async {
    final bool confirmed = await _confirm(
      title: 'Vaciar chat',
      message:
          '¿Vaciar la conversación con ${_contact.alias.value}? Se borrarán '
          'todos los mensajes de este dispositivo.',
      confirmLabel: 'Vaciar',
      destructive: true,
    );
    if (!confirmed || !mounted) {
      return;
    }
    final bool cleared = await widget.conversations.clearConversation(_contact);
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(cleared ? 'Chat vaciado.' : 'No se pudo vaciar el chat.'),
      ),
    );
  }

  Future<void> _onDeleteChat() async {
    final bool confirmed = await _confirm(
      title: 'Eliminar chat',
      message:
          '¿Eliminar la conversación con ${_contact.alias.value}? Se borrarán '
          'los mensajes y el chat de este dispositivo.',
      confirmLabel: 'Eliminar',
      destructive: true,
    );
    if (!confirmed || !mounted) {
      return;
    }
    final bool deleted = await widget.conversations.deleteConversation(
      _contact,
    );
    if (!mounted) {
      return;
    }
    if (deleted) {
      Navigator.of(context).maybePop();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('No se pudo eliminar el chat.')),
      );
    }
  }

  void _startSearch() {
    setState(() => _searching = true);
  }

  void _closeSearch() {
    setState(() {
      _searching = false;
      _search.clear();
    });
  }

  /// Diálogo de confirmación reutilizable.
  Future<bool> _confirm({
    required String title,
    required String message,
    required String confirmLabel,
    bool destructive = false,
  }) async {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: destructive
                ? FilledButton.styleFrom(
                    backgroundColor: scheme.error,
                    foregroundColor: scheme.onError,
                  )
                : null,
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(confirmLabel),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  @override
  Widget build(BuildContext context) {
    // Escucha conversaciones y contactos: la cabecera y el bloqueo del composer
    // reflejan el estado vivo del contacto (p. ej. tras re-verificar).
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable?>[
        widget.conversations,
        widget.onboarding,
      ]),
      builder: (BuildContext context, Widget? _) => _buildChat(context),
    );
  }

  Widget _buildChat(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final QbolaColors qbola = QbolaColors.of(context);
    final Contact contact = _contact;
    final IdentityVerificationState identityState = identityStateOf(contact);
    final bool identityChanged =
        identityState == IdentityVerificationState.changed;
    final Color statusColor = switch (identityState) {
      IdentityVerificationState.verified => qbola.verified,
      IdentityVerificationState.pending => qbola.pending,
      IdentityVerificationState.changed => qbola.identityChanged,
    };
    final String statusLabel = switch (identityState) {
      IdentityVerificationState.verified => 'Verificado',
      IdentityVerificationState.pending => 'Verificación pendiente',
      IdentityVerificationState.changed => 'Identidad modificada',
    };

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        leading: _searching
            ? IconButton(
                icon: const Icon(Icons.arrow_back),
                tooltip: 'Cerrar búsqueda',
                onPressed: _closeSearch,
              )
            : null,
        title: _searching
            ? _searchField(theme)
            : InkWell(
                borderRadius: BorderRadius.circular(QbolaRadius.md),
                onTap: _openContact,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    vertical: QbolaSpacing.xs,
                  ),
                  child: Row(
                    children: <Widget>[
                      QbolaAvatar(
                        label: contact.alias.value,
                        size: QbolaSizes.avatarSm,
                      ),
                      const SizedBox(width: QbolaSpacing.md),
                      Expanded(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: <Widget>[
                            Text(
                              contact.alias.value,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium,
                            ),
                            const SizedBox(height: QbolaSpacing.hair),
                            Row(
                              children: <Widget>[
                                Container(
                                  width: 8,
                                  height: 8,
                                  decoration: BoxDecoration(
                                    color: statusColor,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: QbolaSpacing.xs),
                                Text(
                                  statusLabel,
                                  style: theme.textTheme.labelSmall,
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
        actions: _searching
            ? null
            : <Widget>[
                IconButton(
                  onPressed: _openCall,
                  tooltip: 'Llamar',
                  icon: const Icon(Icons.call_outlined),
                ),
                IconButton(
                  onPressed: _openChatMenu,
                  tooltip: 'Más opciones',
                  icon: const Icon(Icons.more_vert),
                ),
              ],
      ),
      body: Column(
        children: <Widget>[
          Expanded(
            child: DecoratedBox(
              decoration:
                  _chatBackgroundDecoration(SettingsScope.of(context)) ??
                  const BoxDecoration(),
              child: ListenableBuilder(
                listenable: widget.conversations,
                builder: (BuildContext context, Widget? _) {
                  final ContactConversation conversation = widget
                      .conversations
                      .conversationWith(contact);
                  // Si llegan mensajes con el chat abierto, se dan por leídos.
                  if (conversation.unread > 0) {
                    WidgetsBinding.instance.addPostFrameCallback(
                      (_) => widget.conversations.markRead(contact),
                    );
                  }
                  final List<ChatMessage> all = conversation.messages;
                  final String query = _search.text.trim().toLowerCase();
                  final List<ChatMessage> messages =
                      _searching && query.isNotEmpty
                      ? all
                            .where(
                              (ChatMessage message) =>
                                  message.text.toLowerCase().contains(query),
                            )
                            .toList()
                      : all;
                  if (messages.isEmpty) {
                    if (_searching) {
                      return const QbolaEmptyState(
                        icon: Icons.search_off,
                        title: 'Sin resultados',
                        message:
                            'No hay mensajes que coincidan con la '
                            'búsqueda.',
                      );
                    }
                    return const QbolaEmptyState(
                      icon: Icons.chat_bubble_outline,
                      title: 'Aún no hay mensajes',
                      message:
                          'Escribe abajo para empezar. La mensajería todavía no '
                          'está conectada: los mensajes quedan solo en este '
                          'dispositivo.',
                    );
                  }
                  return ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.symmetric(
                      horizontal: QbolaSpacing.lg,
                      vertical: QbolaSpacing.md,
                    ),
                    itemCount: messages.length,
                    itemBuilder: (BuildContext context, int index) {
                      final ChatMessage message = messages[index];
                      final ChatBubbleDirection direction = message.isOutgoing
                          ? ChatBubbleDirection.outgoing
                          : ChatBubbleDirection.incoming;
                      final Widget? receipt = message.isOutgoing
                          ? _receiptIcon(message.state, qbola)
                          : null;
                      // Un mensaje de voz se reproduce desde su blob local
                      // (P2.4); el resto son burbujas de texto.
                      final Widget bubble =
                          message.contentType == MessageContentType.audio
                          ? AudioMessageBubble(
                              direction: direction,
                              loadBytes: () =>
                                  widget.conversations.readPayload(message),
                              timestamp: _clockTime(message.sentAt),
                              receipt: receipt,
                            )
                          : ChatBubble(
                              message: message.text,
                              direction: direction,
                              timestamp: _clockTime(message.sentAt),
                              receipt: receipt,
                            );
                      return _AppearingBubble(
                        animate: !_searching && index >= _initialMessageCount,
                        child: Padding(
                          padding: const EdgeInsets.only(
                            bottom: QbolaSpacing.sm,
                          ),
                          child: bubble,
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ),
          if (identityChanged)
            _IdentityChangedBar(
              onReverify: widget.onboarding == null ? null : _onReverify,
            )
          else if (contact.status == ContactStatus.pending)
            _MessageRequestBar(
              onAccept: widget.onboarding == null ? null : _onAcceptRequest,
              onBlock: widget.onboarding == null ? null : _onBlockRequest,
            )
          else if (_recording)
            _RecordingBar(
              elapsed: _recordElapsed,
              onCancel: () => unawaited(_finishRecording(send: false)),
              onSend: () => unawaited(_finishRecording(send: true)),
            )
          else
            _Composer(
              controller: _input,
              onSend: _send,
              onAttach: _openAttachments,
              onRecord: _recordBusy ? null : _startRecording,
            ),
        ],
      ),
    );
  }
}

/// Selector de contacto para iniciar una conversación.
class NewChatScreen extends StatelessWidget {
  const NewChatScreen({
    super.key,
    required this.onboarding,
    required this.conversations,
  });

  final OnboardingController onboarding;
  final ConversationsController conversations;

  @override
  Widget build(BuildContext context) {
    final List<Contact> contacts = onboarding.contacts;
    return Scaffold(
      appBar: AppBar(title: const Text('Nuevo chat')),
      body: contacts.isEmpty
          ? QbolaEmptyState(
              icon: Icons.people_outline,
              title: 'Necesitas un contacto',
              message: 'Agrega un contacto para iniciar una conversación.',
              action: FilledButton.icon(
                onPressed: () => openAddContactOptions(
                  context,
                  onboarding,
                  conversations: conversations,
                ),
                icon: const Icon(Icons.person_add_alt),
                label: const Text('Agregar contacto'),
              ),
            )
          : ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: QbolaSpacing.sm),
              itemCount: contacts.length,
              itemBuilder: (BuildContext context, int index) {
                final Contact contact = contacts[index];
                return QbolaContactTile(
                  name: contact.alias.value,
                  verification: identityStateOf(contact),
                  onTap: () => Navigator.of(context).pushReplacement(
                    QbolaPageRoute<void>(
                      builder: (_) => ChatScreen(
                        contact: contact,
                        conversations: conversations,
                        onboarding: onboarding,
                      ),
                    ),
                  ),
                );
              },
            ),
    );
  }
}

/// Aviso de identidad modificada dentro del chat (§7): explica por qué no se
/// puede escribir y ofrece volver a verificar. Sustituye al composer.
class _IdentityChangedBar extends StatelessWidget {
  const _IdentityChangedBar({this.onReverify});

  /// Abre el flujo de re-verificación; si es `null`, solo se muestra el aviso.
  final VoidCallback? onReverify;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(
          top: BorderSide(
            color: scheme.outlineVariant,
            width: QbolaSizes.hairline,
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(QbolaSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const NoticeBanner(
                message:
                    'La identidad de este contacto cambió. Por seguridad, '
                    'Qbolá requiere que vuelvas a verificarlo antes de '
                    'continuar.',
              ),
              if (onReverify != null) ...<Widget>[
                const SizedBox(height: QbolaSpacing.md),
                FilledButton.icon(
                  onPressed: onReverify,
                  icon: const Icon(Icons.qr_code_scanner),
                  label: const Text('Volver a verificar'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Barra de una **solicitud de mensaje**: quien escribe no está en los
/// contactos. Aceptar guarda el contacto y habilita el composer; bloquear lo
/// descarta.
///
/// Mientras el contacto siga en estado `pending` sustituye al composer: no se
/// responde hasta aceptar.
class _MessageRequestBar extends StatelessWidget {
  const _MessageRequestBar({this.onAccept, this.onBlock});

  /// Acepta el mensaje y registra el contacto; si es `null`, solo se informa.
  final VoidCallback? onAccept;

  /// Bloquea al remitente; si es `null`, solo se informa.
  final VoidCallback? onBlock;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(
          top: BorderSide(
            color: scheme.outlineVariant,
            width: QbolaSizes.hairline,
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(QbolaSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const NoticeBanner(
                message:
                    'Esta persona no está en tus contactos. Si aceptas, '
                    'guardarás el contacto y podrás responder.',
                isError: false,
              ),
              if (onAccept != null || onBlock != null) ...<Widget>[
                const SizedBox(height: QbolaSpacing.md),
                Row(
                  children: <Widget>[
                    if (onBlock != null)
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: onBlock,
                          icon: const Icon(Icons.block),
                          label: const Text('Bloquear'),
                        ),
                      ),
                    if (onBlock != null && onAccept != null)
                      const SizedBox(width: QbolaSpacing.md),
                    if (onAccept != null)
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: onAccept,
                          icon: const Icon(Icons.check),
                          label: const Text('Aceptar'),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Barra de composición: adjuntar · texto · enviar/grabar.
class _Composer extends StatelessWidget {
  const _Composer({
    required this.controller,
    required this.onSend,
    required this.onAttach,
    this.onRecord,
  });

  final TextEditingController controller;
  final VoidCallback onSend;
  final VoidCallback onAttach;

  /// Inicia la grabación de un mensaje de voz; `null` desactiva el micrófono.
  final VoidCallback? onRecord;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool sendOnEnter = SettingsScope.of(context).sendOnEnter;
    final OutlineInputBorder pill = OutlineInputBorder(
      borderRadius: BorderRadius.circular(QbolaRadius.pill),
      borderSide: BorderSide.none,
    );

    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(
          top: BorderSide(
            color: scheme.outlineVariant,
            width: QbolaSizes.hairline,
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(QbolaSpacing.sm),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              IconButton(
                onPressed: onAttach,
                tooltip: 'Adjuntar',
                icon: const Icon(Icons.add_circle_outline),
              ),
              Expanded(
                child: TextField(
                  controller: controller,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: sendOnEnter
                      ? TextInputAction.send
                      : TextInputAction.newline,
                  textCapitalization: TextCapitalization.sentences,
                  onSubmitted: sendOnEnter ? (_) => onSend() : null,
                  decoration: InputDecoration(
                    hintText: 'Escribe un mensaje…',
                    isDense: true,
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: QbolaSpacing.lg,
                      vertical: QbolaSpacing.md,
                    ),
                    border: pill,
                    enabledBorder: pill,
                    focusedBorder: pill,
                  ),
                ),
              ),
              const SizedBox(width: QbolaSpacing.sm),
              // Con texto: enviar. Vacío: grabar un mensaje de voz (P2.4).
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: controller,
                builder: (BuildContext context, TextEditingValue value, _) {
                  final bool hasText = value.text.trim().isNotEmpty;
                  return IconButton.filled(
                    onPressed: hasText ? onSend : onRecord,
                    tooltip: hasText ? 'Enviar' : 'Grabar audio',
                    style: IconButton.styleFrom(
                      backgroundColor: scheme.primary,
                      foregroundColor: scheme.onPrimary,
                    ),
                    icon: Icon(hasText ? Icons.send : Icons.mic),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Barra que sustituye al composer mientras se graba un mensaje de voz (P2.4):
/// punto rojo, tiempo transcurrido, descartar y enviar.
class _RecordingBar extends StatelessWidget {
  const _RecordingBar({
    required this.elapsed,
    required this.onCancel,
    required this.onSend,
  });

  /// Tiempo transcurrido de la grabación.
  final Duration elapsed;

  /// Descarta la grabación en curso.
  final VoidCallback onCancel;

  /// Detiene la grabación y envía el mensaje de voz.
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final int seconds = elapsed.inSeconds;
    final String time =
        '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';

    return Container(
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(
          top: BorderSide(
            color: scheme.outlineVariant,
            width: QbolaSizes.hairline,
          ),
        ),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(QbolaSpacing.sm),
          child: Row(
            children: <Widget>[
              IconButton(
                onPressed: onCancel,
                tooltip: 'Descartar',
                icon: const Icon(Icons.delete_outline),
              ),
              const SizedBox(width: QbolaSpacing.xs),
              Container(
                width: 10,
                height: 10,
                decoration: const BoxDecoration(
                  color: Color(0xFFE53935),
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: QbolaSpacing.sm),
              Expanded(
                child: Text(
                  'Grabando… $time',
                  style: textTheme.titleSmall,
                ),
              ),
              Text(
                'máx ${kMaxVoiceDuration.inSeconds} s',
                style: textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: QbolaSpacing.sm),
              IconButton.filled(
                onPressed: onSend,
                tooltip: 'Enviar',
                style: IconButton.styleFrom(
                  backgroundColor: scheme.primary,
                  foregroundColor: scheme.onPrimary,
                ),
                icon: const Icon(Icons.send),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Tipos de adjunto ofrecidos por el composer.
enum _AttachmentKind {
  camera(Icons.camera_alt_outlined, 'Cámara'),
  gallery(Icons.photo_library_outlined, 'Galería'),
  document(Icons.description_outlined, 'Documento'),
  contact(Icons.person_outline, 'Contacto'),
  qr(Icons.qr_code_scanner, 'Escanear QR');

  const _AttachmentKind(this.icon, this.label);

  final IconData icon;
  final String label;
}

/// Acciones del menú ⋮ dentro de la conversación.
enum _ChatMenuAction { styles, media, mute, contact, more }

/// Acciones del submenú "Más".
enum _MoreMenuAction { report, block, clear, shortcut, delete, search }

/// Hora corta en formato `HH:mm`.
String _clockTime(DateTime instant) =>
    '${instant.hour.toString().padLeft(2, '0')}:'
    '${instant.minute.toString().padLeft(2, '0')}';

/// Indicador de estado de un mensaje saliente.
///
/// `waitingAck` = el relay **aceptó** el sobre (acuse de transporte, T11): un
/// solo tick. El doble tick queda reservado para los recibos de entrega/lectura
/// (T8, fuera de P2.2). Sin transporte, el estado es `queued` (reloj).
Icon _receiptIcon(MessageState state, QbolaColors qbola) {
  final Color color = qbola.onBubbleOutgoing.withValues(alpha: 0.75);
  return switch (state) {
    MessageState.failed => Icon(Icons.error_outline, size: 12, color: color),
    MessageState.delivered ||
    MessageState.read => Icon(Icons.done_all, size: 12, color: color),
    MessageState.waitingAck => Icon(Icons.check, size: 12, color: color),
    _ => Icon(Icons.schedule, size: 12, color: color),
  };
}

/// Aparición de una burbuja nueva: fundido y un desplazamiento corto hacia
/// arriba (200 ms, curva de entrada destacada). Sin rebotes (§5.7).
///
/// Con `animate: false` no crea controlador: la burbuja se muestra tal cual.
class _AppearingBubble extends StatefulWidget {
  const _AppearingBubble({required this.child, this.animate = true});

  final Widget child;
  final bool animate;

  @override
  State<_AppearingBubble> createState() => _AppearingBubbleState();
}

class _AppearingBubbleState extends State<_AppearingBubble>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: QbolaDurations.normal,
    value: widget.animate ? 0 : 1,
  );

  @override
  void initState() {
    super.initState();
    if (widget.animate) {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.animate) {
      return widget.child;
    }
    final Animation<double> curved = _controller.drive(
      CurveTween(curve: QbolaCurves.emphasized),
    );
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.06),
          end: Offset.zero,
        ).animate(curved),
        child: widget.child,
      ),
    );
  }
}
