import 'package:flutter/material.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';
import 'package:qbola/ui/theme/qbola_typography.dart';

/// Etiqueta + valor seleccionable, para ID y huellas digitales.
///
/// El valor se muestra en monoespaciada para poder compararlo carácter a
/// carácter (verificación en persona).
class QbolaLabeledValue extends StatelessWidget {
  const QbolaLabeledValue({
    super.key,
    required this.label,
    required this.value,
    this.mono = true,
  });

  /// Etiqueta del dato (p. ej. "ID de Qbolá").
  final String label;

  /// Valor a mostrar (p. ej. `7F92…A81C`).
  final String value;

  /// Usa fuente monoespaciada para el valor.
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(label, style: textTheme.labelMedium),
        const SizedBox(height: QbolaSpacing.hair),
        SelectableText(
          value,
          style: mono
              ? QbolaTypography.mono(scheme, fontSize: 14)
              : textTheme.bodyMedium,
        ),
      ],
    );
  }
}
