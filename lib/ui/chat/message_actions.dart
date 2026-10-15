/// Acciones sobre un mensaje (mantener pulsado): **copiar**, **compartir** y
/// **reenviar**.
///
/// Todo ocurre en el cliente y no toca el protocolo E2E: copiar usa el
/// portapapeles, compartir abre la hoja del sistema (`share_plus`) y reenviar
/// vuelve a cifrar el contenido para otro contacto de Qbolá reutilizando los
/// bytes ya descifrados cuando están en caché (no se vuelve a descargar).
library;

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:qbola/domain/contracts/file_transfer.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/ui/components/list_tiles.dart';
import 'package:qbola/ui/components/qbola_avatar.dart';
import 'package:qbola/ui/components/qbola_section.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';
import 'package:qbola/ui/viewer/viewer_temp_file.dart';
import 'package:share_plus/share_plus.dart';

/// Acción elegida en la hoja de acciones de un mensaje.
enum MessageAction { copy, share, forward }

/// Hoja de acciones de un mensaje. Devuelve la acción elegida, o `null` si se
/// descartó.
Future<MessageAction?> showMessageActionSheet(
  BuildContext context, {
  required bool canCopy,
  required bool canShare,
}) {
  return showModalBottomSheet<MessageAction>(
    context: context,
    builder: (BuildContext sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              QbolaSpacing.lg,
              0,
              QbolaSpacing.lg,
              QbolaSpacing.sm,
            ),
            child: Text(
              'Mensaje',
              style: Theme.of(sheetContext).textTheme.titleLarge,
            ),
          ),
          if (canCopy)
            QbolaSettingsTile(
              icon: Icons.copy_rounded,
              title: 'Copiar',
              subtitle: 'Copiar el texto',
              onTap: () => Navigator.of(sheetContext).pop(MessageAction.copy),
            ),
          if (canShare)
            QbolaSettingsTile(
              icon: Icons.share_outlined,
              title: 'Compartir',
              subtitle: 'Abrir con otra aplicación',
              onTap: () => Navigator.of(sheetContext).pop(MessageAction.share),
            ),
          QbolaSettingsTile(
            icon: Icons.forward_rounded,
            title: 'Reenviar',
            subtitle: 'A otro contacto de Qbolá',
            onTap: () => Navigator.of(sheetContext).pop(MessageAction.forward),
          ),
          const SizedBox(height: QbolaSpacing.sm),
        ],
      ),
    ),
  );
}

/// Selector **múltiple** de contactos para reenviar.
///
/// Devuelve la lista de contactos elegidos, o `null` si se cancela. La selección
/// vacía deshabilita la acción de reenviar.
///
/// Se reutiliza también para **enviar un contacto** ([singleSelection] + textos
/// propios), de modo que no haya dos selectores distintos.
Future<List<Contact>?> showForwardPicker(
  BuildContext context, {
  required List<Contact> contacts,
  String title = 'Reenviar a…',
  String actionLabel = 'Reenviar',
  IconData icon = Icons.forward_rounded,
  bool singleSelection = false,
}) {
  final Set<String> selected = <String>{};
  return showModalBottomSheet<List<Contact>>(
    context: context,
    isScrollControlled: true,
    builder: (BuildContext sheetContext) => StatefulBuilder(
      builder: (BuildContext sheetContext, StateSetter setSheet) {
        void toggle(String id) => setSheet(() {
          if (singleSelection) {
            selected
              ..clear()
              ..add(id);
            return;
          }
          if (selected.contains(id)) {
            selected.remove(id);
          } else {
            selected.add(id);
          }
        });
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  QbolaSpacing.lg,
                  0,
                  QbolaSpacing.lg,
                  QbolaSpacing.sm,
                ),
                child: Text(
                  title,
                  style: Theme.of(sheetContext).textTheme.titleLarge,
                ),
              ),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  padding: const EdgeInsets.symmetric(
                    vertical: QbolaSpacing.sm,
                  ),
                  itemCount: contacts.length,
                  itemBuilder: (BuildContext _, int index) {
                    final Contact contact = contacts[index];
                    final bool isSelected = selected.contains(contact.id.value);
                    return QbolaListTile(
                      leading: QbolaAvatar(label: contact.alias.value),
                      title: Text(contact.alias.value),
                      selected: isSelected,
                      trailing: Checkbox(
                        value: isSelected,
                        onChanged: (bool? value) {
                          if (value ?? false) {
                            toggle(contact.id.value);
                          } else {
                            setSheet(
                              () => selected.remove(contact.id.value),
                            );
                          }
                        },
                      ),
                      onTap: () => toggle(contact.id.value),
                    );
                  },
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(QbolaSpacing.lg),
                child: FilledButton.icon(
                  onPressed: selected.isEmpty
                      ? null
                      : () => Navigator.of(sheetContext).pop(
                          contacts
                              .where(
                                (Contact c) => selected.contains(c.id.value),
                              )
                              .toList(),
                        ),
                  icon: Icon(icon),
                  label: Text(
                    selected.isEmpty
                        ? actionLabel
                        : '$actionLabel (${selected.length})',
                  ),
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

/// Obtiene los bytes de un adjunto mostrando el progreso real de la descarga.
///
/// Devuelve `null` si el usuario cierra el diálogo o si la descarga falla.
Future<Uint8List?> prepareFileBytes(
  BuildContext context, {
  required Future<Uint8List?> Function(FileDownloadProgress?) load,
}) => showDialog<Uint8List?>(
  context: context,
  barrierDismissible: false,
  builder: (BuildContext _) => _PrepareFileDialog(load: load),
);

/// Diálogo modal que descarga el adjunto y cierra con los bytes (o `null`).
class _PrepareFileDialog extends StatefulWidget {
  const _PrepareFileDialog({required this.load});

  final Future<Uint8List?> Function(FileDownloadProgress?) load;

  @override
  State<_PrepareFileDialog> createState() => _PrepareFileDialogState();
}

class _PrepareFileDialogState extends State<_PrepareFileDialog> {
  double? _progress;

  @override
  void initState() {
    super.initState();
    unawaited(_run());
  }

  Future<void> _run() async {
    final Uint8List? bytes = await widget.load((int received, int? total) {
      if (!mounted || total == null || total <= 0) {
        return;
      }
      final double value = (received / total).clamp(0.0, 1.0);
      if (_progress != null && (value - _progress!).abs() < 0.01) {
        return;
      }
      setState(() => _progress = value);
    });
    // Si el usuario cerró el diálogo, `mounted` es false y no se toca el árbol.
    if (mounted) {
      Navigator.of(context).pop(bytes);
    }
  }

  @override
  Widget build(BuildContext context) {
    final double? progress = _progress;
    return AlertDialog(
      content: Row(
        children: <Widget>[
          SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              value: progress,
            ),
          ),
          const SizedBox(width: QbolaSpacing.lg),
          Expanded(
            child: Text(
              progress == null
                  ? 'Preparando el archivo…'
                  : 'Descargando… ${(progress * 100).round()} %',
            ),
          ),
        ],
      ),
    );
  }
}

/// Comparte un texto por la hoja nativa del sistema.
Future<void> shareMessageText(String text) =>
    SharePlus.instance.share(ShareParams(text: text));

/// Comparte un archivo descifrado por la hoja nativa del sistema.
Future<void> shareMessageFile({
  required String name,
  required String mimeType,
  required Uint8List bytes,
}) async {
  final File file = await writeViewerTempFile(name: name, bytes: bytes);
  await SharePlus.instance.share(
    ShareParams(
      files: <XFile>[XFile(file.path, mimeType: mimeType)],
      subject: name,
    ),
  );
}
