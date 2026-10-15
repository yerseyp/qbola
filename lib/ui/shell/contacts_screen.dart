import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:qbola/app/conversations_controller.dart';
import 'package:qbola/app/onboarding_controller.dart';
import 'package:qbola/app/presence_controller.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/ui/chat/chat_screen.dart';
import 'package:qbola/ui/components/list_tiles.dart';
import 'package:qbola/ui/components/qbola_empty_state.dart';
import 'package:qbola/ui/components/qbola_search_field.dart';
import 'package:qbola/ui/navigation/qbola_page_transitions.dart';
import 'package:qbola/ui/onboarding/add_contact_options_screen.dart';
import 'package:qbola/ui/onboarding/notice_banner.dart';
import 'package:qbola/ui/shell/app_bar_menu.dart';
import 'package:qbola/ui/shell/contact_verification.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Pestaña Contactos: lista, búsqueda y alta de contactos.
class ContactsScreen extends StatefulWidget {
  const ContactsScreen({
    super.key,
    required this.controller,
    required this.conversations,
    required this.onOpenContacts,
  });

  final OnboardingController controller;
  final ConversationsController conversations;

  /// Cambia a la pestaña Contactos (desde el menú de tres puntos).
  final VoidCallback onOpenContacts;

  @override
  State<ContactsScreen> createState() => _ContactsScreenState();
}

class _ContactsScreenState extends State<ContactsScreen> {
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    // FASE B: carga las fotos de perfil recibidas para mostrarlas en la lista.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) {
        return;
      }
      for (final Contact contact in widget.controller.contacts) {
        unawaited(
          widget.controller.profilePhoto.loadContactPhoto(contact.id.value),
        );
      }
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Imagen del avatar de [contact] si ya se recibió su foto de perfil.
  ImageProvider<Object>? _avatarOf(Contact contact) {
    final Uint8List? bytes = widget.controller.profilePhoto.contactPhoto(
      contact.id.value,
    );
    return bytes == null ? null : MemoryImage(bytes);
  }

  List<Contact> get _filtered {
    final List<Contact> all = widget.controller.contacts;
    final String query = _query.trim().toLowerCase();
    if (query.isEmpty) {
      return all;
    }
    return all
        .where(
          (Contact contact) =>
              contact.alias.value.toLowerCase().contains(query),
        )
        .toList();
  }

  void _openChat(Contact contact) {
    Navigator.of(context).push(
      QbolaPageRoute<void>(
        builder: (_) => ChatScreen(
          contact: contact,
          conversations: widget.conversations,
          onboarding: widget.controller,
        ),
      ),
    );
  }

  /// Abre el alta de contacto; al confirmar se enlaza con su conversación.
  void _addContact() => openAddContactOptions(
    context,
    widget.controller,
    conversations: widget.conversations,
  );

  @override
  Widget build(BuildContext context) {
    final List<Contact> contacts = widget.controller.contacts;
    final List<Contact> filtered = _filtered;
    final String? warning = widget.controller.contactsWarning;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Contactos'),
        actions: <Widget>[
          QbolaAppBarMenu(
            controller: widget.controller,
            conversations: widget.conversations,
            onOpenContacts: widget.onOpenContacts,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        // Tag propio: convive con el FAB de Chats dentro del IndexedStack.
        heroTag: 'contacts-fab',
        onPressed: _addContact,
        tooltip: 'Agregar contacto',
        child: const Icon(Icons.add),
      ),
      body: Column(
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              QbolaSpacing.lg,
              0,
              QbolaSpacing.lg,
              QbolaSpacing.md,
            ),
            child: QbolaSearchField(
              controller: _search,
              hintText: 'Buscar contactos',
              onChanged: (String value) => setState(() => _query = value),
            ),
          ),
          if (warning != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: QbolaSpacing.lg),
              child: NoticeBanner(message: warning, isError: false),
            ),
          Expanded(
            child: contacts.isEmpty
                ? QbolaEmptyState(
                    icon: Icons.people_outline,
                    title: 'Aún no tienes contactos',
                    message:
                        'Agrega un contacto escaneando su QR o pegando '
                        'su código.',
                    action: FilledButton.icon(
                      onPressed: _addContact,
                      icon: const Icon(Icons.person_add_alt),
                      label: const Text('Agregar contacto'),
                    ),
                  )
                : filtered.isEmpty
                ? const QbolaEmptyState(
                    icon: Icons.search_off,
                    title: 'Sin resultados',
                    message: 'No hay contactos que coincidan con la búsqueda.',
                  )
                : ListenableBuilder(
                    listenable: Listenable.merge(<Listenable?>[
                      widget.controller.profilePhoto,
                      PresenceScope.controllerOf(context),
                    ]),
                    builder: (BuildContext context, Widget? _) {
                      final PresenceController? presence =
                          PresenceScope.controllerOf(context);
                      return ListView.builder(
                        padding: const EdgeInsets.only(top: QbolaSpacing.xs),
                        itemCount: filtered.length,
                        itemBuilder: (BuildContext context, int index) {
                          final Contact contact = filtered[index];
                          return QbolaContactTile(
                            name: contact.alias.value,
                            verification: listIdentityStateOf(contact),
                            avatarImage: _avatarOf(contact),
                            isOnline: presence?.isOnline(contact) ?? false,
                            onTap: () => _openChat(contact),
                          );
                        },
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
