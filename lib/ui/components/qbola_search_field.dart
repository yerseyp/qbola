import 'package:flutter/material.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Campo de búsqueda de Qbolá.
///
/// Redondeado, relleno, con icono de lupa y botón de limpiar que aparece
/// cuando hay texto. La forma y el relleno provienen del tema.
class QbolaSearchField extends StatefulWidget {
  const QbolaSearchField({
    super.key,
    this.controller,
    this.hintText = 'Buscar',
    this.onChanged,
    this.onSubmitted,
    this.onTap,
    this.readOnly = false,
    this.enabled = true,
    this.autofocus = false,
  });

  /// Controlador externo opcional.
  final TextEditingController? controller;

  /// Texto de ayuda.
  final String hintText;

  /// Cambios de texto.
  final ValueChanged<String>? onChanged;

  /// Envío del texto.
  final ValueChanged<String>? onSubmitted;

  /// Toque sobre el campo (útil con [readOnly] para abrir otra pantalla).
  final VoidCallback? onTap;

  /// Solo lectura.
  final bool readOnly;

  /// Habilita o deshabilita el campo.
  final bool enabled;

  /// Enfoca automáticamente al montar.
  final bool autofocus;

  @override
  State<QbolaSearchField> createState() => _QbolaSearchFieldState();
}

class _QbolaSearchFieldState extends State<QbolaSearchField> {
  late final TextEditingController _controller =
      widget.controller ?? TextEditingController();
  bool _ownsController = false;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
  }

  @override
  void dispose() {
    if (_ownsController) {
      _controller.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _controller,
      builder: (BuildContext context, TextEditingValue value, Widget? _) {
        final bool hasText = value.text.isNotEmpty;
        return TextField(
          controller: _controller,
          enabled: widget.enabled,
          readOnly: widget.readOnly,
          autofocus: widget.autofocus,
          onChanged: widget.onChanged,
          onSubmitted: widget.onSubmitted,
          onTap: widget.onTap,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: widget.hintText,
            isDense: true,
            prefixIcon: const Icon(Icons.search, size: QbolaSizes.iconMd),
            suffixIcon: hasText && !widget.readOnly
                ? IconButton(
                    icon: const Icon(Icons.close, size: QbolaSizes.iconSm),
                    tooltip: 'Limpiar',
                    onPressed: () {
                      _controller.clear();
                      widget.onChanged?.call('');
                    },
                  )
                : null,
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(QbolaRadius.pill),
              borderSide: BorderSide.none,
            ),
          ),
        );
      },
    );
  }
}
