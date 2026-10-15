import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:qbola/app/conversations_controller.dart';
import 'package:qbola/app/storage_usage.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/media_category.dart';
import 'package:qbola/ui/components/file_type_visual.dart';
import 'package:qbola/ui/components/list_tiles.dart';
import 'package:qbola/ui/components/qbola_empty_state.dart';
import 'package:qbola/ui/components/qbola_section.dart';
import 'package:qbola/ui/media/media_catalog.dart';
import 'package:qbola/ui/navigation/qbola_page_transitions.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';
import 'package:qbola/ui/viewer/file_viewer.dart';
import 'package:qbola/ui/viewer/system_file_viewer.dart';

/// **Multimedia** de una conversación (FASE Descargas).
///
/// Muestra los archivos compartidos (enviados y recibidos) en **subcarpetas por
/// tipo** —fotos, vídeos, audio, documentos y apps—, las mismas que la carpeta
/// pública «Qbola Descargas». Al abrir un archivo se descarga, se guarda en esa
/// carpeta (y en la galería si es foto o vídeo) y se abre con el visor interno.
///
/// Ver `docs/qbola-descargas.md`.
class ChatMediaScreen extends StatefulWidget {
  const ChatMediaScreen({
    super.key,
    required this.contact,
    required this.conversations,
  });

  /// Contacto dueño de la conversación.
  final Contact contact;

  final ConversationsController conversations;

  @override
  State<ChatMediaScreen> createState() => _ChatMediaScreenState();
}

class _ChatMediaScreenState extends State<ChatMediaScreen> {
  @override
  void initState() {
    super.initState();
    // El arranque solo trae el último mensaje por conversación: al abrir
    // Multimedia se carga el historial completo para listar todos los adjuntos.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(widget.conversations.ensureHistoryLoaded(widget.contact));
    });
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Multimedia')),
      body: ListenableBuilder(
        listenable: widget.conversations,
        builder: (BuildContext context, Widget? _) {
          final Map<MediaCategory, List<ChatMessage>> grouped = mediaByCategory(
            widget.conversations.conversationWith(widget.contact),
          );
          if (grouped.isEmpty) {
            return const QbolaEmptyState(
              icon: Icons.perm_media_outlined,
              title: 'Aún no hay multimedia',
              message:
                  'Las fotos, vídeos, audios, documentos y apps que se compartan '
                  'en esta conversación aparecerán aquí, agrupados por tipo.',
            );
          }
          return ListView(
            padding: const EdgeInsets.only(
              top: QbolaSpacing.xs,
              bottom: QbolaSpacing.xxl,
            ),
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  QbolaSpacing.lg,
                  QbolaSpacing.sm,
                  QbolaSpacing.lg,
                  QbolaSpacing.md,
                ),
                child: Text(
                  'Lo que descargues se guarda en la carpeta «Qbola Descargas» '
                  'del teléfono, en la subcarpeta de su tipo.',
                  style: textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              for (final MediaCategory category in MediaCategory.values)
                QbolaSettingsTile(
                  icon: _iconFor(category),
                  title: category.label,
                  subtitle: _countLabel(grouped[category]),
                  onTap: grouped[category] == null
                      ? null
                      : () => Navigator.of(context).push(
                          QbolaPageRoute<void>(
                            builder: (_) => _MediaCategoryScreen(
                              category: category,
                              items: grouped[category]!,
                              conversations: widget.conversations,
                            ),
                          ),
                        ),
                ),
            ],
          );
        },
      ),
    );
  }

  static IconData _iconFor(MediaCategory category) => switch (category) {
    MediaCategory.fotos => Icons.image_outlined,
    MediaCategory.videos => Icons.movie_outlined,
    MediaCategory.audio => Icons.music_note_outlined,
    MediaCategory.documentos => Icons.description_outlined,
    MediaCategory.apps => Icons.extension_outlined,
  };

  static String _countLabel(List<ChatMessage>? items) {
    final int count = items?.length ?? 0;
    if (count == 0) {
      return 'Sin archivos';
    }
    return count == 1 ? '1 archivo' : '$count archivos';
  }
}

/// Lista de los archivos de una [category] de la conversación.
class _MediaCategoryScreen extends StatefulWidget {
  const _MediaCategoryScreen({
    required this.category,
    required this.items,
    required this.conversations,
  });

  final MediaCategory category;
  final List<ChatMessage> items;
  final ConversationsController conversations;

  @override
  State<_MediaCategoryScreen> createState() => _MediaCategoryScreenState();
}

class _MediaCategoryScreenState extends State<_MediaCategoryScreen> {
  /// Ids de mensajes con una operación en curso (descarga/guardado).
  final Set<String> _busy = <String>{};

  void _snack(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  /// Descarga, guarda en «Qbola Descargas» (y en la galería si procede) y abre.
  Future<void> _saveAndOpen(ChatMessage message) async {
    if (_busy.contains(message.id)) {
      return;
    }
    setState(() => _busy.add(message.id));
    try {
      final ConversationsController conversations = widget.conversations;
      final bool hasAccess = await conversations.downloads.hasAccess();
      if (!mounted) {
        return;
      }
      if (!hasAccess) {
        await conversations.downloads.requestAccess();
        _snack(
          'Concede «Acceso a todos los archivos» y volvé a tocar el archivo.',
        );
        return;
      }
      final String? path = await conversations.saveAttachmentToDownloads(
        message,
        category: widget.category,
      );
      if (!mounted) {
        return;
      }
      if (path == null) {
        _snack('No se pudo descargar el archivo.');
        return;
      }
      await _addToGallery(path);
      if (!mounted) {
        return;
      }
      _snack('Guardado en «Qbola Descargas/${widget.category.folder}».');
      final Uint8List bytes = await File(path).readAsBytes();
      if (!mounted) {
        return;
      }
      final String mime = mimeTypeForFile(message.text);
      final FileViewerRouter router =
          FileViewerScope.maybeOf(context) ?? buildQbolaFileViewers();
      await router.open(
        context,
        FileViewerArgs(
          name: message.text,
          mimeType: mime,
          sizeBytes: message.fileSizeBytes ?? bytes.length,
          visual: resolveFileVisual(mimeType: mime, fileName: message.text),
          bytes: bytes,
        ),
      );
    } on StorageFailure catch (error) {
      if (mounted) {
        _snack(error.message);
      }
    } catch (_) {
      if (mounted) {
        _snack('No se pudo abrir el archivo.');
      }
    } finally {
      if (mounted) {
        setState(() => _busy.remove(message.id));
      }
    }
  }

  /// Copia a la galería del sistema (solo fotos y vídeos). Best-effort: la copia
  /// en «Qbola Descargas» ya quedó hecha.
  Future<void> _addToGallery(String path) async {
    if (widget.category != MediaCategory.fotos &&
        widget.category != MediaCategory.videos) {
      return;
    }
    try {
      if (widget.category == MediaCategory.videos) {
        await Gal.putVideo(path);
      } else {
        await Gal.putImageBytes(
          await File(path).readAsBytes(),
          name: _baseName(path),
        );
      }
    } catch (_) {
      // Best-effort: sin permiso de galería, el archivo igual quedó guardado.
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(widget.category.label)),
      body: ListView.builder(
        padding: const EdgeInsets.only(top: QbolaSpacing.xs),
        itemCount: widget.items.length,
        itemBuilder: (BuildContext context, int index) =>
            _row(widget.items[index]),
      ),
    );
  }

  Widget _row(ChatMessage message) {
    final String name = _displayName(message);
    final FileVisual visual = resolveFileVisual(
      mimeType: mimeTypeForFile(name),
      fileName: name,
    );
    final bool busy = _busy.contains(message.id);
    return QbolaListTile(
      onTap: busy ? null : () => unawaited(_saveAndOpen(message)),
      leading: _FileSeal(visual: visual),
      title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        '${_sizeLabel(message)} · ${_dateLabel(message.sentAt)} · '
        '${message.isOutgoing ? 'Enviado' : 'Recibido'}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      trailing: busy
          ? const SizedBox(
              width: QbolaSizes.iconSm,
              height: QbolaSizes.iconSm,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.download_outlined),
    );
  }

  static String _displayName(ChatMessage message) {
    final String name = message.text.trim();
    if (name.isNotEmpty) {
      return name;
    }
    return switch (message.contentType) {
      MessageContentType.audio => 'Nota de voz',
      MessageContentType.image => 'Imagen',
      MessageContentType.video => 'Vídeo',
      MessageContentType.document => 'Documento',
      _ => 'Archivo',
    };
  }

  static String _sizeLabel(ChatMessage message) {
    final int size = message.fileSizeBytes ?? 0;
    return size <= 0 ? '—' : formatByteSize(size);
  }

  static String _dateLabel(DateTime instant) {
    final DateTime local = instant.toLocal();
    final DateTime now = DateTime.now();
    final DateTime today = DateTime(now.year, now.month, now.day);
    final DateTime day = DateTime(local.year, local.month, local.day);
    final int diff = today.difference(day).inDays;
    if (diff == 0) {
      return '${local.hour.toString().padLeft(2, '0')}:'
          '${local.minute.toString().padLeft(2, '0')}';
    }
    if (diff == 1) {
      return 'Ayer';
    }
    return '${local.day}/${local.month}';
  }

  static String _baseName(String path) {
    final String file = path.split(RegExp(r'[\\/]')).last;
    final int dot = file.lastIndexOf('.');
    return dot <= 0 ? file : file.substring(0, dot);
  }
}

/// Sello compacto del tipo de archivo (color + glifo), como en el chat.
class _FileSeal extends StatelessWidget {
  const _FileSeal({required this.visual});

  final FileVisual visual;

  @override
  Widget build(BuildContext context) {
    final Color color = visual.accent ?? Theme.of(context).colorScheme.primary;
    return Container(
      width: QbolaSizes.avatarMd,
      height: QbolaSizes.avatarMd,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(QbolaRadius.sm),
      ),
      alignment: Alignment.center,
      child: Text(
        visual.glyph,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w700,
          fontSize: 11,
          height: 1,
        ),
      ),
    );
  }
}
