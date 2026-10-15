/// **FV3 · Visor de PDF interno.**
///
/// Renderiza dentro de Qbolá un PDF **ya descifrado**: recibe los bytes que la
/// burbuja ya descargó y descifró. Como el resto de la familia FV, no conoce
/// claves ni habla con Supabase.
///
/// Interacción:
///   * **scroll vertical** entre páginas;
///   * **pellizco / doble toque** para ampliar (el zoom lo aporta el lienzo);
///   * indicador de **página actual / total**;
///   * **salto a página** por número;
///   * fondo oscuro por diseño (mejor contraste para documentos).
///
/// Pendiente dentro de FV3 (no lo cubre el render actual): **búsqueda de
/// texto**, que exige una capa de texto extraída del PDF.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdfx/pdfx.dart';
import 'package:qbola/ui/components/file_type_visual.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';
import 'package:qbola/ui/viewer/file_viewer.dart';

/// Visor interno de PDF (sello `PDF`, MIME `application/pdf`).
final class PdfViewer implements FileViewer {
  const PdfViewer();

  @override
  bool supports(FileVisual visual) => visual.glyph == 'PDF';

  @override
  Future<void> open(BuildContext context, FileViewerArgs args) {
    return Navigator.of(context).push<void>(
      PageRouteBuilder<void>(
        opaque: true,
        transitionDuration: QbolaDurations.normal,
        reverseTransitionDuration: QbolaDurations.fast,
        pageBuilder: (_, _, _) =>
            _PdfViewerScreen(name: args.name, bytes: args.bytes),
        transitionsBuilder:
            (_, Animation<double> animation, _, Widget child) =>
                FadeTransition(opacity: animation, child: child),
      ),
    );
  }
}

/// Pantalla a pantalla completa con el lector de PDF.
class _PdfViewerScreen extends StatefulWidget {
  const _PdfViewerScreen({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;

  @override
  State<_PdfViewerScreen> createState() => _PdfViewerScreenState();
}

class _PdfViewerScreenState extends State<_PdfViewerScreen> {
  late final PdfController _controller;

  /// Página visible (1-based).
  int _page = 1;

  /// Total de páginas del documento (`0` mientras no se sabe).
  int _pages = 0;

  /// Error de apertura/render, si lo hubo.
  Object? _error;

  @override
  void initState() {
    super.initState();
    _controller = PdfController(document: PdfDocument.openData(widget.bytes));
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  /// Diálogo para saltar a una página concreta.
  Future<void> _jumpToPage() async {
    if (_pages <= 0) {
      return;
    }
    final TextEditingController field = TextEditingController(text: '$_page');
    final int? target = await showDialog<int>(
      context: context,
      builder: (BuildContext ctx) => AlertDialog(
        title: const Text('Ir a la página'),
        content: TextField(
          controller: field,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: <TextInputFormatter>[
            FilteringTextInputFormatter.digitsOnly,
          ],
          decoration: InputDecoration(hintText: '1 – $_pages'),
          onSubmitted: (String value) =>
              Navigator.of(ctx).pop(int.tryParse(value)),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(int.tryParse(field.text)),
            child: const Text('Ir'),
          ),
        ],
      ),
    );
    field.dispose();
    if (!mounted || target == null) {
      return;
    }
    _controller.jumpToPage(target.clamp(1, _pages));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          Positioned.fill(child: _buildDocument()),
          _buildTopBar(),
          _buildBottomBar(),
        ],
      ),
    );
  }

  Widget _buildDocument() {
    return PdfView(
      controller: _controller,
      scrollDirection: Axis.vertical,
      onPageChanged: (int page) => setState(() => _page = page),
      onDocumentLoaded: (PdfDocument document) =>
          setState(() => _pages = document.pagesCount),
      onDocumentError: (Object error) => setState(() => _error = error),
      backgroundDecoration: const BoxDecoration(color: Colors.black),
      builders: PdfViewBuilders<DefaultBuilderOptions>(
        options: const DefaultBuilderOptions(),
        documentLoaderBuilder: (_) =>
            const Center(child: CircularProgressIndicator(color: Colors.white70)),
        pageLoaderBuilder: (_) =>
            const Center(child: CircularProgressIndicator(color: Colors.white24)),
        errorBuilder: (_, _) => const _Notice(
          icon: Icons.picture_as_pdf_outlined,
          message: 'No se pudo abrir el PDF',
        ),
      ),
    );
  }

  Widget _buildTopBar() {
    return Align(
      alignment: Alignment.topCenter,
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: <Color>[Color(0xCC000000), Color(0x00000000)],
          ),
        ),
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: QbolaSpacing.xs,
              vertical: QbolaSpacing.xs,
            ),
            child: Row(
              children: <Widget>[
                IconButton(
                  onPressed: () => Navigator.of(context).maybePop(),
                  icon: const Icon(Icons.close),
                  color: Colors.white,
                  tooltip: 'Cerrar',
                ),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        widget.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        _formatBytes(widget.bytes.length),
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.7),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBottomBar() {
    final bool ready = _pages > 0 && _error == null;
    return Align(
      alignment: Alignment.bottomCenter,
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: <Color>[Color(0xCC000000), Color(0x00000000)],
          ),
        ),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: QbolaSpacing.md,
              vertical: QbolaSpacing.sm,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: <Widget>[
                IconButton(
                  onPressed: ready && _page > 1
                      ? () => _controller.jumpToPage(_page - 1)
                      : null,
                  icon: const Icon(Icons.chevron_left),
                  color: Colors.white,
                  disabledColor: Colors.white24,
                  tooltip: 'Página anterior',
                ),
                TextButton(
                  onPressed: ready ? _jumpToPage : null,
                  child: Text(
                    ready ? '$_page / $_pages' : '— / —',
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: ready && _page < _pages
                      ? () => _controller.jumpToPage(_page + 1)
                      : null,
                  icon: const Icon(Icons.chevron_right),
                  color: Colors.white,
                  disabledColor: Colors.white24,
                  tooltip: 'Página siguiente',
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Aviso centrado sobre fondo oscuro (error de apertura).
class _Notice extends StatelessWidget {
  const _Notice({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(icon, color: Colors.white70, size: 40),
        const SizedBox(height: QbolaSpacing.sm),
        Text(message, style: const TextStyle(color: Colors.white70)),
      ],
    );
  }
}

/// Formatea un tamaño en bytes de forma compacta (`1,2 MB`, `340 KB`, `512 B`).
String _formatBytes(int bytes) {
  if (bytes < 1024) {
    return '$bytes B';
  }
  final double kb = bytes / 1024;
  if (kb < 1024) {
    return '${kb.toStringAsFixed(kb < 10 ? 1 : 0)} KB';
  }
  final double mb = kb / 1024;
  return '${mb.toStringAsFixed(mb < 10 ? 1 : 0)} MB';
}
