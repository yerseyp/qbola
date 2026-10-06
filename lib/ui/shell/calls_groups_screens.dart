import 'package:flutter/material.dart';
import 'package:qbola/app/conversations_controller.dart';
import 'package:qbola/app/onboarding_controller.dart';
import 'package:qbola/ui/components/qbola_empty_state.dart';
import 'package:qbola/ui/shell/app_bar_menu.dart';

/// Pestaña Llamadas: aún sin función; llegará con la mensajería.
class CallsScreen extends StatelessWidget {
  const CallsScreen({
    super.key,
    required this.controller,
    required this.conversations,
    required this.onOpenContacts,
  });

  final OnboardingController controller;
  final ConversationsController conversations;
  final VoidCallback onOpenContacts;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Llamadas'),
        actions: <Widget>[
          QbolaAppBarMenu(
            controller: controller,
            conversations: conversations,
            onOpenContacts: onOpenContacts,
          ),
        ],
      ),
      body: const QbolaEmptyState(
        icon: Icons.call_outlined,
        title: 'Aún no hay llamadas',
        message: 'Las llamadas de voz y vídeo llegarán con la mensajería.',
      ),
    );
  }
}

/// Pestaña Grupos: aún sin función; llegará con la mensajería.
class GroupsScreen extends StatelessWidget {
  const GroupsScreen({
    super.key,
    required this.controller,
    required this.conversations,
    required this.onOpenContacts,
  });

  final OnboardingController controller;
  final ConversationsController conversations;
  final VoidCallback onOpenContacts;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Grupos'),
        actions: <Widget>[
          QbolaAppBarMenu(
            controller: controller,
            conversations: conversations,
            onOpenContacts: onOpenContacts,
          ),
        ],
      ),
      body: const QbolaEmptyState(
        icon: Icons.groups_outlined,
        title: 'Aún no hay grupos',
        message: 'Podrás crear grupos cuando llegue la mensajería.',
      ),
    );
  }
}
