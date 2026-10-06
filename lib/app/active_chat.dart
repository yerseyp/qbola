import 'package:flutter/widgets.dart';

/// Conversación abierta en este momento (`null` si no hay ninguna).
///
/// La pantalla de chat publica aquí su contacto al abrirse y lo limpia al
/// cerrarse; el indicador de red flotante lo lee para medir **esa** conversación
/// en lugar del total de todos los chats. Es un [ValueNotifier] porque el
/// indicador debe refrescarse en cuanto cambia.
final class ActiveChatController extends ValueNotifier<String?> {
  ActiveChatController() : super(null);
}

/// Expone el [ActiveChatController] a todo el árbol de widgets.
///
/// Se monta **sobre** el `MaterialApp` para que lo alcance el indicador flotante
/// (que vive en el overlay global) y también las rutas empujadas encima del
/// shell.
class ActiveChatScope extends InheritedNotifier<ActiveChatController> {
  const ActiveChatScope({
    super.key,
    required ActiveChatController controller,
    required super.child,
  }) : super(notifier: controller);

  /// Devuelve el controlador **sin** registrar dependencia.
  ///
  /// Lo usa la pantalla de chat para publicar la conversación abierta: no quiere
  /// reconstruirse cada vez que ese valor cambia.
  static ActiveChatController? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<ActiveChatScope>()?.notifier;

  /// Devuelve el controlador y registra la dependencia (se reconstruye al
  /// cambiar la conversación activa).
  static ActiveChatController of(BuildContext context) {
    final ActiveChatScope? scope = context
        .dependOnInheritedWidgetOfExactType<ActiveChatScope>();
    assert(scope != null, 'No se encontró ActiveChatScope en el árbol.');
    return scope!.notifier!;
  }
}
