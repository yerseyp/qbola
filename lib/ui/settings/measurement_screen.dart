import 'package:flutter/material.dart';
import 'package:qbola/app/network_monitor.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Panel de **medición de datos y velocidad** (sesión de diagnóstico).
///
/// Muestra el consumo acumulado por tipo de operación (mensajes/overhead,
/// adjuntos y llamadas), el registro de las transferencias recientes con su
/// velocidad efectiva, y permite **reiniciar** la sesión para medir un tramo
/// limpio (p. ej. enviar una foto por datos móviles y ver cuánto gastó).
class MeasurementScreen extends StatelessWidget {
  const MeasurementScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final NetworkMonitor monitor = NetworkScope.of(context);
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Medición de datos'),
        actions: <Widget>[
          TextButton.icon(
            onPressed: monitor.resetSession,
            icon: const Icon(Icons.restart_alt, size: 18),
            label: const Text('Reiniciar'),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(QbolaSpacing.md),
        children: <Widget>[
          _summary(context, monitor, theme, scheme),
          const SizedBox(height: QbolaSpacing.lg),
          Text('Por tipo de operación', style: theme.textTheme.titleSmall),
          const SizedBox(height: QbolaSpacing.xs),
          for (final TransferKind kind in TransferKind.values)
            _kindRow(theme, scheme, monitor, kind),
          const SizedBox(height: QbolaSpacing.lg),
          Text('Transferencias recientes', style: theme.textTheme.titleSmall),
          const SizedBox(height: QbolaSpacing.xs),
          _recent(context, monitor, theme, scheme),
        ],
      ),
    );
  }

  Widget _summary(
    BuildContext context,
    NetworkMonitor monitor,
    ThemeData theme,
    ColorScheme scheme,
  ) {
    final Duration elapsed = DateTime.now().difference(monitor.sessionStartedAt);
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
            'Sesión de medición',
            style: theme.textTheme.labelMedium?.copyWith(
              color: scheme.onPrimaryContainer,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: QbolaSpacing.xs),
          Text(
            '${_formatBytes(monitor.totalBytes)} en total · '
            '${_formatDuration(elapsed)}',
            style: theme.textTheme.titleMedium?.copyWith(
              color: scheme.onPrimaryContainer,
            ),
          ),
          const SizedBox(height: QbolaSpacing.xs),
          Text(
            '↑ ${_formatBytes(monitor.sentBytes)} enviados · '
            '↓ ${_formatBytes(monitor.receivedBytes)} recibidos',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: scheme.onPrimaryContainer,
            ),
          ),
          const SizedBox(height: QbolaSpacing.xs),
          Text(
            monitor.latency == null
                ? 'Latencia: sin medir'
                : 'Latencia al relay: ${monitor.latency!.inMilliseconds} ms',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onPrimaryContainer.withValues(alpha: 0.85),
            ),
          ),
        ],
      ),
    );
  }

  Widget _kindRow(
    ThemeData theme,
    ColorScheme scheme,
    NetworkMonitor monitor,
    TransferKind kind,
  ) {
    final int out = monitor.bytesOut(kind);
    final int inb = monitor.bytesIn(kind);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: QbolaSpacing.xs),
      child: Row(
        children: <Widget>[
          Icon(_iconFor(kind), size: QbolaSizes.iconMd, color: scheme.primary),
          const SizedBox(width: QbolaSpacing.md),
          Expanded(child: Text(kind.label, style: theme.textTheme.bodyMedium)),
          Text(
            '↑ ${_formatBytes(out)}  ↓ ${_formatBytes(inb)}',
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w600,
              fontFeatures: const <FontFeature>[
                FontFeature.tabularFigures(),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _recent(
    BuildContext context,
    NetworkMonitor monitor,
    ThemeData theme,
    ColorScheme scheme,
  ) {
    final List<TransferSample> samples = monitor.samples.reversed
        .take(60)
        .toList(growable: false);
    if (samples.isEmpty) {
      return Text(
        'Aún no hay transferencias. Envía o recibe algo para medirlo.',
        style: theme.textTheme.bodySmall,
      );
    }
    return Column(
      children: <Widget>[
        for (final TransferSample sample in samples) _sampleRow(theme, scheme, sample),
      ],
    );
  }

  Widget _sampleRow(
    ThemeData theme,
    ColorScheme scheme,
    TransferSample sample,
  ) {
    final bool out = sample.outgoing;
    final String speed = sample.kbps == null
        ? ''
        : ' · ${_formatKbps(sample.kbps!)}';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        children: <Widget>[
          Icon(
            out ? Icons.arrow_upward : Icons.arrow_downward,
            size: QbolaSizes.iconSm,
            color: out ? scheme.primary : scheme.tertiary,
          ),
          const SizedBox(width: QbolaSpacing.xs),
          Icon(_iconFor(sample.kind), size: QbolaSizes.iconSm, color: scheme.onSurfaceVariant),
          const SizedBox(width: QbolaSpacing.sm),
          Expanded(
            child: Text(
              '${_formatTime(sample.at)} · ${sample.kind.label}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall,
            ),
          ),
          Text(
            '${_formatBytes(sample.bytes)}$speed',
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  static IconData _iconFor(TransferKind kind) => switch (kind) {
    TransferKind.message => Icons.mail_outline,
    TransferKind.attachment => Icons.attach_file,
    TransferKind.call => Icons.phone_in_talk,
  };
}

/// Formatea bytes en B / KB / MB / GB.
String _formatBytes(int bytes) {
  const double kb = 1024;
  const double mb = kb * 1024;
  const double gb = mb * 1024;
  if (bytes < kb) {
    return '$bytes B';
  }
  if (bytes < mb) {
    return '${(bytes / kb).toStringAsFixed(1)} KB';
  }
  if (bytes < gb) {
    return '${(bytes / mb).toStringAsFixed(1)} MB';
  }
  return '${(bytes / gb).toStringAsFixed(2)} GB';
}

/// Velocidad compacta (`820 kbps`, `1.2 Mbps`).
String _formatKbps(double kbps) => kbps >= 1000
    ? '${(kbps / 1000).toStringAsFixed(1)} Mbps'
    : '${kbps.round()} kbps';

/// Hora `HH:MM:SS`.
String _formatTime(DateTime at) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(at.hour)}:${two(at.minute)}:${two(at.second)}';
}

/// Duración compacta (`1 h 05 min`, `3 min 20 s`, `12 s`).
String _formatDuration(Duration d) {
  final int hours = d.inHours;
  final int minutes = d.inMinutes % 60;
  final int seconds = d.inSeconds % 60;
  if (hours > 0) {
    return '$hours h ${minutes.toString().padLeft(2, '0')} min';
  }
  if (minutes > 0) {
    return '$minutes min $seconds s';
  }
  return '$seconds s';
}
