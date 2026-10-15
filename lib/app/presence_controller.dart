// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:qbola/core/clock/clock.dart';
import 'package:qbola/domain/contracts/presence_service.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/infra/codec/envelope_service.dart';

/// Estado de presencia de mis contactos («en línea» / «última vez»).
///
/// Sostiene dos cosas contra el relay:
///   · un **latido** periódico con mi visibilidad (`everyone`/`contacts`/
///     `nobody`, de Ajustes → Privacidad → Estado en línea);
///   · la **consulta** del estado de cada contacto (por su hint).
///
/// Es solo metadato: no toca el protocolo E2E ni el contenido. La lista de
/// contactos vive **en el cliente**; solo se pregunta por los hints que ya se
/// conocen.
///
/// Ver `docs/presence.md`.
final class PresenceController extends ChangeNotifier {
  PresenceController({
    required PresenceService service,
    required EnvelopeService envelopes,
    required List<Contact> Function() contacts,
    required String Function() visibility,
    required Clock clock,
    Duration interval = const Duration(seconds: 60),
    Duration onlineWindow = const Duration(seconds: 120),
  }) : _service = service,
       _envelopes = envelopes,
       _contacts = contacts,
       _visibility = visibility,
       _clock = clock,
       _interval = interval,
       _onlineWindow = onlineWindow;

  final PresenceService _service;
  final EnvelopeService _envelopes;
  final List<Contact> Function() _contacts;

  /// Visibilidad propia declarada (`everyone` | `contacts` | `nobody`).
  final String Function() _visibility;

  final Clock _clock;
  final Duration _interval;

  /// Antigüedad máxima del latido para considerar a alguien «en línea».
  ///
  /// Algo mayor que [_interval] para tolerar un ciclo perdido.
  final Duration _onlineWindow;

  Timer? _timer;
  bool _running = false;
  bool _ticking = false;

  /// Último estado conocido por `contactId`.
  final Map<String, PresenceSnapshot> _snapshots = <String, PresenceSnapshot>{};

  /// Arranca el latido y la consulta periódica (idempotente).
  void start() {
    if (_running) {
      return;
    }
    _running = true;
    unawaited(_tick());
    _timer = Timer.periodic(_interval, (_) => unawaited(_tick()));
  }

  /// Detiene el latido y **retira mi presencia** del relay.
  Future<void> stop() async {
    if (!_running) {
      return;
    }
    _running = false;
    _timer?.cancel();
    _timer = null;
    await _service.ping(visibility: 'nobody');
  }

  /// Detiene el latido **conservando** el último «visto» (app en segundo plano).
  ///
  /// A diferencia de [stop], no retira la presencia: solo deja de latir, así que
  /// el contacto verá «última vez …» en lugar de nada.
  Future<void> pause() async {
    if (!_running) {
      return;
    }
    _running = false;
    _timer?.cancel();
    _timer = null;
    await _service.ping(visibility: _visibility());
  }

  /// Fuerza un ciclo inmediato (p. ej. al cambiar el ajuste de visibilidad).
  Future<void> refreshNow() => _refreshOnce();

  /// `true` si [contact] publica su presencia y latió hace poco.
  bool isOnline(Contact contact) {
    final PresenceSnapshot? snapshot = _snapshots[contact.id.value];
    if (snapshot == null || !snapshot.shares) {
      return false;
    }
    final DateTime? seen = snapshot.lastSeenAt;
    if (seen == null) {
      return false;
    }
    return _clock.now().toUtc().difference(seen) <= _onlineWindow;
  }

  /// Último latido de [contact], o `null` si no lo publica o no hay datos.
  DateTime? lastSeen(Contact contact) {
    final PresenceSnapshot? snapshot = _snapshots[contact.id.value];
    return snapshot != null && snapshot.shares ? snapshot.lastSeenAt : null;
  }

  /// `true` si [contact] comparte su presencia (visibilidad ≠ «Nadie»).
  bool shares(Contact contact) => _snapshots[contact.id.value]?.shares ?? false;

  Future<void> _tick() async {
    if (!_running) {
      return;
    }
    await _refreshOnce();
  }

  /// Publica mi latido y relee la presencia de mis contactos.
  Future<void> _refreshOnce() async {
    if (_ticking) {
      return;
    }
    _ticking = true;
    try {
      await _service.ping(visibility: _visibility());
      final List<Contact> contacts = _contacts();
      if (contacts.isEmpty) {
        return;
      }
      // Una **sola** consulta para todos los contactos: antes era una petición
      // HTTPS por contacto en cada ciclo (caro con datos móviles limitados).
      final List<PresenceSnapshot?> results = await _service.ofMany(
        contacts
            .map((Contact c) => _envelopes.deriveHint(c.signingKey))
            .toList(),
      );
      _snapshots.clear();
      for (int i = 0; i < contacts.length; i++) {
        final PresenceSnapshot? snapshot = results[i];
        if (snapshot != null) {
          _snapshots[contacts[i].id.value] = snapshot;
        }
      }
      notifyListeners();
    } finally {
      _ticking = false;
    }
  }

  @override
  void dispose() {
    _running = false;
    _timer?.cancel();
    _timer = null;
    super.dispose();
  }
}

/// Guarda el [PresenceController] activo y notifica cuando cambia.
///
/// El controlador necesita la identidad **desbloqueada** y la sesión del relay,
/// así que no se puede crear en la raíz: lo crea el shell cuando ya están
/// disponibles y lo adjunta aquí (mismo patrón que `CallHost`).
final class PresenceHost extends ChangeNotifier {
  PresenceController? _controller;

  PresenceController? get controller => _controller;

  void attach(PresenceController controller) {
    if (_controller == controller) {
      return;
    }
    _controller = controller;
    notifyListeners();
  }

  void detach(PresenceController controller) {
    if (_controller != controller) {
      return;
    }
    _controller = null;
    notifyListeners();
  }
}

/// Expone el [PresenceHost] a todo el árbol.
///
/// Va **por encima** de `MaterialApp` (como `CallScope`), porque las rutas
/// empujadas no son descendientes del shell. Para repintar cuando cambia un
/// estado, envuelve el widget en `ListenableBuilder(listenable: controller)`.
class PresenceScope extends InheritedNotifier<PresenceHost> {
  const PresenceScope({
    super.key,
    required PresenceHost host,
    required super.child,
  }) : super(notifier: host);

  static PresenceHost? maybeHost(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PresenceScope>()?.notifier;

  /// Controlador de presencia, o `null` si aún no está disponible.
  static PresenceController? controllerOf(BuildContext context) =>
      maybeHost(context)?.controller;
}
