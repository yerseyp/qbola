import 'package:flutter/material.dart';
import 'package:qbola/app/call_controller.dart';

/// Guarda el [CallController] activo y notifica cuando cambia.
///
/// El controlador necesita la identidad **desbloqueada**, así que no se puede
/// crear en la raíz: lo crea el shell cuando ya está disponible y lo adjunta
/// aquí para que lo vean todas las pantallas (incluidas las rutas empujadas).
final class CallHost extends ChangeNotifier {
  CallController? _controller;

  CallController? get controller => _controller;

  void attach(CallController controller) {
    if (_controller == controller) {
      return;
    }
    _controller = controller;
    notifyListeners();
  }

  void detach(CallController controller) {
    if (_controller != controller) {
      return;
    }
    _controller = null;
    notifyListeners();
  }
}

/// Expone el [CallHost] a todo el árbol (montado **sobre** el `MaterialApp`,
/// como `NetworkScope`, para que lo vean también las rutas empujadas).
class CallScope extends InheritedNotifier<CallHost> {
  const CallScope({super.key, required CallHost host, required super.child})
    : super(notifier: host);

  static CallHost? maybeHost(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<CallScope>()?.notifier;

  /// Controlador de llamadas, o `null` si aún no está disponible.
  static CallController? controllerOf(BuildContext context) =>
      maybeHost(context)?.controller;
}
