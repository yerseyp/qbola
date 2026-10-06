import 'package:flutter/material.dart';
import 'package:qbola/app/conversations_controller.dart';
import 'package:qbola/app/settings_controller.dart';
import 'package:qbola/app/storage_usage.dart';
import 'package:qbola/ui/components/qbola_section.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// **Chat → Multimedia**: qué tipos de multimedia se permiten en el chat.
class MultimediaScreen extends StatelessWidget {
  const MultimediaScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final SettingsController settings = SettingsScope.of(context);

    return Scaffold(
      appBar: AppBar(title: const Text('Multimedia')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: QbolaSpacing.lg),
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              QbolaSpacing.lg,
              0,
              QbolaSpacing.lg,
              QbolaSpacing.lg,
            ),
            child: Text(
              'Elige qué tipos de multimedia se permiten en tus conversaciones. '
              'Bloquear un tipo lo impide al enviar y al recibir.',
              style: textTheme.bodyMedium?.copyWith(
                height: 1.5,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          QbolaSectionCard(
            title: 'Tipos permitidos',
            children: <Widget>[
              QbolaSettingsTile(
                icon: Icons.image_outlined,
                title: 'Imágenes',
                subtitle: settings.mediaImages ? 'Permitidas' : 'Bloqueadas',
                trailing: Switch(
                  value: settings.mediaImages,
                  onChanged: (bool value) => settings.setMediaImages(value),
                ),
                onTap: () => settings.setMediaImages(!settings.mediaImages),
              ),
              QbolaSettingsTile(
                icon: Icons.movie_outlined,
                title: 'Vídeos',
                subtitle: settings.mediaVideos ? 'Permitidos' : 'Bloqueados',
                trailing: Switch(
                  value: settings.mediaVideos,
                  onChanged: (bool value) => settings.setMediaVideos(value),
                ),
                onTap: () => settings.setMediaVideos(!settings.mediaVideos),
              ),
              QbolaSettingsTile(
                icon: Icons.mic_none_outlined,
                title: 'Audio',
                subtitle: settings.mediaAudio ? 'Permitido' : 'Bloqueado',
                trailing: Switch(
                  value: settings.mediaAudio,
                  onChanged: (bool value) => settings.setMediaAudio(value),
                ),
                onTap: () => settings.setMediaAudio(!settings.mediaAudio),
              ),
            ],
          ),
          const SizedBox(height: QbolaSpacing.lg),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: QbolaSpacing.lg),
            child: Text(
              'Se aplicará cuando llegue la mensajería; hoy Qbolá no envía ni '
              'recibe multimedia.',
              style: textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// **Chat → Descargas**: cuánta multimedia está descargada y opción de vaciarla.
class DownloadsScreen extends StatefulWidget {
  const DownloadsScreen({super.key, required this.conversations});

  final ConversationsController conversations;

  @override
  State<DownloadsScreen> createState() => _DownloadsScreenState();
}

class _DownloadsScreenState extends State<DownloadsScreen> {
  late Future<int> _future = widget.conversations.downloadedMediaBytes();
  bool _clearing = false;

  Future<void> _clear() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('Vaciar descargas'),
        content: const Text(
          'Se libera el espacio de la multimedia descargada en este '
          'dispositivo. Tus mensajes, tu texto y tus contactos no se tocan.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Vaciar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    setState(() {
      _clearing = true;
    });
    final int freed = await widget.conversations.clearDownloadedMedia();
    if (!mounted) {
      return;
    }
    setState(() {
      _clearing = false;
      _future = widget.conversations.downloadedMediaBytes();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          freed == 0
              ? 'No había multimedia descargada que liberar.'
              : 'Se liberaron ${formatByteSize(freed)}.',
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Descargas')),
      body: FutureBuilder<int>(
        future: _future,
        builder: (BuildContext context, AsyncSnapshot<int> snapshot) {
          final int? bytes = snapshot.data;
          final bool hasMedia = (bytes ?? 0) > 0;
          return ListView(
            padding: const EdgeInsets.symmetric(vertical: QbolaSpacing.lg),
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  QbolaSpacing.lg,
                  0,
                  QbolaSpacing.lg,
                  QbolaSpacing.lg,
                ),
                child: Text(
                  'Aquí vive la multimedia que Qbolá ha descargado en este '
                  'dispositivo. Puedes liberar ese espacio sin perder los '
                  'mensajes.',
                  style: textTheme.bodyMedium?.copyWith(
                    height: 1.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              QbolaSectionCard(
                title: 'Almacenamiento',
                children: <Widget>[
                  QbolaSettingsTile(
                    icon: Icons.photo_library_outlined,
                    title: 'Multimedia descargada',
                    subtitle: snapshot.hasError
                        ? 'No disponible'
                        : bytes == null
                        ? 'Calculando…'
                        : bytes == 0
                        ? 'Sin multimedia descargada'
                        : formatByteSize(bytes),
                  ),
                  QbolaSettingsTile(
                    icon: Icons.delete_outline,
                    title: 'Vaciar descargas',
                    subtitle: 'Libera el espacio de la multimedia descargada',
                    trailing: _clearing
                        ? const SizedBox(
                            width: QbolaSizes.iconMd,
                            height: QbolaSizes.iconMd,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : null,
                    onTap: hasMedia && !_clearing ? _clear : null,
                  ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
