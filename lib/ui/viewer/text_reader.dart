/// **FV4 · Lector de texto compartido.**
///
/// Pieza común a `TextViewer`, `JsonViewer` y `CodeViewer` (ver
/// `docs/fv4-file-viewers.md`). Expone:
///
///   * **helpers puros** (sin `BuildContext`, testeables): [decodeText],
///     [looksBinary], [DecodedText] y las constantes de límite;
///   * **una** pantalla reutilizable: [TextReaderPage].
///
/// El visor **solo presenta**: recibe los bytes ya descifrados por la burbuja y
/// nunca descarga, no conoce claves ni habla con el relay/Supabase.
library;

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';
import 'package:qbola/ui/viewer/viewer_temp_file.dart';
import 'package:share_plus/share_plus.dart';

// --- Límites de memoria (§8 del plan). Constantes locales, no de protocolo. ---

/// Hasta este tamaño se renderiza el texto **completo**.
const int kTextFullRenderMaxBytes = 1024 * 1024; // 1 MiB

/// Tope de líneas en la **vista parcial**.
const int kTextPartialMaxLines = 20000;

/// Tope de texto (bytes/caracteres) en la **vista parcial**.
const int kTextPartialMaxBytes = 2 * 1024 * 1024; // 2 MiB

/// Solo se indenta un JSON si no supera este tamaño (§8).
const int kJsonPrettyMaxBytes = 256 * 1024; // 256 KB

/// Muestreo para decidir si un archivo parece binario.
const int _binarySampleBytes = 8192;

/// Texto decodificado listo para mostrar, con su clasificación y avisos.
final class DecodedText {
  const DecodedText({
    required this.text,
    required this.binary,
    required this.truncated,
    required this.totalBytes,
    required this.lineCount,
    this.note,
  });

  /// Texto a mostrar (puede estar truncado en la vista parcial; vacío si binario).
  final String text;

  /// `true` si el contenido no parece texto legible.
  final bool binary;

  /// `true` si se aplicó la vista parcial (§8).
  final bool truncated;

  /// Tamaño original en bytes.
  final int totalBytes;

  /// Número de líneas del [text] mostrado.
  final int lineCount;

  /// Aviso a mostrar al usuario (p. ej. «vista parcial»), o `null`.
  final String? note;
}

/// `true` si [bytes] no parecen texto legible.
///
/// Barato: detecta NUL y una alta proporción de bytes de control no imprimibles
/// en una muestra del inicio del archivo.
bool looksBinary(Uint8List bytes) {
  if (bytes.isEmpty) {
    return false;
  }
  final int sample = bytes.length < _binarySampleBytes
      ? bytes.length
      : _binarySampleBytes;
  int suspicious = 0;
  for (int i = 0; i < sample; i++) {
    final int b = bytes[i];
    if (b == 0x00) {
      return true;
    }
    // Imprimibles ASCII + tab/CR/LF/FF/BS + cualquier byte alto (UTF-8).
    final bool printable =
        b == 0x09 ||
        b == 0x0A ||
        b == 0x0D ||
        b == 0x0C ||
        b == 0x08 ||
        b == 0x7F ||
        (b >= 0x20 && b < 0x7F) ||
        b >= 0x80;
    if (!printable) {
      suspicious++;
    }
  }
  return suspicious / sample > 0.1;
}

/// Decodifica [bytes] como UTF-8 (descarta BOM, `allowMalformed`) aplicando los
/// límites de memoria de FV4.
DecodedText decodeText(Uint8List bytes) {
  final int total = bytes.length;
  if (looksBinary(bytes)) {
    return DecodedText(
      text: '',
      binary: true,
      truncated: false,
      totalBytes: total,
      lineCount: 0,
      note: 'Este archivo no parece texto legible.',
    );
  }

  bool truncated = false;
  String source;
  if (total <= kTextFullRenderMaxBytes) {
    source = _decodeUtf8(bytes);
  } else {
    truncated = true;
    final int cut = total < kTextPartialMaxBytes ? total : kTextPartialMaxBytes;
    source = _decodeUtf8(Uint8List.sublistView(bytes, 0, cut));
    if (source.length > kTextPartialMaxBytes) {
      source = source.substring(0, kTextPartialMaxBytes);
    }
  }

  List<String> lines = source.split('\n');
  if (lines.length > kTextPartialMaxLines) {
    truncated = true;
    lines = lines.sublist(0, kTextPartialMaxLines);
    source = lines.join('\n');
  }

  return DecodedText(
    text: source,
    binary: false,
    truncated: truncated,
    totalBytes: total,
    lineCount: lines.length,
    note: truncated
        ? 'Archivo grande: vista parcial (hasta $kTextPartialMaxLines líneas).'
        : null,
  );
}

/// Decodifica UTF-8 tolerante y descarta un BOM inicial si lo hay.
String _decodeUtf8(Uint8List bytes) {
  final String decoded = utf8.decode(bytes, allowMalformed: true);
  return decoded.startsWith('\uFEFF') ? decoded.substring(1) : decoded;
}

/// Empuja [page] con la transición estándar de los visores de Qbolá.
///
/// Compartido por `TextViewer`, `JsonViewer` y `CodeViewer` para no repetir el
/// `PageRouteBuilder` en cada envoltorio.
Future<void> openTextReader(BuildContext context, TextReaderPage page) {
  return Navigator.of(context).push<void>(
    PageRouteBuilder<void>(
      opaque: true,
      transitionDuration: QbolaDurations.normal,
      reverseTransitionDuration: QbolaDurations.fast,
      pageBuilder: (_, _, _) => page,
      transitionsBuilder:
          (_, Animation<double> animation, _, Widget child) =>
              FadeTransition(opacity: animation, child: child),
    ),
  );
}

// --- Pantalla reutilizable ----------------------------------------------------

/// Lector a pantalla completa de un [DecodedText] ya resuelto por el visor.
///
/// No decodifica ni descarga: solo presenta. Los visores concretos
/// (`TextViewer`, `JsonViewer`, `CodeViewer`) son envoltorios finos que calculan
/// su [DecodedText] y abren esta página.
class TextReaderPage extends StatefulWidget {
  const TextReaderPage({
    super.key,
    required this.name,
    required this.decoded,
    this.languageLabel,
    this.showLineNumbers = true,
    this.initialWrap = true,
    this.onOpenWithSystem,
  });

  /// Nombre del archivo (encabezado).
  final String name;

  /// Contenido ya decodificado y clasificado.
  final DecodedText decoded;

  /// Etiqueta de lenguaje (solo `CodeViewer`/`JsonViewer`); `null` si no aplica.
  final String? languageLabel;

  /// Muestra el canal de números de línea.
  final bool showLineNumbers;

  /// Wrap inicial (TXT/JSON `true`, código `false`; ver §9).
  final bool initialWrap;

  /// Acción «Abrir con el sistema» (modo binario). Si es `null`, no se ofrece.
  final VoidCallback? onOpenWithSystem;

  @override
  State<TextReaderPage> createState() => _TextReaderPageState();
}

class _TextReaderPageState extends State<TextReaderPage> {
  /// Métricas del lienzo (altura de línea exacta para alinear el canal).
  static const double _fontSize = 13;
  static const double _heightFactor = 1.5;

  /// Ancho aproximado de un carácter monoespaciado (para el scroll horizontal).
  static const double _charWidth = 8;

  /// Paleta clara (tema claro del visor).
  static const Color _lightBg = Color(0xFFFAFAFB);
  static const Color _lightInk = Color(0xFF1F2330);
  static const Color _lightFaint = Color(0xFF9AA0AE);

  /// Paleta oscura (tema oscuro del visor).
  static const Color _darkBg = Color(0xFF12131A);
  static const Color _darkInk = Color(0xFFE6E8EF);
  static const Color _darkFaint = Color(0xFF8A90A2);

  /// Resaltado de coincidencias: normal / seleccionada (FV4.4).
  static const Color _matchBg = Color(0x66FFD54F);
  static const Color _currentMatchBg = Color(0xCCFFB300);

  late final List<String> _lines = widget.decoded.binary
      ? const <String>[]
      : widget.decoded.text.split('\n');

  late bool _wrap = widget.initialWrap;

  /// Anulación del tema (toggle de sesión, no persistido); `null` = tema de la app.
  bool? _darkOverride;

  final ScrollController _vertical = ScrollController();

  // --- Búsqueda (FV4.4): opera solo sobre el texto ya cargado (`_lines`) -----

  /// `true` mientras la barra de búsqueda está abierta.
  bool _searchOpen = false;

  final TextEditingController _searchController = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  /// Coincidencias de la consulta actual (vacío si no hay búsqueda).
  List<_TextMatch> _matches = const <_TextMatch>[];

  /// Índice de la coincidencia seleccionada dentro de [_matches].
  int _currentMatch = 0;

  @override
  void dispose() {
    _vertical.dispose();
    _searchController.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  // --- Acciones ---

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.decoded.text));
    if (!mounted) {
      return;
    }
    _snack(
      widget.decoded.truncated
          ? 'Copiado (solo la vista parcial).'
          : 'Texto copiado.',
    );
  }

  Future<void> _share() async {
    try {
      final String path = (await writeViewerTempFile(
        name: widget.name,
        bytes: Uint8List.fromList(utf8.encode(widget.decoded.text)),
      )).path;
      await SharePlus.instance.share(
        ShareParams(files: <XFile>[XFile(path, mimeType: 'text/plain')]),
      );
    } catch (_) {
      if (mounted) {
        _snack('No se pudo compartir el archivo.');
      }
    }
  }

  void _snack(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  // --- Construcción ---

  @override
  Widget build(BuildContext context) {
    final bool dark =
        _darkOverride ?? (Theme.of(context).brightness == Brightness.dark);
    final Color bg = dark ? _darkBg : _lightBg;
    final Color ink = dark ? _darkInk : _lightInk;
    final Color faint = dark ? _darkFaint : _lightFaint;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        surfaceTintColor: Colors.transparent,
        foregroundColor: ink,
        elevation: 0,
        titleSpacing: 0,
        title: _searchOpen
            ? _buildSearchField(ink: ink, faint: faint)
            : _buildTitle(faint),
        actions: widget.decoded.binary
            ? _binaryActions(ink)
            : _searchOpen
            ? _searchActions()
            : _textActions(dark: dark),
      ),
      body: widget.decoded.binary
          ? _buildBinary(faint)
          : Column(
              children: <Widget>[
                if (widget.decoded.note != null) _buildNote(faint),
                Expanded(child: _buildDocument(ink, faint)),
              ],
            ),
    );
  }

  String _subtitle() {
    final String size = _formatBytes(widget.decoded.totalBytes);
    final String? label = widget.languageLabel;
    return label == null ? size : '$size · $label';
  }

  /// Encabezado normal del visor: nombre + tamaño/lenguaje.
  Widget _buildTitle(Color faint) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(
          widget.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
        Text(
          _subtitle(),
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w400,
            color: faint,
          ),
        ),
      ],
    );
  }

  // --- Búsqueda (FV4.4) ------------------------------------------------------

  /// Contador «N de M»; «0 de 0» cuando no hay coincidencias.
  String get _counterLabel => _matches.isEmpty
      ? '0 de 0'
      : '${_currentMatch + 1} de ${_matches.length}';

  /// Campo de búsqueda que reemplaza al encabezado mientras está abierta.
  Widget _buildSearchField({required Color ink, required Color faint}) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        TextField(
          controller: _searchController,
          focusNode: _searchFocus,
          autofocus: true,
          textInputAction: TextInputAction.search,
          style: TextStyle(fontSize: 15, color: ink),
          decoration: InputDecoration(
            isDense: true,
            border: InputBorder.none,
            hintText: 'Buscar en el texto mostrado',
            hintStyle: TextStyle(fontSize: 15, color: faint),
          ),
          onChanged: (_) => _recomputeMatches(),
          onSubmitted: (_) => _nextMatch(),
        ),
        if (_searchController.text.isNotEmpty)
          Text(_counterLabel, style: TextStyle(fontSize: 12, color: faint)),
      ],
    );
  }

  List<Widget> _searchActions() => <Widget>[
    IconButton(
      onPressed: _matches.isEmpty ? null : _prevMatch,
      icon: const Icon(Icons.keyboard_arrow_up),
      tooltip: 'Coincidencia anterior',
    ),
    IconButton(
      onPressed: _matches.isEmpty ? null : _nextMatch,
      icon: const Icon(Icons.keyboard_arrow_down),
      tooltip: 'Coincidencia siguiente',
    ),
    IconButton(
      onPressed: _closeSearch,
      icon: const Icon(Icons.close),
      tooltip: 'Cerrar búsqueda',
    ),
  ];

  void _openSearch() {
    setState(() => _searchOpen = true);
  }

  /// Cierra la búsqueda y devuelve el visor a su estado normal (documento intacto).
  void _closeSearch() {
    _searchFocus.unfocus();
    _searchController.clear();
    setState(() {
      _searchOpen = false;
      _matches = const <_TextMatch>[];
      _currentMatch = 0;
    });
  }

  /// Recalcula las coincidencias sobre el texto **ya cargado** ([_lines]).
  ///
  /// Para archivos grandes opera solo sobre la ventana parcial: nunca busca en
  /// lo que no está en memoria. La comparación no distingue mayúsculas.
  void _recomputeMatches() {
    final String query = _searchController.text.trim().toLowerCase();
    final List<_TextMatch> found = <_TextMatch>[];
    if (query.isNotEmpty) {
      for (int i = 0; i < _lines.length; i++) {
        final String haystack = _lines[i].toLowerCase();
        int from = 0;
        while (true) {
          final int at = haystack.indexOf(query, from);
          if (at < 0) {
            break;
          }
          found.add(_TextMatch(i, at, at + query.length));
          from = at + query.length;
        }
      }
    }
    setState(() {
      _matches = found;
      _currentMatch = 0;
    });
    if (found.isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _scrollToCurrentMatch(),
      );
    }
  }

  /// Avanza a la coincidencia siguiente (circular).
  void _nextMatch() {
    if (_matches.isEmpty) {
      return;
    }
    setState(() => _currentMatch = (_currentMatch + 1) % _matches.length);
    _scrollToCurrentMatch();
  }

  /// Retrocede a la coincidencia anterior (circular).
  void _prevMatch() {
    if (_matches.isEmpty) {
      return;
    }
    final int count = _matches.length;
    setState(() => _currentMatch = (_currentMatch - 1 + count) % count);
    _scrollToCurrentMatch();
  }

  /// Desplaza el documento hacia la coincidencia seleccionada.
  ///
  /// Estimación por altura de línea: con *wrap* activo la posición es
  /// aproximada, pero deja la coincidencia dentro del viewport.
  void _scrollToCurrentMatch() {
    if (_matches.isEmpty || !_vertical.hasClients) {
      return;
    }
    final int line = _matches[_currentMatch].lineIndex;
    final ScrollPosition position = _vertical.position;
    final double anchor = line * (_fontSize * _heightFactor) + QbolaSpacing.md;
    final double target = (anchor - position.viewportDimension * 0.3)
        .clamp(0.0, position.maxScrollExtent);
    _vertical.animateTo(
      target,
      duration: QbolaDurations.fast,
      curve: Curves.easeOut,
    );
  }

  /// Coincidencias de la línea [index] (referencias dentro de [_matches]).
  List<_TextMatch> _matchesInLine(int index) {
    if (_matches.isEmpty) {
      return const <_TextMatch>[];
    }
    return <_TextMatch>[
      for (final _TextMatch match in _matches)
        if (match.lineIndex == index) match,
    ];
  }

  /// Segmentos de [line] resaltando sus coincidencias.
  List<InlineSpan> _highlightSpans(String line, List<_TextMatch> matches) {
    final List<InlineSpan> spans = <InlineSpan>[];
    int cursor = 0;
    for (final _TextMatch match in matches) {
      if (match.start > cursor) {
        spans.add(TextSpan(text: line.substring(cursor, match.start)));
      }
      final bool selected =
          _matches.isNotEmpty && identical(_matches[_currentMatch], match);
      spans.add(
        TextSpan(
          text: line.substring(match.start, match.end),
          style: TextStyle(
            backgroundColor: selected ? _currentMatchBg : _matchBg,
          ),
        ),
      );
      cursor = match.end;
    }
    if (cursor < line.length) {
      spans.add(TextSpan(text: line.substring(cursor)));
    }
    return spans;
  }

  List<Widget> _binaryActions(Color ink) => <Widget>[
    if (widget.onOpenWithSystem != null)
      IconButton(
        onPressed: widget.onOpenWithSystem,
        icon: const Icon(Icons.open_in_new),
        tooltip: 'Abrir con el sistema',
      ),
  ];

  List<Widget> _textActions({required bool dark}) => <Widget>[
    IconButton(
      onPressed: _openSearch,
      icon: const Icon(Icons.search),
      tooltip: 'Buscar',
    ),
    IconButton(
      onPressed: () => setState(() => _wrap = !_wrap),
      icon: Icon(_wrap ? Icons.wrap_text : Icons.notes),
      tooltip: _wrap ? 'Ajuste de línea activado' : 'Ajuste de línea desactivado',
    ),
    IconButton(
      onPressed: () => setState(() => _darkOverride = !dark),
      icon: Icon(dark ? Icons.light_mode_outlined : Icons.dark_mode_outlined),
      tooltip: dark ? 'Tema claro' : 'Tema oscuro',
    ),
    IconButton(
      onPressed: _copy,
      icon: const Icon(Icons.copy_all_outlined),
      tooltip: 'Copiar',
    ),
    IconButton(
      onPressed: _share,
      icon: const Icon(Icons.share_outlined),
      tooltip: 'Compartir',
    ),
  ];

  Widget _buildBinary(Color faint) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(QbolaSpacing.xxl),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(Icons.insert_drive_file_outlined, size: 40, color: faint),
            const SizedBox(height: QbolaSpacing.md),
            Text(
              widget.decoded.note ?? 'Contenido no mostrable.',
              textAlign: TextAlign.center,
              style: TextStyle(color: faint),
            ),
            if (widget.onOpenWithSystem != null) ...<Widget>[
              const SizedBox(height: QbolaSpacing.lg),
              FilledButton.icon(
                onPressed: widget.onOpenWithSystem,
                icon: const Icon(Icons.open_in_new),
                label: const Text('Abrir con el sistema'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildNote(Color faint) {
    return Container(
      width: double.infinity,
      color: faint.withValues(alpha: 0.12),
      padding: const EdgeInsets.symmetric(
        horizontal: QbolaSpacing.lg,
        vertical: QbolaSpacing.sm,
      ),
      child: Text(
        widget.decoded.note!,
        style: TextStyle(color: faint, fontSize: 12),
      ),
    );
  }

  /// Lienzo del documento: `ListView` por línea + gutter de números.
  Widget _buildDocument(Color ink, Color faint) {
    final TextStyle codeStyle = TextStyle(
      fontFamily: 'monospace',
      fontSize: _fontSize,
      height: _heightFactor,
      color: ink,
    );
    final TextStyle gutterStyle = TextStyle(
      fontFamily: 'monospace',
      fontSize: _fontSize,
      height: _heightFactor,
      color: faint,
    );
    final double gutterWidth =
        _lines.length.toString().length * 9 + QbolaSpacing.md;

    final Widget list = ListView.builder(
      controller: _vertical,
      padding: const EdgeInsets.symmetric(vertical: QbolaSpacing.md),
      itemCount: _lines.length,
      itemBuilder: (BuildContext context, int index) => _buildRow(
        index,
        gutterWidth: gutterWidth,
        codeStyle: codeStyle,
        gutterStyle: gutterStyle,
      ),
    );

    if (_wrap) {
      return SelectionArea(child: list);
    }

    // Sin wrap: scroll horizontal. Se fija el ancho al de la línea más larga
    // (nunca menor que el viewport) para que el `ListView` tenga ancho acotado.
    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final int maxChars = _lines.fold<int>(
          0,
          (int m, String line) => line.length > m ? line.length : m,
        );
        final double contentWidth = gutterWidth + QbolaSpacing.md +
            maxChars * _charWidth + QbolaSpacing.lg;
        final double width = contentWidth < constraints.maxWidth
            ? constraints.maxWidth
            : contentWidth;
        return SelectionArea(
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: SizedBox(width: width, child: list),
          ),
        );
      },
    );
  }

  Widget _buildRow(
    int index, {
    required double gutterWidth,
    required TextStyle codeStyle,
    required TextStyle gutterStyle,
  }) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        if (widget.showLineNumbers)
          SizedBox(
            width: gutterWidth,
            child: Text(
              '${index + 1}',
              textAlign: TextAlign.right,
              softWrap: false,
              style: gutterStyle,
            ),
          ),
        const SizedBox(width: QbolaSpacing.md),
        Expanded(child: _buildLine(index, codeStyle)),
      ],
    );
  }

  /// Línea del documento: texto plano, o con sus coincidencias resaltadas.
  Widget _buildLine(int index, TextStyle codeStyle) {
    final List<_TextMatch> matches = _matchesInLine(index);
    if (matches.isEmpty) {
      return Text(_lines[index], softWrap: _wrap, style: codeStyle);
    }
    return Text.rich(
      TextSpan(children: _highlightSpans(_lines[index], matches)),
      softWrap: _wrap,
      style: codeStyle,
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

/// Coincidencia de búsqueda: línea y rango `[start, end)` dentro de ella.
final class _TextMatch {
  const _TextMatch(this.lineIndex, this.start, this.end);

  final int lineIndex;
  final int start;
  final int end;
}
