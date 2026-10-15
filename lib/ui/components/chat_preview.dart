/// Vista previa de un mensaje para la **lista de conversaciones**.
///
/// No añade tipos nuevos al protocolo: clasifica a partir de
/// `ChatMessage.contentType` y, para los adjuntos, reutiliza el **Sistema
/// Visual de Tipos de Archivo** ([resolveFileVisual]) sobre el nombre del
/// archivo para elegir el icono (📄 documento, 📎 comprimido, 📱 APK…).
library;

import 'package:qbola/app/conversations_controller.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/ui/components/file_type_visual.dart';

/// Texto de una línea con el que la lista de chats resume [message].
///
/// Ejemplos: `🎤 Mensaje de voz`, `🖼️ Foto`, `🎬 Vídeo`,
/// `📄 presupuesto.pdf`, `📎 proyecto.zip`, `👤 Contacto` o el propio texto.
String chatMessagePreview(ChatMessage message) {
  switch (message.contentType) {
    case MessageContentType.text:
      final String text = message.text.trim();
      return text.isEmpty ? 'Mensaje' : text;
    case MessageContentType.audio:
      return '🎤 Mensaje de voz';
    case MessageContentType.image:
      return '🖼️ Foto';
    case MessageContentType.video:
      return '🎬 Vídeo';
    case MessageContentType.document:
      return _documentPreview(message.text);
    case MessageContentType.contact:
      return '👤 Contacto';
    case MessageContentType.call:
    case MessageContentType.receipt:
    case MessageContentType.profilePhoto:
      return 'Mensaje';
  }
}

/// `icono nombre.ext` para un adjunto; solo el icono si no hay nombre.
String _documentPreview(String name) {
  final String file = name.trim();
  if (file.isEmpty) {
    return '📄 Documento';
  }
  final FileVisual visual = resolveFileVisual(mimeType: '', fileName: file);
  return '${_iconFor(visual.family)} $file';
}

/// Icono del preview según la familia visual del archivo. Se mantiene sobrio:
/// un emoji por delante del nombre, sin colores (la lista debe quedar tranquila).
String _iconFor(FileVisualFamily family) => switch (family) {
  FileVisualFamily.archive => '📎',
  FileVisualFamily.application => '📱',
  FileVisualFamily.audio => '🎵',
  FileVisualFamily.video => '🎬',
  FileVisualFamily.image => '🖼️',
  _ => '📄',
};
