import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:qbola/app/call_controller.dart';
import 'package:qbola/app/call_scope.dart';
import 'package:qbola/ui/chat/call_screen.dart';
import 'package:qbola/ui/components/qbola_avatar.dart';
import 'package:qbola/ui/navigation/qbola_page_transitions.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Franja superior de **llamada activa** (Fase C7.1).
///
/// Permite seguir hablando mientras se usa el resto de Qbolá. **No** es dueña de
/// la llamada: solo dibuja el estado de [CallController] y, al tocarla, pide
/// volver a la pantalla de llamada. Colgar desde aquí termina la llamada.
class MiniCallBar extends StatelessWidget {
  const MiniCallBar({super.key, required this.calls, required this.onTap});

  /// Sesión de llamada (dueña del estado y del `RTCPeerConnection`).
  final CallController calls;

  /// Pide volver a la pantalla de la llamada.
  final VoidCallback onTap;

  /// La franja se muestra con la llamada **activa** y sin sonar: en `ringing` la
  /// UI es la propia pantalla de llamada entrante.
  static bool shouldShow(CallController calls) =>
      calls.hasCall && calls.state != CallState.ringing;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final ColorScheme scheme = theme.colorScheme;
    final Color foreground = scheme.onPrimaryContainer;
    final String alias = calls.peer?.alias.value ?? 'Llamada';

    return Material(
      color: scheme.primaryContainer,
      child: InkWell(
        onTap: onTap,
        child: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: QbolaSpacing.md,
              vertical: QbolaSpacing.xs,
            ),
            child: Row(
              children: <Widget>[
                QbolaAvatar(label: alias, size: QbolaSizes.avatarSm),
                const SizedBox(width: QbolaSpacing.md),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        alias,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: foreground,
                        ),
                      ),
                      Text(
                        calls.onHold ? 'En espera' : _format(calls.elapsed),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: foreground.withValues(alpha: 0.75),
                        ),
                      ),
                    ],
                  ),
                ),
                if (calls.state == CallState.connected)
                  IconButton(
                    tooltip: calls.held ? 'Reanudar' : 'Pausar',
                    onPressed: () => unawaited(calls.toggleHold()),
                    icon: Icon(
                      calls.held ? Icons.play_arrow : Icons.pause,
                      color: foreground,
                    ),
                  ),
                IconButton(
                  tooltip: calls.muted ? 'Activar el micrófono' : 'Silenciar',
                  onPressed: () => unawaited(calls.toggleMute()),
                  icon: Icon(
                    calls.muted ? Icons.mic_off : Icons.mic,
                    color: foreground,
                  ),
                ),
                IconButton(
                  tooltip: 'Colgar',
                  onPressed: () => unawaited(calls.hangup()),
                  icon: Icon(Icons.call_end, color: foreground),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _format(Duration value) {
    final int seconds = value.inSeconds;
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }
}

/// Overlay **global** de la franja de llamada (Fase C7.1).
///
/// Vive sobre `MaterialApp` (como el indicador de red), así que aparece también
/// sobre las rutas empujadas (conversaciones, perfil, ajustes…). Mientras está
/// visible **empuja el contenido hacia abajo** y le retira el relleno superior:
/// la franja ocupa el hueco de la barra de estado (igual que WhatsApp), de modo
/// que nunca tapa el encabezado ni el campo de escritura.
class CallOverlay extends StatelessWidget {
  const CallOverlay({
    super.key,
    required this.navigatorKey,
    required this.callOnTop,
    required this.child,
  });

  /// Navigator raíz: el overlay vive fuera del árbol de rutas y lo necesita
  /// para volver a la pantalla de llamada.
  final GlobalKey<NavigatorState> navigatorKey;

  /// `true` cuando la ruta superior es la pantalla de llamada.
  final ValueListenable<bool> callOnTop;

  /// Contenido de la app (el `Navigator`).
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final CallHost? host = CallScope.maybeHost(context);
    if (host == null) {
      return child;
    }
    return ListenableBuilder(
      listenable: Listenable.merge(<Listenable>[host, callOnTop]),
      builder: (BuildContext context, Widget? _) {
        final CallController? calls = host.controller;
        if (calls == null) {
          return child;
        }
        return ListenableBuilder(
          listenable: calls,
          builder: (BuildContext context, Widget? _) {
            if (callOnTop.value || !MiniCallBar.shouldShow(calls)) {
              return child;
            }
            return Column(
              children: <Widget>[
                MiniCallBar(calls: calls, onTap: _open),
                Expanded(
                  // La franja ya ocupa el borde superior: las rutas no deben
                  // volver a reservar el hueco de la barra de estado.
                  child: MediaQuery.removePadding(
                    context: context,
                    removeTop: true,
                    child: child,
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  /// Vuelve a la pantalla de la llamada en curso (no crea ninguna llamada).
  void _open() {
    if (callOnTop.value) {
      return; // Ya se está abriendo/abierta: no empujar dos veces.
    }
    navigatorKey.currentState?.push<void>(
      CallPageRoute<void>(builder: (_) => const CallScreen()),
    );
  }
}
