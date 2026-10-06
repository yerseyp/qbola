import 'package:flutter/material.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/ui/components/qbola_empty_state.dart';

/// Multimedia compartida en una conversación: imágenes, vídeos y audio.
///
/// La mensajería todavía solo transporta texto, así que por ahora se muestra un
/// estado vacío honesto. Cuando lleguen los adjuntos, esta pantalla los listará.
class ChatMediaScreen extends StatelessWidget {
  const ChatMediaScreen({super.key, required this.contact});

  /// Contacto dueño de la conversación.
  final Contact contact;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Multimedia')),
      body: QbolaEmptyState(
        icon: Icons.perm_media_outlined,
        title: 'Aún no hay multimedia',
        message:
            'Las fotos, vídeos y audios que compartas con '
            '${contact.alias.value} aparecerán aquí.',
      ),
    );
  }
}
