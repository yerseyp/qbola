/// **FV5.3 · Lector de PPTX (solo lectura).**
///
/// Un `.pptx` es un ZIP (OOXML) con `ppt/presentation.xml` y `ppt/slides/N.xml`.
/// Este archivo extrae **el texto por forma y las imágenes embebidas** de cada
/// diapositiva y las presenta en una vista **paginada**.
///
/// No reproduce animaciones, transiciones, notas ni diseño *pixel-perfect*: el
/// objetivo es **lectura legible** (§8 del plan `docs/fv5-office-viewers.md`).
/// El parser es **puro** y corre en un isolate (ver `PptxViewer`).
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:qbola/ui/viewer/office_viewer_support.dart';
import 'package:xml/xml.dart';

// --- Límites (locales de FV5) -------------------------------------------------

/// Límites de memoria del lector de PPTX (§7 del plan).
final class PptxLimits {
  const PptxLimits({
    this.maxSlides = 300,
    this.maxSlideImageBytes = 8 * 1024 * 1024,
    this.maxTextBlocksPerSlide = 200,
  });

  final int maxSlides;
  final int maxSlideImageBytes;
  final int maxTextBlocksPerSlide;
}

// --- Modelo ------------------------------------------------------------------

/// Una diapositiva: bloques de texto (en orden) e imágenes embebidas.
final class PptxSlide {
  const PptxSlide({required this.texts, required this.images});
  final List<String> texts;
  final List<Uint8List> images;
}

/// Presentación completa y acotada.
final class PptxDeck {
  const PptxDeck({required this.slides, required this.truncated});
  final List<PptxSlide> slides;
  final bool truncated;
}

/// Petición de parseo (para ejecutarlo en isolate vía `compute`).
final class PptxParseRequest {
  const PptxParseRequest({required this.bytes});
  final Uint8List bytes;
}

/// Entrada de isolate: delega en [parsePptx].
PptxDeck? parsePptxRequest(PptxParseRequest request) =>
    parsePptx(request.bytes);

// --- Parser puro -------------------------------------------------------------

/// Interpreta [bytes] como PPTX. Devuelve `null` si no es un PPTX válido.
PptxDeck? parsePptx(Uint8List bytes, {PptxLimits limits = const PptxLimits()}) {
  if (bytes.isEmpty) {
    return null;
  }

  final Archive archive;
  try {
    archive = ZipDecoder().decodeBytes(bytes);
  } catch (_) {
    return null;
  }

  final ArchiveFile? presentationFile = archive.find('ppt/presentation.xml');
  if (presentationFile == null) {
    return null;
  }

  final XmlDocument presentation;
  try {
    presentation = XmlDocument.parse(
      utf8.decode(presentationFile.content, allowMalformed: true),
    );
  } catch (_) {
    return null;
  }

  final Map<String, String> presRels =
      _readRels(archive, 'ppt/_rels/presentation.xml.rels');

  // Orden de las diapositivas según `sldIdLst`.
  final List<String> slidePaths = <String>[];
  for (final XmlElement sldId in presentation.findAllElements('sldId')) {
    final String? target = presRels[sldId.getAttribute('r:id')];
    if (target != null) {
      slidePaths.add(_resolve('ppt', target));
    }
  }
  // Respaldo: si no hay lista, ordena `ppt/slides/slideN.xml`.
  if (slidePaths.isEmpty) {
    final List<ArchiveFile> slides = archive.files
        .where((ArchiveFile f) => f.name.startsWith('ppt/slides/slide'))
        .toList()
      ..sort((ArchiveFile a, ArchiveFile b) => a.name.compareTo(b.name));
    slidePaths.addAll(slides.map((ArchiveFile f) => f.name));
  }

  final List<PptxSlide> slides = <PptxSlide>[];
  bool truncated = false;
  for (final String path in slidePaths) {
    if (slides.length >= limits.maxSlides) {
      truncated = true;
      break;
    }
    final ArchiveFile? slideFile = archive.find(path);
    if (slideFile == null) {
      continue;
    }
    final PptxSlide? slide = _parseSlide(archive, path, slideFile, limits);
    if (slide != null) {
      slides.add(slide);
    }
  }

  if (slides.isEmpty) {
    return null;
  }
  return PptxDeck(slides: slides, truncated: truncated);
}

PptxSlide? _parseSlide(
  Archive archive,
  String slidePath,
  ArchiveFile file,
  PptxLimits limits,
) {
  final XmlDocument doc;
  try {
    doc = XmlDocument.parse(utf8.decode(file.content, allowMalformed: true));
  } catch (_) {
    return null;
  }

  final List<String> texts = <String>[];
  for (final XmlElement sp in doc.findAllElements('p:sp')) {
    if (texts.length >= limits.maxTextBlocksPerSlide) {
      break;
    }
    final StringBuffer block = StringBuffer();
    for (final XmlElement p in sp.findAllElements('a:p')) {
      final String line = p
          .findAllElements('a:t')
          .map((XmlElement t) => t.innerText)
          .join();
      if (line.trim().isEmpty) {
        continue;
      }
      if (block.isNotEmpty) {
        block.write('\n');
      }
      block.write(line.trim());
    }
    if (block.isNotEmpty) {
      texts.add(block.toString());
    }
  }

  // Relaciones de la diapositiva (para resolver imágenes).
  final int slash = slidePath.lastIndexOf('/');
  final String slideDir = slidePath.substring(0, slash);
  final String slideName = slidePath.substring(slash + 1);
  final Map<String, String> slideRels =
      _readRels(archive, '$slideDir/_rels/$slideName.rels');

  final List<Uint8List> images = <Uint8List>[];
  for (final XmlElement blip in doc.findAllElements('a:blip')) {
    final String? target = slideRels[blip.getAttribute('r:embed')];
    if (target == null) {
      continue;
    }
    final Uint8List? data =
        archive.find(_resolve(slideDir, target))?.readBytes();
    if (data == null || data.isEmpty || data.length > limits.maxSlideImageBytes) {
      continue;
    }
    images.add(data);
  }

  return PptxSlide(texts: texts, images: images);
}

// --- Utilidades de XML / rutas ----------------------------------------------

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

/// Resuelve [target] (posiblemente relativo con `..`) respecto a [baseDir].
String _resolve(String baseDir, String target) {
  if (target.startsWith('/')) {
    return target.substring(1);
  }
  final List<String> out = <String>[];
  for (final String part in '$baseDir/$target'.split('/')) {
    if (part == '..') {
      if (out.isNotEmpty) {
        out.removeLast();
      }
    } else if (part != '.' && part.isNotEmpty) {
      out.add(part);
    }
  }
  return out.join('/');
}

// --- Presentación ------------------------------------------------------------

/// Página de lectura paginada de un [PptxDeck] (una diapositiva por página).
class PptxPage extends StatefulWidget {
  const PptxPage({
    super.key,
    required this.name,
    required this.deck,
    this.sizeBytes = 0,
    this.onShare,
  });

  final String name;
  final PptxDeck deck;
  final int sizeBytes;
  final Future<void> Function()? onShare;

  @override
  State<PptxPage> createState() => _PptxPageState();
}

class _PptxPageState extends State<PptxPage> {
  bool? _darkOverride;
  int _current = 0;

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
              'PPTX · ${formatOfficeBytes(widget.sizeBytes)}',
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
          if (widget.deck.truncated)
            officeNoticeBand(
              theme,
              'Presentación grande: se muestran las primeras diapositivas.',
            ),
          Expanded(
            child: PageView.builder(
              itemCount: widget.deck.slides.length,
              onPageChanged: (int page) => setState(() => _current = page),
              itemBuilder: (BuildContext context, int index) =>
                  _slide(context, widget.deck.slides[index], theme),
            ),
          ),
          _pageIndicator(theme),
        ],
      ),
    );
  }

  Widget _slide(BuildContext context, PptxSlide slide, OfficeTheme theme) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          for (int i = 0; i < slide.texts.length; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Text(
                slide.texts[i],
                style: TextStyle(
                  color: theme.ink,
                  fontSize: i == 0 ? 22 : 15,
                  fontWeight: i == 0 ? FontWeight.w700 : FontWeight.w400,
                  height: 1.35,
                ),
              ),
            ),
          for (final Uint8List image in slide.images)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Image.memory(
                  image,
                  fit: BoxFit.contain,
                  cacheWidth:
                      (MediaQuery.of(context).size.width *
                              MediaQuery.of(context).devicePixelRatio)
                          .round(),
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => Text(
                    '[imagen no disponible]',
                    style: TextStyle(color: theme.faint, fontSize: 12.5),
                  ),
                ),
              ),
            ),
          if (slide.texts.isEmpty && slide.images.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                'Diapositiva sin contenido de texto.',
                style: TextStyle(color: theme.faint, fontSize: 13),
              ),
            ),
        ],
      ),
    );
  }

  Widget _pageIndicator(OfficeTheme theme) {
    return Container(
      width: double.infinity,
      color: theme.surface,
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Text(
        '${_current + 1} / ${widget.deck.slides.length}',
        textAlign: TextAlign.center,
        style: TextStyle(color: theme.faint, fontSize: 12.5),
      ),
    );
  }
}
