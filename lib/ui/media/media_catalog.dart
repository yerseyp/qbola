import 'package:qbola/app/conversations_controller.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/media_category.dart';
import 'package:qbola/domain/models/profile_photo.dart';
import 'package:qbola/ui/components/file_type_visual.dart';

/// **Catálogo de multimedia** de una conversación (FASE Descargas).
///
/// Agrupa los adjuntos compartidos (enviados y recibidos) en las subcarpetas de
/// tipo de «Qbola Descargas»: fotos, vídeos, audio, documentos y apps.
///
/// El tipo se deduce del `MessageContentType` (congelado) y, para los
/// documentos, de la **extensión** del archivo (reutiliza [resolveFileVisual]).
/// Ver `docs/qbola-descargas.md`.

/// Categoría de carpeta de un adjunto.
MediaCategory mediaCategoryOf({
  required MessageContentType contentType,
  required String fileName,
}) {
  switch (contentType) {
    case MessageContentType.image:
      return MediaCategory.fotos;
    case MessageContentType.video:
      return MediaCategory.videos;
    case MessageContentType.audio:
      return MediaCategory.audio;
    case MessageContentType.document:
      // El MIME no se guarda en la vista: se clasifica por la extensión.
      final FileVisual visual = resolveFileVisual(
        mimeType: '',
        fileName: fileName,
      );
      return switch (visual.family) {
        FileVisualFamily.audio => MediaCategory.audio,
        FileVisualFamily.video => MediaCategory.videos,
        FileVisualFamily.image => MediaCategory.fotos,
        FileVisualFamily.application => MediaCategory.apps,
        _ => MediaCategory.documentos,
      };
    case MessageContentType.text:
    case MessageContentType.contact:
    case MessageContentType.call:
    case MessageContentType.receipt:
    case MessageContentType.profilePhoto:
      return MediaCategory.documentos;
  }
}

/// `true` si [message] es un adjunto que debe aparecer en Multimedia.
///
/// Excluye los mensajes de control y las **fotos de perfil** (que no son
/// mensajes de chat y ya se usan como avatar).
bool isMediaMessage(ChatMessage message) {
  switch (message.contentType) {
    case MessageContentType.image:
      return message.text != kProfilePhotoFileName;
    case MessageContentType.video:
    case MessageContentType.audio:
    case MessageContentType.document:
      return true;
    case MessageContentType.text:
    case MessageContentType.contact:
    case MessageContentType.call:
    case MessageContentType.receipt:
    case MessageContentType.profilePhoto:
      return false;
  }
}

/// Adjuntos de [conversation] agrupados por categoría, del más reciente al más
/// antiguo. Las categorías sin archivos no aparecen.
Map<MediaCategory, List<ChatMessage>> mediaByCategory(
  ContactConversation conversation,
) {
  final Map<MediaCategory, List<ChatMessage>> grouped =
      <MediaCategory, List<ChatMessage>>{};
  for (final ChatMessage message in conversation.messages) {
    if (!isMediaMessage(message)) {
      continue;
    }
    final MediaCategory category = mediaCategoryOf(
      contentType: message.contentType,
      fileName: message.text,
    );
    grouped.putIfAbsent(category, () => <ChatMessage>[]).add(message);
  }
  for (final List<ChatMessage> list in grouped.values) {
    list.sort(
      (ChatMessage a, ChatMessage b) => b.sentAt.compareTo(a.sentAt),
    );
  }
  return grouped;
}
