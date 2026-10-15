import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:qbola/app/conversations_controller.dart';
import 'package:qbola/app/onboarding_controller.dart';
import 'package:qbola/app/profile_photo_controller.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/profile_photo.dart';
import 'package:qbola/ui/components/identity_status_badge.dart';
import 'package:qbola/ui/components/qbola_avatar.dart';
import 'package:qbola/ui/components/qbola_section.dart';
import 'package:qbola/ui/navigation/qbola_page_transitions.dart';
import 'package:qbola/ui/onboarding/identity_screen.dart';
import 'package:qbola/ui/onboarding/my_qr_screen.dart';
import 'package:qbola/ui/settings/name_screen.dart';
import 'package:qbola/ui/settings/settings_screen.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Perfil ("Yo"): identidad, QR, contactos y acceso a Ajustes.
///
/// Antes era una pestaña del navbar; ahora se abre desde el menú de tres puntos
/// (⋮) de la barra superior.
class ProfileScreen extends StatelessWidget {
  const ProfileScreen({
    super.key,
    required this.controller,
    required this.conversations,
    required this.onOpenContacts,
  });

  final OnboardingController controller;

  /// Conversaciones locales; se pasan a Ajustes para gestionar Descargas.
  final ConversationsController conversations;

  /// Lleva a la pestaña Contactos.
  final VoidCallback onOpenContacts;

  /// Abre la edición de la **foto de perfil** desde el propio avatar.
  void _openPhotoSheet(BuildContext context, OnboardingController controller) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (_) => _ProfilePhotoSheet(controller: controller),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String alias = controller.name ?? 'Yo';
    final int contactCount = controller.contacts.length;

    return Scaffold(
      appBar: AppBar(title: const Text('Mi perfil')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: QbolaSpacing.xxl),
        children: <Widget>[
          const SizedBox(height: QbolaSpacing.lg),
          ListenableBuilder(
            listenable: controller.profilePhoto,
            builder: (BuildContext context, Widget? _) {
              final Uint8List? photo = controller.profilePhoto.photo;
              return Center(
                child: _EditableAvatar(
                  label: alias,
                  image: photo == null ? null : MemoryImage(photo),
                  onTap: () => _openPhotoSheet(context, controller),
                ),
              );
            },
          ),
          const SizedBox(height: QbolaSpacing.lg),
          Center(child: Text(alias, style: theme.textTheme.titleLarge)),
          const SizedBox(height: QbolaSpacing.xs),
          // El nombre es también el @usuario: se muestra el estado en vivo.
          ListenableBuilder(
            listenable: controller.username,
            builder: (BuildContext context, Widget? _) {
              final bool published = controller.username.hasUsername;
              return Center(
                child: Text(
                  published
                      ? (controller.username.discoverable
                            ? '@$alias · visible en las búsquedas'
                            : '@$alias · oculto en las búsquedas')
                      : '@$alias · sin publicar',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: QbolaSpacing.sm),
          const Center(
            child: IdentityStatusBadge(
              state: IdentityVerificationState.verified,
            ),
          ),
          const SizedBox(height: QbolaSpacing.xxl),
          QbolaSectionCard(
            title: 'Cuenta',
            children: <Widget>[
              QbolaSettingsTile(
                icon: Icons.alternate_email,
                title: 'Mi nombre',
                subtitle: 'Tu @usuario y tu visibilidad',
                onTap: () => Navigator.of(context).push(
                  QbolaPageRoute<void>(
                    builder: (_) => NameScreen(controller: controller),
                  ),
                ),
              ),
              QbolaSettingsTile(
                icon: Icons.badge_outlined,
                title: 'Mi identidad',
                subtitle: 'Claves públicas y huella digital',
                onTap: () => Navigator.of(context).push(
                  QbolaPageRoute<void>(
                    builder: (_) => IdentityScreen(controller: controller),
                  ),
                ),
              ),
              QbolaSettingsTile(
                icon: Icons.qr_code_2,
                title: 'Mi QR',
                subtitle: 'Comparte tu identidad',
                onTap: () => Navigator.of(context).push(
                  QbolaPageRoute<void>(
                    builder: (_) => MyQrScreen(controller: controller),
                  ),
                ),
              ),
              QbolaSettingsTile(
                icon: Icons.people_outline,
                title: 'Contactos',
                subtitle: contactCount == 1
                    ? '1 contacto'
                    : '$contactCount contactos',
                onTap: onOpenContacts,
              ),
            ],
          ),
          const SizedBox(height: QbolaSpacing.lg),
          QbolaSectionCard(
            title: 'Aplicación',
            children: <Widget>[
              QbolaSettingsTile(
                icon: Icons.settings_outlined,
                title: 'Ajustes',
                subtitle: 'Apariencia, privacidad y más',
                onTap: () => Navigator.of(context).push(
                  QbolaPageRoute<void>(
                    builder: (_) => SettingsScreen(
                      controller: controller,
                      conversations: conversations,
                      onOpenContacts: onOpenContacts,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Avatar del perfil con un botón de cámara: al tocarlo se abre la edición de la
/// foto (elegir, cambiar, quitar y elegir quién la ve).
class _EditableAvatar extends StatelessWidget {
  const _EditableAvatar({
    required this.label,
    required this.onTap,
    this.image,
  });

  final String label;
  final ImageProvider<Object>? image;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: 'Cambiar mi foto de perfil',
      child: InkWell(
        onTap: onTap,
        customBorder: const CircleBorder(),
        child: Stack(
          clipBehavior: Clip.none,
          children: <Widget>[
            QbolaAvatar(
              label: label,
              size: QbolaSizes.avatarXl,
              image: image,
            ),
            Positioned(
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: scheme.primary,
                  shape: BoxShape.circle,
                  border: Border.all(color: scheme.surface, width: 2),
                ),
                child: Icon(
                  Icons.photo_camera,
                  size: 16,
                  color: scheme.onPrimary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Hoja inferior para editar la **foto de perfil** y su visibilidad (FASE B).
///
/// La entrega es **automática** (la orquesta el shell): aquí solo se elige la
/// foto y **a quién** se comparte. Ver `docs/username-discovery.md` §23.
class _ProfilePhotoSheet extends StatefulWidget {
  const _ProfilePhotoSheet({required this.controller});

  final OnboardingController controller;

  @override
  State<_ProfilePhotoSheet> createState() => _ProfilePhotoSheetState();
}

class _ProfilePhotoSheetState extends State<_ProfilePhotoSheet> {
  final ImagePicker _picker = ImagePicker();
  bool _busy = false;

  ProfilePhotoController get _photo => widget.controller.profilePhoto;

  void _snack(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  /// Elige una imagen de la galería y la guarda como foto de perfil.
  Future<void> _pick() async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      final XFile? file = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 512,
        maxHeight: 512,
        imageQuality: 80,
      );
      if (file == null) {
        return;
      }
      final Uint8List bytes = await file.readAsBytes();
      if (bytes.isEmpty) {
        return;
      }
      if (bytes.length > kProfilePhotoMaxBytes) {
        _snack('La imagen es demasiado grande (máximo 2 MB).');
        return;
      }
      await _photo.setPhoto(bytes);
      if (mounted) {
        _snack('Foto actualizada. Se comparte sola con tus contactos.');
      }
    } catch (error) {
      _snack('No se pudo leer la imagen: $error');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  Future<void> _remove() async {
    await _photo.removePhoto();
    _snack('Foto de perfil quitada.');
  }

  /// Elige quién puede ver mi foto.
  Future<void> _pickVisibility() async {
    final PhotoVisibility? chosen = await showDialog<PhotoVisibility>(
      context: context,
      builder: (BuildContext dialogContext) => SimpleDialog(
        title: const Text('Quién puede ver mi foto'),
        children: <Widget>[
          for (final PhotoVisibility option in PhotoVisibility.values)
            SimpleDialogOption(
              onPressed: () => Navigator.of(dialogContext).pop(option),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Icon(
                    Icons.check,
                    size: QbolaSizes.iconMd,
                    color: _photo.visibility == option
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
    if (chosen == null) {
      return;
    }
    await _photo.setVisibility(chosen);
    if (chosen == PhotoVisibility.selected) {
      await _pickSelectedContacts();
    }
  }

  /// Elige uno a uno los contactos que reciben la foto.
  Future<void> _pickSelectedContacts() async {
    final List<Contact> contacts = widget.controller.contacts;
    final Set<String> chosen = Set<String>.from(_photo.selectedContacts);
    await showDialog<void>(
      context: context,
      builder: (BuildContext dialogContext) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setLocal) => AlertDialog(
          title: const Text('Elegir contactos'),
          content: SizedBox(
            width: 340,
            child: contacts.isEmpty
                ? const Text('Todavía no tenés contactos.')
                : ListView(
                    shrinkWrap: true,
                    children: <Widget>[
                      for (final Contact contact in contacts)
                        CheckboxListTile(
                          value: chosen.contains(contact.id.value),
                          onChanged: (bool? value) => setLocal(() {
                            if (value == true) {
                              chosen.add(contact.id.value);
                            } else {
                              chosen.remove(contact.id.value);
                            }
                          }),
                          contentPadding: EdgeInsets.zero,
                          controlAffinity: ListTileControlAffinity.leading,
                          title: Text(contact.alias.value),
                        ),
                    ],
                  ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Listo'),
            ),
          ],
        ),
      ),
    );
    await _photo.setSelectedContacts(chosen);
  }

  String _visibilitySummary() {
    final PhotoVisibility value = _photo.visibility;
    if (value == PhotoVisibility.selected) {
      return '${value.label} · ${_photo.selectedContacts.length}';
    }
    return value.label;
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    return SafeArea(
      child: ListenableBuilder(
        listenable: _photo,
        builder: (BuildContext context, Widget? _) {
          final Uint8List? bytes = _photo.photo;
          return Padding(
            padding: const EdgeInsets.fromLTRB(
              QbolaSpacing.lg,
              0,
              QbolaSpacing.lg,
              QbolaSpacing.lg,
            ),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  Center(
                    child: QbolaAvatar(
                      label: widget.controller.name ?? 'Yo',
                      size: QbolaSizes.avatarXl,
                      image: bytes == null ? null : MemoryImage(bytes),
                    ),
                  ),
                  const SizedBox(height: QbolaSpacing.lg),
                  FilledButton.icon(
                    onPressed: _busy ? null : _pick,
                    icon: Icon(
                      bytes == null ? Icons.add_photo_alternate : Icons.edit,
                    ),
                    label: Text(bytes == null ? 'Elegir foto' : 'Cambiar foto'),
                  ),
                  if (bytes != null) ...<Widget>[
                    const SizedBox(height: QbolaSpacing.sm),
                    OutlinedButton(
                      onPressed: _busy ? null : _remove,
                      child: const Text('Quitar foto'),
                    ),
                  ],
                  const SizedBox(height: QbolaSpacing.lg),
                  QbolaSettingsTile(
                    icon: Icons.visibility_outlined,
                    title: 'Quién puede ver mi foto',
                    subtitle: _visibilitySummary(),
                    onTap: _busy ? null : _pickVisibility,
                  ),
                  if (_photo.visibility == PhotoVisibility.selected)
                    QbolaSettingsTile(
                      icon: Icons.checklist,
                      title: 'Elegir contactos',
                      subtitle: _photo.selectedContacts.isEmpty
                          ? 'Ninguno elegido'
                          : '${_photo.selectedContacts.length} elegidos',
                      onTap: _busy ? null : _pickSelectedContacts,
                    ),
                  const SizedBox(height: QbolaSpacing.sm),
                  Text(
                    'Tu foto se envía cifrada y de forma automática a los '
                    'contactos que correspondan según la visibilidad.',
                    style: textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}
