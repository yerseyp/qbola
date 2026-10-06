import 'package:flutter/material.dart';
import 'package:qbola/app/app_services.dart';
import 'package:qbola/app/network_monitor.dart';
import 'package:qbola/app/onboarding_controller.dart';
import 'package:qbola/app/settings_controller.dart';
import 'package:qbola/ui/brand/qbola_logo.dart';
import 'package:qbola/ui/onboarding/create_identity_screen.dart';
import 'package:qbola/ui/onboarding/notice_banner.dart';
import 'package:qbola/ui/onboarding/unlock_screen.dart';
import 'package:qbola/ui/onboarding/welcome_screen.dart';
import 'package:qbola/ui/shell/qbola_shell.dart';

/// Raíz del flujo de onboarding.
///
/// Construye los servicios (carga de libsodium + resolución del directorio de
/// datos) y muestra la pantalla correspondiente a la etapa del controlador.
class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, this.network});

  /// Monitor de red de la app; se inyecta en los servicios para instrumentar el
  /// tráfico del relay. `null` en tests.
  final NetworkMonitor? network;

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen>
    with WidgetsBindingObserver {
  late final Future<AppServices> _services;
  OnboardingController? _controller;
  SettingsController? _settings;

  /// Momento en que la app pasó a segundo plano (para el bloqueo automático).
  DateTime? _leftAt;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _services = _bootstrap();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _settings = SettingsScope.of(context);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      // `inactive` no cuenta: lo dispara cualquier diálogo del sistema (incluido
      // el aviso biométrico) sin que la app deje de estar en pantalla.
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        _leftAt ??= DateTime.now();
      case AppLifecycleState.resumed:
        _relockIfNeeded();
      case AppLifecycleState.inactive:
      case AppLifecycleState.detached:
        break;
    }
  }

  /// Vuelve a bloquear si se superó el retardo configurado en segundo plano.
  void _relockIfNeeded() {
    final DateTime? leftAt = _leftAt;
    _leftAt = null;
    final OnboardingController? controller = _controller;
    final Duration? delay = _settings?.autoLockDelay.duration;
    if (leftAt == null || controller == null || delay == null) {
      return;
    }
    if (!controller.pinEnabled || DateTime.now().difference(leftAt) < delay) {
      return;
    }
    controller.lock();
    // Al bloquear, la identidad sale de memoria: cualquier ruta abierta
    // (Ajustes, chat…) quedaría encima de la pantalla de desbloqueo.
    if (mounted) {
      Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
    }
  }

  Future<AppServices> _bootstrap() async {
    final services = await AppServices.bootstrap(
      networkMonitor: widget.network,
    );
    _controller = OnboardingController(services)..initialize();
    return services;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<AppServices>(
      future: _services,
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return _CenteredMessage(
            icon: Icons.error_outline,
            title: 'No se pudo iniciar Qbolá',
            message: snapshot.error.toString(),
          );
        }
        final controller = _controller;
        if (!snapshot.hasData || controller == null) {
          return const _Loading();
        }
        return ListenableBuilder(
          listenable: controller,
          builder: (context, _) => _stageView(controller, snapshot.data!),
        );
      },
    );
  }

  Widget _stageView(OnboardingController controller, AppServices services) {
    switch (controller.stage) {
      case OnboardingStage.checking:
        return const _Loading();
      case OnboardingStage.welcome:
        return WelcomeScreen(controller: controller);
      case OnboardingStage.creating:
        return CreateIdentityScreen(controller: controller);
      case OnboardingStage.locked:
        return UnlockScreen(controller: controller);
      case OnboardingStage.ready:
        return QbolaShell(controller: controller, services: services);
      case OnboardingStage.blocked:
        return _BlockedView(controller: controller);
    }
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => const Scaffold(
    body: Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          QbolaLogo(size: 140),
          SizedBox(height: 24),
          CircularProgressIndicator(),
        ],
      ),
    ),
  );
}

/// Estado bloqueado (DTO-13): hay identidad guardada pero no se puede abrir.
class _BlockedView extends StatelessWidget {
  const _BlockedView({required this.controller});

  final OnboardingController controller;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              const Spacer(),
              const Icon(Icons.lock_outline, size: 48),
              const SizedBox(height: 16),
              Text(
                'Identidad no disponible',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 16),
              if (controller.errorMessage != null)
                NoticeBanner(message: controller.errorMessage!),
              const Spacer(),
              FilledButton(
                onPressed: controller.requestNewIdentity,
                child: const Padding(
                  padding: EdgeInsets.symmetric(vertical: 12),
                  child: Text('Crear identidad nueva'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CenteredMessage extends StatelessWidget {
  const _CenteredMessage({
    required this.icon,
    required this.title,
    required this.message,
  });

  final IconData icon;
  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(icon, size: 48),
            const SizedBox(height: 16),
            Text(title, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
          ],
        ),
      ),
    ),
  );
}
