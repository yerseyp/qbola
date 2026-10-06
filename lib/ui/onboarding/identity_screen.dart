import 'package:flutter/material.dart';
import 'package:qbola/app/onboarding_controller.dart';
import 'package:qbola/ui/components/identity_status_badge.dart';
import 'package:qbola/ui/components/qbola_avatar.dart';
import 'package:qbola/ui/components/qbola_section.dart';
import 'package:qbola/ui/components/qbola_value.dart';
import 'package:qbola/ui/navigation/qbola_page_transitions.dart';
import 'package:qbola/ui/onboarding/my_qr_screen.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// "Mi identidad": alias, estado, claves públicas y seguridad.
class IdentityScreen extends StatelessWidget {
  const IdentityScreen({super.key, required this.controller});

  final OnboardingController controller;

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    final identity = controller.identity;
    final card = controller.card;
    if (identity == null || card == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Mi identidad')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: QbolaSpacing.lg),
          children: <Widget>[
            Center(
              child: QbolaAvatar(
                label: identity.alias.value,
                size: QbolaSizes.avatarXl,
              ),
            ),
            const SizedBox(height: QbolaSpacing.lg),
            Center(
              child: Text(identity.alias.value, style: textTheme.titleLarge),
            ),
            const SizedBox(height: QbolaSpacing.sm),
            const Center(
              child: IdentityStatusBadge(
                state: IdentityVerificationState.verified,
              ),
            ),
            const SizedBox(height: QbolaSpacing.xxl),
            QbolaSectionCard(
              title: 'Claves públicas',
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.all(QbolaSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      QbolaLabeledValue(
                        label: 'ID de Qbolá',
                        value: identity.id.value,
                      ),
                      const SizedBox(height: QbolaSpacing.lg),
                      QbolaLabeledValue(
                        label: 'Huella digital',
                        value: card.fingerprint.value,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: QbolaSpacing.lg),
            const QbolaSectionCard(
              title: 'Seguridad',
              children: <Widget>[
                QbolaSettingsTile(
                  icon: Icons.link,
                  title: 'Identidad vinculada',
                  subtitle: 'Clave de firma y clave de intercambio',
                ),
                QbolaSettingsTile(
                  icon: Icons.verified_user,
                  title: 'Clave verificada',
                  subtitle: 'Tu identidad está lista para usarse',
                ),
              ],
            ),
            const SizedBox(height: QbolaSpacing.xxl),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: QbolaSpacing.lg),
              child: FilledButton.icon(
                onPressed: () => Navigator.of(context).push(
                  QbolaPageRoute<void>(
                    builder: (_) => MyQrScreen(controller: controller),
                  ),
                ),
                icon: const Icon(Icons.qr_code_2),
                label: const Text('Ver mi QR'),
              ),
            ),
            const SizedBox(height: QbolaSpacing.lg),
          ],
        ),
      ),
    );
  }
}
