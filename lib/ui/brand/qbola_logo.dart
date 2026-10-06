import 'package:flutter/material.dart';

/// Logo de marca de Qbolá: el nombre, sin fondo.
///
/// El PNG (1024²) se declara en `pubspec.yaml`; el `.webp` original y el
/// conversor viven en `assets/branding/` y `tool/`. Ver `docs/qbola-1-0-ui-ux.md`
/// §9.1.
class QbolaLogo extends StatelessWidget {
  const QbolaLogo({super.key, this.size = 160});

  final double size;

  @override
  Widget build(BuildContext context) {
    // El wordmark viene en blanco (para el splash sobre negro). Se tiñe con el
    // color del texto del tema para que se vea completo en claro y en oscuro.
    return Image.asset(
      'assets/branding/qbola-wordmark.png',
      width: size,
      height: size,
      fit: BoxFit.contain,
      color: Theme.of(context).colorScheme.onSurface,
      colorBlendMode: BlendMode.srcIn,
      filterQuality: FilterQuality.high,
    );
  }
}
