import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:qbola/app/chat_background_store.dart';
import 'package:qbola/app/settings_controller.dart';
import 'package:qbola/ui/components/qbola_section.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// **Ajustes → Personalizar**: fondo de las conversaciones.
///
/// Ofrece los fondos integrados (en `assets/fondos/`) o una foto personal de
/// la galería. La elección se persiste y se aplica en la pantalla de chat.
class PersonalizeScreen extends StatefulWidget {
  const PersonalizeScreen({super.key});

  @override
  State<PersonalizeScreen> createState() => _PersonalizeScreenState();
}

class _PersonalizeScreenState extends State<PersonalizeScreen> {
  final ImagePicker _picker = ImagePicker();
  bool _saving = false;

  /// Elige una foto de la galería, la guarda y la deja como fondo.
  Future<void> _pickPhoto() async {
    if (_saving) {
      return;
    }
    try {
      final XFile? file = await _picker.pickImage(source: ImageSource.gallery);
      if (file == null || !mounted) {
        return;
      }
      setState(() => _saving = true);
      final Uint8List bytes = await file.readAsBytes();
      final String path = await saveChatBackgroundImage(bytes);
      if (!mounted) {
        return;
      }
      final SettingsController settings = SettingsScope.of(context);
      final String previous = settings.chatBackgroundPath;
      await settings.setChatBackgroundPath(path);
      await settings.setChatBackground(ChatBackground.custom);
      if (previous.isNotEmpty && previous != path) {
        await deleteChatBackgroundImage(previous);
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo usar esa foto: $error')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  /// Quita la foto personal y vuelve a "sin fondo".
  Future<void> _removePhoto(SettingsController settings) async {
    final String previous = settings.chatBackgroundPath;
    await settings.setChatBackground(ChatBackground.none);
    await settings.setChatBackgroundPath('');
    await deleteChatBackgroundImage(previous);
  }

  @override
  Widget build(BuildContext context) {
    final SettingsController settings = SettingsScope.of(context);
    final TextTheme textTheme = Theme.of(context).textTheme;
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final String customPath = settings.chatBackgroundPath;
    final List<ChatBackground> options = <ChatBackground>[
      ChatBackground.none,
      ...ChatBackground.values.where((ChatBackground b) => b.isBuiltIn),
      if (customPath.isNotEmpty) ChatBackground.custom,
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Personalizar')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: QbolaSpacing.lg),
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              QbolaSpacing.lg,
              0,
              QbolaSpacing.lg,
              QbolaSpacing.lg,
            ),
            child: Text(
              'Elige el fondo de tus conversaciones. Puedes usar uno integrado '
              'o una foto tuya.',
              style: textTheme.bodyMedium?.copyWith(
                height: 1.5,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          QbolaSectionCard(
            title: 'Fondo de chat',
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.all(QbolaSpacing.md),
                child: GridView.count(
                  crossAxisCount: 3,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: QbolaSpacing.md,
                  crossAxisSpacing: QbolaSpacing.md,
                  children: <Widget>[
                    for (final ChatBackground option in options)
                      _BackgroundOption(
                        option: option,
                        selected: settings.chatBackground == option,
                        customPath: customPath,
                        onTap: () => settings.setChatBackground(option),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: QbolaSpacing.lg),
          QbolaSectionCard(
            title: 'Tono de llamada',
            children: <Widget>[
              // Se aplica al ringback saliente y al ringtone entrante.
              for (final CallRingtone option in CallRingtone.values)
                ListTile(
                  leading: Icon(
                    settings.callRingtone == option
                        ? Icons.radio_button_checked
                        : Icons.radio_button_unchecked,
                  ),
                  title: Text(option.label),
                  onTap: () => settings.setCallRingtone(option),
                ),
            ],
          ),
          const SizedBox(height: QbolaSpacing.lg),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: QbolaSpacing.lg),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                FilledButton.tonalIcon(
                  onPressed: _saving ? null : _pickPhoto,
                  icon: const Icon(Icons.photo_library_outlined),
                  label: Text(
                    _saving
                        ? 'Guardando…'
                        : customPath.isEmpty
                        ? 'Elegir una foto'
                        : 'Cambiar la foto',
                  ),
                ),
                if (customPath.isNotEmpty) ...<Widget>[
                  const SizedBox(height: QbolaSpacing.sm),
                  TextButton(
                    onPressed: () => _removePhoto(settings),
                    child: const Text('Quitar la foto'),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Vista previa seleccionable de un fondo.
class _BackgroundOption extends StatelessWidget {
  const _BackgroundOption({
    required this.option,
    required this.selected,
    required this.customPath,
    required this.onTap,
  });

  final ChatBackground option;
  final bool selected;
  final String customPath;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return InkWell(
      borderRadius: BorderRadius.circular(QbolaRadius.md),
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(QbolaRadius.md),
          border: Border.all(
            color: selected ? scheme.primary : scheme.outlineVariant,
            width: selected ? 2 : QbolaSizes.hairline,
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: <Widget>[
            _preview(context),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                color: const Color(0x73000000),
                padding: const EdgeInsets.symmetric(
                  vertical: QbolaSpacing.hair,
                  horizontal: QbolaSpacing.xs,
                ),
                child: Text(
                  option.label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(
                    context,
                  ).textTheme.labelSmall?.copyWith(color: Colors.white),
                ),
              ),
            ),
            if (selected)
              Positioned(
                top: QbolaSpacing.xs,
                right: QbolaSpacing.xs,
                child: Container(
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    shape: BoxShape.circle,
                  ),
                  padding: const EdgeInsets.all(2),
                  child: Icon(Icons.check, size: 14, color: scheme.onPrimary),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _preview(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final String? asset = option.asset;
    if (asset != null) {
      return Image.asset(asset, fit: BoxFit.cover);
    }
    if (option == ChatBackground.custom && customPath.isNotEmpty) {
      return Image.file(File(customPath), fit: BoxFit.cover);
    }
    return Container(
      color: scheme.surfaceContainerHighest,
      child: Icon(
        Icons.format_color_reset_outlined,
        color: scheme.onSurfaceVariant,
      ),
    );
  }
}
