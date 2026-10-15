/// **FV7 · Visor interno de SVG.**
///
/// Un SVG es un **vector**, así que se trata como imagen: se renderiza a pantalla
/// completa con zoom/arrastre y un conmutador de **fondo claro/oscuro** (útil
/// para iconos de un solo color). La renderización la hace `flutter_svg`
/// (offline, sin WebView).
///
/// No toca protocolo, cifrado ni almacenamiento: recibe los bytes ya
/// descifrados (ver `docs/qbola-file-experience.md` §FV8).
library;

import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:qbola/ui/components/file_type_visual.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';
import 'package:qbola/ui/viewer/file_viewer.dart';
import 'package:qbola/ui/viewer/office_viewer_support.dart';

/// Visor interno de gráficos vectoriales (`.svg`).
final class SvgViewer implements FileViewer {
  const SvgViewer();

  @override
  bool supports(FileVisual visual) => visual.glyph == 'SVG';

  @override
  Future<void> open(BuildContext context, FileViewerArgs args) async {
    await pushViewerPage(
      context,
      SvgPage(name: args.name, sizeBytes: args.sizeBytes, bytes: args.bytes),
    );
  }
}

/// Página del visor de SVG: lienzo con zoom y fondo claro/oscuro.
class SvgPage extends StatefulWidget {
  const SvgPage({
    super.key,
    required this.name,
    required this.sizeBytes,
    required this.bytes,
  });

  final String name;
  final int sizeBytes;
  final Uint8List bytes;

  @override
  State<SvgPage> createState() => _SvgPageState();
}

class _SvgPageState extends State<SvgPage> {
  /// Fondo oscuro por defecto (como el resto de visores de medios); el usuario
  /// puede cambiarlo para ver iconos de color claro sobre blanco.
  bool _dark = true;

  @override
  Widget build(BuildContext context) {
    final Color background = _dark ? const Color(0xFF12131A) : Colors.white;

    return Scaffold(
      backgroundColor: background,
      appBar: AppBar(
        backgroundColor: background,
        foregroundColor: _dark ? Colors.white : Colors.black87,
        elevation: 0,
        title: Text(widget.name, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: <Widget>[
          IconButton(
            tooltip: _dark ? 'Fondo claro' : 'Fondo oscuro',
            icon: Icon(
              _dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
            ),
            onPressed: () => setState(() => _dark = !_dark),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          Expanded(
            child: InteractiveViewer(
              minScale: 0.5,
              maxScale: 12,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(QbolaSpacing.xl),
                  child: SvgPicture.memory(
                    widget.bytes,
                    width: 320,
                    fit: BoxFit.contain,
                    placeholderBuilder: (_) => const SizedBox(
                      width: 48,
                      height: 48,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                  ),
                ),
              ),
            ),
          ),
          Container(
            width: double.infinity,
            color: _dark
                ? const Color(0xFF1A1C26)
                : const Color(0xFFF1F1F8),
            padding: const EdgeInsets.symmetric(
              horizontal: QbolaSpacing.lg,
              vertical: QbolaSpacing.sm,
            ),
            child: Text(
              '${formatOfficeBytes(widget.sizeBytes)} · Imagen vectorial (SVG)',
              style: TextStyle(
                fontSize: 12.5,
                color: _dark ? const Color(0xFF8B90A0) : const Color(0xFF5C6478),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
