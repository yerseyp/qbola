import 'package:flutter/material.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Bloque de una pantalla informativa: subtítulo + cuerpo de texto.
class InfoSection {
  const InfoSection({required this.title, required this.body});

  /// Subtítulo del bloque.
  final String title;

  /// Texto del bloque (párrafos separados por saltos de línea).
  final String body;
}

/// Pantalla informativa de solo lectura.
///
/// Se reutiliza para el Centro de ayuda, la Información de seguridad y los
/// textos legales (Términos y Privacidad). No define colores propios: usa el
/// tema como el resto de la app.
class InfoScreen extends StatelessWidget {
  const InfoScreen({
    super.key,
    required this.title,
    required this.sections,
  });

  final String title;
  final List<InfoSection> sections;

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text(title)),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(
            QbolaSpacing.lg,
            QbolaSpacing.lg,
            QbolaSpacing.lg,
            QbolaSpacing.xxl,
          ),
          children: <Widget>[
            for (final InfoSection section in sections)
              Padding(
                padding: const EdgeInsets.only(bottom: QbolaSpacing.xxl),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(section.title, style: textTheme.titleSmall),
                    const SizedBox(height: QbolaSpacing.sm),
                    Text(
                      section.body,
                      style: textTheme.bodyMedium?.copyWith(
                        height: 1.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
