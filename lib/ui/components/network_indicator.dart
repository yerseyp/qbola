import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:qbola/app/active_chat.dart';
import 'package:qbola/app/network_monitor.dart';
import 'package:qbola/app/settings_controller.dart';
import 'package:qbola/ui/theme/qbola_colors.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Indicador compacto de red: **velocidad** (latencia al relay) y **datos**
/// usados.
///
/// Sin [contactId] muestra el total de todos los chats; con él, lo intercambiado
/// con ese contacto (su conversación). Se suscribe al [NetworkMonitor] vía
/// [NetworkScope], así que se refresca solo.
///
/// [shadows] sirve para el HUD flotante: al no llevar fondo, un halo del color
/// de la superficie mantiene el texto legible sobre cualquier contenido.
class NetworkIndicator extends StatelessWidget {
  const NetworkIndicator({super.key, this.contactId, this.shadows});

  /// Contacto cuya conversación se mide. `null` = todos los chats.
  final String? contactId;

  /// Halo opcional bajo el texto (para flotar sin fondo).
  final List<Shadow>? shadows;

  @override
  Widget build(BuildContext context) {
    final NetworkMonitor monitor = NetworkScope.of(context);
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final ConnectionQuality quality = monitor.quality;
    final Duration? latency = monitor.latency;
    final String contact = contactId ?? '';
    final int bytes = contact.isEmpty
        ? monitor.totalBytes
        : monitor.bytesFor(contact);
    final String speed = latency == null
        ? quality.label
        : '${latency.inMilliseconds} ms';
    final bool healthy =
        quality == ConnectionQuality.excellent ||
        quality == ConnectionQuality.good;
    final Color color = healthy ? scheme.onSurfaceVariant : scheme.error;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Icon(_iconFor(quality), size: QbolaSizes.iconSm, color: color),
        const SizedBox(width: QbolaSpacing.xs),
        Text(
          '$speed · ${_formatBytes(bytes)}',
          maxLines: 1,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: color,
            shadows: shadows,
          ),
        ),
      ],
    );
  }

  static IconData _iconFor(ConnectionQuality quality) => switch (quality) {
    ConnectionQuality.excellent => Icons.signal_cellular_alt,
    ConnectionQuality.good => Icons.signal_cellular_alt_2_bar,
    ConnectionQuality.weak => Icons.signal_cellular_alt_1_bar,
    ConnectionQuality.offline => Icons.signal_cellular_off,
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

/// Color semántico de un veredicto de capacidad (verde · naranja · rojo).
Color _statusColor(QbolaColors qbola, CapabilityStatus status) =>
    switch (status) {
      CapabilityStatus.good => qbola.verified,
      CapabilityStatus.limited => qbola.pending,
      CapabilityStatus.poor => qbola.identityChanged,
    };

/// Indicador de red **flotante y arrastrable**.
///
/// Se monta en el overlay global (sobre todas las pantallas) y **sin fondo**:
/// solo los números y, debajo, el veredicto de qué se puede hacer (Vídeo ·
/// Llamada · Audio · Texto) en verde, naranja o rojo. Tocar abre el detalle.
///
/// Muestra el total de todos los chats y, cuando hay una conversación abierta,
/// los MB de **esa** conversación: la lee de [ActiveChatScope]. La posición se
/// arrastra con el dedo y queda guardada para la próxima vez. No aparece hasta
/// que el [NetworkMonitor] está activo (fuera del onboarding no hay nada que
/// medir).
class FloatingNetworkIndicator extends StatefulWidget {
  const FloatingNetworkIndicator({super.key, required this.navigatorKey});

  /// Navigator raíz de la app: el HUD vive fuera del árbol de rutas, así que lo
  /// necesita para abrir el detalle.
  final GlobalKey<NavigatorState> navigatorKey;

  @override
  State<FloatingNetworkIndicator> createState() =>
      _FloatingNetworkIndicatorState();
}

class _FloatingNetworkIndicatorState extends State<FloatingNetworkIndicator> {
  /// Posición normalizada (0..1) dentro del área arrastrable. `null` mientras el
  /// usuario no lo mueva: se usa la guardada o la de defecto (arriba a la
  /// derecha, bajo la barra superior).
  Offset? _fraction;

  /// Para medir el tamaño real del HUD al calcular el rango de arrastre.
  final GlobalKey _hudKey = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final NetworkMonitor monitor = NetworkScope.of(context);
    if (!monitor.isActive) {
      return const SizedBox.shrink();
    }
    final ActiveChatController active = ActiveChatScope.of(context);
    final SettingsController settings = SettingsScope.of(context);
    final EdgeInsets insets = _reservedInsets(context);

    return LayoutBuilder(
      builder: (BuildContext context, BoxConstraints constraints) {
        final Size screen = constraints.biggest;
        final Offset fraction =
            _fraction ?? settings.networkIndicatorPos ?? const Offset(1, 0);
        // Se acota al ancho disponible para que el texto nunca desborde.
        return CustomSingleChildLayout(
          delegate: _HudLayoutDelegate(fraction: fraction, insets: insets),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: math.max(0, screen.width - insets.horizontal),
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerRight,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _openDetails,
                onPanUpdate: (DragUpdateDetails details) =>
                    _onDrag(details, screen, insets),
                onPanEnd: (DragEndDetails _) => _persist(settings),
                child: KeyedSubtree(
                  key: _hudKey,
                  child: _hud(context, monitor, active.value),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  /// Contenido del HUD: números arriba, capacidades debajo.
  Widget _hud(BuildContext context, NetworkMonitor monitor, String? contactId) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    // Halo del color de la superficie: hace legible el texto sin fondo sobre
    // cualquier contenido.
    final List<Shadow> halo = <Shadow>[
      Shadow(color: scheme.surface.withValues(alpha: 0.9), blurRadius: 6),
    ];

    final List<Widget> capabilities = <Widget>[];
    for (final NetworkCapability capability in NetworkCapability.values) {
      if (capabilities.isNotEmpty) {
        capabilities.add(const SizedBox(width: QbolaSpacing.sm));
      }
      capabilities.add(
        Text(
          capability.label,
          maxLines: 1,
          style: theme.textTheme.labelSmall?.copyWith(
            color: _statusColor(QbolaColors.of(context), monitor.statusFor(capability)),
            shadows: halo,
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: <Widget>[
        NetworkIndicator(contactId: contactId, shadows: halo),
        const SizedBox(height: QbolaSpacing.hair),
        Row(mainAxisSize: MainAxisSize.min, children: capabilities),
      ],
    );
  }

  void _onDrag(DragUpdateDetails details, Size screen, EdgeInsets insets) {
    final Size hud = _hudKey.currentContext?.size ?? Size.zero;
    final double rangeX = screen.width - insets.horizontal - hud.width;
    final double rangeY = screen.height - insets.vertical - hud.height;
    final Offset current = _fraction ?? const Offset(1, 0);
    setState(() {
      _fraction = Offset(
        rangeX <= 0
            ? current.dx
            : (current.dx + details.delta.dx / rangeX).clamp(0.0, 1.0),
        rangeY <= 0
            ? current.dy
            : (current.dy + details.delta.dy / rangeY).clamp(0.0, 1.0),
      );
    });
  }

  void _persist(SettingsController settings) {
    final Offset? value = _fraction;
    if (value != null) {
      unawaited(settings.setNetworkIndicatorPos(value));
    }
  }

  /// Abre el detalle de la conexión (números completos y capacidades).
  void _openDetails() {
    final BuildContext? sheetContext = widget
        .navigatorKey
        .currentState
        ?.overlay
        ?.context;
    if (sheetContext == null) {
      return;
    }
    showModalBottomSheet<void>(
      context: sheetContext,
      builder: (BuildContext context) => const _NetworkDetailSheet(),
    );
  }

  /// Margen respecto a los bordes, dejando hueco bajo la barra de estado y sobre
  /// la barra de navegación para no tapar los controles nativos.
  EdgeInsets _reservedInsets(BuildContext context) {
    final EdgeInsets safe = MediaQuery.paddingOf(context);
    return EdgeInsets.fromLTRB(
      QbolaSpacing.md,
      safe.top + QbolaSizes.appBarHeight + QbolaSpacing.md,
      QbolaSpacing.md,
      safe.bottom + QbolaSpacing.md,
    );
  }
}

/// Detalle de la conexión: se abre al tocar el HUD.
class _NetworkDetailSheet extends StatelessWidget {
  const _NetworkDetailSheet();

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final NetworkMonitor monitor = NetworkScope.of(context);
    final String? contactId = ActiveChatScope.of(context).value;
    final Duration? latency = monitor.latency;
    final bool healthy =
        monitor.quality == ConnectionQuality.excellent ||
        monitor.quality == ConnectionQuality.good;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(
          QbolaSpacing.lg,
          QbolaSpacing.lg,
          QbolaSpacing.lg,
          QbolaSpacing.xl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text('Conexión', style: theme.textTheme.titleLarge),
            const SizedBox(height: QbolaSpacing.lg),
            _detailRow(
              theme,
              icon: Icons.speed,
              label: 'Velocidad',
              value: latency == null
                  ? monitor.quality.label
                  : '${latency.inMilliseconds} ms · ${monitor.quality.label}',
              color: healthy ? null : scheme.error,
            ),
            const SizedBox(height: QbolaSpacing.sm),
            _detailRow(
              theme,
              icon: Icons.swap_vert,
              label: 'Datos',
              value:
                  '${_formatBytes(monitor.sentBytes)} enviados · '
                  '${_formatBytes(monitor.receivedBytes)} recibidos',
            ),
            if (contactId != null && contactId.isNotEmpty) ...<Widget>[
              const SizedBox(height: QbolaSpacing.sm),
              _detailRow(
                theme,
                icon: Icons.chat_bubble_outline,
                label: 'Esta conversación',
                value: _formatBytes(monitor.bytesFor(contactId)),
              ),
            ],
            const SizedBox(height: QbolaSpacing.lg),
            for (final NetworkCapability capability in NetworkCapability.values)
              _capabilityRow(context, monitor, capability),
            const SizedBox(height: QbolaSpacing.sm),
            Text(
              'Orientativo: se calcula con el retardo medido al relay, no es '
              'una prueba de cada medio.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }

  Widget _detailRow(
    ThemeData theme, {
    required IconData icon,
    required String label,
    required String value,
    Color? color,
  }) {
    final Color valueColor = color ?? theme.colorScheme.onSurface;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(icon, size: QbolaSizes.iconMd, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(width: QbolaSpacing.md),
        Expanded(child: Text(label, style: theme.textTheme.bodyMedium)),
        const SizedBox(width: QbolaSpacing.md),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: valueColor,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }

  Widget _capabilityRow(
    BuildContext context,
    NetworkMonitor monitor,
    NetworkCapability capability,
  ) {
    final ThemeData theme = Theme.of(context);
    final CapabilityStatus status = monitor.statusFor(capability);
    final Color color = _statusColor(QbolaColors.of(context), status);
    final String label = switch (status) {
      CapabilityStatus.good => 'Disponible',
      CapabilityStatus.limited => 'Justo',
      CapabilityStatus.poor => 'No recomendado',
    };
    final IconData icon = switch (status) {
      CapabilityStatus.good => Icons.check_circle_outline,
      CapabilityStatus.limited => Icons.error_outline,
      CapabilityStatus.poor => Icons.cancel_outlined,
    };

    return Padding(
      padding: const EdgeInsets.only(bottom: QbolaSpacing.sm),
      child: Row(
        children: <Widget>[
          Icon(icon, size: QbolaSizes.iconSm, color: color),
          const SizedBox(width: QbolaSpacing.md),
          Expanded(child: Text(capability.label, style: theme.textTheme.bodyMedium)),
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              color: color,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Coloca el HUD dentro del área arrastrable según su fracción (0..1).
class _HudLayoutDelegate extends SingleChildLayoutDelegate {
  const _HudLayoutDelegate({required this.fraction, required this.insets});

  final Offset fraction;
  final EdgeInsets insets;

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) =>
      constraints.loosen();

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final double availableX = math.max(
      0,
      size.width - insets.horizontal - childSize.width,
    );
    final double availableY = math.max(
      0,
      size.height - insets.vertical - childSize.height,
    );
    return Offset(
      insets.left + fraction.dx * availableX,
      insets.top + fraction.dy * availableY,
    );
  }

  @override
  bool shouldRelayout(_HudLayoutDelegate oldDelegate) =>
      fraction != oldDelegate.fraction || insets != oldDelegate.insets;
}
