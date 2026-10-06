import 'package:flutter/material.dart';

import 'package:qbola/app/active_chat.dart';
import 'package:qbola/app/network_monitor.dart';
import 'package:qbola/app/settings_controller.dart';
import 'package:qbola/ui/components/network_indicator.dart';
import 'package:qbola/ui/onboarding/onboarding_screen.dart';
import 'package:qbola/ui/theme/qbola_theme.dart';

/// Raíz de la aplicación Qbolá.
///
/// Recibe el [SettingsController] ya cargado desde `main()`, de modo que las
/// preferencias guardadas (tema, tamaño de texto) se apliquen desde el primer
/// frame. También posee el [NetworkMonitor] (latencia al relay + tráfico) y lo
/// expone a todo el árbol con [NetworkScope].
class QbolaApp extends StatefulWidget {
  const QbolaApp({super.key, required this.settings});

  final SettingsController settings;

  @override
  State<QbolaApp> createState() => _QbolaAppState();
}

class _QbolaAppState extends State<QbolaApp> {
  /// Monitor de red: vive con la app entera.
  final NetworkMonitor _network = NetworkMonitor();

  /// Conversación abierta actualmente; la publica la pantalla de chat.
  final ActiveChatController _activeChat = ActiveChatController();

  /// Navigator raíz: el HUD flotante vive fuera del árbol de rutas y lo necesita
  /// para abrir el detalle de la conexión.
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

  @override
  void dispose() {
    _activeChat.dispose();
    _network.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return NetworkScope(
      monitor: _network,
      child: ActiveChatScope(
        controller: _activeChat,
        child: SettingsScope(
          controller: widget.settings,
          child: ListenableBuilder(
            listenable: widget.settings,
            builder: (BuildContext context, Widget? _) => MaterialApp(
              title: 'Qbolá',
              debugShowCheckedModeBanner: false,
              theme: QbolaTheme.light(),
              darkTheme: QbolaTheme.dark(),
              // Sistema por defecto; el usuario puede forzarlo en Ajustes →
              // Apariencia.
              themeMode: widget.settings.themeMode,
              builder: (BuildContext context, Widget? child) => _TextScale(
                factor: widget.settings.textSize.scale,
                // El indicador de red flota **sobre** toda la app: se dibuja en
                // el overlay raíz para que también quede por encima de las rutas
                // empujadas (conversaciones, ajustes, perfil…).
                child: Stack(
                  fit: StackFit.expand,
                  children: <Widget>[
                    child ?? const SizedBox.shrink(),
                    const FloatingNetworkIndicator(),
                  ],
                ),
              ),
              home: OnboardingScreen(network: _network),
            ),
          ),
        ),
      ),
    );
  }
}

/// Aplica el tamaño de texto elegido **sobre** la escala del sistema, para no
/// anular la accesibilidad del dispositivo.
class _TextScale extends StatelessWidget {
  const _TextScale({required this.factor, required this.child});

  final double factor;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final TextScaler system = MediaQuery.textScalerOf(context);
    return MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(system.scale(1) * factor)),
      child: child,
    );
  }
}
