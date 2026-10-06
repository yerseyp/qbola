import 'package:flutter/material.dart';
import 'package:qbola/ui/theme/qbola_colors.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Dirección de una burbuja de chat.
enum ChatBubbleDirection {
  /// Mensaje recibido (izquierda, fondo neutro).
  incoming,

  /// Mensaje enviado (derecha, color de marca).
  outgoing,
}

/// Burbuja de mensaje de Qbolá.
///
/// La esquina "de cola" (inferior-izquierda en entrantes, inferior-derecha en
/// salientes) reduce su radio para dar dirección sin usar rabos triangulares.
class ChatBubble extends StatelessWidget {
  const ChatBubble({
    super.key,
    this.message,
    this.content,
    this.direction = ChatBubbleDirection.incoming,
    this.timestamp,
    this.receipt,
    this.maxWidth,
  }) : assert(
         message != null || content != null,
         'la burbuja necesita message o content',
       );

  /// Texto del mensaje. Se ignora si se aporta [content].
  final String? message;

  /// Contenido alternativo al texto (p. ej. un mensaje de voz). Sustituye a
  /// [message] manteniendo la misma burbuja: fondo, esquinas y pie.
  final Widget? content;

  /// Dirección de la burbuja.
  final ChatBubbleDirection direction;

  /// Hora corta mostrada al pie.
  final String? timestamp;

  /// Indicador de estado (p. ej. ✓✓); solo para salientes.
  final Widget? receipt;

  /// Ancho máximo explícito; por defecto 78 % del ancho de pantalla.
  final double? maxWidth;

  @override
  Widget build(BuildContext context) {
    final QbolaColors qbola = QbolaColors.of(context);
    final TextTheme textTheme = Theme.of(context).textTheme;
    final bool outgoing = direction == ChatBubbleDirection.outgoing;

    final Color background = outgoing
        ? qbola.bubbleOutgoing
        : qbola.bubbleIncoming;
    final Color foreground = outgoing
        ? qbola.onBubbleOutgoing
        : qbola.onBubbleIncoming;

    final Radius large = Radius.circular(QbolaRadius.lg);
    final Radius tail = Radius.circular(QbolaRadius.sm);

    return Align(
      alignment: outgoing ? Alignment.centerRight : Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth:
              maxWidth ??
              MediaQuery.sizeOf(context).width * QbolaSizes.bubbleMaxWidthFactor,
        ),
        child: Container(
          padding: const EdgeInsets.symmetric(
            horizontal: QbolaSpacing.lg,
            vertical: QbolaSpacing.md - QbolaSpacing.hair,
          ),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.only(
              topLeft: large,
              topRight: large,
              bottomLeft: outgoing ? large : tail,
              bottomRight: outgoing ? tail : large,
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: <Widget>[
              Align(
                alignment: Alignment.centerLeft,
                child:
                    content ??
                    Text(
                      message ?? '',
                      style: textTheme.bodyLarge?.copyWith(color: foreground),
                    ),
              ),
              if (timestamp != null || receipt != null) ...<Widget>[
                const SizedBox(height: QbolaSpacing.xs),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    if (timestamp != null)
                      Text(
                        timestamp!,
                        style: textTheme.labelSmall?.copyWith(
                          color: foreground.withValues(alpha: 0.72),
                        ),
                      ),
                    if (receipt != null) ...<Widget>[
                      if (timestamp != null)
                        const SizedBox(width: QbolaSpacing.xs),
                      receipt!,
                    ],
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
