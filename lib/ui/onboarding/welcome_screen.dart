import 'package:flutter/material.dart';
import 'package:qbola/app/onboarding_controller.dart';
import 'package:qbola/ui/brand/qbola_logo.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Bienvenida: logo + acceso a la creación de identidad.
class WelcomeScreen extends StatelessWidget {
  const WelcomeScreen({super.key, required this.controller});

  final OnboardingController controller;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final TextTheme textTheme = theme.textTheme;

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(QbolaSpacing.xxl),
          child: Column(
            children: <Widget>[
              const Spacer(),
              const QbolaLogo(size: 180),
              const SizedBox(height: QbolaSpacing.xxl),
              Text(
                'Mensajería privada, sin servidores y sin teléfono ni correo.\n'
                'Tu identidad son tus claves.',
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: controller.beginCreate,
                  child: const Text('Crear identidad'),
                ),
              ),
              const SizedBox(height: QbolaSpacing.sm),
            ],
          ),
        ),
      ),
    );
  }
}
