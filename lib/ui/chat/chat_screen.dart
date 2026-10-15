import 'dart:async';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qbola/app/active_chat.dart';
import 'package:qbola/app/call_scope.dart';
import 'package:qbola/app/conversations_controller.dart';
import 'package:qbola/app/onboarding_controller.dart';
import 'package:qbola/app/presence_controller.dart';
import 'package:qbola/app/settings_controller.dart';
import 'package:qbola/domain/chat/voice_record_policy.dart';
import 'package:qbola/domain/contact/contact_card_codec.dart';
import 'package:qbola/domain/contracts/file_transfer.dart';
import 'package:qbola/domain/models/call_log.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/file_attachment.dart' show MediaThumbnail;
import 'package:qbola/infra/audio/voice_recorder.dart';
import 'package:qbola/ui/chat/attachment_panel.dart';
import 'package:qbola/ui/chat/attachment_thumbnail.dart';
import 'package:qbola/ui/chat/call_screen.dart';
import 'package:qbola/ui/chat/chat_background.dart';
import 'package:qbola/ui/chat/chat_media_screen.dart';
import 'package:qbola/ui/chat/message_actions.dart';
import 'package:qbola/ui/components/audio_message_bubble.dart';
import 'package:qbola/ui/components/chat_bubble.dart';
import 'package:qbola/ui/components/contact_message_bubble.dart';
import 'package:qbola/ui/components/file_message_bubble.dart';
import 'package:qbola/ui/components/file_type_visual.dart';
import 'package:qbola/ui/components/identity_status_badge.dart';
import 'package:qbola/ui/components/list_tiles.dart';
import 'package:qbola/ui/components/media_album_bubble.dart';
import 'package:qbola/ui/components/qbola_avatar.dart';
import 'package:qbola/ui/components/qbola_empty_state.dart';
import 'package:qbola/ui/components/qbola_floating_bar.dart';
import 'package:qbola/ui/components/qbola_section.dart';
import 'package:qbola/ui/navigation/qbola_page_transitions.dart';
import 'package:qbola/ui/onboarding/add_contact_options_screen.dart';
import 'package:qbola/ui/onboarding/notice_banner.dart';
import 'package:qbola/ui/onboarding/scan_qr_screen.dart';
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

  /// Muestra la flecha «ir al mensaje más reciente» cuando el usuario se aleja
  /// del final de la conversación.
  final ValueNotifier<bool> _showJumpToLatest = ValueNotifier<bool>(false);

  /// Distancia al final (px) a partir de la cual se muestra la flecha.
  static const double _jumpToLatestThreshold = 240;

  /// Búsqueda dentro de la conversación (menú ⋮ → Más → Buscar).
  final TextEditingController _search = TextEditingController();
  bool _searching = false;

  /// Mensaje al que se está respondiendo (citado), o `null`.
  ChatMessage? _replyTarget;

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

  /// Desplazamiento del dedo desde que empezó la grabación: hacia la izquierda
  /// cancela, hacia arriba bloquea (gesto estilo WhatsApp).
  Offset _recordDrag = Offset.zero;

  /// `true` cuando el dedo se deslizó a la izquierda lo suficiente: al soltar
  /// se **descarta** el audio en vez de enviarlo.
  bool _recordCancelling = false;

  /// `true` cuando el dedo se deslizó hacia arriba: la grabación queda
  /// **bloqueada** y continúa sin mantener el botón pulsado.
  bool _recordLocked = false;

  /// El micrófono ya está concedido: se recuerda para no volver a esperar por
  /// el permiso en cada grabación.
  bool _micGranted = false;

  /// Carpeta temporal, resuelta una sola vez (ahorra un viaje a la plataforma
  /// por cada grabación).
  String? _recordingDir;

  /// Arranque del motor de grabación en curso: [_finishRecording] lo espera
  /// antes de pararlo, para no cortarlo a medio encender. El resultado indica si
  /// el micrófono llegó a encenderse.
  Future<bool>? _recordStart;

  /// Mensajes ya presentes al abrir la pantalla: esos no se animan, solo los
  /// que llegan después (§5.7).
  late final int _initialMessageCount = widget.conversations
      .conversationWith(widget.contact)
      .messages
      .length;

  /// Publica aquí la conversación abierta; el indicador de red flotante la lee
  /// para medir los MB de **este** chat en vez del total.
  ActiveChatController? _activeChat;

  /// Códec de los contactos compartidos dentro del chat (`qbola:contact:…`).
  final ContactCardCodec _contactCardCodec = ContactCardCodec();

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScrollChanged);
    // Al abrir la conversación, sus mensajes quedan leídos y el indicador de red
    // flotante pasa a medir esta conversación.
    WidgetsBinding.instance.addPostFrameCallback((_) => _openConversation());
  }

  /// Prepara la conversación al abrirla: carga el historial completo, la marca
  /// como leída, resuelve el avatar del contacto y **coloca la vista en el
  /// último mensaje** (no en el principio).
  Future<void> _openConversation() async {
    if (!mounted) {
      return;
    }
    // PE5: el historial completo se carga al abrir el chat (el arranque solo
    // trae el último mensaje por conversación, para que la lista sea rápida).
    await widget.conversations.ensureHistoryLoaded(_contact);
    if (!mounted) {
      return;
    }
    widget.conversations.markRead(widget.contact);
    // FASE B: foto de perfil recibida del contacto (si la hay).
    final OnboardingController? onboarding = widget.onboarding;
    if (onboarding != null) {
      unawaited(onboarding.profilePhoto.loadContactPhoto(_contact.id.value));
    }
    _activeChat?.value = _contact.id.value;
    _jumpToLatest();
  }

  /// Salta al final de la conversación (lo último escrito) al abrirla.
  ///
  /// Con `ListView.builder` el `maxScrollExtent` es una **estimación** que crece
  /// mientras se maquetan los mensajes, así que se salta en cada frame **mientras
  /// el tope siga creciendo** (con un tope de intentos) hasta quedar pegado al
  /// final. Con un número fijo de reintentos la vista se quedaba a mitad —o al
  /// principio— de las conversaciones largas.
  void _jumpToLatest([int attemptsLeft = 30, double lastExtent = -1]) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) {
        return;
      }
      final double extent = _scroll.position.maxScrollExtent;
      _scroll.jumpTo(extent);
      if (extent > lastExtent && attemptsLeft > 0) {
        _jumpToLatest(attemptsLeft - 1, extent);
      } else {
        _onScrollChanged();
      }
    });
  }

  /// Publica si hay que mostrar la flecha «ir al más reciente».
  ///
  /// Aparece cuando la vista se aleja del final (más de [_jumpToLatestThreshold])
  /// y se oculta al volver abajo, para no tapar la conversación sin motivo.
  void _onScrollChanged() {
    if (!_scroll.hasClients) {
      return;
    }
    final ScrollPosition position = _scroll.position;
    final bool away =
        position.maxScrollExtent - position.pixels > _jumpToLatestThreshold;
    if (away != _showJumpToLatest.value) {
      _showJumpToLatest.value = away;
    }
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
    _scroll.removeListener(_onScrollChanged);
    _scroll.dispose();
    _showJumpToLatest.dispose();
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

  /// Empieza a grabar un mensaje de voz.
  ///
  /// La **UI reacciona al instante** (la cápsula y el cronómetro arrancan con la
  /// pulsación) y el motor de grabación se levanta en paralelo: esperar a que el
  /// micrófono esté listo era lo que hacía parecer lenta la grabación.
  Future<void> _startRecording() async {
    if (_recording || _recordBusy) {
      return;
    }
    if (identityStateOf(_contact) == IdentityVerificationState.changed) {
      return;
    }
    // El permiso (solo la primera vez) es interactivo: se pide antes de pintar
    // la grabación, porque no tendría sentido cronometrar mientras se responde.
    if (!_micGranted) {
      setState(() => _recordBusy = true);
      bool granted = false;
      try {
        granted = await _recorder.ensurePermission();
      } catch (_) {
        granted = false;
      }
      if (!mounted) {
        return;
      }
      setState(() => _recordBusy = false);
      if (!granted) {
        _showSnack('Qbolá necesita el micrófono para grabar mensajes de voz.');
        return;
      }
      _micGranted = true;
    }

    setState(() {
      _recording = true;
      _recordElapsed = Duration.zero;
      _recordDrag = Offset.zero;
      _recordCancelling = false;
      _recordLocked = false;
    });
    _recordStartedAt = DateTime.now();
    _recordTicker?.cancel();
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

    _recordStart = _startRecorderEngine();
    unawaited(_recordStart!.catchError((Object _) => false));
  }

  /// Levanta el motor de grabación: carpeta temporal (se resuelve una sola vez)
  /// y arranque del micrófono. Devuelve `false` si no llegó a encenderse (y en
  /// ese caso revierte la grabación en curso).
  Future<bool> _startRecorderEngine() async {
    try {
      final String dir = _recordingDir ??= (await getTemporaryDirectory()).path;
      final String path =
          '$dir/qbola-voice-rec-'
          '${DateTime.now().microsecondsSinceEpoch}.$kVoiceFileExtension';
      await _recorder.start(path);
      return true;
    } catch (_) {
      if (mounted) {
        _showSnack('No se pudo iniciar la grabación.');
      }
      _resetRecordingUi();
      return false;
    }
  }

  /// Revierte la UI de grabación sin tocar el motor (falló al encenderse).
  void _resetRecordingUi() {
    _recordTicker?.cancel();
    _recordTicker = null;
    _recordStartedAt = null;
    if (!mounted) {
      return;
    }
    setState(() {
      _recording = false;
      _recordBusy = false;
      _recordElapsed = Duration.zero;
      _recordDrag = Offset.zero;
      _recordCancelling = false;
      _recordLocked = false;
    });
  }

  /// Actualiza el estado del gesto de grabación con el desplazamiento [delta]
  /// desde el punto donde se pulsó.
  void _updateRecordDrag(Offset delta) {
    if (!_recording || _recordLocked) {
      return;
    }
    setState(() {
      _recordDrag = delta;
      // Deslizar a la izquierda cancela (se puede volver atrás); deslizar hacia
      // arriba bloquea: una vez bloqueado ya no se envía al soltar.
      if (voiceRecordLocks(dy: delta.dy)) {
        _recordLocked = true;
        _recordCancelling = false;
        return;
      }
      _recordCancelling = voiceRecordCancels(dx: delta.dx, locked: false);
    });
  }

  /// El dedo se levantó: envía, descarta o sigue (si quedó bloqueada) según las
  /// reglas del gesto.
  void _releaseRecordGesture() {
    if (!_recording) {
      return;
    }
    switch (voiceRecordRelease(
      locked: _recordLocked,
      cancelling: _recordCancelling,
      elapsed: _recordElapsed,
    )) {
      case VoiceRecordRelease.keep:
        return;
      case VoiceRecordRelease.send:
        unawaited(_finishRecording(send: true));
      case VoiceRecordRelease.discard:
        final bool tooShort = !_recordCancelling;
        unawaited(_finishRecording(send: false));
        if (tooShort) {
          _showSnack('Mantén pulsado para grabar un mensaje de voz.');
        }
    }
  }

  /// El gesto se interrumpió (cancelación del sistema): descarta el audio.
  void _abortRecordGesture() {
    if (!_recording || _recordLocked) {
      return;
    }
    unawaited(_finishRecording(send: false));
  }

  /// Termina la grabación: [send] `true` la envía; `false` la descarta.
  Future<void> _finishRecording({required bool send}) async {
    if (!_recording) {
      return;
    }
    final Future<bool>? starting = _recordStart;
    _recordStart = null;
    _recordTicker?.cancel();
    _recordTicker = null;
    _recordStartedAt = null;
    setState(() {
      _recording = false;
      _recordBusy = true;
      _recordElapsed = Duration.zero;
      _recordDrag = Offset.zero;
      _recordCancelling = false;
      _recordLocked = false;
    });

    // Si el motor todavía se estaba encendiendo se espera: pararlo a medias
    // dejaba el micrófono colgado. Si no llegó a encenderse, no hay qué parar.
    if (starting != null) {
      final bool ready = await starting.catchError((Object _) => false);
      if (!ready || !mounted) {
        return;
      }
    }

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
    final String? replyToId = _replyTarget?.id;
    widget.conversations.sendText(_contact, text, replyToId: replyToId);
    _input.clear();
    if (replyToId != null) {
      setState(() => _replyTarget = null);
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
  }

  /// Marca [message] como el mensaje al que se responde (deslizar a la derecha).
  void _startReply(ChatMessage message) =>
      setState(() => _replyTarget = message);

  /// Cancela la cita en curso.
  void _cancelReply() => setState(() => _replyTarget = null);

  /// Limpia la cita y devuelve el `id` para incluirlo en el próximo envío.
  String? _takeReplyId() {
    final ChatMessage? target = _replyTarget;
    if (target == null) {
      return null;
    }
    setState(() => _replyTarget = null);
    return target.id.isEmpty ? null : target.id;
  }

  /// Cita a mostrar sobre la burbuja [message], resolviendo el mensaje citado.
  Widget? _quoteFor(ChatMessage message, List<ChatMessage> all) {
    final String? id = message.replyToId;
    if (id == null || id.isEmpty) {
      return null;
    }
    ChatMessage? original;
    for (final ChatMessage candidate in all) {
      if (candidate.id == id) {
        original = candidate;
        break;
      }
    }
    return ChatQuote(
      author: original == null
          ? _contact.alias.value
          : (original.isOutgoing ? 'Tú' : _contact.alias.value),
      text: _quoteSnippet(original),
      outgoing: message.isOutgoing,
    );
  }

  /// Fragmento legible del mensaje citado (texto o descripción del adjunto).
  String _quoteSnippet(ChatMessage? message) {
    if (message == null) {
      return 'Mensaje original';
    }
    switch (message.contentType) {
      case MessageContentType.text:
      case MessageContentType.contact:
        final String text = message.text.trim();
        return text.isEmpty ? 'Mensaje' : text;
      case MessageContentType.audio:
        return '🎙️ Mensaje de voz';
      case MessageContentType.image:
        return '🖼️ Foto';
      case MessageContentType.video:
        return '🎬 Vídeo';
      case MessageContentType.document:
        return '📄 ${message.text.isEmpty ? 'Documento' : message.text}';
      case MessageContentType.call:
      case MessageContentType.receipt:
      case MessageContentType.profilePhoto:
        return 'Mensaje';
    }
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

  /// Abre el panel de adjuntos: cámara en vivo, galería con miniaturas reales
  /// y barra de categorías, con efecto de perspectiva.
  Future<void> _openAttachments() async {
    // El teclado se cierra para que no compita con el panel.
    FocusScope.of(context).unfocus();
    // Con la identidad modificada no se envía nada hasta re-verificar (§7).
    if (identityStateOf(_contact) == IdentityVerificationState.changed) {
      return;
    }
    await showAttachmentPanel(
      context,
      onSend:
          ({
            required Uint8List bytes,
            required String name,
            required String mimeType,
            MediaThumbnail? thumbnail,
          }) => _sendAttachment(
            bytes: bytes,
            name: name,
            mimeType: mimeType,
            thumbnail: thumbnail,
          ),
      onPickDocument: () => unawaited(_pickDocument()),
      onPickContact: () => unawaited(_pickContact()),
      onScanQr: () => unawaited(_scanQr()),
      onUseSystemCamera: () => unawaited(_pickCamera()),
    );
  }

  /// Envía un **contacto** de Qbolá a la conversación (ficha con su identidad).
  Future<void> _pickContact() async {
    final List<Contact> contacts =
        widget.onboarding?.contacts ?? const <Contact>[];
    if (contacts.isEmpty) {
      _showSnack('Todavía no tienes contactos que enviar.');
      return;
    }
    final List<Contact>? picked = await showForwardPicker(
      context,
      contacts: contacts,
      title: 'Enviar contacto',
      actionLabel: 'Enviar',
      icon: Icons.person_add_alt_1_outlined,
      singleSelection: true,
    );
    if (picked == null || picked.isEmpty || !mounted) {
      return;
    }
    await widget.conversations.sendContact(
      _contact,
      _shareContact(picked.first),
      replyToId: _takeReplyId(),
    );
    if (mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
    }
  }

  /// Código del contacto elegido (`qbola:contact:…`): el receptor lo ve como una
  /// tarjeta con el nombre y puede añadirlo con un toque.
  String _shareContact(Contact contact) => _contactCardCodec.encode(
    alias: contact.alias,
    signingKey: contact.signingKey,
    exchangeKey: contact.exchangeKey,
  );

  /// `true` si el contacto compartido en [text] ya está en la lista local.
  bool _isContactAdded(String text) {
    final SharedContact? shared = _contactCardCodec.decodeOrNull(text);
    if (shared == null) {
      return false;
    }
    final List<Contact> contacts =
        widget.onboarding?.contacts ?? const <Contact>[];
    return contacts.any(
      (Contact contact) => contact.signingKey == shared.signingKey,
    );
  }

  /// Añade a la lista local el contacto compartido en [text].
  Future<void> _addSharedContact(String text) async {
    final SharedContact? shared = _contactCardCodec.decodeOrNull(text);
    final OnboardingController? onboarding = widget.onboarding;
    if (shared == null || onboarding == null) {
      _showSnack('No se pudo añadir el contacto.');
      return;
    }
    final bool added = await onboarding.addSharedContact(shared);
    if (!mounted) {
      return;
    }
    _showSnack(
      added
          ? 'Contacto añadido. Verifica su huella digital en persona.'
          : (onboarding.errorMessage ?? 'Ese contacto ya está en tu lista.'),
    );
  }

  /// Abre la conversación con el contacto compartido en [text].
  ///
  /// Si aún no está en la lista, se añade primero (queda pendiente de verificar
  /// la huella en persona) y luego se abre el chat.
  Future<void> _openSharedContactChat(String text) async {
    final SharedContact? shared = _contactCardCodec.decodeOrNull(text);
    final OnboardingController? onboarding = widget.onboarding;
    if (shared == null || onboarding == null) {
      _showSnack('No se pudo abrir el contacto.');
      return;
    }
    Contact? contact = _contactForShared(shared);
    if (contact == null) {
      await onboarding.addSharedContact(shared);
      contact = _contactForShared(shared);
    }
    if (contact == null || !mounted) {
      _showSnack('No se pudo abrir el contacto.');
      return;
    }
    final Contact target = contact;
    await Navigator.of(context).push(
      QbolaPageRoute<void>(
        builder: (_) => ChatScreen(
          contact: target,
          conversations: widget.conversations,
          onboarding: onboarding,
        ),
      ),
    );
  }

  /// Contacto local que coincide con [shared], o `null` si no está en la lista.
  Contact? _contactForShared(SharedContact shared) {
    for (final Contact contact
        in widget.onboarding?.contacts ?? const <Contact>[]) {
      if (contact.signingKey == shared.signingKey) {
        return contact;
      }
    }
    return null;
  }

  /// Escanea un QR y envía su contenido a la conversación.
  Future<void> _scanQr() async {
    final QrScanResult? result = await Navigator.of(context).push<QrScanResult>(
      MaterialPageRoute<QrScanResult>(builder: (_) => const ScanQrScreen()),
    );
    if (!mounted || result is! QrScanned) {
      return;
    }
    await widget.conversations.sendText(
      _contact,
      result.text,
      replyToId: _takeReplyId(),
    );
    if (mounted) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
    }
  }

  /// Elige un documento cualquiera (PDF, ZIP, APK…) con el selector del sistema.
  Future<void> _pickDocument() async {
    try {
      final PlatformFile? file = await FilePicker.pickFile(
        dialogTitle: 'Elegir archivo',
      );
      if (file == null) {
        return;
      }
      final String mime = mimeTypeForFile(file.name);
      final Uint8List bytes = await file.readAsBytes();
      await _sendAttachment(
        bytes: bytes,
        name: file.name,
        mimeType: mime,
        // Solo las imágenes llevan vista previa; el resto, tarjeta de archivo.
        thumbnail: mime.startsWith('image/')
            ? await buildThumbnail(bytes)
            : null,
      );
    } catch (_) {
      _showSnack('No se pudo seleccionar el archivo.');
    }
  }

  /// Toma una foto con la cámara.
  Future<void> _pickCamera() async {
    try {
      final XFile? photo = await ImagePicker().pickImage(
        source: ImageSource.camera,
      );
      if (photo == null) {
        return;
      }
      final Uint8List bytes = await photo.readAsBytes();
      await _sendAttachment(
        bytes: bytes,
        name: photo.name,
        mimeType: photo.mimeType ?? mimeTypeForFile(photo.name),
        thumbnail: await buildThumbnail(bytes),
      );
    } catch (_) {
      _showSnack('No se pudo tomar la foto.');
    }
  }

  /// Envía el adjunto elegido y avisa del resultado.
  Future<void> _sendAttachment({
    required Uint8List bytes,
    required String name,
    required String mimeType,
    MediaThumbnail? thumbnail,
  }) async {
    final bool sent = await widget.conversations.sendFile(
      _contact,
      bytes: bytes,
      name: name,
      mimeType: mimeType,
      thumbnail: thumbnail,
      replyToId: _takeReplyId(),
    );
    if (!mounted) {
      return;
    }
    if (!sent) {
      _showSnack(
        widget.conversations.warning ?? 'No se pudo enviar el archivo.',
      );
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToBottom());
  }

  /// Menú de acciones de un mensaje (mantener pulsado).
  Future<void> _onMessageLongPress(ChatMessage message) async {
    final bool isText =
        message.contentType == MessageContentType.text ||
        message.contentType == MessageContentType.contact;
    final MessageAction? action = await showMessageActionSheet(
      context,
      canCopy: isText && message.text.trim().isNotEmpty,
      canShare: true,
    );
    if (action == null || !mounted) {
      return;
    }
    switch (action) {
      case MessageAction.copy:
        await Clipboard.setData(ClipboardData(text: message.text));
        if (mounted) {
          _showSnack('Texto copiado');
        }
      case MessageAction.share:
        await _shareMessage(message);
      case MessageAction.forward:
        await _forwardMessage(message);
    }
  }

  /// Comparte el mensaje por la hoja del sistema (a WhatsApp, correo, etc.).
  Future<void> _shareMessage(ChatMessage message) async {
    try {
      switch (message.contentType) {
        case MessageContentType.text:
        case MessageContentType.contact:
          await shareMessageText(message.text);
        case MessageContentType.audio:
          final Uint8List? bytes = await widget.conversations.readPayload(
            message,
          );
          if (bytes == null) {
            if (mounted) {
              _showSnack('No se pudo preparar el audio.');
            }
            return;
          }
          await shareMessageFile(
            name: 'nota-de-voz.m4a',
            mimeType: kVoiceMimeType,
            bytes: bytes,
          );
        case MessageContentType.image:
        case MessageContentType.video:
        case MessageContentType.document:
          final Uint8List? bytes = await _attachmentBytes(message);
          if (bytes == null) {
            if (mounted) {
              _showSnack('No se pudo preparar el archivo.');
            }
            return;
          }
          await shareMessageFile(
            name: message.text.isEmpty ? 'archivo' : message.text,
            mimeType: mimeTypeForFile(message.text),
            bytes: bytes,
          );
        case MessageContentType.call:
        case MessageContentType.receipt:
        case MessageContentType.profilePhoto:
          // Un mensaje de control (llamada/acuse/foto de perfil) no es un
          // adjunto: no se comparte.
          return;
      }
    } catch (_) {
      if (mounted) {
        _showSnack('No se pudo compartir.');
      }
    }
  }

  /// Reenvía el mensaje a uno o varios contactos de Qbolá.
  Future<void> _forwardMessage(ChatMessage message) async {
    if (identityStateOf(_contact) == IdentityVerificationState.changed) {
      return;
    }
    final List<Contact> contacts =
        widget.onboarding?.contacts ?? const <Contact>[];
    if (contacts.isEmpty) {
      _showSnack('Necesitas otro contacto para reenviar.');
      return;
    }
    final List<Contact>? targets = await showForwardPicker(
      context,
      contacts: contacts,
    );
    if (targets == null || targets.isEmpty || !mounted) {
      return;
    }

    // Prepara una sola vez los bytes del adjunto/audio (evita re-descargar).
    Uint8List? payloadBytes;
    switch (message.contentType) {
      case MessageContentType.audio:
        payloadBytes = await widget.conversations.readPayload(message);
        if (payloadBytes == null) {
          if (mounted) {
            _showSnack('No se pudo preparar el audio.');
          }
          return;
        }
      case MessageContentType.image:
      case MessageContentType.video:
      case MessageContentType.document:
        payloadBytes = await _attachmentBytes(message);
        if (payloadBytes == null) {
          if (mounted) {
            _showSnack('No se pudo preparar el archivo.');
          }
          return;
        }
      case MessageContentType.text:
      case MessageContentType.contact:
      case MessageContentType.call:
      case MessageContentType.receipt:
      case MessageContentType.profilePhoto:
        break;
    }

    for (final Contact target in targets) {
      switch (message.contentType) {
        case MessageContentType.text:
        case MessageContentType.contact:
          await widget.conversations.sendText(target, message.text);
        case MessageContentType.audio:
          await widget.conversations.sendAudio(target, payloadBytes!);
        case MessageContentType.image:
        case MessageContentType.video:
        case MessageContentType.document:
          await widget.conversations.sendFile(
            target,
            bytes: payloadBytes!,
            name: message.text.isEmpty ? 'archivo' : message.text,
            mimeType: mimeTypeForFile(message.text),
          );
        case MessageContentType.call:
        case MessageContentType.receipt:
        case MessageContentType.profilePhoto:
          // Un mensaje de control (llamada/acuse/foto de perfil) no se reenvía.
          return;
      }
    }
    if (mounted) {
      _showSnack(
        targets.length == 1
            ? 'Reenviado a ${targets.first.alias.value}'
            : 'Reenviado a ${targets.length} contactos',
      );
    }
  }

  /// Bytes del adjunto: los de memoria si ya están, o descargándolos con aviso
  /// de progreso.
  Future<Uint8List?> _attachmentBytes(ChatMessage message) {
    final Uint8List? cached = widget.conversations.cachedAttachment(message);
    if (cached != null) {
      return Future<Uint8List?>.value(cached);
    }
    return prepareFileBytes(
      context,
      load: (FileDownloadProgress? onProgress) =>
          widget.conversations.loadAttachment(message, onProgress: onProgress),
    );
  }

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
    QbolaPageRoute<void>(
      builder: (_) => ChatMediaScreen(
        contact: _contact,
        conversations: widget.conversations,
      ),
    ),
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

  /// Abre la pantalla de llamada (voz 1:1, Fase 7.1).
  Future<void> _openCall() async {
    if (CallScope.controllerOf(context) == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Las llamadas no están disponibles.')),
      );
      return;
    }
    await Navigator.of(context).push<void>(
      CallPageRoute<void>(
        builder: (_) => CallScreen(contact: _contact, start: true),
      ),
    );
  }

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

  /// Subtítulo del encabezado: aviso de identidad **modificada** o presencia.
  ///
  /// Ya no se muestra «Verificado» ni «Verificación pendiente». Si el contacto
  /// no comparte su presencia (Ajuste «Estado en línea» → Nadie), no se dibuja
  /// nada.
  Widget _statusLine(
    ThemeData theme,
    QbolaColors qbola,
    Contact contact,
    bool identityChanged,
  ) {
    if (identityChanged) {
      return _statusDot(theme, qbola.identityChanged, 'Identidad modificada');
    }
    final PresenceController? presence = PresenceScope.controllerOf(context);
    if (presence == null) {
      return const SizedBox.shrink();
    }
    return ListenableBuilder(
      listenable: presence,
      builder: (BuildContext context, Widget? _) {
        if (presence.isOnline(contact)) {
          return _statusDot(theme, qbola.online, 'En línea');
        }
        final DateTime? seen = presence.lastSeen(contact)?.toLocal();
        if (seen == null) {
          return const SizedBox.shrink();
        }
        return _statusDot(
          theme,
          theme.colorScheme.outline,
          'Última vez ${_lastSeenLabel(seen)}',
        );
      },
    );
  }

  /// Punto de color + texto del estado.
  Widget _statusDot(ThemeData theme, Color color, String label) => Row(
    children: <Widget>[
      Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: QbolaSpacing.xs),
      Text(label, style: theme.textTheme.labelSmall),
    ],
  );

  /// Avatar del encabezado con un borde circular sutil que lo separa del fondo.
  Widget _borderedAvatar(Widget avatar, ThemeData theme) => Container(
    padding: const EdgeInsets.all(1.5),
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      border: Border.all(color: theme.colorScheme.outlineVariant),
    ),
    child: avatar,
  );

  /// Barra superior **flotante**: cápsula redondeada separada de los bordes,
  /// con superficie translúcida y sombra suave. Sustituye al antiguo `AppBar`
  /// manteniendo las mismas acciones y callbacks.
  Widget _floatingNavBar(
    ThemeData theme,
    QbolaColors qbola,
    Contact contact,
    bool identityChanged,
  ) {
    final EdgeInsets safe = MediaQuery.paddingOf(context);
    return QbolaFloatingBar(
      // Margen exterior: respeta la barra de estado arriba y deja ver el fondo
      // del chat a izquierda/derecha y por debajo.
      margin: EdgeInsets.fromLTRB(
        QbolaSpacing.md + safe.left,
        safe.top + QbolaSpacing.sm,
        QbolaSpacing.md + safe.right,
        QbolaSpacing.sm,
      ),
      padding: const EdgeInsets.symmetric(horizontal: QbolaSpacing.xs),
      child: Row(
        children: <Widget>[
          IconButton(
            onPressed: _searching
                ? _closeSearch
                : () => Navigator.of(context).maybePop(),
            tooltip: _searching ? 'Cerrar búsqueda' : 'Volver',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.arrow_back),
          ),
          Expanded(
            child: _searching
                ? _searchField(theme)
                : InkWell(
                    borderRadius: BorderRadius.circular(QbolaRadius.md),
                    onTap: _openContact,
                    child: Row(
                      children: <Widget>[
                        if (widget.onboarding == null)
                          _borderedAvatar(
                            QbolaAvatar(
                              label: contact.alias.value,
                              size: QbolaSizes.avatarSm,
                            ),
                            theme,
                          )
                        else
                          // FASE B: con la foto de perfil recibida, si la hay.
                          ListenableBuilder(
                            listenable: widget.onboarding!.profilePhoto,
                            builder: (BuildContext context, Widget? _) {
                              final Uint8List? bytes = widget
                                  .onboarding!
                                  .profilePhoto
                                  .contactPhoto(contact.id.value);
                              return _borderedAvatar(
                                QbolaAvatar(
                                  label: contact.alias.value,
                                  size: QbolaSizes.avatarSm,
                                  image: bytes == null
                                      ? null
                                      : MemoryImage(bytes),
                                ),
                                theme,
                              );
                            },
                          ),
                        const SizedBox(width: QbolaSpacing.sm),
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
                              _statusLine(
                                theme,
                                qbola,
                                contact,
                                identityChanged,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
          ),
          if (!_searching) ...<Widget>[
            IconButton(
              onPressed: _openCall,
              tooltip: 'Llamar',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.call_outlined),
            ),
            IconButton(
              onPressed: _openChatMenu,
              tooltip: 'Más opciones',
              visualDensity: VisualDensity.compact,
              icon: const Icon(Icons.more_vert),
            ),
          ],
        ],
      ),
    );
  }

  /// `true` si [message] es una foto o un vídeo: los únicos medios que se
  /// agrupan en un álbum (los documentos van sueltos).
  bool _isMediaMessage(ChatMessage message) =>
      message.contentType == MessageContentType.image ||
      message.contentType == MessageContentType.video;

  /// Ventana máxima entre dos medios consecutivos para considerarlos parte del
  /// mismo envío. Un lote se sube en segundos; pasado este margen se separa.
  static const Duration _albumWindow = Duration(seconds: 90);

  /// `true` si [next] continúa el álbum que empieza en [prev].
  bool _sameAlbum(ChatMessage prev, ChatMessage next) =>
      _isMediaMessage(prev) &&
      _isMediaMessage(next) &&
      prev.isOutgoing == next.isOutgoing &&
      next.sentAt.difference(prev.sentAt).abs() <= _albumWindow;

  /// Grupo de medios que **empieza** en `timeline[index]`, o `null` si ese
  /// mensaje no inicia una agrupación (es un medio suelto).
  List<ChatMessage>? _albumFrom(List<Object> timeline, int index) {
    final Object item = timeline[index];
    if (item is! ChatMessage || !_isMediaMessage(item)) {
      return null;
    }
    final List<ChatMessage> group = <ChatMessage>[item];
    int cursor = index + 1;
    while (cursor < timeline.length) {
      final Object next = timeline[cursor];
      if (next is ChatMessage && _sameAlbum(group.last, next)) {
        group.add(next);
        cursor++;
      } else {
        break;
      }
    }
    return group.length >= 2 ? group : null;
  }

  /// `true` si `timeline[index]` es la **continuación** de un álbum ya dibujado
  /// por su primer elemento: se omite para no repetir la cuadrícula.
  bool _isAlbumContinuation(List<Object> timeline, int index) {
    if (index == 0) {
      return false;
    }
    final Object prev = timeline[index - 1];
    final Object item = timeline[index];
    return prev is ChatMessage && item is ChatMessage && _sameAlbum(prev, item);
  }

  /// Convierte un mensaje de medio en el elemento que pinta el álbum.
  AlbumMedia _albumMedia(ChatMessage message) => AlbumMedia(
    name: message.text.isEmpty ? 'Archivo' : message.text,
    mimeType: mimeTypeForFile(message.text),
    sizeBytes: message.fileSizeBytes ?? 0,
    isVideo: message.contentType == MessageContentType.video,
    loadBytes: (FileDownloadProgress? onProgress) =>
        widget.conversations.loadAttachment(message, onProgress: onProgress),
    thumbnailLoader: () => widget.conversations.thumbnailOf(message),
  );

  Widget _buildChat(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final QbolaColors qbola = QbolaColors.of(context);
    final Contact contact = _contact;
    // «Verificado»/«Verificación pendiente» ya no se rotulan: solo se avisa si
    // las claves del contacto CAMBIARON (aviso de seguridad).
    final bool identityChanged =
        identityStateOf(contact) == IdentityVerificationState.changed;

    return Scaffold(
      // El fondo de la conversación cubre **toda** la pantalla: el navbar y el
      // compositor flotan sobre él con márgenes, esquinas redondeadas y sombra.
      body: DecoratedBox(
        decoration:
            chatBackgroundDecoration(SettingsScope.of(context)) ??
            const BoxDecoration(),
        child: Column(
          children: <Widget>[
            AnnotatedRegion<SystemUiOverlayStyle>(
              // Sin AppBar, el estilo de la barra de estado se aporta aquí:
              // iconos oscuros en tema claro y claros en oscuro.
              value: theme.brightness == Brightness.dark
                  ? SystemUiOverlayStyle.light
                  : SystemUiOverlayStyle.dark,
              child: _floatingNavBar(theme, qbola, contact, identityChanged),
            ),
            Expanded(
              child: ListenableBuilder(
                listenable: Listenable.merge(<Listenable?>[
                  widget.conversations,
                  widget.onboarding?.callLog,
                ]),
                builder: (BuildContext context, Widget? _) {
                  final ContactConversation conversation = widget.conversations
                      .conversationWith(contact);
                  // Si llegan mensajes con el chat abierto, se dan por leídos.
                  if (conversation.unread > 0) {
                    WidgetsBinding.instance.addPostFrameCallback(
                      (_) => widget.conversations.markRead(contact),
                    );
                  }
                  final List<ChatMessage> all = conversation.messages;
                  final String query = _search.text.trim().toLowerCase();
                  final bool filtering = _searching && query.isNotEmpty;
                  final List<ChatMessage> messages = filtering
                      ? all
                            .where(
                              (ChatMessage message) =>
                                  message.text.toLowerCase().contains(query),
                            )
                            .toList()
                      : all;
                  // Bitácora de llamadas del contacto. Solo se intercala al
                  // mostrar la conversación completa, no en una búsqueda.
                  final List<CallLogEntry> calls = filtering
                      ? const <CallLogEntry>[]
                      : (widget.onboarding?.callLog.forContact(
                              contact.id.value,
                            ) ??
                            const <CallLogEntry>[]);
                  // Línea de tiempo: mensajes y llamadas ordenados por fecha.
                  final List<Object> timeline = <Object>[...messages, ...calls]
                    ..sort(
                      (Object a, Object b) =>
                          _timelineAt(a).compareTo(_timelineAt(b)),
                    );
                  if (timeline.isEmpty) {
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
                  // La lista se guarda en una variable para poder superponerle
                  // la flecha «ir al más reciente» sin reindentar el resto.
                  final Widget list = ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.symmetric(
                      horizontal: QbolaChat.listPaddingH,
                      vertical: QbolaChat.listPaddingV,
                    ),
                    itemCount: timeline.length,
                    itemBuilder: (BuildContext context, int index) {
                      // Continuación de un álbum ya dibujado: se omite para no
                      // repetir la misma cuadrícula.
                      if (_isAlbumContinuation(timeline, index)) {
                        return const SizedBox.shrink();
                      }
                      final Object item = timeline[index];
                      if (item is CallLogEntry) {
                        return _CallLogLine(entry: item);
                      }
                      final ChatMessage message = item as ChatMessage;
                      // Espaciado inteligente: los mensajes consecutivos del
                      // mismo remitente se acercan; los de remitentes distintos
                      // mantienen aire para distinguirse.
                      final Object? next = index + 1 < timeline.length
                          ? timeline[index + 1]
                          : null;
                      final bool sameSenderAsNext =
                          next is ChatMessage &&
                          next.isOutgoing == message.isOutgoing;
                      final ChatBubbleDirection direction = message.isOutgoing
                          ? ChatBubbleDirection.outgoing
                          : ChatBubbleDirection.incoming;
                      final Widget? receipt = message.isOutgoing
                          ? _receiptIcon(message.state, qbola)
                          : null;
                      // Cita (responder): resuelve el mensaje referenciado.
                      final Widget? quote = _quoteFor(message, messages);
                      // Avance de subida (0..1) si es un archivo propio que
                      // todavía se está enviando; `null` en cualquier otro caso.
                      final double? uploadProgress = message.isOutgoing
                          ? widget.conversations.uploadProgressFor(message.id)
                          : null;
                      // Fotos/vídeos consecutivos del mismo remitente se
                      // agrupan en un álbum (estilo Telegram/WhatsApp): una sola
                      // cuadrícula en lugar de varias burbujas sueltas.
                      final List<ChatMessage>? album = _albumFrom(
                        timeline,
                        index,
                      );
                      // El audio se reproduce desde su blob local (P2.4); los
                      // adjuntos se descargan del relay de objetos; el resto
                      // son burbujas de texto.
                      final Widget bubble = album != null
                          ? MediaAlbumBubble(
                              direction: direction,
                              items: album
                                  .map(_albumMedia)
                                  .toList(growable: false),
                              timestamp: _clockTime(album.last.sentAt),
                              receipt: message.isOutgoing
                                  ? _receiptIcon(album.last.state, qbola)
                                  : null,
                              quote: quote,
                            )
                          : switch (message.contentType) {
                              MessageContentType.audio => AudioMessageBubble(
                                direction: direction,
                                loadBytes: () =>
                                    widget.conversations.readPayload(message),
                                timestamp: _clockTime(message.sentAt),
                                receipt: receipt,
                              ),
                              MessageContentType.image ||
                              MessageContentType.video ||
                              MessageContentType.document => FileMessageBubble(
                                direction: direction,
                                contentType: message.contentType,
                                name: message.text.isEmpty
                                    ? 'Archivo'
                                    : message.text,
                                mimeType: mimeTypeForFile(message.text),
                                sizeBytes: message.fileSizeBytes ?? 0,
                                autoDownload: widget.conversations
                                    .shouldAutoDownloadAttachment(message),
                                uploading: uploadProgress != null,
                                uploadProgress: uploadProgress,
                                // Forma real del medio (si ya se conoce): reserva el
                                // hueco y evita saltos al hacer scroll.
                                aspect: widget.conversations.aspectOf(message),
                                thumbnailLoader:
                                    message.contentType ==
                                        MessageContentType.document
                                    ? null
                                    : () => widget.conversations.thumbnailOf(
                                        message,
                                      ),
                                loadBytes: (FileDownloadProgress? onProgress) =>
                                    widget.conversations.loadAttachment(
                                      message,
                                      onProgress: onProgress,
                                    ),
                                timestamp: _clockTime(message.sentAt),
                                receipt: receipt,
                                quote: quote,
                              ),
                              MessageContentType.text => ChatBubble(
                                message: message.text,
                                direction: direction,
                                timestamp: _clockTime(message.sentAt),
                                receipt: receipt,
                                quote: quote,
                              ),
                              MessageContentType.contact =>
                                ContactMessageBubble(
                                  direction: direction,
                                  text: message.text,
                                  timestamp: _clockTime(message.sentAt),
                                  receipt: receipt,
                                  quote: quote,
                                  alreadyAdded: _isContactAdded(message.text),
                                  onAdd: () => unawaited(
                                    _addSharedContact(message.text),
                                  ),
                                  onMessage: () => unawaited(
                                    _openSharedContactChat(message.text),
                                  ),
                                ),
                              // Los mensajes de control (despertar de llamada y acuse
                              // de entrega/lectura) y la foto de perfil no se dibujan.
                              MessageContentType.call ||
                              MessageContentType.receipt ||
                              MessageContentType.profilePhoto =>
                                const SizedBox.shrink(),
                            };
                      // Las acciones (citar, mantener pulsado) recaen en el
                      // primer elemento del álbum; en un mensaje normal, en él
                      // mismo.
                      final ChatMessage actionTarget = album?.first ?? message;
                      return _AppearingBubble(
                        animate: !_searching && index >= _initialMessageCount,
                        child: Padding(
                          padding: EdgeInsets.only(
                            bottom: sameSenderAsNext
                                ? QbolaChat.spacingSameSender
                                : QbolaChat.spacingOtherSender,
                          ),
                          // Deslizar hacia la derecha cita el mensaje (responder).
                          child: Dismissible(
                            key: ValueKey<String>(
                              actionTarget.id.isEmpty
                                  ? 'msg-$index'
                                  : actionTarget.id,
                            ),
                            direction: DismissDirection.startToEnd,
                            dismissThresholds: const <DismissDirection, double>{
                              DismissDirection.startToEnd: 0.2,
                            },
                            background: const _ReplySwipeBackground(),
                            confirmDismiss: (DismissDirection _) async {
                              _startReply(actionTarget);
                              return false;
                            },
                            // Mantener pulsado abre las acciones del mensaje
                            // (copiar, compartir, reenviar).
                            child: GestureDetector(
                              onLongPress: () =>
                                  unawaited(_onMessageLongPress(actionTarget)),
                              child: bubble,
                            ),
                          ),
                        ),
                      );
                    },
                  );
                  return Stack(
                    children: <Widget>[
                      Positioned.fill(child: list),
                      // Flecha «ir al mensaje más reciente»: solo aparece cuando
                      // el usuario ha subido en la conversación.
                      Positioned(
                        right: QbolaChat.listPaddingH,
                        bottom: 12,
                        child: _JumpToLatestButton(
                          visible: _showJumpToLatest,
                          onTap: _scrollToBottom,
                        ),
                      ),
                    ],
                  );
                },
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
            else
              ChatComposer(
                controller: _input,
                onSend: _send,
                onAttach: _openAttachments,
                onRecordStart: _recordBusy || _recording
                    ? null
                    : _startRecording,
                recording: _recording,
                recordLocked: _recordLocked,
                recordCancelling: _recordCancelling,
                recordElapsed: _recordElapsed,
                recordDrag: _recordDrag,
                onRecordDrag: _updateRecordDrag,
                onRecordRelease: _releaseRecordGesture,
                onRecordAbort: _abortRecordGesture,
                onRecordCancel: () => unawaited(_finishRecording(send: false)),
                onRecordSend: () => unawaited(_finishRecording(send: true)),
                replyAuthor: _replyTarget == null
                    ? null
                    : (_replyTarget!.isOutgoing ? 'Tú' : _contact.alias.value),
                replySnippet: _replyTarget == null
                    ? null
                    : _quoteSnippet(_replyTarget),
                onCancelReply: _cancelReply,
              ),
          ],
        ),
      ),
    );
  }
}

/// Flecha flotante «ir al mensaje más reciente» del chat.
///
/// Aparece cuando el usuario ha subido en la conversación y, con un toque, baja
/// al final. La visibilidad la decide `_ChatScreenState._onScrollChanged`.
class _JumpToLatestButton extends StatelessWidget {
  const _JumpToLatestButton({required this.visible, required this.onTap});

  final ValueNotifier<bool> visible;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return ValueListenableBuilder<bool>(
      valueListenable: visible,
      builder: (BuildContext context, bool show, Widget? _) {
        return IgnorePointer(
          ignoring: !show,
          child: AnimatedSlide(
            duration: QbolaDurations.fast,
            curve: QbolaCurves.standard,
            offset: show ? Offset.zero : const Offset(0, 0.5),
            child: AnimatedOpacity(
              duration: QbolaDurations.fast,
              opacity: show ? 1 : 0,
              child: Material(
                color: scheme.surfaceContainerHighest,
                elevation: 3,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onTap,
                  customBorder: const CircleBorder(),
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Icon(
                      Icons.keyboard_arrow_down_rounded,
                      size: 24,
                      color: scheme.onSurface,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
      },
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

/// Barra de composición: emojis · texto · adjuntar · enviar/grabar.
///
/// Compacta y en forma de cápsula; el panel de emojis sustituye al teclado.
///
/// Pública para poder probar su disposición (el desborde de la cápsula de
/// grabación) sin montar toda la pantalla, igual que `CallSlideControl`.
class ChatComposer extends StatefulWidget {
  const ChatComposer({
    super.key,
    required this.controller,
    required this.onSend,
    required this.onAttach,
    this.onRecordStart,
    this.recording = false,
    this.recordLocked = false,
    this.recordCancelling = false,
    this.recordElapsed = Duration.zero,
    this.recordDrag = Offset.zero,
    this.onRecordDrag,
    this.onRecordRelease,
    this.onRecordAbort,
    this.onRecordCancel,
    this.onRecordSend,
    this.replyAuthor,
    this.replySnippet,
    this.onCancelReply,
  });

  final TextEditingController controller;
  final VoidCallback onSend;
  final VoidCallback onAttach;

  /// Empieza a grabar al **pulsar** el micrófono (el gesto decide el resto).
  /// `null` desactiva el micrófono.
  final VoidCallback? onRecordStart;

  /// `true` mientras se graba: la cápsula muestra el tiempo y las pistas del
  /// gesto en lugar del campo de escritura.
  final bool recording;

  /// La grabación quedó **bloqueada** (se deslizó hacia arriba): continúa sin
  /// mantener pulsado y se cierra con los botones.
  final bool recordLocked;

  /// El dedo se deslizó a la izquierda: al soltar se descarta.
  final bool recordCancelling;

  /// Tiempo transcurrido de la grabación en curso.
  final Duration recordElapsed;

  /// Desplazamiento del dedo desde el inicio de la grabación.
  final Offset recordDrag;

  /// Actualiza el desplazamiento del gesto de grabación.
  final ValueChanged<Offset>? onRecordDrag;

  /// El dedo se levantó (enviar o descartar, según el gesto).
  final VoidCallback? onRecordRelease;

  /// El gesto se interrumpió (descartar).
  final VoidCallback? onRecordAbort;

  /// Descarta la grabación (estado bloqueado).
  final VoidCallback? onRecordCancel;

  /// Envía la grabación (estado bloqueado).
  final VoidCallback? onRecordSend;

  /// Autor del mensaje citado, o `null` si no se está respondiendo.
  final String? replyAuthor;

  /// Fragmento del mensaje citado.
  final String? replySnippet;

  /// Cancela la cita en curso.
  final VoidCallback? onCancelReply;

  @override
  State<ChatComposer> createState() => _ChatComposerState();
}

class _ChatComposerState extends State<ChatComposer> {
  /// Foco del campo de escritura (cierra el panel de emojis al recuperarlo).
  final FocusNode _focus = FocusNode();

  /// `true` mientras el panel de emojis ocupa el lugar del teclado.
  bool _emojiOpen = false;

  /// Punto donde se pulsó el micrófono: origen para medir el gesto de
  /// grabación (cancelar deslizando a la izquierda, bloquear hacia arriba).
  Offset? _recordPointerStart;

  @override
  void initState() {
    super.initState();
    _focus.addListener(_onFocusChange);
  }

  @override
  void dispose() {
    _focus.removeListener(_onFocusChange);
    _focus.dispose();
    super.dispose();
  }

  void _onFocusChange() {
    // Al recuperar el foco el campo, el panel de emojis se cierra.
    if (_focus.hasFocus && _emojiOpen) {
      setState(() => _emojiOpen = false);
    }
  }

  /// Abre/cierra el panel de emojis (oculta el teclado al abrirlo).
  void _toggleEmoji() {
    setState(() => _emojiOpen = !_emojiOpen);
    if (_emojiOpen) {
      _focus.unfocus();
    }
  }

  /// Inserta [emoji] en la posición del cursor del campo de escritura.
  void _insertEmoji(String emoji) {
    final TextEditingController c = widget.controller;
    final TextEditingValue value = c.value;
    final TextSelection selection = value.selection;
    final bool valid = selection.isValid;
    final int start = valid ? selection.start : value.text.length;
    final int end = valid ? selection.end : value.text.length;
    final String text = value.text.replaceRange(start, end, emoji);
    c.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: start + emoji.length),
    );
  }

  /// Formatea la duración de la grabación como `m:ss`.
  String _recordTime(Duration elapsed) {
    final int seconds = elapsed.inSeconds;
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  /// Contenido de la cápsula **mientras se graba**: punto rojo, tiempo y las
  /// pistas del gesto (deslizar para cancelar / hacia arriba para bloquear).
  /// Bloqueada, muestra el botón de descartar y deja el envío al botón derecho.
  Widget _recordingCapsule(ColorScheme scheme) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    final double shift = widget.recordDrag.dx.clamp(-140.0, 0.0);
    final bool willCancel = widget.recordCancelling;

    return Row(
      children: <Widget>[
        if (widget.recordLocked)
          IconButton(
            onPressed: widget.onRecordCancel,
            tooltip: 'Descartar el audio',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.delete_outline),
          )
        else
          const SizedBox(width: QbolaSpacing.sm),
        Container(
          width: 10,
          height: 10,
          decoration: const BoxDecoration(
            color: Color(0xFFE53935),
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: QbolaSpacing.sm),
        Text(_recordTime(widget.recordElapsed), style: textTheme.titleSmall),
        const SizedBox(width: QbolaSpacing.xs),
        Expanded(
          child: widget.recordLocked
              ? const SizedBox.shrink()
              : Align(
                  alignment: Alignment.centerLeft,
                  child: Transform.translate(
                    offset: Offset(shift, 0),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          willCancel
                              ? Icons.delete_outline
                              : Icons.chevron_left,
                          size: 16,
                          color: willCancel
                              ? scheme.error
                              : scheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 2),
                        Flexible(
                          child: Text(
                            willCancel
                                ? 'Suelta para cancelar'
                                : 'Desliza para cancelar',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: textTheme.labelMedium?.copyWith(
                              color: willCancel
                                  ? scheme.error
                                  : scheme.onSurfaceVariant,
                              fontWeight: willCancel ? FontWeight.w700 : null,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
        ),
        if (!widget.recordLocked)
          const Padding(
            padding: EdgeInsets.only(right: QbolaSpacing.sm),
            child: Icon(Icons.lock_outline, size: 16),
          ),
      ],
    );
  }

  /// Botón de acción del compositor con el **gesto de grabación**:
  /// pulsar para grabar, soltar para enviar, deslizar a la izquierda para
  /// cancelar y hacia arriba para bloquear.
  ///
  /// El `Listener` envuelve **siempre** al botón (también en modo "Enviar")
  /// porque el puntero se enruta al pulsar: si el widget cambiara de forma a
  /// mitad del gesto, dejaría de recibir los movimientos.
  Widget _actionButton({required ColorScheme scheme, required bool hasText}) {
    return Listener(
      onPointerDown: (PointerDownEvent event) {
        if (widget.recording || hasText || widget.onRecordStart == null) {
          return;
        }
        _recordPointerStart = event.position;
        widget.onRecordStart!();
      },
      onPointerMove: (PointerMoveEvent event) {
        final Offset? start = _recordPointerStart;
        if (!widget.recording || start == null) {
          return;
        }
        widget.onRecordDrag?.call(event.position - start);
      },
      onPointerUp: (PointerUpEvent _) {
        _recordPointerStart = null;
        if (widget.recording) {
          widget.onRecordRelease?.call();
        }
      },
      onPointerCancel: (PointerCancelEvent _) {
        _recordPointerStart = null;
        if (widget.recording) {
          widget.onRecordAbort?.call();
        }
      },
      child: widget.recording && !widget.recordLocked
          ? _RoundAction(
              icon: Icons.mic,
              tooltip: 'Grabando: desliza para cancelar o bloquear',
              // Sin acción: el gesto manda; se mantiene pulsable para no
              // mostrarlo deshabilitado mientras graba.
              onPressed: () {},
              background: const Color(0xFFE53935),
              foreground: Colors.white,
            )
          : _RoundAction(
              icon: widget.recording || hasText ? Icons.send : Icons.mic,
              tooltip: widget.recording
                  ? 'Enviar el audio'
                  : (hasText ? 'Enviar' : 'Grabar audio'),
              onPressed: widget.recording
                  ? widget.onRecordSend
                  : (hasText ? widget.onSend : widget.onRecordStart),
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool sendOnEnter = SettingsScope.of(context).sendOnEnter;
    final EdgeInsets safe = MediaQuery.paddingOf(context);

    // Flotante: la cápsula se separa de los bordes y deja ver el fondo del chat
    // alrededor. Con el teclado abierto `safe.bottom` es 0, así que el margen
    // inferior no se duplica.
    return Padding(
      padding: EdgeInsets.fromLTRB(
        QbolaSpacing.md + safe.left,
        QbolaSpacing.xs,
        QbolaSpacing.md + safe.right,
        safe.bottom + QbolaSpacing.sm,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (widget.replyAuthor != null) _buildReplyBar(context, scheme),
          if (_emojiOpen) _buildEmojiPanel(scheme),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Expanded(
                // Cápsula: emoji · texto · adjuntar.
                child: QbolaFloatingBar(
                  color: scheme.surfaceContainerHigh,
                  radius: QbolaRadius.pill,
                  border: false,
                  padding: const EdgeInsets.symmetric(
                    horizontal: QbolaSpacing.hair,
                  ),
                  // El input se queda **montado y con su tamaño** mientras se
                  // graba: la grabación entra deslizándose por encima en vez de
                  // reemplazarlo, así el ancho de la cápsula no cambia.
                  child: Stack(
                    children: <Widget>[
                      IgnorePointer(
                        ignoring: widget.recording,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: <Widget>[
                            _CapsuleIcon(
                              icon: Icons.emoji_emotions_outlined,
                              tooltip: 'Emojis',
                              onPressed: _toggleEmoji,
                              color: _emojiOpen ? scheme.primary : null,
                            ),
                            Expanded(
                              child: TextField(
                                controller: widget.controller,
                                focusNode: _focus,
                                minLines: 1,
                                maxLines: 4,
                                textInputAction: sendOnEnter
                                    ? TextInputAction.send
                                    : TextInputAction.newline,
                                textCapitalization:
                                    TextCapitalization.sentences,
                                onSubmitted: sendOnEnter
                                    ? (_) => widget.onSend()
                                    : null,
                                style: Theme.of(
                                  context,
                                ).textTheme.bodyMedium?.copyWith(height: 1.3),
                                decoration: const InputDecoration(
                                  hintText: 'Escribe un mensaje…',
                                  isDense: true,
                                  filled: false,
                                  border: InputBorder.none,
                                  enabledBorder: InputBorder.none,
                                  focusedBorder: InputBorder.none,
                                  contentPadding: EdgeInsets.symmetric(
                                    vertical: QbolaSpacing.sm,
                                  ),
                                ),
                              ),
                            ),
                            _CapsuleIcon(
                              icon: Icons.attach_file,
                              tooltip: 'Adjuntar',
                              onPressed: widget.onAttach,
                            ),
                          ],
                        ),
                      ),
                      // La grabación entra desde el botón (derecha) y cubre el
                      // input mientras dura.
                      //
                      // El `ClipRRect` es imprescindible: el `Stack` **no**
                      // recorta (no hay desborde de layout), así que la cápsula
                      // oculta —desplazada a la derecha— se dibujaba fuera del
                      // input, asomando alrededor del botón de grabar.
                      Positioned.fill(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(QbolaRadius.pill),
                          child: AnimatedSlide(
                            offset: widget.recording
                                ? Offset.zero
                                : const Offset(1, 0),
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.easeOutCubic,
                            child: IgnorePointer(
                              ignoring: !widget.recording,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: scheme.surfaceContainerHigh,
                                  borderRadius: BorderRadius.circular(
                                    QbolaRadius.pill,
                                  ),
                                ),
                                child: _recordingCapsule(scheme),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: QbolaSpacing.sm),
              // Con texto: enviar. Vacío: grabar un mensaje de voz (P2.4). El
              // **gesto** del micrófono decide luego si se envía, se cancela o
              // se bloquea.
              ValueListenableBuilder<TextEditingValue>(
                valueListenable: widget.controller,
                builder: (BuildContext context, TextEditingValue value, _) =>
                    _actionButton(
                      scheme: scheme,
                      hasText: value.text.trim().isNotEmpty,
                    ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Panel de emojis que ocupa el lugar del teclado (compacto, sin dependencias).
  Widget _buildEmojiPanel(ColorScheme scheme) {
    return Container(
      height: QbolaChat.emojiPanelHeight,
      margin: const EdgeInsets.only(
        top: QbolaSpacing.sm,
        bottom: QbolaSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(QbolaRadius.lg),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: GridView.builder(
        padding: const EdgeInsets.all(QbolaSpacing.sm),
        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
          crossAxisCount: 8,
        ),
        itemCount: _kEmojis.length,
        itemBuilder: (BuildContext context, int index) {
          final String emoji = _kEmojis[index];
          return InkWell(
            borderRadius: BorderRadius.circular(QbolaRadius.sm),
            onTap: () => _insertEmoji(emoji),
            child: Center(
              child: Text(emoji, style: const TextStyle(fontSize: 24)),
            ),
          );
        },
      ),
    );
  }

  /// Barra de cita mostrada sobre el compositor mientras se responde.
  Widget _buildReplyBar(BuildContext context, ColorScheme scheme) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: QbolaSpacing.hair),
      padding: const EdgeInsets.symmetric(
        horizontal: QbolaSpacing.md,
        vertical: QbolaSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(QbolaRadius.sm),
        border: Border(left: BorderSide(color: scheme.primary, width: 3)),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  widget.replyAuthor ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: scheme.primary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                Text(
                  widget.replySnippet ?? '',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: widget.onCancelReply,
            tooltip: 'Cancelar respuesta',
            icon: const Icon(Icons.close, size: 18),
          ),
        ],
      ),
    );
  }
}

/// Icono compacto dentro de la cápsula del compositor (emoji, adjuntar).
class _CapsuleIcon extends StatelessWidget {
  const _CapsuleIcon({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.color,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: onPressed,
      tooltip: tooltip,
      iconSize: 20,
      padding: EdgeInsets.zero,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints(minWidth: 36, minHeight: 36),
      color: color ?? Theme.of(context).colorScheme.onSurfaceVariant,
      icon: Icon(icon),
    );
  }
}

/// Botón circular de acción del compositor (enviar/grabar), en morado de marca.
class _RoundAction extends StatelessWidget {
  const _RoundAction({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.background,
    this.foreground,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  /// Color del botón; por defecto el primario del tema (se usa el rojo de
  /// grabación cuando el micrófono está activo).
  final Color? background;
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return SizedBox(
      width: QbolaChat.composerActionSize,
      height: QbolaChat.composerActionSize,
      child: IconButton.filled(
        onPressed: onPressed,
        tooltip: tooltip,
        padding: EdgeInsets.zero,
        style: IconButton.styleFrom(
          backgroundColor: background ?? scheme.primary,
          foregroundColor: foreground ?? scheme.onPrimary,
          shape: const CircleBorder(),
          minimumSize: const Size.square(QbolaChat.composerActionSize),
          tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          elevation: 2,
          shadowColor: scheme.shadow.withValues(alpha: 0.3),
        ),
        icon: Icon(icon),
      ),
    );
  }
}

/// Emojis ofrecidos por el panel del compositor (curado, sin dependencias).
const List<String> _kEmojis = <String>[
  '😀',
  '😃',
  '😄',
  '😁',
  '😆',
  '😅',
  '😂',
  '🤣',
  '😊',
  '😇',
  '🙂',
  '🙃',
  '😉',
  '😌',
  '😍',
  '🥰',
  '😘',
  '😗',
  '😜',
  '🤪',
  '🤗',
  '🤔',
  '🤨',
  '😐',
  '😴',
  '😪',
  '😢',
  '😭',
  '😤',
  '😠',
  '😱',
  '🥳',
  '👍',
  '👎',
  '👏',
  '🙌',
  '🙏',
  '💪',
  '👋',
  '🤝',
  '❤️',
  '🧡',
  '💛',
  '💚',
  '💙',
  '💜',
  '🔥',
  '✨',
  '🎉',
  '🎂',
  '☕',
  '🍕',
  '⚽',
  '🎵',
  '📷',
  '🎙️',
];

/// Acciones del menú ⋮ dentro de la conversación.
enum _ChatMenuAction { styles, media, mute, contact, more }

/// Acciones del submenú "Más".
enum _MoreMenuAction { report, block, clear, shortcut, delete, search }

/// Hora corta en formato `HH:mm`.
String _clockTime(DateTime instant) =>
    '${instant.hour.toString().padLeft(2, '0')}:'
    '${instant.minute.toString().padLeft(2, '0')}';

/// «Última vez» en lenguaje natural («hace 5 min», «ayer», «el 12/09»).
String _lastSeenLabel(DateTime seen) {
  final Duration diff = DateTime.now().difference(seen);
  if (diff.inMinutes < 1) {
    return 'hace un momento';
  }
  if (diff.inMinutes < 60) {
    return 'hace ${diff.inMinutes} min';
  }
  if (diff.inHours < 24) {
    return 'hace ${diff.inHours} h';
  }
  if (diff.inDays == 1) {
    return 'ayer';
  }
  if (diff.inDays < 7) {
    return 'hace ${diff.inDays} días';
  }
  final String day = seen.day.toString().padLeft(2, '0');
  final String month = seen.month.toString().padLeft(2, '0');
  return 'el $day/$month';
}

/// Instante de un elemento de la línea de tiempo (mensaje o llamada).
DateTime _timelineAt(Object item) =>
    item is CallLogEntry ? item.at : (item as ChatMessage).sentAt;

/// Línea de sistema en la conversación para una llamada terminada.
class _CallLogLine extends StatelessWidget {
  const _CallLogLine({required this.entry});

  final CallLogEntry entry;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final bool missed = entry.outcome.isMissed;
    final Color color = missed ? scheme.error : scheme.onSurfaceVariant;
    final IconData icon = switch (entry.outcome) {
      CallOutcome.missed || CallOutcome.noAnswer => Icons.call_missed,
      CallOutcome.rejected => Icons.call_end,
      CallOutcome.busy => Icons.phone_disabled_outlined,
      CallOutcome.canceled || CallOutcome.failed => Icons.call_missed_outgoing,
      CallOutcome.completed =>
        entry.isOutgoing ? Icons.call_made : Icons.call_received,
    };

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: QbolaSpacing.sm),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: QbolaSpacing.md,
            vertical: QbolaSpacing.xs,
          ),
          decoration: BoxDecoration(
            color: scheme.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(QbolaRadius.pill),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Icon(icon, size: 16, color: color),
              const SizedBox(width: QbolaSpacing.xs),
              Text(
                '${entry.description} · ${_clockTime(entry.at.toLocal())}',
                style: textTheme.labelMedium?.copyWith(color: color),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Indicador de estado de un mensaje saliente.
///
/// `waitingAck` = el relay **aceptó** el sobre (acuse de transporte, T11): un
/// solo tick. El **doble tick** refleja los recibos E2E (T8): gris al
/// **entregar** y en el **morado de marca** al **leer**. Sin transporte, el
/// estado es `queued` (reloj).
Icon _receiptIcon(MessageState state, QbolaColors qbola) {
  final Color muted = qbola.onBubbleOutgoing.withValues(alpha: 0.75);
  return switch (state) {
    MessageState.failed => Icon(Icons.error_outline, size: 12, color: muted),
    // Leído: doble tick en **rojo intenso** (el destinatario lo leyó).
    MessageState.read => const Icon(
      Icons.done_all,
      size: 12,
      color: QbolaPalette.receiptRead,
    ),
    // Entregado: doble tick **rosado intenso** (llegó, aún sin leer).
    MessageState.delivered => const Icon(
      Icons.done_all,
      size: 12,
      color: QbolaPalette.receiptDelivered,
    ),
    MessageState.waitingAck => Icon(Icons.check, size: 12, color: muted),
    _ => Icon(Icons.schedule, size: 12, color: muted),
  };
}

/// Fondo mostrado al deslizar una burbuja hacia la derecha: icono de responder.
class _ReplySwipeBackground extends StatelessWidget {
  const _ReplySwipeBackground();

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(left: QbolaSpacing.lg),
        child: Icon(Icons.reply_rounded, color: scheme.primary),
      ),
    );
  }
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
