import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:photo_manager/photo_manager.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Galería del dispositivo **dentro** del panel de adjuntos.
///
/// Muestra una rejilla de miniaturas reales (paginada, sin cargar los originales
/// en memoria) con selección múltiple de fotos y vídeos. Informa de la selección
/// hacia arriba; el envío lo hace el panel con el flujo existente.
class AttachmentGalleryView extends StatefulWidget {
  const AttachmentGalleryView({super.key, required this.onSelectionChanged});

  /// Selección actual (en orden de elección).
  final ValueChanged<List<AssetEntity>> onSelectionChanged;

  @override
  State<AttachmentGalleryView> createState() => _AttachmentGalleryViewState();
}

enum _GalleryState { checking, denied, restricted, ready, empty, error }

class _AttachmentGalleryViewState extends State<AttachmentGalleryView>
    with WidgetsBindingObserver {
  static const int _pageSize = 60;
  static const ThumbnailSize _thumbSize = ThumbnailSize(300, 300);

  final ScrollController _scroll = ScrollController();

  /// Caché de miniaturas por id (evita recomputar en cada rebuild).
  final Map<String, Future<Uint8List?>> _thumbs = <String, Future<Uint8List?>>{};

  _GalleryState _state = _GalleryState.checking;
  AssetPathEntity? _album;
  final List<AssetEntity> _assets = <AssetEntity>[];
  final List<AssetEntity> _selected = <AssetEntity>[];
  int _page = 0;
  bool _loadingMore = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _scroll.addListener(_onScroll);
    unawaited(_load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _scroll.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Al volver de Ajustes (o del selector del sistema), vuelve a comprobar el
    // permiso: así el usuario ve la galería sin tener que cambiar de categoría.
    if (state == AppLifecycleState.resumed &&
        (_state == _GalleryState.denied ||
            _state == _GalleryState.restricted)) {
      unawaited(_load());
    }
  }

  void _onScroll() {
    if (!_scroll.hasClients) {
      return;
    }
    if (_scroll.position.pixels >=
        _scroll.position.maxScrollExtent - 400) {
      unawaited(_loadMore());
    }
  }

  Future<void> _load() async {
    setState(() => _state = _GalleryState.checking);
    final PermissionState permission = await PhotoManager.requestPermissionExtend();
    if (!mounted) {
      return;
    }
    if (permission == PermissionState.denied) {
      setState(() => _state = _GalleryState.denied);
      return;
    }
    final bool limited = permission == PermissionState.limited;
    try {
      final List<AssetPathEntity> albums = await PhotoManager.getAssetPathList(
        type: RequestType.common,
        onlyAll: true,
        filterOption: FilterOptionGroup(
          orders: <OrderOption>[
            const OrderOption(type: OrderOptionType.createDate, asc: false),
          ],
        ),
      );
      if (!mounted) {
        return;
      }
      if (albums.isEmpty) {
        setState(() => _state = _GalleryState.empty);
        return;
      }
      _album = albums.first;
      _assets.clear();
      _page = 0;
      await _loadMore();
      if (!mounted) {
        return;
      }
      setState(() {
        _state = _assets.isEmpty
            ? _GalleryState.empty
            : (limited ? _GalleryState.restricted : _GalleryState.ready);
      });
    } on Object {
      if (mounted) {
        setState(() => _state = _GalleryState.error);
      }
    }
  }

  /// Reabre el selector del sistema para ampliar el acceso parcial actual.
  Future<void> _chooseMore() async {
    await PhotoManager.presentLimited(type: RequestType.common);
    if (mounted) {
      unawaited(_load());
    }
  }

  Future<void> _loadMore() async {
    final AssetPathEntity? album = _album;
    if (album == null || _loadingMore) {
      return;
    }
    _loadingMore = true;
    try {
      final List<AssetEntity> next = await album.getAssetListPaged(
        page: _page,
        size: _pageSize,
      );
      if (!mounted) {
        return;
      }
      if (next.isNotEmpty) {
        setState(() {
          _assets.addAll(next);
          _page += 1;
        });
      }
    } on Object {
      // La paginación no debe romper la galería: se detiene en lo cargado.
    } finally {
      _loadingMore = false;
    }
  }

  void _toggle(AssetEntity asset) {
    final int index = _selected.indexWhere(
      (AssetEntity a) => a.id == asset.id,
    );
    setState(() {
      if (index >= 0) {
        _selected.removeAt(index);
      } else {
        _selected.add(asset);
      }
    });
    widget.onSelectionChanged(List<AssetEntity>.unmodifiable(_selected));
  }

  Future<Uint8List?> _thumbFor(AssetEntity asset) => _thumbs.putIfAbsent(
    asset.id,
    () => asset.thumbnailDataWithSize(_thumbSize, quality: 70),
  );

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    switch (_state) {
      case _GalleryState.checking:
        return const Center(child: CircularProgressIndicator());
      case _GalleryState.denied:
        return _message(
          scheme,
          Icons.photo_library_outlined,
          'Qbolá necesita permiso para ver tus fotos y vídeos.',
          action: FilledButton(
            onPressed: () => PhotoManager.openSetting(),
            child: const Text('Abrir Ajustes'),
          ),
        );
      case _GalleryState.error:
        return _message(
          scheme,
          Icons.error_outline,
          'No se pudo abrir la galería.',
          action: OutlinedButton(
            onPressed: _load,
            child: const Text('Reintentar'),
          ),
        );
      case _GalleryState.empty:
        return _message(
          scheme,
          Icons.image_not_supported_outlined,
          'No hay fotos ni vídeos en el dispositivo.',
        );
      case _GalleryState.ready:
      case _GalleryState.restricted:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (_state == _GalleryState.restricted)
              Padding(
                padding: const EdgeInsets.only(bottom: QbolaSpacing.sm),
                child: Row(
                  children: <Widget>[
                    Expanded(
                      child: Text(
                        'Acceso parcial: solo ves las fotos que autorizaste.',
                        style: Theme.of(context).textTheme.labelSmall,
                      ),
                    ),
                    TextButton(
                      onPressed: _chooseMore,
                      child: const Text('Elegir más'),
                    ),
                  ],
                ),
              ),
            Expanded(
              child: GridView.builder(
                controller: _scroll,
                padding: EdgeInsets.zero,
                gridDelegate:
                    const SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: 3,
                      mainAxisSpacing: 3,
                      crossAxisSpacing: 3,
                    ),
                itemCount: _assets.length,
                itemBuilder: (BuildContext context, int index) {
                  final AssetEntity asset = _assets[index];
                  final int selectedIndex = _selected.indexWhere(
                    (AssetEntity a) => a.id == asset.id,
                  );
                  return _Tile(
                    asset: asset,
                    thumbFuture: _thumbFor(asset),
                    selectedIndex: selectedIndex,
                    onTap: () => _toggle(asset),
                  );
                },
              ),
            ),
          ],
        );
    }
  }

  Widget _message(
    ColorScheme scheme,
    IconData icon,
    String text, {
    Widget? action,
  }) => Center(
    child: Padding(
      padding: const EdgeInsets.all(QbolaSpacing.lg),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(icon, size: 32, color: scheme.outline),
          const SizedBox(height: QbolaSpacing.sm),
          Text(
            text,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          if (action != null) ...<Widget>[
            const SizedBox(height: QbolaSpacing.lg),
            action,
          ],
        ],
      ),
    ),
  );
}

/// Celda de la rejilla: miniatura + marca de vídeo + indicador de selección.
class _Tile extends StatelessWidget {
  const _Tile({
    required this.asset,
    required this.thumbFuture,
    required this.selectedIndex,
    required this.onTap,
  });

  final AssetEntity asset;
  final Future<Uint8List?> thumbFuture;
  final int selectedIndex;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool selected = selectedIndex >= 0;
    return GestureDetector(
      onTap: onTap,
      child: Stack(
        fit: StackFit.expand,
        children: <Widget>[
          ClipRRect(
            borderRadius: BorderRadius.circular(QbolaRadius.sm),
            child: FutureBuilder<Uint8List?>(
              future: thumbFuture,
              builder: (BuildContext context, AsyncSnapshot<Uint8List?> snap) {
                final Uint8List? bytes = snap.data;
                if (bytes == null) {
                  return Container(color: scheme.surfaceContainerHighest);
                }
                return Image.memory(
                  bytes,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                );
              },
            ),
          ),
          if (asset.type == AssetType.video)
            Positioned(
              left: 4,
              bottom: 4,
              child: _Badge(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: <Widget>[
                    const Icon(
                      Icons.play_arrow,
                      size: 12,
                      color: Colors.white,
                    ),
                    const SizedBox(width: 2),
                    Text(
                      _duration(asset.duration),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          if (selected)
            Container(
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(QbolaRadius.sm),
                border: Border.all(color: scheme.primary, width: 2),
              ),
            ),
          Positioned(
            top: 4,
            right: 4,
            child: Container(
              width: 22,
              height: 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: selected ? scheme.primary : Colors.black26,
                border: Border.all(color: Colors.white, width: 1.5),
              ),
              alignment: Alignment.center,
              child: selected
                  ? Text(
                      '${selectedIndex + 1}',
                      style: TextStyle(
                        color: scheme.onPrimary,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    )
                  : null,
            ),
          ),
        ],
      ),
    );
  }

  static String _duration(int seconds) {
    final int m = seconds ~/ 60;
    final int s = seconds % 60;
    return '$m:${s.toString().padLeft(2, '0')}';
  }
}

/// Píldora oscura para las marcas sobre la miniatura.
class _Badge extends StatelessWidget {
  const _Badge({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
    decoration: BoxDecoration(
      color: Colors.black54,
      borderRadius: BorderRadius.circular(QbolaRadius.sm),
    ),
    child: child,
  );
}
