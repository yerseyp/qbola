/// **FV5.1 · Lector de DOCX (solo lectura).**
///
/// Un `.docx` es un ZIP (OOXML) con `word/document.xml` dentro. Este archivo
/// extrae **párrafos, encabezados, formato de run (negrita/cursiva/subrayado),
/// listas, tablas e imágenes embebidas** y los presenta con widgets Flutter.
///
/// No es un motor *pixel-perfect*: el objetivo es **lectura legible** (§8 del
/// plan `docs/fv5-office-viewers.md`). El parser es **puro** (sin `BuildContext`)
/// y corre en un isolate (ver `DocxViewer`).
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:qbola/ui/viewer/office_viewer_support.dart';
import 'package:xml/xml.dart';

// --- Límites (locales de FV5; no son constantes de protocolo) -----------------

/// Límites de memoria del lector de DOCX (§7 del plan).
final class DocxLimits {
  const DocxLimits({
    this.maxBlocks = 20000,
    this.maxInlineImageBytes = 4 * 1024 * 1024,
  });

  /// Tope de bloques (párrafos/listas/tablas/imágenes).
  final int maxBlocks;

  /// Imágenes embebidas mayores que esto no se decodifican.
  final int maxInlineImageBytes;
}

// --- Modelo ------------------------------------------------------------------

/// Bloque de nivel superior dentro de un DOCX.
sealed class DocxBlock {
  const DocxBlock();
}

/// Encabezado (`Heading 1..6` / `Title`). [level] va de 1 a 6.
final class DocxHeading extends DocxBlock {
  const DocxHeading(this.level, this.text);
  final int level;
  final String text;
}

/// Run de texto con formato.
final class DocxRun {
  const DocxRun(
    this.text, {
    this.bold = false,
    this.italic = false,
    this.underline = false,
  });

  final String text;
  final bool bold;
  final bool italic;
  final bool underline;
}

/// Párrafo normal, compuesto por runs con formato.
final class DocxParagraph extends DocxBlock {
  const DocxParagraph(this.runs);
  final List<DocxRun> runs;
}

/// Elemento de lista (bullet).
final class DocxListItem extends DocxBlock {
  const DocxListItem(this.text);
  final String text;
}

/// Tabla simple: filas de celdas de texto.
final class DocxTable extends DocxBlock {
  const DocxTable(this.rows);
  final List<List<String>> rows;
}

/// Imagen embebida.
final class DocxImage extends DocxBlock {
  const DocxImage(this.bytes, {this.alt});
  final Uint8List bytes;
  final String? alt;
}

/// Documento ya interpretado y acotado.
final class DocxDocument {
  const DocxDocument({required this.blocks, required this.truncated});
  final List<DocxBlock> blocks;

  /// `true` si se alcanzó [DocxLimits.maxBlocks].
  final bool truncated;
}

// --- Parser puro -------------------------------------------------------------

/// Interpreta [bytes] como DOCX. Devuelve `null` si no es un DOCX válido
/// (→ el visor delega en el sistema).
DocxDocument? parseDocx(Uint8List bytes, {DocxLimits limits = const DocxLimits()}) {
  if (bytes.isEmpty) {
    return null;
  }

  final Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes);
  } catch (_) {
    return null;
  }

  final ArchiveFile? mainFile = archive.find('word/document.xml');
  if (mainFile == null) {
    return null;
  }

  final XmlDocument document;
  try {
    document =
        XmlDocument.parse(utf8.decode(mainFile.content, allowMalformed: true));
  } catch (_) {
    return null;
  }

  final XmlElement? body = _first(document.rootElement, 'w:body');
  if (body == null) {
    return null;
  }

  final Map<String, String> rels = _readRelationships(archive);

  final List<DocxBlock> blocks = <DocxBlock>[];
  bool truncated = false;
  for (final XmlElement child in body.childElements) {
    if (blocks.length >= limits.maxBlocks) {
      truncated = true;
      break;
    }
    switch (child.name.local) {
      case 'p':
        _parseParagraph(child, blocks, limits, rels, archive);
      case 'tbl':
        final DocxTable? table = _parseTable(child);
        if (table != null) {
          blocks.add(table);
        }
      default:
        break;
    }
  }

  return DocxDocument(blocks: blocks, truncated: truncated);
}

void _parseParagraph(
  XmlElement p,
  List<DocxBlock> out,
  DocxLimits limits,
  Map<String, String> rels,
  Archive archive,
) {
  // Imágenes del párrafo (dibujos de Word → `a:blip`).
  for (final XmlElement blip in p.findAllElements('a:blip')) {
    final Uint8List? image =
        _imageBytes(blip.getAttribute('r:embed'), rels, archive, limits);
    if (image != null) {
      out.add(DocxImage(image));
    }
  }

  final XmlElement? pPr = _first(p, 'w:pPr');
  final String? styleId =
      pPr == null ? null : _first(pPr, 'w:pStyle')?.getAttribute('w:val');
  final int? heading = _headingLevel(styleId);
  final bool isList = pPr != null && _first(pPr, 'w:numPr') != null;

  final String text = _plainText(p);
  if (text.trim().isEmpty && heading == null && !isList) {
    return; // párrafo vacío (espaciador)
  }

  if (heading != null) {
    out.add(DocxHeading(heading, text.trim()));
    return;
  }
  if (isList) {
    out.add(DocxListItem(text.trim()));
    return;
  }
  out.add(DocxParagraph(_runs(p)));
}

List<DocxRun> _runs(XmlElement p) {
  final List<DocxRun> runs = <DocxRun>[];
  for (final XmlElement r in p.findAllElements('w:r')) {
    final String text = _runText(r);
    if (text.isEmpty) {
      continue;
    }
    final XmlElement? rPr = _first(r, 'w:rPr');
    runs.add(
      DocxRun(
        text,
        bold: _toggle(rPr, 'w:b'),
        italic: _toggle(rPr, 'w:i'),
        underline: _toggle(rPr, 'w:u'),
      ),
    );
  }
  return runs;
}

DocxTable? _parseTable(XmlElement tbl) {
  final List<List<String>> rows = <List<String>>[];
  for (final XmlElement tr in tbl.findElements('w:tr')) {
    final List<String> cells = <String>[];
    for (final XmlElement tc in tr.findElements('w:tc')) {
      cells.add(_plainText(tc).trim());
    }
    if (cells.isNotEmpty) {
      rows.add(cells);
    }
  }
  return rows.isEmpty ? null : DocxTable(rows);
}

// --- Utilidades de XML -------------------------------------------------------

XmlElement? _first(XmlElement parent, String name) {
  final Iterable<XmlElement> found = parent.findElements(name);
  return found.isEmpty ? null : found.first;
}

/// Texto plano: concatena todos los `w:t`, con `w:tab`/`w:br` como espacios/saltos.
String _plainText(XmlElement element) {
  final StringBuffer sb = StringBuffer();
  for (final XmlElement child in element.descendants.whereType<XmlElement>()) {
    switch (child.name.local) {
      case 't':
        sb.write(child.innerText);
      case 'tab':
        sb.write('\t');
      case 'br':
      case 'cr':
        sb.write('\n');
      default:
        break;
    }
  }
  return sb.toString();
}

String _runText(XmlElement r) {
  final StringBuffer sb = StringBuffer();
  for (final XmlElement child in r.childElements) {
    switch (child.name.local) {
      case 't':
        sb.write(child.innerText);
      case 'tab':
        sb.write('\t');
      case 'br':
      case 'cr':
        sb.write('\n');
      default:
        break;
    }
  }
  return sb.toString();
}

/// `true` si el toggle `w:b`/`w:i`/`w:u` está activo (sin `w:val` ⇒ activo).
bool _toggle(XmlElement? rPr, String name) {
  if (rPr == null) {
    return false;
  }
  final XmlElement? el = _first(rPr, name);
  if (el == null) {
    return false;
  }
  final String? val = el.getAttribute('w:val');
  if (val == null) {
    return true;
  }
  return val != '0' && val.toLowerCase() != 'false' && val != 'none';
}

int? _headingLevel(String? styleId) {
  if (styleId == null) {
    return null;
  }
  final String s = styleId.toLowerCase();
  if (s == 'title') {
    return 1;
  }
  final Match? match = RegExp(r'heading\s*(\d)').firstMatch(s);
  if (match != null) {
    return int.parse(match.group(1)!).clamp(1, 6);
  }
  return null;
}

Map<String, String> _readRelationships(Archive archive) {
  final ArchiveFile? relsFile = archive.find('word/_rels/document.xml.rels');
  if (relsFile == null) {
    return const <String, String>{};
  }
  try {
    final XmlDocument doc = XmlDocument.parse(
      utf8.decode(relsFile.content, allowMalformed: true),
    );
    final Map<String, String> map = <String, String>{};
    for (final XmlElement rel in doc.findAllElements('Relationship')) {
      final String? id = rel.getAttribute('Id');
      final String? target = rel.getAttribute('Target');
      if (id != null && target != null) {
        map[id] = target;
      }
    }
    return map;
  } catch (_) {
    return const <String, String>{};
  }
}

Uint8List? _imageBytes(
  String? relId,
  Map<String, String> rels,
  Archive archive,
  DocxLimits limits,
) {
  if (relId == null) {
    return null;
  }
  final String? target = rels[relId];
  if (target == null) {
    return null;
  }
  final String path =
      target.startsWith('/') ? target.substring(1) : 'word/$target';
  final Uint8List? data = archive.find(path)?.readBytes();
  if (data == null || data.isEmpty || data.length > limits.maxInlineImageBytes) {
    return null;
  }
  return data;
}

// --- Presentación ------------------------------------------------------------

/// Página de lectura de un [DocxDocument] ya interpretado.
class DocxReaderPage extends StatefulWidget {
  const DocxReaderPage({
    super.key,
    required this.name,
    required this.document,
    this.sizeBytes = 0,
  });

  final String name;
  final DocxDocument document;
  final int sizeBytes;

  @override
  State<DocxReaderPage> createState() => _DocxReaderPageState();
}

class _DocxReaderPageState extends State<DocxReaderPage> {
  /// `null` ⇒ sigue el tema de la app; si no, anula la sesión (§9).
  bool? _darkOverride;

  @override
  Widget build(BuildContext context) {
    final OfficeTheme theme = OfficeTheme.resolve(context, _darkOverride);
    final bool isDark =
        _darkOverride ?? Theme.of(context).brightness == Brightness.dark;

    return Scaffold(
      backgroundColor: theme.bg,
      appBar: AppBar(
        backgroundColor: theme.surface,
        foregroundColor: theme.ink,
        elevation: 0,
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Text(
              widget.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w600),
            ),
            Text(
              'DOCX · ${formatOfficeBytes(widget.sizeBytes)}',
              style: TextStyle(fontSize: 11.5, color: theme.faint),
            ),
          ],
        ),
        actions: <Widget>[
          officeThemeToggle(
            isDark: isDark,
            onToggle: () => setState(() => _darkOverride = !isDark),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          if (widget.document.truncated)
            officeNoticeBand(
              theme,
              'Documento grande: se muestra una parte del contenido.',
            ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              itemCount: widget.document.blocks.length,
              itemBuilder: (BuildContext context, int index) =>
                  _buildBlock(context, widget.document.blocks[index], theme),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBlock(BuildContext context, DocxBlock block, OfficeTheme theme) {
    switch (block) {
      case DocxHeading(:final int level, :final String text):
        return Padding(
          padding: const EdgeInsets.only(top: 18, bottom: 6),
          child: Text(
            text,
            style: TextStyle(
              color: theme.ink,
              fontSize: _headingFontSize(level),
              fontWeight: FontWeight.w700,
              height: 1.25,
            ),
          ),
        );
      case DocxParagraph(:final List<DocxRun> runs):
        if (runs.isEmpty) {
          return const SizedBox(height: 8);
        }
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Text.rich(
            TextSpan(
              children: <InlineSpan>[
                for (final DocxRun run in runs) _runSpan(run, theme),
              ],
            ),
            style: TextStyle(color: theme.ink, fontSize: 14.5, height: 1.45),
          ),
        );
      case DocxListItem(:final String text):
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 2.5),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                '•  ',
                style: TextStyle(color: theme.ink, fontSize: 14.5, height: 1.45),
              ),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(color: theme.ink, fontSize: 14.5, height: 1.45),
                ),
              ),
            ],
          ),
        );
      case DocxTable(:final List<List<String>> rows):
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: _buildTable(rows, theme),
        );
      case DocxImage(:final Uint8List bytes):
        final int cacheWidth =
            (MediaQuery.of(context).size.width *
                    MediaQuery.of(context).devicePixelRatio)
                .round();
        return Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Image.memory(
              bytes,
              fit: BoxFit.contain,
              cacheWidth: cacheWidth,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => Text(
                '[imagen no disponible]',
                style: TextStyle(color: theme.faint, fontSize: 12.5),
              ),
            ),
          ),
        );
    }
  }

  InlineSpan _runSpan(DocxRun run, OfficeTheme theme) {
    return TextSpan(
      text: run.text,
      style: TextStyle(
        color: theme.ink,
        fontWeight: run.bold ? FontWeight.w700 : FontWeight.w400,
        fontStyle: run.italic ? FontStyle.italic : FontStyle.normal,
        decoration: run.underline ? TextDecoration.underline : null,
        decorationColor: theme.ink,
      ),
    );
  }

  Widget _buildTable(List<List<String>> rows, OfficeTheme theme) {
    return Table(
      border: TableBorder.all(color: theme.line, width: 0.8),
      defaultVerticalAlignment: TableCellVerticalAlignment.top,
      children: <TableRow>[
        for (int r = 0; r < rows.length; r++)
          TableRow(
            decoration: r == 0 ? BoxDecoration(color: theme.chip) : null,
            children: <Widget>[
              for (final String cell in rows[r])
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  child: Text(
                    cell,
                    style: TextStyle(
                      color: theme.ink,
                      fontSize: 13,
                      height: 1.3,
                      fontWeight: r == 0 ? FontWeight.w600 : FontWeight.w400,
                    ),
                  ),
                ),
            ],
          ),
      ],
    );
  }

  double _headingFontSize(int level) {
    switch (level) {
      case 1:
        return 23;
      case 2:
        return 20;
      case 3:
        return 17.5;
      default:
        return 15.5;
    }
  }
}
