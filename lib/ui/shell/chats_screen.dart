import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:qbola/app/conversations_controller.dart';
import 'package:qbola/app/onboarding_controller.dart';
import 'package:qbola/app/presence_controller.dart';
import 'package:qbola/app/release_controller.dart';
import 'package:qbola/app/settings_controller.dart';
import 'package:qbola/domain/models/app_release.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/ui/chat/chat_screen.dart';
import 'package:qbola/ui/chat/qbola_news_screen.dart';
import 'package:qbola/ui/components/chat_preview.dart';
import 'package:qbola/ui/components/list_tiles.dart';
import 'package:qbola/ui/components/qbola_empty_state.dart';
import 'package:qbola/ui/components/qbola_search_field.dart';
import 'package:qbola/ui/components/qbola_section.dart';
import 'package:qbola/ui/navigation/qbola_page_transitions.dart';
import 'package:qbola/ui/onboarding/add_contact_options_screen.dart';
import 'package:qbola/ui/onboarding/notice_banner.dart';
import 'package:qbola/ui/shell/app_bar_menu.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Pestaña Chats: pantalla principal de Qbolá.
class ChatsScreen extends StatefulWidget {
  const ChatsScreen({
    super.key,
    required this.controller,
    required this.conversations,
    required this.releases,
    required this.onOpenContacts,
  });

  final OnboardingController controller;
  final ConversationsController conversations;

  /// Novedades/versiones publicadas de Qbolá (conversación oficial «Qbolá»).
  final ReleaseController releases;

  /// Cambia a la pestaña Contactos (desde el menú de tres puntos).
  final VoidCallback onOpenContacts;

  @override
  State<ChatsScreen> createState() => _ChatsScreenState();
}

class _ChatsScreenState extends State<ChatsScreen> {
  final TextEditingController _search = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Conversaciones filtradas por la búsqueda.
  ///
  /// Si la previsualización está desactivada, **no** se busca en el contenido
  /// de los mensajes (ocultarlo en la lista y filtrarlo por su texto sería
  /// filtrar información privada).
  List<ContactConversation> _filtered(bool showPreview) {
    final List<ContactConversation> all = widget.conversations.conversations;
    final String query = _query.trim().toLowerCase();
    if (query.isEmpty) {
      return all;
    }
    return all
        .where(
          (ContactConversation conversation) =>
              conversation.contact.alias.value.toLowerCase().contains(query) ||
              (showPreview &&
                  conversation.preview.toLowerCase().contains(query)),
        )
        .toList();
  }

  /// Estado **vivo** del contacto.
  ///
  /// La conversación guarda un snapshot del contacto; al aceptar/bloquear una
  /// solicitud hay que releer el estado actual del controlador de contactos.
  ContactStatus _statusOf(Contact contact) {
    for (final Contact live in widget.controller.contacts) {
      if (live.id == contact.id) {
        return live.status;
      }
    }
    return contact.status;
  }

  /// Conversaciones normales: excluye solicitudes pendientes y bloqueados.
  List<ContactConversation> _activeConversations(bool showPreview) =>
      _filtered(showPreview).where((ContactConversation conversation) {
        final ContactStatus status = _statusOf(conversation.contact);
        return status != ContactStatus.pending &&
            status != ContactStatus.blocked;
      }).toList();

  /// Solicitudes de mensaje pendientes de aceptar.
  List<ContactConversation> _requests(bool showPreview) =>
      _filtered(showPreview)
          .where(
            (ContactConversation conversation) =>
                _statusOf(conversation.contact) == ContactStatus.pending,
          )
          .toList();

  /// Vista previa del último mensaje para la lista.
  ///
  /// Con la previsualización desactivada se muestra un texto neutro (no se
  /// filtra ni se expone el contenido).
  String _previewOf(ContactConversation conversation, bool showPreview) {
    if (!showPreview) {
      return 'Mensaje';
    }
    final List<ChatMessage> messages = conversation.messages;
    return messages.isEmpty
        ? 'Sin mensajes todavía'
        : chatMessagePreview(messages.last);
  }

  /// Imagen del avatar de [contact] si ya se recibió su foto de perfil.
  ImageProvider<Object>? _avatarOf(Contact contact) {
    final Uint8List? bytes = widget.controller.profilePhoto.contactPhoto(
      contact.id.value,
    );
    return bytes == null ? null : MemoryImage(bytes);
  }

  /// Fila de conversación (o solicitud): abre el chat correspondiente.
  Widget _chatTile(ContactConversation conversation, bool showPreview) {
    final DateTime? last = conversation.lastMessageAt;
    final PresenceController? presence = PresenceScope.controllerOf(context);
    return QbolaChatTile(
      name: conversation.contact.alias.value,
      avatarImage: _avatarOf(conversation.contact),
      isOnline: presence?.isOnline(conversation.contact) ?? false,
      preview: _previewOf(conversation, showPreview),
      time: last == null ? null : _clockTime(last),
      unreadCount: conversation.unread,
      onTap: () => Navigator.of(context).push(
        QbolaPageRoute<void>(
          builder: (_) => ChatScreen(
            contact: conversation.contact,
            conversations: widget.conversations,
            onboarding: widget.controller,
          ),
        ),
      ),
    );
  }

  /// Fila fija de la conversación oficial **«Qbolá»**: novedades y
  /// actualizaciones. Siempre disponible (no es un contacto E2E).
  Widget _newsTile() {
    final AppRelease? latest = widget.releases.latest;
    return QbolaChatTile(
      name: 'Qbolá',
      preview: latest == null ? 'Novedades y actualizaciones' : latest.title,
      unreadCount: widget.releases.hasUpdate ? 1 : 0,
      onTap: () => Navigator.of(context).push(
        QbolaPageRoute<void>(
          builder: (_) => QbolaNewsScreen(releases: widget.releases),
        ),
      ),
    );
  }

  Future<void> _openActions() => showModalBottomSheet<void>(
    context: context,
    builder: (BuildContext sheetContext) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              QbolaSpacing.lg,
              0,
              QbolaSpacing.lg,
              QbolaSpacing.sm,
            ),
            child: Text(
              'Nuevo',
              style: Theme.of(sheetContext).textTheme.titleLarge,
            ),
          ),
          QbolaSettingsTile(
            icon: Icons.chat_bubble_outline,
            title: 'Nuevo chat',
            subtitle: 'Elige un contacto',
            onTap: () {
              Navigator.of(sheetContext).pop();
              Navigator.of(context).push(
                QbolaPageRoute<void>(
                  builder: (_) => NewChatScreen(
                    onboarding: widget.controller,
                    conversations: widget.conversations,
                  ),
                ),
              );
            },
          ),
          QbolaSettingsTile(
            icon: Icons.person_add_alt,
            title: 'Agregar contacto',
            subtitle: 'Escaneando, importando o con su código',
            onTap: () {
              Navigator.of(sheetContext).pop();
              openAddContactOptions(
                context,
                widget.controller,
                conversations: widget.conversations,
              );
            },
          ),
          const SizedBox(height: QbolaSpacing.sm),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final bool showPreview = SettingsScope.of(context).messagePreview;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Qbolá'),
        actions: <Widget>[
          QbolaAppBarMenu(
            controller: widget.controller,
            conversations: widget.conversations,
            onOpenContacts: widget.onOpenContacts,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        // Las pestañas viven a la vez en el IndexedStack: sin un heroTag
        // propio, este FAB y el de Contactos comparten el tag por defecto y
        // Flutter lanza "multiple heroes that share the same tag".
        heroTag: 'chats-fab',
        onPressed: _openActions,
        tooltip: 'Nuevo',
        child: const Icon(Icons.add),
      ),
      body: Column(
        children: <Widget>[
          // Aviso de degradación (p. ej. relay no disponible): hasta ahora
          // `ConversationsController.warning` no se mostraba en ninguna parte.
          ListenableBuilder(
            listenable: widget.conversations,
            builder: (BuildContext context, Widget? _) {
              final String? warning = widget.conversations.warning;
              if (warning == null) {
                return const SizedBox.shrink();
              }
              return Padding(
                padding: const EdgeInsets.fromLTRB(
                  QbolaSpacing.lg,
                  QbolaSpacing.sm,
                  QbolaSpacing.lg,
                  0,
                ),
                child: NoticeBanner(message: warning, isError: false),
              );
            },
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(
              QbolaSpacing.lg,
              0,
              QbolaSpacing.lg,
              QbolaSpacing.md,
            ),
            child: QbolaSearchField(
              controller: _search,
              hintText: 'Buscar conversaciones',
              onChanged: (String value) => setState(() => _query = value),
            ),
          ),
          // Conversación oficial «Qbolá», siempre disponible. Se oculta solo
          // mientras se busca (no es una conversación).
          if (_query.trim().isEmpty)
            ListenableBuilder(
              listenable: widget.releases,
              builder: (BuildContext context, Widget? _) => _newsTile(),
            ),
          Expanded(
            child: ListenableBuilder(
              listenable: Listenable.merge(<Listenable?>[
                widget.conversations,
                widget.controller,
                widget.controller.profilePhoto,
                PresenceScope.controllerOf(context),
              ]),
              builder: (BuildContext context, Widget? _) {
                final bool hasAny =
                    widget.conversations.conversations.isNotEmpty;
                if (!hasAny) {
                  return QbolaEmptyState(
                    icon: Icons.chat_bubble_outline,
                    title: 'Aún no hay conversaciones',
                    message:
                        'Inicia un chat con un contacto verificado y '
                        'aparecerá aquí.',
                    action: FilledButton.icon(
                      onPressed: _openActions,
                      icon: const Icon(Icons.add),
                      label: const Text('Nuevo chat'),
                    ),
                  );
                }
                final List<ContactConversation> requests = _requests(
                  showPreview,
                );
                final List<ContactConversation> items = _activeConversations(
                  showPreview,
                );
                if (requests.isEmpty && items.isEmpty) {
                  return const QbolaEmptyState(
                    icon: Icons.search_off,
                    title: 'Sin resultados',
                    message:
                        'No hay conversaciones que coincidan con la búsqueda.',
                  );
                }
                // PE2: lista **virtualizada** (solo se construyen las filas
                // visibles); antes se materializaban todos los tiles de golpe.
                final List<_ChatRow> rows = <_ChatRow>[
                  if (requests.isNotEmpty) const _ChatRow.header('Solicitudes'),
                  for (final ContactConversation request in requests)
                    _ChatRow.tile(request),
                  if (requests.isNotEmpty && items.isNotEmpty)
                    const _ChatRow.header('Chats'),
                  for (final ContactConversation item in items)
                    _ChatRow.tile(item),
                ];
                return ListView.builder(
                  padding: const EdgeInsets.only(top: QbolaSpacing.xs),
                  itemCount: rows.length,
                  itemBuilder: (BuildContext context, int index) {
                    final _ChatRow row = rows[index];
                    final String? title = row.title;
                    return title == null
                        ? _chatTile(row.conversation!, showPreview)
                        : QbolaSectionHeader(title: title);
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

/// Hora corta en formato `HH:mm`.
String _clockTime(DateTime instant) =>
    '${instant.hour.toString().padLeft(2, '0')}:'
    '${instant.minute.toString().padLeft(2, '0')}';

/// Fila de la lista de chats (PE2): encabezado de sección o tile.
///
/// Permite `ListView.builder` (virtualizado) sobre una secuencia mixta de
/// encabezados y conversaciones.
final class _ChatRow {
  const _ChatRow._(this.title, this.conversation);

  const _ChatRow.header(String title) : this._(title, null);

  const _ChatRow.tile(ContactConversation conversation)
    : this._(null, conversation);

  final String? title;
  final ContactConversation? conversation;
}
