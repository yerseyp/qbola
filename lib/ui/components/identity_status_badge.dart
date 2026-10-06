import 'package:flutter/material.dart';
import 'package:qbola/ui/theme/qbola_colors.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Estado de verificación de una identidad, tal como lo percibe el usuario.
///
/// Es un tipo **de UI**: el dominio (`ContactStatus`, `identityChanged`) se
/// traduce a este estado en la capa de pantalla.
enum IdentityVerificationState {
  /// Identidad comprobada criptográficamente.
  verified,

  /// Contacto incorporado pero aún sin verificar en persona.
  pending,

  /// Las claves del contacto cambiaron: requiere re-verificación.
  changed,
}

/// Badge del estado de identidad de un contacto.
///
/// Comunica con una sola mirada *"esta persona está verificada"*, sin exponer
/// criptografía. Es el diferenciador visual de Qbolá.
class IdentityStatusBadge extends StatelessWidget {
  const IdentityStatusBadge({
    super.key,
    required this.state,
    this.compact = false,
    this.showIcon = true,
  });

  /// Estado a mostrar.
  final IdentityVerificationState state;

  /// Versión reducida (una palabra), para filas de lista.
  final bool compact;

  /// Muestra el icono del estado.
  final bool showIcon;

  @override
  Widget build(BuildContext context) {
    final QbolaColors qbola = QbolaColors.of(context);
    final TextTheme textTheme = Theme.of(context).textTheme;
    final _BadgeStyle style = _resolve(state, qbola);

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? QbolaSpacing.sm : QbolaSpacing.md,
        vertical: compact ? QbolaSpacing.hair + QbolaSpacing.xs : QbolaSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: style.background,
        borderRadius: BorderRadius.circular(QbolaRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          if (showIcon) ...<Widget>[
            Icon(style.icon, size: QbolaSizes.iconSm - 4, color: style.iconColor),
            const SizedBox(width: QbolaSpacing.xs),
          ],
          Text(
            compact ? style.shortLabel : style.label,
            style: textTheme.labelMedium?.copyWith(
              color: style.foreground,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  static _BadgeStyle _resolve(
    IdentityVerificationState state,
    QbolaColors qbola,
  ) => switch (state) {
    IdentityVerificationState.verified => _BadgeStyle(
      label: 'Identidad verificada',
      shortLabel: 'Verificado',
      icon: Icons.verified_user,
      iconColor: qbola.verified,
      foreground: qbola.onVerifiedContainer,
      background: qbola.verifiedContainer,
    ),
    IdentityVerificationState.pending => _BadgeStyle(
      label: 'Verificación pendiente',
      shortLabel: 'Pendiente',
      icon: Icons.schedule,
      iconColor: qbola.pending,
      foreground: qbola.onPendingContainer,
      background: qbola.pendingContainer,
    ),
    IdentityVerificationState.changed => _BadgeStyle(
      label: 'Identidad modificada',
      shortLabel: 'Modificada',
      icon: Icons.gpp_maybe,
      iconColor: qbola.identityChanged,
      foreground: qbola.onIdentityChangedContainer,
      background: qbola.identityChangedContainer,
    ),
  };
}

/// Estilo resuelto para un estado de identidad.
final class _BadgeStyle {
  const _BadgeStyle({
    required this.label,
    required this.shortLabel,
    required this.icon,
    required this.iconColor,
    required this.foreground,
    required this.background,
  });

  final String label;
  final String shortLabel;
  final IconData icon;
  final Color iconColor;
  final Color foreground;
  final Color background;
}
