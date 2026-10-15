import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:qbola/domain/models/nearby_authorization.dart';
import 'package:qbola/infra/storage/settings_store.dart';

/// Tamaño de texto de la interfaz.
enum QbolaTextSize {
  small('Pequeño', 0.9),
  normal('Normal', 1.0),
  large('Grande', 1.15);

  const QbolaTextSize(this.label, this.scale);

  /// Etiqueta visible al usuario.
  final String label;

  /// Factor aplicado al texto de toda la app.
  final double scale;
}

/// Tiempo que la app puede estar en segundo plano antes de volver a bloquearse.
///
/// Solo tiene efecto si hay un PIN activo (sin PIN no hay forma de reabrir).
enum AutoLockDelay {
  off('Desactivado', null),
  thirtySeconds('30 segundos', Duration(seconds: 30)),
  oneMinute('1 minuto', Duration(minutes: 1)),
  fiveMinutes('5 minutos', Duration(minutes: 5));

  const AutoLockDelay(this.label, this.duration);

  /// Etiqueta visible al usuario.
  final String label;

  /// Tiempo en segundo plano antes de bloquear; `null` = desactivado.
  final Duration? duration;
}

/// Quién puede iniciar una conversación contigo.
///
/// Se aplica cuando llegue la mensajería; hoy Qbolá no recibe nada todavía.
enum ContactPolicy {
  everyone('Todos', 'Cualquiera que tenga tu QR o tu código'),
  contacts('Solo mis contactos', 'Solo quien ya está en tu lista'),
  nobody('Nadie', 'Nadie puede iniciar una conversación');

  const ContactPolicy(this.label, this.description);

  /// Etiqueta visible.
  final String label;

  /// Explicación de la opción.
  final String description;
}

/// Fondo de las conversaciones (Ajustes → Personalizar).
enum ChatBackground {
  none('Sin fondo', null),
  fondo1('Fondo 1', 'assets/fondos/fondo_1.jpg'),
  fondo2('Fondo 2', 'assets/fondos/fondo_2.jpg'),
  fondo3('Fondo 3', 'assets/fondos/fondo_3.jpg'),
  fondo4('Fondo 4', 'assets/fondos/fondo_4.jpg'),
  custom('Mi foto', null);

  const ChatBackground(this.label, this.asset);

  /// Etiqueta visible.
  final String label;

  /// Asset integrado; `null` en "sin fondo" y en la foto personal.
  final String? asset;

  /// Si es uno de los fondos integrados (no la foto personal).
  bool get isBuiltIn => asset != null;
}

/// Quién puede ver cuándo estás en línea.
///
/// Se aplica cuando llegue la mensajería; hoy Qbolá no publica presencia.
enum OnlineVisibility {
  everyone('Todos', 'Cualquiera que tenga tu QR o tu código'),
  contacts('Solo mis contactos', 'Solo quien ya está en tu lista'),
  nobody('Nadie', 'Nadie verá cuándo estás en línea');

  const OnlineVisibility(this.label, this.description);

  /// Etiqueta visible.
  final String label;

  /// Explicación de la opción.
  final String description;
}

/// Tono de llamada (Ajustes → Personalizar).
///
/// Se usa como *ringback* en las llamadas salientes y como *ringtone* en las
/// entrantes. El usuario puede cambiarlo; la elección se persiste.
enum CallRingtone {
  clasico('Clásico', 'assets/sounds/old-phone-ringtone-version-3.mp3'),
  notificacion('Notificación', 'assets/sounds/notificacion.mp3');

  const CallRingtone(this.label, this.asset);

  /// Etiqueta visible al usuario.
  final String label;

  /// Asset de audio del tono.
  final String asset;
}

/// Preferencias de la aplicación, con persistencia en disco.
///
/// Si se construye sin [SettingsStore] (p. ej. en tests) funciona solo en
/// memoria.
final class SettingsController extends ChangeNotifier {
  SettingsController([this._store]);

  /// Claves de persistencia.
  static const String themeModeKey = 'theme_mode';
  static const String textSizeKey = 'text_size';
  static const String sendOnEnterKey = 'send_on_enter';
  static const String messagePreviewKey = 'message_preview';
  static const String notifyMessagesKey = 'notify_messages';
  static const String notifyNewContactsKey = 'notify_new_contacts';
  static const String notifyContactRequestsKey = 'notify_contact_requests';
  static const String notifySecurityKey = 'notify_security';
  static const String notifySoundKey = 'notify_sound';
  static const String autoLockKey = 'auto_lock';
  static const String contactPolicyKey = 'contact_policy';
  static const String readReceiptsKey = 'read_receipts';
  static const String onlineVisibilityKey = 'online_visibility';
  static const String mediaImagesKey = 'media_images';
  static const String mediaVideosKey = 'media_videos';
  static const String mediaAudioKey = 'media_audio';
  static const String chatBackgroundKey = 'chat_background';
  static const String chatBackgroundPathKey = 'chat_background_path';
  static const String mutedContactsKey = 'muted_contacts';
  static const String networkIndicatorPosKey = 'network_indicator_pos';
  static const String callRingtoneKey = 'call_ringtone';

  /// HUD de diagnóstico (latencia/tráfico y capacidades) sobre la app.
  static const String networkHudKey = 'network_hud';

  /// Relay cercano (C9.7): permitir que otros usen este dispositivo y quién.
  static const String nearbyRelayEnabledKey = 'nearby_relay_enabled';
  static const String nearbyRelayAudienceKey = 'nearby_relay_audience';

  /// Red local / Nearby (C9.15): descubrir y usar dispositivos QBola cercanos.
  static const String nearbyEnabledKey = 'nearby_enabled';

  final SettingsStore? _store;

  ThemeMode _themeMode = ThemeMode.system;
  QbolaTextSize _textSize = QbolaTextSize.normal;
  bool _sendOnEnter = true;
  bool _messagePreview = true;
  bool _notifyMessages = true;
  bool _notifyNewContacts = true;
  bool _notifyContactRequests = true;
  bool _notifySecurity = true;
  bool _notifySound = true;
  AutoLockDelay _autoLockDelay = AutoLockDelay.off;
  ContactPolicy _contactPolicy = ContactPolicy.contacts;
  bool _readReceipts = true;
  OnlineVisibility _onlineVisibility = OnlineVisibility.contacts;
  bool _mediaImages = true;
  bool _mediaVideos = true;
  bool _mediaAudio = true;
  ChatBackground _chatBackground = ChatBackground.none;
  String _chatBackgroundPath = '';
  Set<String> _mutedContacts = <String>{};
  Offset? _networkIndicatorPos;
  CallRingtone _callRingtone = CallRingtone.clasico;

  /// HUD de diagnóstico. **Apagado por defecto**: es información de desarrollo
  /// (latencia, tráfico, capacidades) que no debe verse en el uso normal.
  bool _networkHud = false;

  /// Relay cercano (C9.7). **Apagado y cerrado por defecto**: no hay acceso
  /// abierto (spec §7).
  bool _nearbyRelayEnabled = false;
  RelayAudience _nearbyRelayAudience = RelayAudience.nobody;

  /// Red local / Nearby (C9.15). **Apagado por defecto**: descubrir y anunciar la
  /// identidad en la LAN es una decisión explícita del usuario (spec §7).
  bool _nearbyEnabled = false;

  /// Modo de color activo (Sistema / Claro / Oscuro).
  ThemeMode get themeMode => _themeMode;

  /// Tamaño de texto elegido.
  QbolaTextSize get textSize => _textSize;

  /// Si la tecla de envío del teclado manda el mensaje directamente.
  bool get sendOnEnter => _sendOnEnter;

  /// Si se muestra el contenido del último mensaje en la lista de Chats.
  bool get messagePreview => _messagePreview;

  /// Si se notifican los mensajes entrantes (interruptor general).
  bool get notifyMessages => _notifyMessages;

  /// Si se notifican los mensajes de contactos nuevos.
  bool get notifyNewContacts => _notifyNewContacts;

  /// Si se notifican las solicitudes de contacto.
  bool get notifyContactRequests => _notifyContactRequests;

  /// Si se notifican las alertas de seguridad (p. ej. identidad modificada).
  bool get notifySecurity => _notifySecurity;

  /// Si suena el aviso al llegar un mensaje nuevo.
  bool get notifySound => _notifySound;

  /// Retardo del bloqueo automático por inactividad.
  AutoLockDelay get autoLockDelay => _autoLockDelay;

  /// Quién puede iniciar una conversación contigo.
  ContactPolicy get contactPolicy => _contactPolicy;

  /// Si se envían confirmaciones de lectura al leer un mensaje.
  bool get readReceipts => _readReceipts;

  /// Quién puede ver cuándo estás en línea.
  OnlineVisibility get onlineVisibility => _onlineVisibility;

  /// Si se permite recibir/enviar imágenes.
  bool get mediaImages => _mediaImages;

  /// Si se permite recibir/enviar vídeos.
  bool get mediaVideos => _mediaVideos;

  /// Si se permite recibir/enviar audio.
  bool get mediaAudio => _mediaAudio;

  /// Fondo elegido para las conversaciones.
  ChatBackground get chatBackground => _chatBackground;

  /// Ruta de la foto personal de fondo ('' si no hay).
  String get chatBackgroundPath => _chatBackgroundPath;

  /// Si las notificaciones de la conversación con [contactId] están silenciadas.
  bool isMuted(String contactId) => _mutedContacts.contains(contactId);

  /// Posición del indicador de red flotante, **normalizada** (0..1) sobre el
  /// área disponible. `null` si nunca se movió: se usa la esquina superior
  /// derecha por defecto.
  Offset? get networkIndicatorPos => _networkIndicatorPos;

  /// Tono de llamada elegido por el usuario.
  CallRingtone get callRingtone => _callRingtone;

  /// Si se muestra el HUD de diagnóstico (latencia/tráfico) sobre la app.
  bool get networkHud => _networkHud;

  /// Si este dispositivo puede actuar como **relay cercano** (transportar
  /// mensajes de otros cuando no tengan Internet).
  bool get nearbyRelayEnabled => _nearbyRelayEnabled;

  /// Quién puede usar este dispositivo como relay cercano.
  RelayAudience get nearbyRelayAudience => _nearbyRelayAudience;

  /// Si Qbolá descubre y usa dispositivos QBola cercanos por red local (Nearby).
  bool get nearbyEnabled => _nearbyEnabled;

  /// Carga las preferencias guardadas.
  ///
  /// Nunca lanza: si el almacén falla, se mantienen los valores por defecto
  /// (la app no debe bloquearse por un ajuste ilegible).
  Future<void> load() async {
    final SettingsStore? store = _store;
    if (store == null) {
      return;
    }
    try {
      // PE2: una sola lectura + un solo `jsonDecode` del archivo (antes: una
      // lectura completa por cada clave).
      final Map<String, Object?> values = await store.readAll();
      String? read(String key) {
        final Object? value = values[key];
        return value is String ? value : null;
      }

      _themeMode = _themeModeFromWire(read(themeModeKey));
      _textSize = _textSizeFromWire(read(textSizeKey));
      _sendOnEnter = read(sendOnEnterKey) != 'false';
      _messagePreview = read(messagePreviewKey) != 'false';
      _notifyMessages = read(notifyMessagesKey) != 'false';
      _notifyNewContacts = read(notifyNewContactsKey) != 'false';
      _notifyContactRequests = read(notifyContactRequestsKey) != 'false';
      _notifySecurity = read(notifySecurityKey) != 'false';
      _notifySound = read(notifySoundKey) != 'false';
      _autoLockDelay = _autoLockFromWire(read(autoLockKey));
      _contactPolicy = _contactPolicyFromWire(read(contactPolicyKey));
      _readReceipts = read(readReceiptsKey) != 'false';
      _onlineVisibility = _onlineVisibilityFromWire(read(onlineVisibilityKey));
      _mediaImages = read(mediaImagesKey) != 'false';
      _mediaVideos = read(mediaVideosKey) != 'false';
      _mediaAudio = read(mediaAudioKey) != 'false';
      _chatBackground = _chatBackgroundFromWire(read(chatBackgroundKey));
      _chatBackgroundPath = read(chatBackgroundPathKey) ?? '';
      _mutedContacts = _mutedContactsFromWire(read(mutedContactsKey));
      _networkIndicatorPos = _offsetFromWire(read(networkIndicatorPosKey));
      _callRingtone = _callRingtoneFromWire(read(callRingtoneKey));
      _networkHud = read(networkHudKey) == 'true';
      _nearbyRelayEnabled = read(nearbyRelayEnabledKey) == 'true';
      _nearbyRelayAudience = _relayAudienceFromWire(
        read(nearbyRelayAudienceKey),
      );
      _nearbyEnabled = read(nearbyEnabledKey) == 'true';
      notifyListeners();
    } on Object {
      // Se mantienen los valores por defecto.
      return;
    }
  }

  /// Cambia el modo de color y lo persiste.
  Future<void> setThemeMode(ThemeMode mode) async {
    if (mode == _themeMode) {
      return;
    }
    _themeMode = mode;
    notifyListeners();
    await _persist(themeModeKey, _themeModeToWire(mode));
  }

  /// Cambia el tamaño de texto y lo persiste.
  Future<void> setTextSize(QbolaTextSize size) async {
    if (size == _textSize) {
      return;
    }
    _textSize = size;
    notifyListeners();
    await _persist(textSizeKey, size.name);
  }

  /// Activa o desactiva "Enter para enviar" y lo persiste.
  Future<void> setSendOnEnter(bool value) async {
    if (value == _sendOnEnter) {
      return;
    }
    _sendOnEnter = value;
    notifyListeners();
    await _persist(sendOnEnterKey, value.toString());
  }

  /// Activa o desactiva la previsualización de mensajes y lo persiste.
  Future<void> setMessagePreview(bool value) async {
    if (value == _messagePreview) {
      return;
    }
    _messagePreview = value;
    notifyListeners();
    await _persist(messagePreviewKey, value.toString());
  }

  /// Activa o desactiva las notificaciones de mensajes y lo persiste.
  Future<void> setNotifyMessages(bool value) async {
    if (value == _notifyMessages) {
      return;
    }
    _notifyMessages = value;
    notifyListeners();
    await _persist(notifyMessagesKey, value.toString());
  }

  /// Activa o desactiva las notificaciones de contactos nuevos.
  Future<void> setNotifyNewContacts(bool value) async {
    if (value == _notifyNewContacts) {
      return;
    }
    _notifyNewContacts = value;
    notifyListeners();
    await _persist(notifyNewContactsKey, value.toString());
  }

  /// Activa o desactiva las notificaciones de solicitudes de contacto.
  Future<void> setNotifyContactRequests(bool value) async {
    if (value == _notifyContactRequests) {
      return;
    }
    _notifyContactRequests = value;
    notifyListeners();
    await _persist(notifyContactRequestsKey, value.toString());
  }

  /// Activa o desactiva las alertas de seguridad.
  Future<void> setNotifySecurity(bool value) async {
    if (value == _notifySecurity) {
      return;
    }
    _notifySecurity = value;
    notifyListeners();
    await _persist(notifySecurityKey, value.toString());
  }

  /// Activa o desactiva el sonido de los avisos y lo persiste.
  Future<void> setNotifySound(bool value) async {
    if (value == _notifySound) {
      return;
    }
    _notifySound = value;
    notifyListeners();
    await _persist(notifySoundKey, value.toString());
  }

  /// Cambia el retardo del bloqueo automático y lo persiste.
  Future<void> setAutoLockDelay(AutoLockDelay value) async {
    if (value == _autoLockDelay) {
      return;
    }
    _autoLockDelay = value;
    notifyListeners();
    await _persist(autoLockKey, value.name);
  }

  /// Cambia quién puede contactarte y lo persiste.
  Future<void> setContactPolicy(ContactPolicy value) async {
    if (value == _contactPolicy) {
      return;
    }
    _contactPolicy = value;
    notifyListeners();
    await _persist(contactPolicyKey, value.name);
  }

  /// Activa o desactiva las confirmaciones de lectura y lo persiste.
  Future<void> setReadReceipts(bool value) async {
    if (value == _readReceipts) {
      return;
    }
    _readReceipts = value;
    notifyListeners();
    await _persist(readReceiptsKey, value.toString());
  }

  /// Cambia quién puede ver tu estado en línea y lo persiste.
  Future<void> setOnlineVisibility(OnlineVisibility value) async {
    if (value == _onlineVisibility) {
      return;
    }
    _onlineVisibility = value;
    notifyListeners();
    await _persist(onlineVisibilityKey, value.name);
  }

  /// Activa o desactiva la multimedia de tipo imagen y lo persiste.
  Future<void> setMediaImages(bool value) async {
    if (value == _mediaImages) {
      return;
    }
    _mediaImages = value;
    notifyListeners();
    await _persist(mediaImagesKey, value.toString());
  }

  /// Activa o desactiva la multimedia de tipo vídeo y lo persiste.
  Future<void> setMediaVideos(bool value) async {
    if (value == _mediaVideos) {
      return;
    }
    _mediaVideos = value;
    notifyListeners();
    await _persist(mediaVideosKey, value.toString());
  }

  /// Activa o desactiva la multimedia de tipo audio y lo persiste.
  Future<void> setMediaAudio(bool value) async {
    if (value == _mediaAudio) {
      return;
    }
    _mediaAudio = value;
    notifyListeners();
    await _persist(mediaAudioKey, value.toString());
  }

  /// Cambia el fondo de las conversaciones y lo persiste.
  Future<void> setChatBackground(ChatBackground value) async {
    if (value == _chatBackground) {
      return;
    }
    _chatBackground = value;
    notifyListeners();
    await _persist(chatBackgroundKey, value.name);
  }

  /// Guarda la ruta de la foto personal de fondo y la persiste.
  Future<void> setChatBackgroundPath(String value) async {
    if (value == _chatBackgroundPath) {
      return;
    }
    _chatBackgroundPath = value;
    notifyListeners();
    await _persist(chatBackgroundPathKey, value);
  }

  /// Silencia o reactiva las notificaciones de la conversación con [contactId].
  Future<void> setMuted(String contactId, bool muted) async {
    final bool changed = muted
        ? _mutedContacts.add(contactId)
        : _mutedContacts.remove(contactId);
    if (!changed) {
      return;
    }
    notifyListeners();
    await _persist(mutedContactsKey, jsonEncode(_mutedContacts.toList()));
  }

  /// Guarda la posición del indicador de red flotante y la persiste.
  ///
  /// Se llama al **soltar** el arrastre, no en cada movimiento.
  Future<void> setNetworkIndicatorPos(Offset value) async {
    if (_networkIndicatorPos == value) {
      return;
    }
    _networkIndicatorPos = value;
    notifyListeners();
    await _persist(
      networkIndicatorPosKey,
      '${value.dx.toStringAsFixed(3)},${value.dy.toStringAsFixed(3)}',
    );
  }

  /// Cambia el tono de llamada y lo persiste.
  Future<void> setCallRingtone(CallRingtone value) async {
    if (value == _callRingtone) {
      return;
    }
    _callRingtone = value;
    notifyListeners();
    await _persist(callRingtoneKey, value.name);
  }

  /// Muestra u oculta el HUD de diagnóstico y lo persiste.
  Future<void> setNetworkHud(bool value) async {
    if (value == _networkHud) {
      return;
    }
    _networkHud = value;
    notifyListeners();
    await _persist(networkHudKey, value.toString());
  }

  /// Activa o desactiva el relay cercano y lo persiste.
  Future<void> setNearbyRelayEnabled(bool value) async {
    if (value == _nearbyRelayEnabled) {
      return;
    }
    _nearbyRelayEnabled = value;
    notifyListeners();
    await _persist(nearbyRelayEnabledKey, value.toString());
  }

  /// Cambia quién puede usar este dispositivo como relay y lo persiste.
  Future<void> setNearbyRelayAudience(RelayAudience value) async {
    if (value == _nearbyRelayAudience) {
      return;
    }
    _nearbyRelayAudience = value;
    notifyListeners();
    await _persist(nearbyRelayAudienceKey, value.name);
  }

  /// Activa o desactiva la red local (Nearby) y lo persiste.
  Future<void> setNearbyEnabled(bool value) async {
    if (value == _nearbyEnabled) {
      return;
    }
    _nearbyEnabled = value;
    notifyListeners();
    await _persist(nearbyEnabledKey, value.toString());
  }

  Future<void> _persist(String key, String value) async {
    try {
      await _store?.writeValue(key, value);
    } on Object {
      // La preferencia queda aplicada en memoria aunque no se pueda guardar.
      return;
    }
  }

  static String _themeModeToWire(ThemeMode mode) => switch (mode) {
    ThemeMode.system => 'system',
    ThemeMode.light => 'light',
    ThemeMode.dark => 'dark',
  };

  static ThemeMode _themeModeFromWire(String? value) => switch (value) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };

  static QbolaTextSize _textSizeFromWire(String? value) => switch (value) {
    'small' => QbolaTextSize.small,
    'large' => QbolaTextSize.large,
    _ => QbolaTextSize.normal,
  };

  static AutoLockDelay _autoLockFromWire(String? value) {
    for (final AutoLockDelay option in AutoLockDelay.values) {
      if (option.name == value) {
        return option;
      }
    }
    return AutoLockDelay.off;
  }

  static ContactPolicy _contactPolicyFromWire(String? value) {
    for (final ContactPolicy option in ContactPolicy.values) {
      if (option.name == value) {
        return option;
      }
    }
    return ContactPolicy.contacts;
  }

  static OnlineVisibility _onlineVisibilityFromWire(String? value) {
    for (final OnlineVisibility option in OnlineVisibility.values) {
      if (option.name == value) {
        return option;
      }
    }
    return OnlineVisibility.contacts;
  }

  static ChatBackground _chatBackgroundFromWire(String? value) {
    for (final ChatBackground option in ChatBackground.values) {
      if (option.name == value) {
        return option;
      }
    }
    return ChatBackground.none;
  }

  static CallRingtone _callRingtoneFromWire(String? value) {
    for (final CallRingtone option in CallRingtone.values) {
      if (option.name == value) {
        return option;
      }
    }
    return CallRingtone.clasico;
  }

  static RelayAudience _relayAudienceFromWire(String? value) {
    for (final RelayAudience option in RelayAudience.values) {
      if (option.name == value) {
        return option;
      }
    }
    return RelayAudience.nobody;
  }

  /// Lee la lista de contactos silenciados; tolera valores corruptos.
  static Set<String> _mutedContactsFromWire(String? value) {
    if (value == null || value.isEmpty) {
      return <String>{};
    }
    try {
      final Object? decoded = jsonDecode(value);
      if (decoded is List) {
        return decoded.whereType<String>().toSet();
      }
    } on Object {
      // Valor ilegible: se parte de una lista vacía.
    }
    return <String>{};
  }

  /// Lee una posición normalizada "x,y"; tolera valores corruptos.
  static Offset? _offsetFromWire(String? value) {
    if (value == null || value.isEmpty) {
      return null;
    }
    final List<String> parts = value.split(',');
    if (parts.length != 2) {
      return null;
    }
    final double? x = double.tryParse(parts[0]);
    final double? y = double.tryParse(parts[1]);
    if (x == null || y == null) {
      return null;
    }
    return Offset(
      x.clamp(0.0, 1.0).toDouble(),
      y.clamp(0.0, 1.0).toDouble(),
    );
  }
}

/// Expone el [SettingsController] a todo el árbol de widgets.
///
/// Se usa en lugar de enhebrar el controlador por cada pantalla: son
/// preferencias transversales. Al ser un [InheritedNotifier], los widgets que
/// llaman a [of] se reconstruyen cuando cambian los ajustes.
class SettingsScope extends InheritedNotifier<SettingsController> {
  const SettingsScope({
    super.key,
    required SettingsController controller,
    required super.child,
  }) : super(notifier: controller);

  /// Devuelve el controlador y registra la dependencia.
  static SettingsController of(BuildContext context) {
    final SettingsScope? scope = context
        .dependOnInheritedWidgetOfExactType<SettingsScope>();
    assert(scope != null, 'No se encontró SettingsScope en el árbol.');
    return scope!.notifier!;
  }
}
