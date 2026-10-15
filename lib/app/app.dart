import 'package:flutter/material.dart';

import 'package:qbola/app/active_chat.dart';
import 'package:qbola/app/call_scope.dart';
import 'package:qbola/app/network_monitor.dart';
import 'package:qbola/app/presence_controller.dart';
import 'package:qbola/app/settings_controller.dart';
import 'package:qbola/ui/components/mini_call_bar.dart';
import 'package:qbola/ui/components/network_indicator.dart';
import 'package:qbola/ui/navigation/qbola_page_transitions.dart';
import 'package:qbola/ui/onboarding/onboarding_screen.dart';
import 'package:qbola/ui/theme/qbola_theme.dart';
import 'package:qbola/ui/viewer/file_viewer.dart';
import 'package:qbola/ui/viewer/system_file_viewer.dart';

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

  /// Servicio de llamadas: lo crea el shell (necesita la identidad desbloqueada)
  /// y lo publica aquí para toda la app.
  final CallHost _calls = CallHost();

  /// Presencia (en línea / última vez): la crea el shell cuando hay sesión y la
  /// publica aquí para toda la app.
  final PresenceHost _presence = PresenceHost();

  /// Navigator raíz: el HUD flotante vive fuera del árbol de rutas y lo necesita
  /// para abrir el detalle de la conexión.
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();

  /// `true` cuando la ruta superior es la pantalla de llamada (C7.1): la franja
  /// de llamada no debe dibujarse encima de la propia pantalla.
  final ValueNotifier<bool> _callOnTop = ValueNotifier<bool>(false);
  late final NavigatorObserver _routeObserver = _TopRouteObserver(
    callOnTop: _callOnTop,
  );

  /// Router de visores de archivos (FV1). Los visores internos se registran en
  /// `buildQbolaFileViewers()`; hoy todo delega en el visor de sistema.
  final FileViewerRouter _fileViewers = buildQbolaFileViewers();

  @override
  void dispose() {
    _callOnTop.dispose();
    _presence.dispose();
    _calls.dispose();
    _activeChat.dispose();
    _network.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return CallScope(
      host: _calls,
      child: PresenceScope(
        host: _presence,
        child: NetworkScope(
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
                  navigatorKey: _navigatorKey,
                  navigatorObservers: <NavigatorObserver>[_routeObserver],
                  theme: QbolaTheme.light(),
                  darkTheme: QbolaTheme.dark(),
                  // Sistema por defecto; el usuario puede forzarlo en Ajustes →
                  // Apariencia.
                  themeMode: widget.settings.themeMode,
                  builder: (BuildContext context, Widget? child) => FileViewerScope(
                    router: _fileViewers,
                    child: _TextScale(
                      factor: widget.settings.textSize.scale,
                      // El indicador de red flota **sobre** toda la app: se
                      // dibuja en el overlay raíz para que también quede por
                      // encima de las rutas empujadas (conversaciones, ajustes,
                      // perfil…). La franja de llamada (C7.1) va debajo y
                      // empuja el contenido.
                      child: Stack(
                        fit: StackFit.expand,
                        children: <Widget>[
                          CallOverlay(
                            navigatorKey: _navigatorKey,
                            callOnTop: _callOnTop,
                            child: child ?? const SizedBox.shrink(),
                          ),
                          // HUD de diagnóstico (latencia/tráfico y
                          // capacidades): solo con el interruptor de Ajustes →
                          // Avanzado → Diagnóstico. Apagado por defecto: es
                          // información de desarrollo.
                          if (widget.settings.networkHud)
                            FloatingNetworkIndicator(
                              navigatorKey: _navigatorKey,
                            ),
                        ],
                      ),
                    ),
                  ),
                  home: OnboardingScreen(network: _network),
                ),
              ),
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

/// Observa la **ruta superior** del Navigator (Fase C7.1).
///
/// Publica si la ruta superior es la pantalla de llamada ([CallPageRoute]): es
/// lo que consume el overlay para no dibujar la franja encima de la propia
/// pantalla de llamada.
class _TopRouteObserver extends NavigatorObserver {
  _TopRouteObserver({required this.callOnTop});

  final ValueNotifier<bool> callOnTop;

  void _update(Route<dynamic>? top) {
    callOnTop.value = top is CallPageRoute<dynamic>;
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _update(route);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _update(previousRoute);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _update(previousRoute);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) =>
      _update(newRoute);
}
