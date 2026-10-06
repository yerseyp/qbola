import 'package:flutter/material.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Estado vacío de Qbolá: icono, título, mensaje y acción opcional.
///
/// Se usa en listas sin contenido (sin chats, sin contactos, sin resultados).
class QbolaEmptyState extends StatelessWidget {
  const QbolaEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.action,
  });

  /// Icono representativo.
  final IconData icon;

  /// Título principal.
  final String title;

  /// Texto explicativo.
  final String? message;

  /// Acción sugerida (botón o enlace).
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(QbolaSpacing.xxxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Container(
              width: QbolaSizes.iconXl * 2,
              height: QbolaSizes.iconXl * 2,
              decoration: BoxDecoration(
                color: scheme.surfaceContainerHigh,
                shape: BoxShape.circle,
              ),
              child: Icon(
                icon,
                size: QbolaSizes.iconXl,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: QbolaSpacing.xl),
            Text(
              title,
              textAlign: TextAlign.center,
              style: textTheme.titleMedium,
            ),
            if (message != null) ...<Widget>[
              const SizedBox(height: QbolaSpacing.sm),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
            if (action != null) ...<Widget>[
              const SizedBox(height: QbolaSpacing.xxl),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}
