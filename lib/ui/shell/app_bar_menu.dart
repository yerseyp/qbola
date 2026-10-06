import 'package:flutter/material.dart';
import 'package:qbola/app/conversations_controller.dart';
import 'package:qbola/app/onboarding_controller.dart';
import 'package:qbola/ui/navigation/qbola_page_transitions.dart';
import 'package:qbola/ui/onboarding/my_qr_screen.dart';
import 'package:qbola/ui/settings/settings_screen.dart';
import 'package:qbola/ui/shell/profile_screen.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Acciones del menú de tres puntos (⋮) de la barra superior.
enum _MenuAction { profile, qr, settings }

/// Menú de tres puntos (⋮) de la barra superior: Mi perfil · Mi QR · Ajustes.
///
/// Es global: aparece en todas las pestañas. Antes el perfil era la pestaña
/// "Yo" del navbar; ahora se accede desde aquí.
///
/// Se abre con [showMenu] en vez de [PopupMenuButton] para no crear un
/// [Tooltip] (el botón de la barra no lo necesita y así se evita el ciclo de
/// vida del tooltip en pantallas que viven a la vez en el `IndexedStack`).
class QbolaAppBarMenu extends StatelessWidget {
  const QbolaAppBarMenu({
    super.key,
    required this.controller,
    required this.conversations,
    required this.onOpenContacts,
  });

  final OnboardingController controller;
  final ConversationsController conversations;

  /// Cambia a la pestaña Contactos (desde el perfil o Ajustes).
  final VoidCallback onOpenContacts;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      onPressed: () => _showMenu(context),
      icon: const Icon(Icons.more_vert),
    );
  }

  Future<void> _showMenu(BuildContext context) async {
    final RenderBox overlay =
        Overlay.of(context).context.findRenderObject()! as RenderBox;
    final RenderBox button = context.findRenderObject()! as RenderBox;
    final RelativeRect position = RelativeRect.fromRect(
      Rect.fromPoints(
        button.localToGlobal(Offset.zero, ancestor: overlay),
        button.localToGlobal(
          button.size.bottomRight(Offset.zero),
          ancestor: overlay,
        ),
      ),
      Offset.zero & overlay.size,
    );
    final _MenuAction? action = await showMenu<_MenuAction>(
      context: context,
      position: position,
      items: <PopupMenuEntry<_MenuAction>>[
        _item(_MenuAction.profile, Icons.person_outline, 'Mi perfil'),
        _item(_MenuAction.qr, Icons.qr_code_2, 'Mi QR'),
        _item(_MenuAction.settings, Icons.settings_outlined, 'Ajustes'),
      ],
    );
    if (action != null && context.mounted) {
      _open(context, action);
    }
  }

  PopupMenuItem<_MenuAction> _item(
    _MenuAction action,
    IconData icon,
    String label,
  ) => PopupMenuItem<_MenuAction>(
    value: action,
    child: Row(
      children: <Widget>[
        Icon(icon, size: QbolaSizes.iconSm),
        const SizedBox(width: QbolaSpacing.md),
        Text(label),
      ],
    ),
  );

  void _open(BuildContext context, _MenuAction action) {
    final NavigatorState navigator = Navigator.of(context);
    switch (action) {
      case _MenuAction.profile:
        navigator.push(
          QbolaPageRoute<void>(
            builder: (_) => ProfileScreen(
              controller: controller,
              conversations: conversations,
              onOpenContacts: onOpenContacts,
            ),
          ),
        );
      case _MenuAction.qr:
        navigator.push(
          QbolaPageRoute<void>(
            builder: (_) => MyQrScreen(controller: controller),
          ),
        );
      case _MenuAction.settings:
        navigator.push(
          QbolaPageRoute<void>(
            builder: (_) => SettingsScreen(
              controller: controller,
              conversations: conversations,
              onOpenContacts: onOpenContacts,
            ),
          ),
        );
    }
  }
}
