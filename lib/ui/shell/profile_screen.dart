import 'package:flutter/material.dart';
import 'package:qbola/app/conversations_controller.dart';
import 'package:qbola/app/onboarding_controller.dart';
import 'package:qbola/ui/components/identity_status_badge.dart';
import 'package:qbola/ui/components/qbola_avatar.dart';
import 'package:qbola/ui/components/qbola_section.dart';
import 'package:qbola/ui/navigation/qbola_page_transitions.dart';
import 'package:qbola/ui/onboarding/identity_screen.dart';
import 'package:qbola/ui/onboarding/my_qr_screen.dart';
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

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String alias = controller.identity?.alias.value ?? 'Yo';
    final int contactCount = controller.contacts.length;

    return Scaffold(
      appBar: AppBar(title: const Text('Mi perfil')),
      body: ListView(
        padding: const EdgeInsets.only(bottom: QbolaSpacing.xxl),
        children: <Widget>[
          const SizedBox(height: QbolaSpacing.lg),
          Center(child: QbolaAvatar(label: alias, size: QbolaSizes.avatarXl)),
          const SizedBox(height: QbolaSpacing.lg),
          Center(child: Text(alias, style: theme.textTheme.titleLarge)),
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
