/// **FV5.2 · Lector de XLSX y CSV (solo lectura).**
///
/// Un `.xlsx` es un ZIP (OOXML) con `xl/workbook.xml`, `xl/sharedStrings.xml` y
/// `xl/worksheets/sheetN.xml`. Este archivo extrae **hojas y valores de celda**
/// y los presenta en una cuadrícula **virtualizada**.
///
/// No recalcula fórmulas ni interpreta formatos (fechas/moneda): muestra el
/// **valor almacenado**, que es lo que hace legible la hoja (§8 del plan
/// `docs/fv5-office-viewers.md`). El parser es **puro** y corre en un isolate
/// (ver `SheetViewer`).
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:qbola/ui/viewer/office_viewer_support.dart';
import 'package:xml/xml.dart';

// --- Límites (locales de FV5) -------------------------------------------------

/// Límites de memoria del lector de hojas (§7 del plan).
final class SheetLimits {
  const SheetLimits({
    this.maxRows = 5000,
    this.maxCols = 256,
    this.maxCells = 200000,
    this.maxSheets = 50,
  });

  final int maxRows;
  final int maxCols;
  final int maxCells;
  final int maxSheets;
}

// --- Modelo ------------------------------------------------------------------

/// Una hoja de cálculo ya interpretada.
final class SheetData {
  const SheetData({required this.name, required this.rows, required this.truncated});

  final String name;

  /// Filas de celdas (texto ya resuelto). Se recortan las celdas vacías finales.
  final List<List<String>> rows;

  /// `true` si se alcanzó algún tope de [SheetLimits].
  final bool truncated;
}

/// Libro con una o más hojas.
final class SheetWorkbook {
  const SheetWorkbook({required this.sheets, required this.truncated});
  final List<SheetData> sheets;
  final bool truncated;
}

/// Petición de parseo (para ejecutarlo en isolate vía `compute`).
final class SheetParseRequest {
  const SheetParseRequest({required this.bytes, required this.fileName});
  final Uint8List bytes;
  final String fileName;
}

/// Entrada de isolate: delega en [parseWorkbook].
SheetWorkbook? parseWorkbookRequest(SheetParseRequest request) =>
    parseWorkbook(request.bytes, fileName: request.fileName);

// --- Parser puro -------------------------------------------------------------

/// Interpreta [bytes] como hoja de cálculo. Devuelve `null` si no es válida
/// (→ el visor delega en el sistema). CSV por extensión; XLSX por estructura.
SheetWorkbook? parseWorkbook(
  Uint8List bytes, {
  required String fileName,
  SheetLimits limits = const SheetLimits(),
}) {
  if (bytes.isEmpty) {
    return null;
  }
  if (fileName.toLowerCase().endsWith('.csv')) {
    return _parseCsv(bytes, limits);
  }
  return _parseXlsx(bytes, limits);
}

// --- CSV ---------------------------------------------------------------------

SheetWorkbook _parseCsv(Uint8List bytes, SheetLimits limits) {
  final String text = utf8.decode(bytes, allowMalformed: true);
  final String delimiter = _detectDelimiter(text);
  final List<List<String>> all = _splitCsv(text, delimiter);

  bool truncated = false;
  final List<List<String>> rows = <List<String>>[];
  int cells = 0;
  for (final List<String> row in all) {
    if (rows.length >= limits.maxRows) {
      truncated = true;
      break;
    }
    rows.add(_boundedRow(row, limits, () => truncated = true, cells));
    cells += rows.last.length;
    if (cells >= limits.maxCells) {
      truncated = true;
      break;
    }
  }

  return SheetWorkbook(
    sheets: <SheetData>[
      SheetData(name: 'CSV', rows: rows, truncated: truncated),
    ],
    truncated: truncated,
  );
}

String _detectDelimiter(String text) {
  final int firstBreak = text.indexOf('\n');
  final String firstLine = firstBreak < 0 ? text : text.substring(0, firstBreak);
  final int commas = ','.allMatches(firstLine).length;
  final int semicolons = ';'.allMatches(firstLine).length;
  return semicolons > commas ? ';' : ',';
}

List<List<String>> _splitCsv(String text, String delimiter) {
  final List<List<String>> rows = <List<String>>[];
  List<String> current = <String>[];
  final StringBuffer field = StringBuffer();
  bool inQuotes = false;
  int i = 0;
  while (i < text.length) {
    final String ch = text[i];
    if (inQuotes) {
      if (ch == '"') {
        if (i + 1 < text.length && text[i + 1] == '"') {
          field.write('"');
          i += 2;
          continue;
        }
        inQuotes = false;
        i++;
        continue;
      }
      field.write(ch);
      i++;
      continue;
    }
    if (ch == '"') {
      inQuotes = true;
      i++;
      continue;
    }
    if (ch == delimiter) {
      current.add(field.toString());
      field.clear();
      i++;
      continue;
    }
    if (ch == '\r') {
      i++;
      continue;
    }
    if (ch == '\n') {
      current.add(field.toString());
      field.clear();
      rows.add(current);
      current = <String>[];
      i++;
      continue;
    }
    field.write(ch);
    i++;
  }
  if (field.isNotEmpty || current.isNotEmpty) {
    current.add(field.toString());
    rows.add(current);
  }
  return rows;
}

// --- XLSX --------------------------------------------------------------------

SheetWorkbook? _parseXlsx(Uint8List bytes, SheetLimits limits) {
  final Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes);
  } catch (_) {
    return null;
  }

  final ArchiveFile? workbookFile = archive.find('xl/workbook.xml');
  if (workbookFile == null) {
    return null;
  }

  final XmlDocument workbook;
  try {
    workbook = XmlDocument.parse(
      utf8.decode(workbookFile.content, allowMalformed: true),
    );
  } catch (_) {
    return null;
  }

  final Map<String, String> rels = _readRels(archive, 'xl/_rels/workbook.xml.rels');
  final List<String> shared = _readSharedStrings(archive);

  final List<SheetData> sheets = <SheetData>[];
  bool truncated = false;
  for (final XmlElement sheet in workbook.findAllElements('sheet')) {
    if (sheets.length >= limits.maxSheets) {
      truncated = true;
      break;
    }
    final String name = sheet.getAttribute('name') ?? 'Hoja ${sheets.length + 1}';
    final String? target = rels[sheet.getAttribute('r:id')];
    final String? path =
        target == null ? null : (target.startsWith('/') ? target.substring(1) : 'xl/$target');
    final ArchiveFile? sheetFile = path == null ? null : archive.find(path);
    if (sheetFile == null) {
      continue;
    }
    final SheetData? data = _parseSheet(sheetFile, name, shared, limits);
    if (data != null) {
      sheets.add(data);
      truncated = truncated || data.truncated;
    }
  }

  if (sheets.isEmpty) {
    return null;
  }
  return SheetWorkbook(sheets: sheets, truncated: truncated);
}

SheetData? _parseSheet(
  ArchiveFile file,
  String name,
  List<String> shared,
  SheetLimits limits,
) {
  final XmlDocument doc;
  try {
    doc = XmlDocument.parse(utf8.decode(file.content, allowMalformed: true));
  } catch (_) {
    return null;
  }

  final List<List<String>> rows = <List<String>>[];
  bool truncated = false;
  int cells = 0;

  for (final XmlElement row in doc.findAllElements('row')) {
    if (rows.length >= limits.maxRows || cells >= limits.maxCells) {
      truncated = true;
      break;
    }
    final List<String> values = <String>[];
    for (final XmlElement c in row.findElements('c')) {
      final int index = _columnIndex(c.getAttribute('r'));
      if (index >= limits.maxCols) {
        truncated = true;
        break;
      }
      final int at = index < 0 ? values.length : index;
      while (values.length <= at) {
        values.add('');
      }
      values[at] = _cellValue(c, shared);
      cells++;
    }
    rows.add(_trimTrailingEmpty(values));
  }

  return SheetData(name: name, rows: rows, truncated: truncated);
}

String _cellValue(XmlElement c, List<String> shared) {
  switch (c.getAttribute('t')) {
    case 's':
      final int? idx = int.tryParse(_first(c, 'v')?.innerText ?? '');
      if (idx != null && idx >= 0 && idx < shared.length) {
        return shared[idx];
      }
      return '';
    case 'inlineStr':
      final XmlElement? inline = _first(c, 'is');
      return inline == null
          ? ''
          : inline
              .findAllElements('t')
              .map((XmlElement t) => t.innerText)
              .join();
    case 'b':
      return _first(c, 'v')?.innerText == '1' ? 'VERDADERO' : 'FALSO';
    default:
      return _first(c, 'v')?.innerText ?? '';
  }
}

List<String> _readSharedStrings(Archive archive) {
  final ArchiveFile? file = archive.find('xl/sharedStrings.xml');
  if (file == null) {
    return const <String>[];
  }
  try {
    final XmlDocument doc =
        XmlDocument.parse(utf8.decode(file.content, allowMalformed: true));
    return doc
        .findAllElements('si')
        .map(
          (XmlElement si) =>
              si.findAllElements('t').map((XmlElement t) => t.innerText).join(),
        )
        .toList();
  } catch (_) {
    return const <String>[];
  }
}

Map<String, String> _readRels(Archive archive, String path) {
  final ArchiveFile? file = archive.find(path);
  if (file == null) {
    return const <String, String>{};
  }
  try {
    final XmlDocument doc =
        XmlDocument.parse(utf8.decode(file.content, allowMalformed: true));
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

/// Índice de columna (0-based) a partir de una referencia como `B7` → 1.
int _columnIndex(String? ref) {
  if (ref == null) {
    return -1;
  }
  int value = 0;
  int letters = 0;
  for (int i = 0; i < ref.length; i++) {
    final int c = ref.codeUnitAt(i);
    if (c >= 65 && c <= 90) {
      value = value * 26 + (c - 64);
      letters++;
    } else {
      break;
    }
  }
  return letters == 0 ? -1 : value - 1;
}

List<String> _boundedRow(
  List<String> row,
  SheetLimits limits,
  void Function() onCut,
  int alreadyCounted,
) {
  if (row.length > limits.maxCols) {
    onCut();
    return _trimTrailingEmpty(row.sublist(0, limits.maxCols));
  }
  return _trimTrailingEmpty(row);
}

List<String> _trimTrailingEmpty(List<String> row) {
  int end = row.length;
  while (end > 0 && row[end - 1].trim().isEmpty) {
    end--;
  }
  return row.sublist(0, end);
}

XmlElement? _first(XmlElement parent, String name) {
  final Iterable<XmlElement> found = parent.findElements(name);
  return found.isEmpty ? null : found.first;
}

// --- Presentación ------------------------------------------------------------

/// Página de lectura de un [SheetWorkbook], con cuadrícula **virtualizada**
/// (solo se construyen las filas visibles) y selector de hoja.
class SheetPage extends StatefulWidget {
  const SheetPage({
    super.key,
    required this.name,
    required this.workbook,
    this.sizeBytes = 0,
    this.onShare,
  });

  final String name;
  final SheetWorkbook workbook;
  final int sizeBytes;
  final Future<void> Function()? onShare;

  @override
  State<SheetPage> createState() => _SheetPageState();
}

class _SheetPageState extends State<SheetPage> {
  static const double _rowHeight = 30;
  static const double _cellWidth = 120;
  static const double _gutterWidth = 48;

  bool? _darkOverride;
  int _sheetIndex = 0;

  @override
  Widget build(BuildContext context) {
    final OfficeTheme theme = OfficeTheme.resolve(context, _darkOverride);
    final bool isDark =
        _darkOverride ?? Theme.of(context).brightness == Brightness.dark;
    final SheetData sheet = widget.workbook.sheets[_sheetIndex];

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
              '${_formatLabel(widget.name)} · ${formatOfficeBytes(widget.sizeBytes)}',
              style: TextStyle(fontSize: 11.5, color: theme.faint),
            ),
          ],
        ),
        actions: <Widget>[
          if (widget.onShare != null)
            IconButton(
              tooltip: 'Compartir',
              icon: const Icon(Icons.share_outlined),
              onPressed: () => widget.onShare!(),
            ),
          officeThemeToggle(
            isDark: isDark,
            onToggle: () => setState(() => _darkOverride = !isDark),
          ),
        ],
      ),
      body: Column(
        children: <Widget>[
          if (widget.workbook.sheets.length > 1) _sheetSelector(theme),
          if (widget.workbook.truncated || sheet.truncated)
            officeNoticeBand(theme, 'Hoja grande: se muestra una parte del contenido.'),
          Expanded(child: _grid(sheet, theme)),
        ],
      ),
    );
  }

  Widget _sheetSelector(OfficeTheme theme) {
    return SizedBox(
      height: 44,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        itemCount: widget.workbook.sheets.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (BuildContext context, int index) {
          final bool selected = index == _sheetIndex;
          return Center(
            child: ChoiceChip(
              label: Text(widget.workbook.sheets[index].name),
              selected: selected,
              labelStyle: TextStyle(
                color: selected ? theme.surface : theme.ink,
                fontSize: 12.5,
              ),
              selectedColor: theme.ink,
              backgroundColor: theme.chip,
              side: BorderSide(color: theme.line),
              onSelected: (_) => setState(() => _sheetIndex = index),
            ),
          );
        },
      ),
    );
  }

  Widget _grid(SheetData sheet, OfficeTheme theme) {
    final int cols = _usedColumns(sheet);
    final double totalWidth = _gutterWidth + cols * _cellWidth;
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: SizedBox(
        width: totalWidth,
        child: Column(
          children: <Widget>[
            _headerRow(cols, theme),
            Expanded(
              child: sheet.rows.isEmpty
                  ? Center(
                      child: Text(
                        'Hoja vacía',
                        style: TextStyle(color: theme.faint),
                      ),
                    )
                  : ListView.builder(
                      padding: EdgeInsets.zero,
                      itemExtent: _rowHeight,
                      itemCount: sheet.rows.length,
                      itemBuilder: (BuildContext context, int index) =>
                          _dataRow(sheet.rows[index], index, cols, theme),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _headerRow(int cols, OfficeTheme theme) {
    return _rowFrame(
      theme,
      <Widget>[
        _cell('', theme, width: _gutterWidth, header: true),
        for (int c = 0; c < cols; c++)
          _cell(_columnLabel(c), theme, header: true),
      ],
    );
  }

  Widget _dataRow(List<String> row, int index, int cols, OfficeTheme theme) {
    return _rowFrame(
      theme,
      <Widget>[
        _cell('${index + 1}', theme, width: _gutterWidth, header: true),
        for (int c = 0; c < cols; c++) _cell(c < row.length ? row[c] : '', theme),
      ],
    );
  }

  Widget _rowFrame(OfficeTheme theme, List<Widget> children) {
    return SizedBox(height: _rowHeight, child: Row(children: children));
  }

  Widget _cell(
    String text,
    OfficeTheme theme, {
    double width = _cellWidth,
    bool header = false,
  }) {
    return Container(
      width: width,
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: BoxDecoration(
        color: header ? theme.chip : null,
        border: Border(
          right: BorderSide(color: theme.line, width: 0.6),
          bottom: BorderSide(color: theme.line, width: 0.6),
        ),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(
          color: header ? theme.faint : theme.ink,
          fontSize: 12.5,
          fontWeight: header ? FontWeight.w600 : FontWeight.w400,
        ),
      ),
    );
  }

  int _usedColumns(SheetData sheet) {
    int cols = 0;
    for (final List<String> row in sheet.rows) {
      if (row.length > cols) {
        cols = row.length;
      }
    }
    return cols;
  }

  String _formatLabel(String fileName) {
    final int dot = fileName.lastIndexOf('.');
    if (dot < 0 || dot == fileName.length - 1) {
      return 'XLSX';
    }
    return fileName.substring(dot + 1).toUpperCase();
  }

  String _columnLabel(int index) {
    int n = index;
    final StringBuffer sb = StringBuffer();
    while (true) {
      sb.write(String.fromCharCode(65 + (n % 26)));
      n = n ~/ 26 - 1;
      if (n < 0) {
        break;
      }
    }
    return sb.toString().split('').reversed.join();
  }
}
