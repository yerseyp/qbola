import 'package:flutter/material.dart';
import 'package:qbola/ui/components/identity_status_badge.dart';
import 'package:qbola/ui/components/qbola_avatar.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Fila base de Qbolá: leading + título + subtítulo + trailing, con ripple.
///
/// Es la primitiva sobre la que se construyen [QbolaChatTile] y
/// [QbolaContactTile]. Usa widgets en título/subtítulo para dar libertad a
/// cada pantalla.
class QbolaListTile extends StatelessWidget {
  const QbolaListTile({
    super.key,
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.onTap,
    this.onLongPress,
    this.selected = false,
    this.dense = false,
  });

  /// Título de la fila.
  final Widget title;

  /// Línea secundaria opcional.
  final Widget? subtitle;

  /// Elemento inicial (normalmente un [QbolaAvatar]).
  final Widget? leading;

  /// Elemento final (hora, contador, chevron…).
  final Widget? trailing;

  /// Acción al tocar.
  final VoidCallback? onTap;

  /// Acción al mantener pulsado.
  final VoidCallback? onLongPress;

  /// Resalta la fila como seleccionada.
  final bool selected;

  /// Reduce el espacio vertical (filas densas).
  final bool dense;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return Material(
      color: selected
          ? scheme.primary.withValues(alpha: 0.10)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(QbolaRadius.md),
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(QbolaRadius.md),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: QbolaSpacing.lg,
            vertical: dense ? QbolaSpacing.sm : QbolaSpacing.md,
          ),
          child: Row(
            children: <Widget>[
              if (leading != null) ...<Widget>[
                leading!,
                const SizedBox(width: QbolaSpacing.md),
              ],
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    title,
                    if (subtitle != null) ...<Widget>[
                      const SizedBox(height: QbolaSpacing.hair),
                      subtitle!,
                    ],
                  ],
                ),
              ),
              if (trailing != null) ...<Widget>[
                const SizedBox(width: QbolaSpacing.md),
                trailing!,
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Fila de conversación: avatar + nombre + último mensaje + hora/no leídos.
class QbolaChatTile extends StatelessWidget {
  const QbolaChatTile({
    super.key,
    required this.name,
    required this.preview,
    this.time,
    this.unreadCount = 0,
    this.isOnline = false,
    this.avatarImage,
    this.onTap,
  });

  /// Nombre del contacto o del chat.
  final String name;

  /// Último mensaje o borrador.
  final String preview;

  /// Hora corta (p. ej. `16:32`).
  final String? time;

  /// Mensajes no leídos; `0` oculta el contador.
  final int unreadCount;

  /// Muestra el punto de presencia en línea.
  final bool isOnline;

  /// Imagen opcional del avatar.
  final ImageProvider<Object>? avatarImage;

  /// Acción al tocar.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    // Una conversación con mensajes sin leer se lee "más fuerte": nombre y
    // última línea en negrita y a color pleno, para que destaque sin recurrir
    // a colores estridentes.
    final bool unread = unreadCount > 0;

    return QbolaListTile(
      onTap: onTap,
      leading: QbolaAvatar(
        label: name,
        image: avatarImage,
        showPresence: isOnline,
        isOnline: isOnline,
      ),
      title: Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: textTheme.titleMedium?.copyWith(
          fontWeight: unread ? FontWeight.w700 : null,
        ),
      ),
      subtitle: Text(
        preview,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: textTheme.bodyMedium?.copyWith(
          color: unread ? scheme.onSurface : scheme.onSurfaceVariant,
          fontWeight: unread ? FontWeight.w600 : null,
        ),
      ),
      trailing: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          if (time != null)
            Text(
              time!,
              style: textTheme.labelSmall?.copyWith(
                color: unread ? scheme.primary : scheme.onSurfaceVariant,
                fontWeight: unread ? FontWeight.w700 : null,
              ),
            ),
          if (unreadCount > 0) ...<Widget>[
            const SizedBox(height: QbolaSpacing.xs),
            _UnreadBadge(count: unreadCount),
          ],
        ],
      ),
    );
  }
}

/// Fila de contacto: avatar + nombre + estado de identidad (o subtítulo).
class QbolaContactTile extends StatelessWidget {
  const QbolaContactTile({
    super.key,
    required this.name,
    this.verification,
    this.subtitle,
    this.avatarImage,
    this.isOnline = false,
    this.onTap,
  });

  /// Nombre del contacto.
  final String name;

  /// Estado de identidad; si es `null` se muestra [subtitle].
  final IdentityVerificationState? verification;

  /// Subtítulo alternativo cuando no hay estado de identidad.
  final String? subtitle;

  /// Imagen opcional del avatar.
  final ImageProvider<Object>? avatarImage;

  /// Muestra el punto de presencia en línea sobre el avatar.
  final bool isOnline;

  /// Acción al tocar.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final IdentityVerificationState? state = verification;

    return QbolaListTile(
      onTap: onTap,
      leading: QbolaAvatar(
        label: name,
        image: avatarImage,
        showPresence: isOnline,
        isOnline: isOnline,
      ),
      title: Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: textTheme.titleMedium,
      ),
      subtitle: state != null
          ? Padding(
              padding: const EdgeInsets.only(top: QbolaSpacing.xs),
              child: Align(
                alignment: Alignment.centerLeft,
                child: IdentityStatusBadge(state: state, compact: true),
              ),
            )
          : subtitle == null
          ? null
          : Text(
              subtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: textTheme.bodyMedium?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
    );
  }
}

/// Contador de mensajes no leídos.
class _UnreadBadge extends StatelessWidget {
  const _UnreadBadge({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final String label = count > 99 ? '99+' : '$count';

    return Container(
      constraints: const BoxConstraints(minWidth: QbolaSpacing.xl),
      padding: const EdgeInsets.symmetric(
        horizontal: QbolaSpacing.sm - QbolaSpacing.xs,
        vertical: QbolaSpacing.hair,
      ),
      decoration: BoxDecoration(
        color: scheme.primary,
        borderRadius: BorderRadius.circular(QbolaRadius.pill),
      ),
      alignment: Alignment.center,
      child: Text(
        label,
        style: textTheme.labelSmall?.copyWith(
          color: scheme.onPrimary,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
