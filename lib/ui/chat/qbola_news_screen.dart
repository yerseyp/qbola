import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:open_filex/open_filex.dart';
import 'package:path_provider/path_provider.dart';
import 'package:qbola/app/app_build.dart';
import 'package:qbola/app/release_controller.dart';
import 'package:qbola/app/settings_controller.dart';
import 'package:qbola/domain/models/app_release.dart';
import 'package:qbola/ui/chat/chat_background.dart';
import 'package:qbola/ui/components/qbola_empty_state.dart';
import 'package:qbola/ui/components/qbola_floating_bar.dart';
import 'package:qbola/ui/theme/qbola_colors.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';
import 'package:qbola/ui/viewer/office_viewer_support.dart';

/// Conversación oficial «Qbolá»: novedades de cada versión y actualización.
///
/// No usa E2E ni contactos: se alimenta de la tabla pública `app_releases` del
/// relay. Comparte el lenguaje visual de la conversación (barras flotantes,
/// fondo del chat) sin tocar la mensajería.
class QbolaNewsScreen extends StatefulWidget {
  const QbolaNewsScreen({super.key, required this.releases});

  final ReleaseController releases;

  @override
  State<QbolaNewsScreen> createState() => _QbolaNewsScreenState();
}

class _QbolaNewsScreenState extends State<QbolaNewsScreen> {
  /// `true` mientras se descarga/instala una actualización.
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // Refresca al abrir (best-effort): puede haber una versión nueva.
    widget.releases.refresh();
  }

  void _snack(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  /// Descarga el APK y delega en el instalador de Android (nunca silencioso).
  Future<void> _install(AppRelease release) async {
    if (_busy) {
      return;
    }
    if (release.apkUrl.isEmpty) {
      _snack('Esta versión no tiene descarga directa.');
      return;
    }
    setState(() => _busy = true);
    try {
      final File file = await _downloadApk(release.apkUrl);
      final OpenResult result = await OpenFilex.open(
        file.path,
        type: 'application/vnd.android.package-archive',
      );
      if (result.type != ResultType.done) {
        _snack('No se pudo abrir el instalador: ${result.message}');
      }
    } on Object {
      _snack('No se pudo descargar la actualización.');
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  /// Baja el APK a un temporal (sigue redirecciones de GitHub Releases).
  Future<File> _downloadApk(String url) async {
    final HttpClient client = HttpClient();
    try {
      final HttpClientRequest request = await client.getUrl(Uri.parse(url));
      final HttpClientResponse response = await request.close();
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('HTTP ${response.statusCode}');
      }
      final Directory dir = await getTemporaryDirectory();
      final File file = File('${dir.path}/qbola-update.apk');
      final IOSink sink = file.openWrite();
      await response.forEach(sink.add);
      await sink.flush();
      await sink.close();
      return file;
    } finally {
      client.close(force: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: theme.brightness == Brightness.dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: Scaffold(
        body: DecoratedBox(
          decoration:
              chatBackgroundDecoration(SettingsScope.of(context)) ??
              const BoxDecoration(),
          child: Column(
            children: <Widget>[
              _navBar(theme),
              Expanded(
                child: ListenableBuilder(
                  listenable: widget.releases,
                  builder: (BuildContext context, Widget? _) =>
                      _content(theme),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Barra superior flotante, igual que la de una conversación.
  Widget _navBar(ThemeData theme) {
    final EdgeInsets safe = MediaQuery.paddingOf(context);
    final QbolaColors qbola = QbolaColors.of(context);
    return QbolaFloatingBar(
      margin: EdgeInsets.fromLTRB(
        QbolaSpacing.md + safe.left,
        safe.top + QbolaSpacing.sm,
        QbolaSpacing.md + safe.right,
        QbolaSpacing.sm,
      ),
      padding: const EdgeInsets.symmetric(horizontal: QbolaSpacing.xs),
      child: Row(
        children: <Widget>[
          IconButton(
            onPressed: () => Navigator.of(context).maybePop(),
            tooltip: 'Volver',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.arrow_back),
          ),
          const SizedBox(width: QbolaSpacing.xs),
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: theme.colorScheme.primary,
              shape: BoxShape.circle,
            ),
            alignment: Alignment.center,
            child: Text(
              'Q',
              style: theme.textTheme.titleSmall?.copyWith(
                color: theme.colorScheme.onPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          const SizedBox(width: QbolaSpacing.sm),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Text('Qbolá', style: theme.textTheme.titleMedium),
                    const SizedBox(width: QbolaSpacing.xs),
                    Icon(Icons.verified, size: 16, color: qbola.verified),
                  ],
                ),
                Text('Novedades y actualizaciones', style: theme.textTheme.labelSmall),
              ],
            ),
          ),
          IconButton(
            onPressed: widget.releases.refresh,
            tooltip: 'Buscar novedades',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
    );
  }

  Widget _content(ThemeData theme) {
    final ReleaseController releases = widget.releases;
    final List<AppRelease> all = releases.releases;
    if (all.isEmpty) {
      if (releases.status == ReleaseStatus.loading ||
          releases.status == ReleaseStatus.idle) {
        return const Center(child: CircularProgressIndicator());
      }
      return QbolaEmptyState(
        icon: Icons.campaign_outlined,
        title: 'No hay novedades por ahora',
        message: 'Aquí verás los cambios de cada versión de Qbolá.',
        action: FilledButton.icon(
          onPressed: releases.refresh,
          icon: const Icon(Icons.refresh),
          label: const Text('Reintentar'),
        ),
      );
    }

    final bool update = releases.hasUpdate;
    final List<AppRelease> history = update ? all.sublist(1) : all;

    return ListView(
      padding: const EdgeInsets.fromLTRB(
        QbolaSpacing.md,
        QbolaSpacing.xs,
        QbolaSpacing.md,
        QbolaSpacing.xxl,
      ),
      children: <Widget>[
        if (update) ...<Widget>[
          _UpdateCard(
            release: all.first,
            installed: releases.installed,
            busy: _busy,
            onInstall: () => _install(all.first),
          ),
          const SizedBox(height: QbolaSpacing.lg),
        ],
        for (final AppRelease release in history) ...<Widget>[
          _ReleaseCard(release: release),
          const SizedBox(height: QbolaSpacing.md),
        ],
        _Footer(installed: releases.installed),
      ],
    );
  }
}

/// Tarjeta destacada cuando hay una versión más nueva que la instalada.
class _UpdateCard extends StatelessWidget {
  const _UpdateCard({
    required this.release,
    required this.installed,
    required this.busy,
    required this.onInstall,
  });

  final AppRelease release;
  final AppVersion installed;
  final bool busy;
  final VoidCallback onInstall;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(QbolaSpacing.lg),
      decoration: BoxDecoration(
        color: scheme.primaryContainer,
        borderRadius: BorderRadius.circular(QbolaRadius.lg),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'Nueva versión disponible',
            style: theme.textTheme.labelMedium?.copyWith(
              color: scheme.onPrimaryContainer,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
            ),
          ),
          const SizedBox(height: QbolaSpacing.xs),
          Text(
            'v${release.versionName} · ${release.title}',
            style: theme.textTheme.titleMedium?.copyWith(
              color: scheme.onPrimaryContainer,
            ),
          ),
          if (release.bullets.isNotEmpty) ...<Widget>[
            const SizedBox(height: QbolaSpacing.sm),
            for (final String bullet in release.bullets)
              _Bullet(text: bullet, color: scheme.onPrimaryContainer),
          ],
          const SizedBox(height: QbolaSpacing.lg),
          Row(
            children: <Widget>[
              Expanded(
                child: FilledButton.icon(
                  onPressed: busy ? null : onInstall,
                  icon: busy
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.download_rounded),
                  label: Text(busy ? 'Descargando…' : 'Actualizar'),
                ),
              ),
            ],
          ),
          const SizedBox(height: QbolaSpacing.xs),
          Text(
            release.sizeBytes == null
                ? 'Android mostrará su pantalla de instalación.'
                : '${formatOfficeBytes(release.sizeBytes!)} · '
                      'Android mostrará su pantalla de instalación.'
                      '${installed.name.isEmpty ? '' : ' Instalada: v${installed.name}.'}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onPrimaryContainer.withValues(alpha: 0.85),
            ),
          ),
        ],
      ),
    );
  }
}

/// Tarjeta de una versión publicada (historial de novedades).
class _ReleaseCard extends StatelessWidget {
  const _ReleaseCard({required this.release});

  final AppRelease release;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    return Container(
      padding: const EdgeInsets.all(QbolaSpacing.lg),
      decoration: BoxDecoration(
        color: scheme.surface.withValues(alpha: 0.9),
        borderRadius: BorderRadius.circular(QbolaRadius.lg),
        boxShadow: qbolaFloatingShadow(scheme, alpha: 0.06),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Expanded(
                child: Text(release.title, style: theme.textTheme.titleSmall),
              ),
              const SizedBox(width: QbolaSpacing.sm),
              Text(
                'v${release.versionName}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          if (release.publishedAt != null) ...<Widget>[
            const SizedBox(height: QbolaSpacing.hair),
            Text(
              _formatDate(release.publishedAt!),
              style: theme.textTheme.labelSmall,
            ),
          ],
          if (release.bullets.isNotEmpty) ...<Widget>[
            const SizedBox(height: QbolaSpacing.sm),
            for (final String bullet in release.bullets)
              _Bullet(text: bullet, color: scheme.onSurface),
          ],
        ],
      ),
    );
  }
}

/// Viñeta de una nota de versión.
class _Bullet extends StatelessWidget {
  const _Bullet({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: QbolaSpacing.xs),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            '•  ',
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: color),
          ),
          Expanded(
            child: Text(
              text,
              style: Theme.of(
                context,
              ).textTheme.bodyMedium?.copyWith(color: color),
            ),
          ),
        ],
      ),
    );
  }
}

/// Pie con la versión instalada y el origen de las novedades.
class _Footer extends StatelessWidget {
  const _Footer({required this.installed});

  final AppVersion installed;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String version = installed.name.isEmpty
        ? ''
        : 'Versión instalada: v${installed.name} (${installed.code}).';
    return Padding(
      padding: const EdgeInsets.only(top: QbolaSpacing.sm),
      child: Text(
        '$version Estas novedades las publica el equipo de Qbolá.',
        textAlign: TextAlign.center,
        style: theme.textTheme.labelSmall,
      ),
    );
  }
}

String _formatDate(DateTime instant) {
  final DateTime local = instant.toLocal();
  final String day = local.day.toString().padLeft(2, '0');
  final String month = local.month.toString().padLeft(2, '0');
  return '$day/$month/${local.year}';
}
