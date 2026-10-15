import 'dart:io';

import 'package:flutter/material.dart';
import 'package:qbola/app/conversations_controller.dart';
import 'package:qbola/app/onboarding_controller.dart';
import 'package:qbola/app/settings_controller.dart';
import 'package:qbola/app/storage_usage.dart';
import 'package:qbola/domain/models/nearby_authorization.dart';
import 'package:qbola/domain/models/pin.dart';
import 'package:qbola/domain/username/username_policy.dart';
import 'package:qbola/ui/brand/qbola_logo.dart';
import 'package:qbola/ui/components/qbola_section.dart';
import 'package:qbola/ui/navigation/qbola_page_transitions.dart';
import 'package:qbola/ui/onboarding/identity_screen.dart';
import 'package:qbola/ui/onboarding/my_qr_screen.dart';
import 'package:qbola/ui/settings/info_screen.dart';
import 'package:qbola/ui/settings/media_screens.dart';
import 'package:qbola/ui/settings/name_screen.dart';
import 'package:qbola/ui/settings/personalize_screen.dart';
import 'package:qbola/ui/settings/security_screens.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';
import 'package:share_plus/share_plus.dart';

/// Versión mostrada en "Acerca de Qbolá". Refleja `version` de pubspec.yaml.
const String _appVersion = '1.0.0';

/// Contenido de Ajustes → Ayuda → Centro de ayuda.
const List<InfoSection> _helpSections = <InfoSection>[
  InfoSection(
    title: '¿Qué es Qbolá?',
    body:
        'Qbolá es una app de mensajería privada. Tu identidad vive en este '
        'dispositivo y se basa en un par de claves criptográficas que solo tú '
        'controlas; no depende de una cuenta en la nube.',
  ),
  InfoSection(
    title: '¿Cómo agrego un contacto?',
    body:
        'Toca el botón + en Chats o Contactos y elige Escanear QR, Importar QR '
        '(desde una imagen) o Introducir código. Qbolá te mostrará los datos '
        'del contacto para que los confirmes antes de guardarlo.',
  ),
  InfoSection(
    title: '¿Qué significa "identidad verificada"?',
    body:
        'Significa que comparaste la huella digital de esa persona en persona '
        'y coincide con la que muestra su Qbolá. Es la única forma de estar '
        'seguro de que hablas con quien crees.',
  ),
  InfoSection(
    title: '¿Qué hago si aparece "identidad modificada"?',
    body:
        'Es una señal de seguridad: los datos de ese contacto cambiaron. Abre '
        'su detalle y toca "Volver a verificar" para escanear el QR nuevo y '
        'comparar la huella. Hasta entonces, Qbolá bloquea el envío de '
        'mensajes.',
  ),
  InfoSection(
    title: '¿Dónde se guardan mis datos?',
    body:
        'En este dispositivo, en archivos cifrados. Si activas el PIN, la '
        'clave se protege además con tu PIN. Qbolá no sube tus datos a ningún '
        'servidor.',
  ),
];

/// Contenido de Ajustes → Ayuda → Información de seguridad.
const List<InfoSection> _securitySections = <InfoSection>[
  InfoSection(
    title: 'Tu identidad es tuya',
    body:
        'Al crear tu identidad, Qbolá genera un par de claves. La clave '
        'secreta nunca sale del dispositivo: se guarda en el almacén de claves '
        'del sistema.',
  ),
  InfoSection(
    title: 'La verificación es en persona',
    body:
        'El estado "verificado" solo se consigue comparando la huella digital '
        'con la otra persona. Qbolá te da las herramientas, pero no puede '
        'verificar a nadie por ti.',
  ),
  InfoSection(
    title: 'Almacenamiento cifrado',
    body:
        'Tus datos se guardan cifrados en el dispositivo. El PIN, si lo '
        'activas, añade una segunda capa sobre la clave del dispositivo.',
  ),
  InfoSection(
    title: 'Nunca se acepta un cambio en silencio',
    body:
        'Si la identidad de un contacto cambia, Qbolá la marca como modificada, '
        'bloquea el envío y te pide volver a verificar. Una identidad no se '
        'sustituye sin tu confirmación.',
  ),
];

/// Contenido de Ajustes → Acerca de Qbolá → Términos.
const List<InfoSection> _termsSections = <InfoSection>[
  InfoSection(
    title: 'Resumen de la versión 1.0',
    body:
        'Estos términos son un resumen para la versión 1.0 de Qbolá y no '
        'sustituyen a un contrato legal.',
  ),
  InfoSection(
    title: 'Uso de la aplicación',
    body:
        'Qbolá es una app de mensajería privada. Al usarla aceptas que '
        'verificar las identidades de tus contactos es responsabilidad tuya: '
        'Qbolá te da las herramientas, no la garantía.',
  ),
  InfoSection(
    title: 'Tus datos y tu identidad',
    body:
        'Los datos que creas permanecen en tu dispositivo. Si pierdes el '
        'dispositivo o desinstalas la app sin copia de seguridad, podrías '
        'perder tu identidad y tus contactos.',
  ),
  InfoSection(
    title: 'Sin garantías',
    body:
        'Qbolá es software en desarrollo: se ofrece tal cual, sin garantía de '
        'disponibilidad ni de ausencia de errores.',
  ),
];

/// Contenido de Ajustes → Acerca de Qbolá → Privacidad.
const List<InfoSection> _privacySections = <InfoSection>[
  InfoSection(
    title: 'Qué datos salen de tu dispositivo',
    body:
        'Ninguno. Qbolá no tiene servidores que reciban tu actividad, tus '
        'contactos ni tus mensajes.',
  ),
  InfoSection(
    title: 'Qué se guarda en el dispositivo',
    body:
        'Tu identidad (claves), tus contactos y tus ajustes. La identidad y '
        'los contactos van en vaults cifrados; los ajustes se guardan sin '
        'cifrar porque no contienen datos sensibles.',
  ),
  InfoSection(
    title: 'Permisos',
    body:
        'Cámara: para escanear códigos QR. Galería: para importar un QR desde '
        'una imagen y para guardar tu propio código. Qbolá no accede a nada '
        'más.',
  ),
  InfoSection(
    title: 'Eliminar tus datos',
    body:
        'Puedes eliminar contactos desde su detalle y limpiar la caché desde '
        'Ajustes → Datos. Desinstalar la app borra todo lo guardado.',
  ),
];

/// Pantalla de Ajustes de Qbolá 1.0.
///
/// Estructura completa según `docs/qbola-1-0-ui-ux.md` §11.9. Los apartados sin
/// implementación muestran un aviso de "próximamente" en lugar de fingir
/// funcionar. Preferencias reales hoy: **Apariencia** (modo y tamaño de texto),
/// **Chat → Enter para enviar**, **Privacidad → Previsualización** y
/// **Datos → Almacenamiento**.
class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    super.key,
    required this.controller,
    required this.conversations,
    this.onOpenContacts,
  });

  final OnboardingController controller;

  /// Conversaciones locales: da acceso a la multimedia descargada (Descargas).
  final ConversationsController conversations;

  /// Cambia a la pestaña Contactos del shell (Cuenta → Contactos). Si es
  /// `null`, la fila queda sin acción.
  final VoidCallback? onOpenContacts;

  /// Resumen de los tipos de multimedia permitidos (Chat → Multimedia).
  String _mediaSummary(SettingsController settings) {
    final List<String> allowed = <String>[
      if (settings.mediaImages) 'imagen',
      if (settings.mediaVideos) 'vídeo',
      if (settings.mediaAudio) 'audio',
    ];
    if (allowed.length == 3) {
      return 'Imagen, vídeo y audio permitidos';
    }
    if (allowed.isEmpty) {
      return 'Toda la multimedia bloqueada';
    }
    return 'Permitido: ${allowed.join(', ')}';
  }

  QbolaSettingsTile _themeOption(
    BuildContext context,
    SettingsController settings,
    ThemeMode mode,
    IconData icon,
    String label,
  ) => QbolaSettingsTile(
    icon: icon,
    title: label,
    onTap: () => settings.setThemeMode(mode),
    trailing: Icon(
      Icons.check,
      size: QbolaSizes.iconMd,
      color: settings.themeMode == mode
          ? Theme.of(context).colorScheme.primary
          : Colors.transparent,
    ),
  );

  Future<void> _pickTextSize(
    BuildContext context,
    SettingsController settings,
  ) async {
    final QbolaTextSize? chosen = await showDialog<QbolaTextSize>(
      context: context,
      builder: (BuildContext dialogContext) => SimpleDialog(
        title: const Text('Tamaño del texto'),
        children: <Widget>[
          for (final QbolaTextSize option in QbolaTextSize.values)
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(option),
              child: Row(
                children: <Widget>[
                  Icon(
                    Icons.check,
                    size: QbolaSizes.iconMd,
                    color: settings.textSize == option
                        ? Theme.of(context).colorScheme.primary
                        : Colors.transparent,
                  ),
                  const SizedBox(width: QbolaSpacing.md),
                  Text(option.label),
                ],
              ),
            ),
        ],
      ),
    );
    if (chosen != null) {
      await settings.setTextSize(chosen);
    }
  }

  /// Elige el retardo del bloqueo automático.
  Future<void> _pickAutoLock(
    BuildContext context,
    SettingsController settings,
  ) async {
    final AutoLockDelay? chosen = await showDialog<AutoLockDelay>(
      context: context,
      builder: (BuildContext dialogContext) => SimpleDialog(
        title: const Text('Bloqueo automático'),
        children: <Widget>[
          for (final AutoLockDelay option in AutoLockDelay.values)
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(option),
              child: Row(
                children: <Widget>[
                  Icon(
                    Icons.check,
                    size: QbolaSizes.iconMd,
                    color: settings.autoLockDelay == option
                        ? Theme.of(context).colorScheme.primary
                        : Colors.transparent,
                  ),
                  const SizedBox(width: QbolaSpacing.md),
                  Text(option.label),
                ],
              ),
            ),
        ],
      ),
    );
    if (chosen != null) {
      await settings.setAutoLockDelay(chosen);
    }
  }

  /// Elige quién puede iniciar una conversación contigo.
  Future<void> _pickContactPolicy(
    BuildContext context,
    SettingsController settings,
  ) async {
    final ContactPolicy? chosen = await showDialog<ContactPolicy>(
      context: context,
      builder: (BuildContext dialogContext) => SimpleDialog(
        title: const Text('Quién puede contactarme'),
        children: <Widget>[
          for (final ContactPolicy option in ContactPolicy.values)
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(option),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(
                    Icons.check,
                    size: QbolaSizes.iconMd,
                    color: settings.contactPolicy == option
                        ? Theme.of(context).colorScheme.primary
                        : Colors.transparent,
                  ),
                  const SizedBox(width: QbolaSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(option.label),
                        const SizedBox(height: QbolaSpacing.xs),
                        Text(
                          option.description,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    if (chosen != null) {
      await settings.setContactPolicy(chosen);
    }
  }

  /// Elige quién puede ver tu estado en línea.
  Future<void> _pickOnlineVisibility(
    BuildContext context,
    SettingsController settings,
  ) async {
    final OnlineVisibility? chosen = await showDialog<OnlineVisibility>(
      context: context,
      builder: (BuildContext dialogContext) => SimpleDialog(
        title: const Text('Estado en línea'),
        children: <Widget>[
          for (final OnlineVisibility option in OnlineVisibility.values)
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(option),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(
                    Icons.check,
                    size: QbolaSizes.iconMd,
                    color: settings.onlineVisibility == option
                        ? Theme.of(context).colorScheme.primary
                        : Colors.transparent,
                  ),
                  const SizedBox(width: QbolaSpacing.md),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        Text(option.label),
                        const SizedBox(height: QbolaSpacing.xs),
                        Text(
                          option.description,
                          style: Theme.of(context).textTheme.bodySmall
                              ?.copyWith(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    if (chosen != null) {
      await settings.setOnlineVisibility(chosen);
    }
  }

  /// Fila con interruptor. Tocar la fila alterna el valor; [enabled] permite
  /// desactivarla cuando depende de otro ajuste (p. ej. el general de avisos).
  QbolaSettingsTile _switchTile(
    String title,
    IconData icon,
    bool value,
    ValueChanged<bool> onChanged, {
    String? subtitle,
    bool enabled = true,
  }) => QbolaSettingsTile(
    icon: icon,
    title: title,
    subtitle: subtitle,
    trailing: Switch(value: value, onChanged: enabled ? onChanged : null),
    onTap: enabled ? () => onChanged(!value) : null,
  );

  /// Abre una pantalla informativa (ayuda, seguridad o legal).
  void _openInfo(BuildContext context, String title, List<InfoSection> body) {
    Navigator.of(context).push(
      QbolaPageRoute<void>(
        builder: (_) => InfoScreen(title: title, sections: body),
      ),
    );
  }

  /// Pide una descripción del problema y la comparte junto a la información
  /// técnica del equipo.
  Future<void> _reportProblem(BuildContext context) async {
    final String? description = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => const _ReportProblemDialog(),
    );
    if (description == null) {
      return;
    }
    await SharePlus.instance.share(
      ShareParams(
        subject: 'Problema en Qbolá',
        text:
            '$description\n\n'
            '--- Información técnica (no hace falta borrarla) ---\n'
            'Qbolá $_appVersion\n'
            '${Platform.operatingSystem} ${Platform.operatingSystemVersion}',
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    // Escucha también al controlador de identidad: el estado del PIN y de la
    // biometría se cambia desde esta misma pantalla y debe reflejarse al
    // instante (una ruta empujada no se reconstruye sola).
    return ListenableBuilder(
      listenable: controller,
      builder: (BuildContext context, Widget? _) => _buildSettings(context),
    );
  }

  Widget _buildSettings(BuildContext context) {
    final SettingsController settings = SettingsScope.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Ajustes')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: QbolaSpacing.xxl),
        children: <Widget>[
          QbolaSectionCard(
            title: 'Cuenta',
            children: <Widget>[
              QbolaSettingsTile(
                icon: Icons.badge_outlined,
                title: 'Mi identidad',
                onTap: () => Navigator.of(context).push(
                  QbolaPageRoute<void>(
                    builder: (_) => IdentityScreen(controller: controller),
                  ),
                ),
              ),
              QbolaSettingsTile(
                icon: Icons.qr_code_2,
                title: 'Mi QR',
                onTap: () => Navigator.of(context).push(
                  QbolaPageRoute<void>(
                    builder: (_) => MyQrScreen(controller: controller),
                  ),
                ),
              ),
              ListenableBuilder(
                listenable: controller.username,
                builder: (BuildContext context, Widget? _) {
                  final String name = controller.name ?? '';
                  final bool published =
                      controller.username.hasUsername &&
                      normalizeUsername(name) == controller.username.username;
                  final String state = !published
                      ? 'sin publicar'
                      : controller.username.discoverable
                      ? 'visible en las búsquedas'
                      : 'oculto en las búsquedas';
                  return QbolaSettingsTile(
                    icon: Icons.alternate_email,
                    title: 'Mi nombre',
                    subtitle: name.isEmpty ? null : '@$name · $state',
                    onTap: () => Navigator.of(context).push(
                      QbolaPageRoute<void>(
                        builder: (_) => NameScreen(controller: controller),
                      ),
                    ),
                  );
                },
              ),
              QbolaSettingsTile(
                icon: Icons.people_outline,
                title: 'Contactos',
                subtitle: 'Ver la lista de contactos',
                onTap: onOpenContacts == null
                    ? null
                    : () {
                        // Cierra Ajustes y cambia a la pestaña Contactos.
                        Navigator.of(context).pop();
                        onOpenContacts!.call();
                      },
              ),
            ],
          ),
          const SizedBox(height: QbolaSpacing.lg),
          QbolaSectionCard(
            title: 'Seguridad',
            children: <Widget>[
              QbolaSettingsTile(
                icon: Icons.pin_outlined,
                title: 'PIN',
                subtitle: controller.pinEnabled
                    ? 'Activado: pide el PIN al abrir Qbolá'
                    : 'Desactivado: abre sin PIN',
                trailing: Switch(
                  value: controller.pinEnabled,
                  onChanged: (bool value) =>
                      _togglePin(context, controller, value),
                ),
                onTap: () =>
                    _togglePin(context, controller, !controller.pinEnabled),
              ),
              _BiometricTile(controller: controller),
              QbolaSettingsTile(
                icon: Icons.timer_outlined,
                title: 'Bloqueo automático',
                subtitle: controller.pinEnabled
                    ? settings.autoLockDelay.label
                    : 'Activa un PIN para usar el bloqueo automático',
                onTap: controller.pinEnabled
                    ? () => _pickAutoLock(context, settings)
                    : null,
              ),
              QbolaSettingsTile(
                icon: Icons.shield_outlined,
                title: 'Protección de identidad',
                subtitle: 'Qué protege tu identidad hoy',
                onTap: () => Navigator.of(context).push(
                  QbolaPageRoute<void>(
                    builder: (_) =>
                        IdentityProtectionScreen(controller: controller),
                  ),
                ),
              ),
              QbolaSettingsTile(
                icon: Icons.lock_outline,
                title: 'Almacenamiento seguro',
                subtitle: 'Qué se guarda y cómo está cifrado',
                onTap: () => Navigator.of(context).push(
                  QbolaPageRoute<void>(
                    builder: (_) => const SecureStorageScreen(),
                  ),
                ),
              ),
              QbolaSettingsTile(
                icon: Icons.devices_outlined,
                title: 'Dispositivos y sesiones',
                subtitle: 'Este dispositivo y la sesión abierta',
                onTap: () => Navigator.of(context).push(
                  QbolaPageRoute<void>(
                    builder: (_) => DevicesScreen(controller: controller),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: QbolaSpacing.lg),
          QbolaSectionCard(
            title: 'Privacidad',
            footer:
                'Estas opciones se aplicarán cuando la mensajería esté '
                'conectada.',
            children: <Widget>[
              QbolaSettingsTile(
                icon: Icons.person_search_outlined,
                title: 'Quién puede contactarme',
                subtitle: settings.contactPolicy.label,
                onTap: () => _pickContactPolicy(context, settings),
              ),
              _switchTile(
                'Confirmaciones de lectura',
                Icons.done_all,
                settings.readReceipts,
                settings.setReadReceipts,
                subtitle: settings.readReceipts
                    ? 'Se avisa a tus contactos cuando lees sus mensajes'
                    : 'Tus contactos no sabrán cuándo lees sus mensajes',
              ),
              QbolaSettingsTile(
                icon: Icons.radio_button_unchecked,
                title: 'Estado en línea',
                subtitle: settings.onlineVisibility.label,
                onTap: () => _pickOnlineVisibility(context, settings),
              ),
              QbolaSettingsTile(
                icon: Icons.preview_outlined,
                title: 'Previsualización de mensajes',
                subtitle: settings.messagePreview
                    ? 'Se muestra el último mensaje en la lista de Chats'
                    : 'El contenido se oculta en la lista de Chats',
                trailing: Switch(
                  value: settings.messagePreview,
                  onChanged: (bool value) => settings.setMessagePreview(value),
                ),
                onTap: () =>
                    settings.setMessagePreview(!settings.messagePreview),
              ),
            ],
          ),
          const SizedBox(height: QbolaSpacing.lg),
          QbolaSectionCard(
            title: 'Relay cercano',
            footer:
                'Permite transportar mensajes de otros usuarios cuando no '
                'tengan Internet. Este dispositivo nunca puede leer el '
                'contenido.',
            children: <Widget>[
              QbolaSettingsTile(
                icon: Icons.wifi_tethering,
                title: 'Red local (Nearby)',
                subtitle: settings.nearbyEnabled
                    ? 'Qbolá descubre y usa dispositivos QBola cercanos'
                    : 'Solo se usa Internet',
                trailing: Switch(
                  value: settings.nearbyEnabled,
                  onChanged: (bool value) => settings.setNearbyEnabled(value),
                ),
                onTap: () =>
                    settings.setNearbyEnabled(!settings.nearbyEnabled),
              ),
              QbolaSettingsTile(
                icon: Icons.wifi_tethering,
                title: 'Permitir que otros usen mi relay',
                subtitle: settings.nearbyRelayEnabled
                    ? 'Activado'
                    : 'Desactivado',
                trailing: Switch(
                  value: settings.nearbyRelayEnabled,
                  onChanged: (bool value) =>
                      settings.setNearbyRelayEnabled(value),
                ),
                onTap: () => settings.setNearbyRelayEnabled(
                  !settings.nearbyRelayEnabled,
                ),
              ),
              QbolaSettingsTile(
                icon: Icons.group_outlined,
                title: 'Quién puede usar mi relay',
                subtitle: _relayAudienceLabel(settings.nearbyRelayAudience),
                onTap: settings.nearbyRelayEnabled
                    ? () => _pickRelayAudience(context, settings)
                    : null,
              ),
            ],
          ),
          const SizedBox(height: QbolaSpacing.lg),
          QbolaSectionCard(
            title: 'Chat',
            children: <Widget>[
              QbolaSettingsTile(
                icon: Icons.keyboard_return,
                title: 'Enter para enviar',
                subtitle: settings.sendOnEnter
                    ? 'La tecla de envío manda el mensaje'
                    : 'La tecla de envío inserta un salto de línea',
                trailing: Switch(
                  value: settings.sendOnEnter,
                  onChanged: (bool value) => settings.setSendOnEnter(value),
                ),
                onTap: () => settings.setSendOnEnter(!settings.sendOnEnter),
              ),
              QbolaSettingsTile(
                icon: Icons.perm_media_outlined,
                title: 'Multimedia',
                subtitle: _mediaSummary(settings),
                onTap: () => Navigator.of(context).push(
                  QbolaPageRoute<void>(
                    builder: (_) => const MultimediaScreen(),
                  ),
                ),
              ),
              QbolaSettingsTile(
                icon: Icons.download_outlined,
                title: 'Descargas',
                subtitle: 'Ver y vaciar la multimedia descargada',
                onTap: () => Navigator.of(context).push(
                  QbolaPageRoute<void>(
                    builder: (_) =>
                        DownloadsScreen(conversations: conversations),
                  ),
                ),
              ),
              _AttachmentCacheTile(conversations: conversations),
            ],
          ),
          const SizedBox(height: QbolaSpacing.lg),
          QbolaSectionCard(
            title: 'Personalizar',
            children: <Widget>[
              QbolaSettingsTile(
                icon: Icons.wallpaper_outlined,
                title: 'Fondo de chat',
                subtitle: settings.chatBackground.label,
                onTap: () => Navigator.of(context).push(
                  QbolaPageRoute<void>(
                    builder: (_) => const PersonalizeScreen(),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: QbolaSpacing.lg),
          QbolaSectionCard(
            title: 'Notificaciones',
            footer:
                'El aviso del sistema y el sonido suenan al llegar un mensaje '
                'nuevo. Puedes silenciar un chat concreto desde su menú ⋮.',
            children: <Widget>[
              _switchTile(
                'Mensajes',
                Icons.notifications_outlined,
                settings.notifyMessages,
                settings.setNotifyMessages,
              ),
              _switchTile(
                'Sonido',
                Icons.volume_up_outlined,
                settings.notifySound,
                settings.setNotifySound,
                enabled: settings.notifyMessages,
              ),
              _switchTile(
                'Mensajes de contactos nuevos',
                Icons.person_add_alt,
                settings.notifyNewContacts,
                settings.setNotifyNewContacts,
                enabled: settings.notifyMessages,
              ),
              _switchTile(
                'Solicitudes de contacto',
                Icons.inbox_outlined,
                settings.notifyContactRequests,
                settings.setNotifyContactRequests,
                enabled: settings.notifyMessages,
              ),
              _switchTile(
                'Alertas de seguridad',
                Icons.security_outlined,
                settings.notifySecurity,
                settings.setNotifySecurity,
              ),
            ],
          ),
          const SizedBox(height: QbolaSpacing.lg),
          QbolaSectionCard(
            title: 'Apariencia',
            children: <Widget>[
              _themeOption(
                context,
                settings,
                ThemeMode.system,
                Icons.brightness_auto_outlined,
                'Sistema',
              ),
              _themeOption(
                context,
                settings,
                ThemeMode.light,
                Icons.light_mode_outlined,
                'Claro',
              ),
              _themeOption(
                context,
                settings,
                ThemeMode.dark,
                Icons.dark_mode_outlined,
                'Oscuro',
              ),
              QbolaSettingsTile(
                icon: Icons.format_size,
                title: 'Tamaño del texto',
                subtitle: settings.textSize.label,
                onTap: () => _pickTextSize(context, settings),
              ),
            ],
          ),
          const SizedBox(height: QbolaSpacing.lg),
          QbolaSectionCard(
            title: 'Avanzado',
            footer:
                'Opciones de diagnóstico. Normalmente no hace falta tocarlas.',
            children: <Widget>[
              QbolaSettingsTile(
                icon: Icons.monitor_heart_outlined,
                title: 'Diagnóstico',
                subtitle: settings.networkHud
                    ? 'Muestra latencia, tráfico y capacidades sobre la app'
                    : 'Oculto',
                trailing: Switch(
                  value: settings.networkHud,
                  onChanged: (bool value) => settings.setNetworkHud(value),
                ),
                onTap: () => settings.setNetworkHud(!settings.networkHud),
              ),
            ],
          ),
          const SizedBox(height: QbolaSpacing.lg),
          QbolaSectionCard(
            title: 'Datos',
            children: <Widget>[
              const _StorageUsageTile(),
              const _CacheTile(),
              const _MediaTile(),
            ],
          ),
          const SizedBox(height: QbolaSpacing.lg),
          QbolaSectionCard(
            title: 'Ayuda',
            children: <Widget>[
              QbolaSettingsTile(
                icon: Icons.help_outline,
                title: 'Centro de ayuda',
                subtitle: 'Preguntas frecuentes de Qbolá',
                onTap: () =>
                    _openInfo(context, 'Centro de ayuda', _helpSections),
              ),
              QbolaSettingsTile(
                icon: Icons.bug_report_outlined,
                title: 'Reportar problema',
                subtitle: 'Envía los detalles por la hoja de compartir',
                onTap: () => _reportProblem(context),
              ),
              QbolaSettingsTile(
                icon: Icons.privacy_tip_outlined,
                title: 'Información de seguridad',
                subtitle: 'Cómo protege Qbolá tu identidad',
                onTap: () => _openInfo(
                  context,
                  'Información de seguridad',
                  _securitySections,
                ),
              ),
            ],
          ),
          const SizedBox(height: QbolaSpacing.lg),
          QbolaSectionCard(
            title: 'Acerca de Qbolá',
            children: <Widget>[
              // Refleja `version` de pubspec.yaml.
              const QbolaSettingsTile(
                icon: Icons.info_outline,
                title: 'Versión',
                subtitle: _appVersion,
              ),
              QbolaSettingsTile(
                icon: Icons.description_outlined,
                title: 'Licencias',
                subtitle: 'Software de código abierto utilizado',
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: 'Qbolá',
                  applicationVersion: _appVersion,
                  applicationIcon: const QbolaLogo(size: 48),
                ),
              ),
              QbolaSettingsTile(
                icon: Icons.gavel_outlined,
                title: 'Términos',
                subtitle: 'Resumen de uso de Qbolá',
                onTap: () =>
                    _openInfo(context, 'Términos de uso', _termsSections),
              ),
              QbolaSettingsTile(
                icon: Icons.policy_outlined,
                title: 'Privacidad',
                subtitle: 'Qué datos maneja Qbolá',
                onTap: () => _openInfo(
                  context,
                  'Política de privacidad',
                  _privacySections,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Fila de uso de almacenamiento con desglose por archivo.
class _StorageUsageTile extends StatefulWidget {
  const _StorageUsageTile();

  @override
  State<_StorageUsageTile> createState() => _StorageUsageTileState();
}

class _StorageUsageTileState extends State<_StorageUsageTile> {
  late Future<DataUsage> _future = measureAppDataUsage();

  Future<void> _showBreakdown(DataUsage usage) async {
    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('Almacenamiento'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Text('Total: ${formatByteSize(usage.totalBytes)}'),
            const SizedBox(height: QbolaSpacing.md),
            if (usage.entries.isEmpty)
              const Text('Todavía no hay datos guardados.')
            else
              for (final DataUsageEntry entry in usage.entries)
                Padding(
                  padding: const EdgeInsets.only(bottom: QbolaSpacing.sm),
                  child: Row(
                    children: <Widget>[
                      Expanded(child: Text(entry.label)),
                      Text(
                        formatByteSize(entry.bytes),
                        style: Theme.of(dialogContext).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
            const SizedBox(height: QbolaSpacing.md),
            Text(
              'Identidad, contactos y mensajes se guardan cifrados; los '
              'ajustes, no.',
              style: Theme.of(dialogContext).textTheme.bodySmall,
            ),
          ],
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cerrar'),
          ),
        ],
      ),
    );
    // Al cerrar, se recalcula por si cambiaron los datos.
    if (mounted) {
      // Bloque (no flecha): `setState` no admite que el callback devuelva un
      // Future, y `measureAppDataUsage()` devuelve uno.
      setState(() {
        _future = measureAppDataUsage();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<DataUsage>(
      future: _future,
      builder: (BuildContext context, AsyncSnapshot<DataUsage> snapshot) {
        final DataUsage? usage = snapshot.data;
        return QbolaSettingsTile(
          icon: Icons.storage_outlined,
          title: 'Almacenamiento',
          subtitle: snapshot.hasError
              ? 'No disponible'
              : usage == null
              ? 'Calculando…'
              : formatByteSize(usage.totalBytes),
          onTap: usage == null ? null : () => _showBreakdown(usage),
        );
      },
    );
  }
}

/// Fila del desbloqueo rápido con biometría.
///
/// Requiere un PIN activo y biometría disponible en el dispositivo; si falta
/// cualquiera de las dos cosas, queda deshabilitada y explica por qué.
class _BiometricTile extends StatefulWidget {
  const _BiometricTile({required this.controller});

  final OnboardingController controller;

  @override
  State<_BiometricTile> createState() => _BiometricTileState();
}

class _BiometricTileState extends State<_BiometricTile> {
  @override
  void initState() {
    super.initState();
    // Relee disponibilidad y estado al abrir Ajustes: al arrancar puede haberse
    // desbloqueado sin pasar por la pantalla de PIN.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => widget.controller.refreshBiometrics(),
    );
  }

  Future<void> _toggle(bool value) async {
    final bool ok = await widget.controller.setBiometric(value);
    if (!ok && mounted) {
      final String? error = widget.controller.errorMessage;
      if (error != null) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(error)));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final OnboardingController controller = widget.controller;
    final bool available =
        controller.pinEnabled && controller.biometricAvailable;
    final String subtitle;
    if (!controller.pinEnabled) {
      subtitle = 'Activa primero un PIN';
    } else if (!controller.biometricAvailable) {
      subtitle = 'Este dispositivo no tiene biometría disponible';
    } else if (controller.biometricEnabled) {
      subtitle = 'Desbloquea Qbolá con tu huella o rostro';
    } else {
      subtitle = 'Desbloquea Qbolá sin teclear el PIN';
    }

    return QbolaSettingsTile(
      icon: Icons.fingerprint,
      title: 'Biometría',
      subtitle: subtitle,
      trailing: Switch(
        value: controller.biometricEnabled,
        onChanged: available ? _toggle : null,
      ),
      onTap: available ? () => _toggle(!controller.biometricEnabled) : null,
    );
  }
}

/// Fila de contenido multimedia: tamaño de los blobs cifrados de los mensajes.
class _MediaTile extends StatefulWidget {
  const _MediaTile();

  @override
  State<_MediaTile> createState() => _MediaTileState();
}

class _MediaTileState extends State<_MediaTile> {
  late final Future<int> _future = measureAppMediaBytes();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<int>(
      future: _future,
      builder: (BuildContext context, AsyncSnapshot<int> snapshot) {
        final int? bytes = snapshot.data;
        return QbolaSettingsTile(
          icon: Icons.photo_library_outlined,
          title: 'Multimedia',
          subtitle: snapshot.hasError
              ? 'No disponible'
              : bytes == null
              ? 'Calculando…'
              : bytes == 0
              ? 'Sin archivos multimedia'
              : '${formatByteSize(bytes)} en mensajes',
        );
      },
    );
  }
}

/// Fila de la **caché de adjuntos** (ahorro de datos): cuánto ocupa y su límite.
class _AttachmentCacheTile extends StatelessWidget {
  const _AttachmentCacheTile({required this.conversations});

  final ConversationsController conversations;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: conversations,
      builder: (BuildContext context, Widget? _) {
        final int bytes = conversations.attachmentCacheBytes;
        return QbolaSettingsTile(
          icon: Icons.inventory_2_outlined,
          title: 'Adjuntos guardados',
          subtitle: bytes == 0
              ? 'Ninguno todavía: cada archivo se baja al abrirlo'
              : '${formatByteSize(bytes)} en '
                    '${conversations.attachmentCacheCount} archivos · no se '
                    'vuelven a descargar',
          onTap: () => showDialog<void>(
            context: context,
            builder: (BuildContext _) =>
                _AttachmentCacheDialog(conversations: conversations),
          ),
        );
      },
    );
  }
}

/// Ajustes de la caché de adjuntos: límite de tamaño y vaciado.
class _AttachmentCacheDialog extends StatelessWidget {
  const _AttachmentCacheDialog({required this.conversations});

  final ConversationsController conversations;

  /// Límites ofrecidos, en MiB.
  static const List<int> _limitsMb = <int>[256, 512, 1024, 2048];

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: conversations,
      builder: (BuildContext context, Widget? _) {
        final int currentMb =
            conversations.attachmentCacheMaxBytes ~/ (1024 * 1024);
        return AlertDialog(
          title: const Text('Adjuntos guardados'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  'Los archivos que ya descargaste se guardan cifrados en este '
                  'dispositivo para no volver a gastar datos. Ahora ocupan '
                  '${formatByteSize(conversations.attachmentCacheBytes)}.',
                ),
                const SizedBox(height: QbolaSpacing.lg),
                Text(
                  'Límite de la caché',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                for (final int mb in _limitsMb)
                  QbolaSettingsTile(
                    title: '$mb MB',
                    trailing: mb == currentMb
                        ? const Icon(Icons.check_rounded)
                        : null,
                    onTap: () =>
                        conversations.setAttachmentCacheMaxBytes(mb * 1024 * 1024),
                  ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: conversations.attachmentCacheBytes == 0
                  ? null
                  : () {
                      final ScaffoldMessengerState messenger =
                          ScaffoldMessenger.of(context);
                      conversations.clearAttachmentCache();
                      messenger.showSnackBar(
                        const SnackBar(
                          content: Text('Caché de adjuntos vaciada.'),
                        ),
                      );
                    },
              child: const Text('Vaciar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Listo'),
            ),
          ],
        );
      },
    );
  }
}

/// Fila de caché: muestra lo que ocupan los temporales y permite vaciarla.
class _CacheTile extends StatefulWidget {
  const _CacheTile();

  @override
  State<_CacheTile> createState() => _CacheTileState();
}

class _CacheTileState extends State<_CacheTile> {
  late Future<int> _future = measureAppCacheBytes();
  bool _clearing = false;

  Future<void> _clear() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('Vaciar caché'),
        content: const Text(
          'Se borrarán los archivos temporales de Qbolá. Tus contactos, tu '
          'identidad y tus ajustes no se tocan.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Vaciar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    setState(() => _clearing = true);
    final int freed = await clearAppCache();
    if (!mounted) {
      return;
    }
    setState(() {
      _clearing = false;
      _future = measureAppCacheBytes();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          freed > 0
              ? 'Caché vaciada: ${formatByteSize(freed)} liberados.'
              : 'La caché ya estaba vacía.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<int>(
      future: _future,
      builder: (BuildContext context, AsyncSnapshot<int> snapshot) {
        final int? bytes = snapshot.data;
        return QbolaSettingsTile(
          icon: Icons.cleaning_services_outlined,
          title: 'Caché',
          subtitle: snapshot.hasError
              ? 'No disponible'
              : bytes == null
              ? 'Calculando…'
              : bytes == 0
              ? 'Sin archivos temporales'
              : '${formatByteSize(bytes)} de archivos temporales',
          trailing: _clearing
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : null,
          onTap: _clearing ? null : _clear,
        );
      },
    );
  }
}

/// Diálogo para describir el problema antes de compartirlo.
class _ReportProblemDialog extends StatefulWidget {
  const _ReportProblemDialog();

  @override
  State<_ReportProblemDialog> createState() => _ReportProblemDialogState();
}

class _ReportProblemDialogState extends State<_ReportProblemDialog> {
  final TextEditingController _field = TextEditingController();

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _submit() {
    final String value = _field.text.trim();
    if (value.isEmpty) {
      return;
    }
    Navigator.of(context).pop(value);
  }

  @override
  Widget build(BuildContext context) {
    final bool valid = _field.text.trim().isNotEmpty;
    return AlertDialog(
      title: const Text('Reportar problema'),
      content: TextField(
        controller: _field,
        autofocus: true,
        minLines: 3,
        maxLines: 6,
        textCapitalization: TextCapitalization.sentences,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(
          labelText: '¿Qué pasó?',
          hintText: 'Cuéntanos qué esperabas y qué ocurrió',
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: valid ? _submit : null,
          child: const Text('Compartir'),
        ),
      ],
    );
  }
}

/// Activa (pidiendo un PIN nuevo) o desactiva (con confirmación) el PIN.
Future<void> _togglePin(
  BuildContext context,
  OnboardingController controller,
  bool enable,
) async {
  if (enable) {
    final String? value = await showDialog<String>(
      context: context,
      builder: (BuildContext dialogContext) => const _SetPinDialog(),
    );
    if (value == null || !context.mounted) {
      return;
    }
    await _applyPin(context, controller, Pin(value));
    return;
  }

  final ColorScheme scheme = Theme.of(context).colorScheme;
  final bool? confirmed = await showDialog<bool>(
    context: context,
    builder: (BuildContext dialogContext) => AlertDialog(
      title: const Text('Desactivar PIN'),
      content: const Text(
        'Tu identidad quedará protegida solo por el almacén de claves del '
        'dispositivo. ¿Quieres continuar?',
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: scheme.error,
            foregroundColor: scheme.onError,
          ),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: const Text('Desactivar'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) {
    return;
  }
  await _applyPin(context, controller, null);
}

Future<void> _applyPin(
  BuildContext context,
  OnboardingController controller,
  Pin? pin,
) async {
  final bool ok = await controller.setPin(pin);
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(controller.errorMessage ?? 'No se pudo cambiar el PIN.'),
      ),
    );
  }
}

/// Diálogo para elegir un PIN nuevo.
class _SetPinDialog extends StatefulWidget {
  const _SetPinDialog();

  @override
  State<_SetPinDialog> createState() => _SetPinDialogState();
}

class _SetPinDialogState extends State<_SetPinDialog> {
  final TextEditingController _field = TextEditingController();

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _submit() {
    if (_field.text.length < Pin.minLength) {
      return;
    }
    Navigator.of(context).pop(_field.text);
  }

  @override
  Widget build(BuildContext context) {
    final bool valid = _field.text.length >= Pin.minLength;
    return AlertDialog(
      title: const Text('Activar PIN'),
      content: TextField(
        controller: _field,
        autofocus: true,
        obscureText: true,
        maxLength: Pin.maxLength,
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => _submit(),
        decoration: const InputDecoration(
          labelText: 'PIN',
          hintText: 'Mínimo ${Pin.minLength} caracteres',
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: valid ? _submit : null,
          child: const Text('Activar'),
        ),
      ],
    );
  }
}

/// Etiqueta de la audiencia del relay cercano (C9.7, spec §7).
String _relayAudienceLabel(RelayAudience audience) => switch (audience) {
  RelayAudience.nobody => 'Nadie',
  RelayAudience.contacts => 'Solo mis contactos',
  RelayAudience.approved => 'Solo dispositivos aprobados',
  RelayAudience.ownDevices => 'Solo mis dispositivos',
};

/// Explicación de cada opción de audiencia del relay.
String _relayAudienceDescription(RelayAudience audience) =>
    switch (audience) {
      RelayAudience.nobody => 'Nadie usará este dispositivo como relay',
      RelayAudience.contacts => 'Solo quien ya está en tu lista de contactos',
      RelayAudience.approved => 'Solo dispositivos que apruebes uno a uno',
      RelayAudience.ownDevices => 'Solo tus propios dispositivos',
    };

/// Diálogo para elegir quién puede usar este dispositivo como relay.
Future<void> _pickRelayAudience(
  BuildContext context,
  SettingsController settings,
) async {
  final RelayAudience? chosen = await showDialog<RelayAudience>(
    context: context,
    builder: (BuildContext dialogContext) => SimpleDialog(
      title: const Text('Quién puede usar mi relay'),
      children: <Widget>[
        for (final RelayAudience option in RelayAudience.values)
          SimpleDialogOption(
            onPressed: () => Navigator.of(dialogContext).pop(option),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(
                  Icons.check,
                  size: QbolaSizes.iconMd,
                  color: settings.nearbyRelayAudience == option
                      ? Theme.of(dialogContext).colorScheme.primary
                      : Colors.transparent,
                ),
                const SizedBox(width: QbolaSpacing.md),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(_relayAudienceLabel(option)),
                      const SizedBox(height: QbolaSpacing.xs),
                      Text(
                        _relayAudienceDescription(option),
                        style: Theme.of(dialogContext).textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
  if (chosen != null) {
    await settings.setNearbyRelayAudience(chosen);
  }
}
