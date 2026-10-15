import 'package:flutter/material.dart';
import 'package:qbola/domain/contact/contact_card_codec.dart';
import 'package:qbola/ui/components/chat_bubble.dart';
import 'package:qbola/ui/components/qbola_avatar.dart';
import 'package:qbola/ui/theme/qbola_colors.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Burbuja de un **contacto compartido** dentro de la conversación.
///
/// Si el cuerpo es un contacto de Qbolá (`qbola:contact:…`) se dibuja como
/// **tarjeta**: avatar + nombre y dos acciones (abrir conversación y añadirlo a
/// los contactos). Si no, se dibuja como texto normal (compatibilidad con
/// mensajes antiguos).
class ContactMessageBubble extends StatelessWidget {
  const ContactMessageBubble({
    super.key,
    required this.direction,
    required this.text,
    required this.timestamp,
    required this.alreadyAdded,
    required this.onAdd,
    required this.onMessage,
    this.receipt,
    this.quote,
  });

  final ChatBubbleDirection direction;
  final String text;
  final String? timestamp;

  /// `true` si ese contacto ya está en la lista de contactos.
  final bool alreadyAdded;

  /// Añade el contacto compartido a la lista de contactos.
  final VoidCallback onAdd;

  /// Abre una conversación con el contacto compartido.
  final VoidCallback onMessage;

  final Widget? receipt;
  final Widget? quote;

  /// Ancho mínimo de la tarjeta: mantiene el tamaño estable aunque cambie la
  /// etiqueta de las acciones (p. ej. «Añadir a contactos» → «En tus contactos»).
  static const double _minWidth = 214;

  @override
  Widget build(BuildContext context) {
    final SharedContact? shared = ContactCardCodec().decodeOrNull(text);
    if (shared == null) {
      // Cuerpo no reconocido: se muestra como texto (nada se pierde).
      return ChatBubble(
        message: text,
        direction: direction,
        timestamp: timestamp,
        receipt: receipt,
        quote: quote,
      );
    }
    final QbolaColors qbola = QbolaColors.of(context);
    final bool outgoing = direction == ChatBubbleDirection.outgoing;
    final Color foreground = outgoing
        ? qbola.onBubbleOutgoing
        : qbola.onBubbleIncoming;

    return ChatBubble(
      direction: direction,
      timestamp: timestamp,
      receipt: receipt,
      quote: quote,
      content: Semantics(
        label: 'Contacto ${shared.alias.value}',
        child: ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: _minWidth,
            maxWidth: 260,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              QbolaAvatar(label: shared.alias.value),
              const SizedBox(width: QbolaSpacing.sm),
              Flexible(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      shared.alias.value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: foreground,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Contacto de Qbolá',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: foreground.withValues(alpha: 0.75),
                      ),
                    ),
                    const SizedBox(height: QbolaSpacing.sm),
                    // Acciones apiladas (una por línea): el alto de la tarjeta
                    // no cambia al variar la etiqueta.
                    _pill(
                      context,
                      foreground,
                      icon: Icons.chat_bubble_outline,
                      label: 'Enviar mensaje',
                      onTap: onMessage,
                    ),
                    const SizedBox(height: QbolaSpacing.xs),
                    _pill(
                      context,
                      foreground,
                      icon: alreadyAdded
                          ? Icons.check_circle_outline
                          : Icons.person_add_alt_1_outlined,
                      label: alreadyAdded
                          ? 'En tus contactos'
                          : 'Añadir a contactos',
                      onTap: alreadyAdded ? null : onAdd,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _pill(
    BuildContext context,
    Color foreground, {
    required IconData icon,
    required String label,
    required VoidCallback? onTap,
  }) => InkWell(
    onTap: onTap,
    borderRadius: BorderRadius.circular(QbolaRadius.pill),
    child: Container(
      padding: const EdgeInsets.symmetric(
        horizontal: QbolaSpacing.sm,
        vertical: QbolaSpacing.xs,
      ),
      decoration: BoxDecoration(
        color: foreground.withValues(alpha: onTap == null ? 0.08 : 0.14),
        borderRadius: BorderRadius.circular(QbolaRadius.pill),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 16, color: foreground),
          const SizedBox(width: QbolaSpacing.xs),
          Text(
            label,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: foreground,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    ),
  );
}
