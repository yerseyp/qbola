import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qbola/app/app_services.dart';
import 'package:qbola/app/conversations_controller.dart';
import 'package:qbola/app/notification_sound.dart';
import 'package:qbola/app/notifications.dart';
import 'package:qbola/app/onboarding_controller.dart';
import 'package:qbola/app/settings_controller.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/identity.dart';
import 'package:qbola/ui/shell/calls_groups_screens.dart';
import 'package:qbola/ui/shell/chats_screen.dart';
import 'package:qbola/ui/shell/contacts_screen.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Shell de navegación de Qbolá 1.0: Chats · Contactos · Llamadas · Grupos.
///
/// Las pestañas se mantienen montadas en un [IndexedStack] para conservar su
/// estado (búsqueda, scroll) al cambiar de pestaña. El perfil ("Yo") ya no es
/// una pestaña: se abre desde el menú de tres puntos (⋮) de la barra superior.
class QbolaShell extends StatefulWidget {
  const QbolaShell({
    super.key,
    required this.controller,
    required this.services,
  });

  final OnboardingController controller;
  final AppServices services;

  @override
  State<QbolaShell> createState() => _QbolaShellState();
}

class _QbolaShellState extends State<QbolaShell> {
  int _index = 0;

  /// Conversaciones respaldadas por el almacén local cifrado (P2.1).
  late final ConversationsController _conversations;

  /// Sonido de "mensaje nuevo".
  final NotificationSound _sound = NotificationSound();

  /// Preferencias (silencio por chat, sonido, avisos): se leen en [callbacks].
  SettingsController? _settings;

  @override
  void initState() {
    super.initState();
    // En `ready` la identidad ya está desbloqueada y por tanto existe la DMK.
    final Identity identity = widget.controller.identity!;
    _conversations = ConversationsController(
      services: widget.services,
      localIdentity: identity,
      contacts: () => widget.controller.contacts,
      signingSecretKey: widget.controller.signingSecretKeyProvider,
      exchangeSecretKey: widget.controller.exchangeSecretKeyProvider,
      onPendingContact: widget.controller.addPendingContact,
      onIncomingMessage: _onIncomingMessage,
    );
    _conversations.load();
    // Arranca la medición de red (latencia al relay) al entrar al shell.
    widget.services.networkMonitor?.start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _settings = SettingsScope.of(context);
  }

  @override
  void dispose() {
    widget.services.networkMonitor?.stop();
    unawaited(_sound.dispose());
    _conversations.dispose();
    super.dispose();
  }

  /// Avisa de un mensaje entrante: sonido (si está activado) + aviso del
  /// sistema, respetando el interruptor general y el silencio por chat.
  void _onIncomingMessage(Contact contact) {
    final SettingsController? settings = _settings;
    if (settings == null || !settings.notifyMessages) {
      return;
    }
    if (settings.isMuted(contact.id.value)) {
      return;
    }
    if (settings.notifySound) {
      unawaited(_sound.play());
    }
    unawaited(
      AppNotifications.instance?.showMessage(
        title: contact.alias.value,
        body: 'Nuevo mensaje',
        payload: contact.id.value,
      ),
    );
  }

  void _select(int index) => setState(() => _index = index);

  /// Abre la pestaña Contactos cerrando lo que esté apilado encima (perfil o
  /// Ajustes, abiertos desde el menú de tres puntos).
  void _openContacts() {
    Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
    _select(1);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: <Widget>[
          ChatsScreen(
            controller: widget.controller,
            conversations: _conversations,
            onOpenContacts: _openContacts,
          ),
          ContactsScreen(
            controller: widget.controller,
            conversations: _conversations,
            onOpenContacts: _openContacts,
          ),
          CallsScreen(
            controller: widget.controller,
            conversations: _conversations,
            onOpenContacts: _openContacts,
          ),
          GroupsScreen(
            controller: widget.controller,
            conversations: _conversations,
            onOpenContacts: _openContacts,
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(
          QbolaSpacing.lg,
          0,
          QbolaSpacing.lg,
          QbolaSpacing.xxl,
        ),
        child: Material(
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          elevation: 6,
          shadowColor: const Color(0x1F000000),
          borderRadius: BorderRadius.circular(QbolaRadius.pill),
          clipBehavior: Clip.antiAlias,
          child: NavigationBar(
            selectedIndex: _index,
            onDestinationSelected: _select,
            destinations: const <NavigationDestination>[
              NavigationDestination(
                icon: Icon(Icons.chat_bubble_outline),
                selectedIcon: Icon(Icons.chat_bubble),
                label: 'Chats',
              ),
              NavigationDestination(
                icon: Icon(Icons.people_outline),
                selectedIcon: Icon(Icons.people),
                label: 'Contactos',
              ),
              NavigationDestination(
                icon: Icon(Icons.call_outlined),
                selectedIcon: Icon(Icons.call),
                label: 'Llamadas',
              ),
              NavigationDestination(
                icon: Icon(Icons.groups_outlined),
                selectedIcon: Icon(Icons.groups),
                label: 'Grupos',
              ),
            ],
          ),
        ),
      ),
    );
  }
}
