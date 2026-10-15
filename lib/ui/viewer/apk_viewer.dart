/// **FV7 · Visor interno de APK.**
///
/// Muestra una **ficha** del paquete Android (nombre, tamaño, tipo) y ofrece
/// **Instalar**. Regla del proyecto: la instalación la sigue haciendo **Android**
/// con su propio flujo y permisos; nunca es silenciosa (ver
/// `docs/qbola-file-experience.md` §FV7).
///
/// No toca protocolo, cifrado ni almacenamiento: recibe los bytes ya
/// descifrados.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qbola/ui/components/file_type_visual.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';
import 'package:qbola/ui/viewer/file_viewer.dart';
import 'package:qbola/ui/viewer/office_viewer_support.dart';

/// Visor interno de aplicaciones Android (`.apk`).
final class ApkViewer implements FileViewer {
  const ApkViewer();

  @override
  bool supports(FileVisual visual) =>
      visual.family == FileVisualFamily.application && visual.glyph == 'APK';

  @override
  Future<void> open(BuildContext context, FileViewerArgs args) async {
    await pushViewerPage(
      context,
      ApkPage(name: args.name, sizeBytes: args.sizeBytes, bytes: args.bytes),
    );
  }
}

/// Ficha del APK con la acción de instalación.
class ApkPage extends StatelessWidget {
  const ApkPage({
    super.key,
    required this.name,
    required this.sizeBytes,
    required this.bytes,
  });

  final String name;
  final int sizeBytes;
  final Uint8List bytes;

  /// Escribe el APK en un temporal y delega en el instalador del sistema.
  Future<void> _install(BuildContext context) async {
    final Directory dir = await getTemporaryDirectory();
    final File file = File('${dir.path}/${_safeName(name)}');
    await file.writeAsBytes(bytes, flush: true);
    final OpenResult result = await OpenFilex.open(
      file.path,
      type: 'application/vnd.android.package-archive',
    );
    if (!context.mounted || result.type == ResultType.done) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('No se pudo abrir el instalador: ${result.message}')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(QbolaSpacing.xl),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Container(
                width: 72,
                height: 72,
                decoration: BoxDecoration(
                  color: QbolaFilePalette.application,
                  borderRadius: BorderRadius.circular(QbolaRadius.lg),
                ),
                alignment: Alignment.center,
                child: const Text(
                  'APK',
                  style: TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w700,
                    fontSize: 20,
                    letterSpacing: 0.5,
                  ),
                ),
              ),
              const SizedBox(height: QbolaSpacing.lg),
              Text(
                name,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: QbolaSpacing.xs),
              Text(
                '${formatOfficeBytes(sizeBytes)} · Aplicación Android',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: QbolaSpacing.xl),
              FilledButton.icon(
                onPressed: () => _install(context),
                icon: const Icon(Icons.download_rounded),
                label: const Text('Instalar'),
              ),
              const SizedBox(height: QbolaSpacing.sm),
              Text(
                'Android mostrará su propia pantalla de instalación y permisos.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Nombre apto para el sistema de archivos (sin separadores ni comodines).
  static String _safeName(String value) {
    final String cleaned = value.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_').trim();
    return cleaned.isEmpty ? 'qbola-app.apk' : cleaned;
  }
}
