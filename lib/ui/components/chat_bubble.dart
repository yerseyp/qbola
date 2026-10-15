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
///
/// Es deliberadamente **compacta**: padding reducido y, en los mensajes de solo
/// texto, la hora y los checks se integran en la misma línea que el texto
/// cuando caben; si no, caen a la esquina inferior derecha. Ver [QbolaChat].
class ChatBubble extends StatelessWidget {
  const ChatBubble({
    super.key,
    this.message,
    this.content,
    this.direction = ChatBubbleDirection.incoming,
    this.timestamp,
    this.receipt,
    this.quote,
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

  /// Cita (responder) mostrada sobre el contenido, o `null` si no es una cita.
  final Widget? quote;

  /// Ancho máximo explícito; por defecto 82 % del ancho de pantalla.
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

    final Radius large = Radius.circular(QbolaChat.bubbleRadius);
    final Radius tail = Radius.circular(QbolaChat.bubbleTailRadius);

    final TextStyle textStyle = (textTheme.bodyLarge ?? const TextStyle())
        .copyWith(color: foreground, height: QbolaChat.bubbleTextHeight);

    final Widget? meta = (timestamp == null && receipt == null)
        ? null
        : _BubbleMeta(
            timestamp: timestamp,
            receipt: receipt,
            foreground: foreground,
            textTheme: textTheme,
          );

    // Solo el mensaje de texto sin cita admite metadatos en línea: con contenido
    // propio (audio, archivo) o con cita, van en su propia fila a la derecha
    // para no deformar el contenido.
    final bool inlineMeta = content == null && quote == null;

    final Widget body;
    if (content != null) {
      // Contenido propio (adjunto, audio, contacto): la burbuja se ajusta al
      // ancho del contenido y el pie (hora + checks) queda abajo a la derecha.
      // No se usa `Align` (que estiraría la burbuja hasta el ancho máximo): así
      // un vídeo vertical no deja un hueco vacío a su lado.
      body = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: <Widget>[
          content!,
          if (meta != null)
            Padding(
              padding: const EdgeInsets.only(top: QbolaSpacing.hair),
              child: meta,
            ),
        ],
      );
    } else if (inlineMeta) {
      body = Wrap(
        alignment: WrapAlignment.end,
        crossAxisAlignment: WrapCrossAlignment.end,
        spacing: QbolaChat.bubbleMetaGap,
        children: <Widget>[
          Text(message ?? '', style: textStyle),
          ?meta,
        ],
      );
    } else {
      body = Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(message ?? '', style: textStyle),
          if (meta != null)
            Padding(
              padding: const EdgeInsets.only(top: QbolaSpacing.hair),
              child: Align(alignment: Alignment.centerRight, child: meta),
            ),
        ],
      );
    }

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
            horizontal: QbolaChat.bubblePaddingH,
            vertical: QbolaChat.bubblePaddingV,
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
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              ?quote,
              body,
            ],
          ),
        ),
      ),
    );
  }
}

/// Hora y checks de una burbuja, en una fila mínima.
///
/// Se usa tanto en línea (mensajes de texto cortos) como al pie (mensajes
/// largos, con cita o con contenido propio).
class _BubbleMeta extends StatelessWidget {
  const _BubbleMeta({
    required this.foreground,
    required this.textTheme,
    this.timestamp,
    this.receipt,
  });

  final String? timestamp;
  final Widget? receipt;
  final Color foreground;
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        if (timestamp != null)
          Text(
            timestamp!,
            style: textTheme.labelSmall?.copyWith(
              color: foreground.withValues(alpha: 0.7),
              // `height: 1` evita que la hora infle el alto de línea cuando va
              // en la misma línea que el texto.
              height: 1,
            ),
          ),
        if (timestamp != null && receipt != null)
          const SizedBox(width: QbolaSpacing.xs),
        ?receipt,
      ],
    );
  }
}

/// Vista previa de la cita de un mensaje respondido.
///
/// Se muestra sobre el contenido de la burbuja: barra de acento, autor y un
/// fragmento del mensaje citado. Colores adaptados a la dirección de la burbuja.
class ChatQuote extends StatelessWidget {
  const ChatQuote({
    super.key,
    required this.author,
    required this.text,
    required this.outgoing,
  });

  /// Nombre de quien escribió el mensaje citado.
  final String author;

  /// Fragmento del mensaje citado.
  final String text;

  /// `true` si la burbuja que contiene la cita es saliente.
  final bool outgoing;

  @override
  Widget build(BuildContext context) {
    final QbolaColors qbola = QbolaColors.of(context);
    final TextTheme textTheme = Theme.of(context).textTheme;
    final Color foreground = outgoing
        ? qbola.onBubbleOutgoing
        : qbola.onBubbleIncoming;
    final Color accent = outgoing ? qbola.onBubbleOutgoing : qbola.bubbleOutgoing;

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: QbolaSpacing.xs),
      padding: const EdgeInsets.symmetric(
        horizontal: QbolaSpacing.sm,
        vertical: QbolaSpacing.hair,
      ),
      decoration: BoxDecoration(
        color: foreground.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(QbolaRadius.sm),
        border: Border(left: BorderSide(color: accent, width: 3)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            author,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.labelSmall?.copyWith(
              color: accent,
              fontWeight: FontWeight.w700,
            ),
          ),
          Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.bodySmall?.copyWith(color: foreground),
          ),
        ],
      ),
    );
  }
}
