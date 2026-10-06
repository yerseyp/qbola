import 'package:flutter/material.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Cabecera de sección con acción opcional a la derecha.
class QbolaSectionHeader extends StatelessWidget {
  const QbolaSectionHeader({super.key, required this.title, this.action});

  /// Título de la sección.
  final String title;

  /// Acción opcional (p. ej. "Ver todo").
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        QbolaSpacing.lg,
        QbolaSpacing.lg,
        QbolaSpacing.lg,
        QbolaSpacing.sm,
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Text(
              title,
              style: textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w600,
                letterSpacing: 0.4,
              ),
            ),
          ),
          ?action,
        ],
      ),
    );
  }
}

/// Tarjeta de sección: agrupa filas separadas por divisores finos.
///
/// Sustituye al patrón de "tarjeta dentro de tarjeta": una sola superficie
/// con filas internas.
class QbolaSectionCard extends StatelessWidget {
  const QbolaSectionCard({super.key, this.title, this.footer, required this.children});

  /// Título opcional mostrado encima de la tarjeta.
  final String? title;

  /// Pie de apoyo mostrado debajo de la tarjeta.
  final String? footer;

  /// Filas de la tarjeta.
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    final List<Widget> rows = <Widget>[];
    for (int i = 0; i < children.length; i++) {
      rows.add(children[i]);
      if (i < children.length - 1) {
        rows.add(
          Divider(
            height: QbolaSizes.hairline,
            thickness: QbolaSizes.hairline,
            indent: QbolaSpacing.lg,
            endIndent: QbolaSpacing.lg,
            color: scheme.outlineVariant,
          ),
        );
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        if (title != null) QbolaSectionHeader(title: title!),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: QbolaSpacing.lg),
          child: Container(
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              color: scheme.surfaceContainer,
              borderRadius: BorderRadius.circular(QbolaRadius.lg),
            ),
            child: Column(children: rows),
          ),
        ),
        if (footer != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(
              QbolaSpacing.lg,
              QbolaSpacing.sm,
              QbolaSpacing.lg,
              0,
            ),
            child: Text(footer!, style: textTheme.bodySmall),
          ),
      ],
    );
  }
}

/// Fila de ajuste: icono opcional + título + subtítulo + trailing.
class QbolaSettingsTile extends StatelessWidget {
  const QbolaSettingsTile({
    super.key,
    required this.title,
    this.subtitle,
    this.icon,
    this.trailing,
    this.onTap,
    this.destructive = false,
  });

  /// Etiqueta principal.
  final String title;

  /// Descripción secundaria.
  final String? subtitle;

  /// Icono inicial.
  final IconData? icon;

  /// Elemento final; por defecto muestra un chevron si hay [onTap].
  final Widget? trailing;

  /// Acción al tocar.
  final VoidCallback? onTap;

  /// Pinta título e icono en color de error (acciones destructivas).
  final bool destructive;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final Color titleColor = destructive ? scheme.error : scheme.onSurface;
    final Color iconColor = destructive ? scheme.error : scheme.onSurfaceVariant;

    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: QbolaSpacing.lg,
          vertical: QbolaSpacing.md,
        ),
        child: Row(
          children: <Widget>[
            if (icon != null) ...<Widget>[
              Icon(icon, size: QbolaSizes.iconMd, color: iconColor),
              const SizedBox(width: QbolaSpacing.md),
            ],
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(title, style: textTheme.bodyLarge?.copyWith(color: titleColor)),
                  if (subtitle != null) ...<Widget>[
                    const SizedBox(height: QbolaSpacing.hair),
                    Text(subtitle!, style: textTheme.bodySmall),
                  ],
                ],
              ),
            ),
            const SizedBox(width: QbolaSpacing.md),
            trailing ??
                (onTap == null
                    ? const SizedBox.shrink()
                    : Icon(
                        Icons.chevron_right,
                        size: QbolaSizes.iconMd,
                        color: scheme.onSurfaceVariant,
                      )),
          ],
        ),
      ),
    );
  }
}
