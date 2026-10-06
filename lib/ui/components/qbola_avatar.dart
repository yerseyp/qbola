import 'package:flutter/material.dart';
import 'package:qbola/ui/theme/qbola_colors.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Avatar circular de Qbolá.
///
/// Si no hay imagen, muestra las iniciales del nombre sobre un fondo de
/// contenedor del tema (rota entre primario/secundario/terciario según el
/// nombre, de forma determinista). Puede mostrar un punto de presencia.
class QbolaAvatar extends StatelessWidget {
  const QbolaAvatar({
    super.key,
    required this.label,
    this.size = QbolaSizes.avatarMd,
    this.image,
    this.showPresence = false,
    this.isOnline = false,
  });

  /// Nombre o alias del que se derivan las iniciales.
  final String label;

  /// Diámetro del avatar.
  final double size;

  /// Imagen opcional; si es `null` se usan las iniciales.
  final ImageProvider<Object>? image;

  /// Muestra el punto de presencia.
  final bool showPresence;

  /// Estado de presencia; solo relevante si [showPresence] es `true`.
  final bool isOnline;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final QbolaColors qbola = QbolaColors.of(context);

    final Widget circle = ClipOval(
      child: image == null
          ? _initialsAvatar(scheme)
          : Image(
              image: image!,
              width: size,
              height: size,
              fit: BoxFit.cover,
            ),
    );

    if (!showPresence) {
      return SizedBox(width: size, height: size, child: circle);
    }

    final double dot = size * (QbolaSizes.statusDot / QbolaSizes.avatarMd);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          circle,
          Positioned(
            right: -dot * 0.15,
            bottom: -dot * 0.15,
            child: Container(
              width: dot,
              height: dot,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: isOnline ? qbola.online : scheme.outline,
                border: Border.all(color: scheme.surface, width: dot * 0.18),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _initialsAvatar(ColorScheme scheme) {
    final List<Color> backgrounds = <Color>[
      scheme.primaryContainer,
      scheme.secondaryContainer,
      scheme.tertiaryContainer,
    ];
    final List<Color> foregrounds = <Color>[
      scheme.onPrimaryContainer,
      scheme.onSecondaryContainer,
      scheme.onTertiaryContainer,
    ];
    final int index = label.isEmpty
        ? 0
        : label.codeUnits.fold<int>(0, (int sum, int unit) => sum + unit) %
              backgrounds.length;

    return Container(
      width: size,
      height: size,
      color: backgrounds[index],
      alignment: Alignment.center,
      child: Text(
        _initials(label),
        style: TextStyle(
          fontSize: size * 0.38,
          height: 1,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.2,
          color: foregrounds[index],
        ),
      ),
    );
  }

  static String _initials(String label) {
    final List<String> parts = label
        .trim()
        .split(RegExp(r'\s+'))
        .where((String part) => part.isNotEmpty)
        .toList();
    if (parts.isEmpty) {
      return '?';
    }
    if (parts.length == 1) {
      final String only = parts.first;
      return (only.length >= 2 ? only.substring(0, 2) : only).toUpperCase();
    }
    return (parts.first.substring(0, 1) + parts[1].substring(0, 1)).toUpperCase();
  }
}
