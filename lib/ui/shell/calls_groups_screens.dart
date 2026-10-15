import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:qbola/app/call_log_controller.dart';
import 'package:qbola/app/call_scope.dart';
import 'package:qbola/app/conversations_controller.dart';
import 'package:qbola/app/onboarding_controller.dart';
import 'package:qbola/domain/models/call_log.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/ui/chat/call_screen.dart';
import 'package:qbola/ui/chat/chat_screen.dart';
import 'package:qbola/ui/components/list_tiles.dart';
import 'package:qbola/ui/components/qbola_avatar.dart';
import 'package:qbola/ui/components/qbola_empty_state.dart';
import 'package:qbola/ui/navigation/qbola_page_transitions.dart';
import 'package:qbola/ui/shell/app_bar_menu.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Pestaña Llamadas: registro local de las llamadas terminadas.
class CallsScreen extends StatefulWidget {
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
  State<CallsScreen> createState() => _CallsScreenState();
}

class _CallsScreenState extends State<CallsScreen> {
  @override
  void initState() {
    super.initState();
    // Carga las fotos de perfil ya recibidas para mostrarlas como avatar.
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

  /// Busca el contacto vivo por su ID; `null` si ya no existe.
  Contact? _contactOf(String contactId) {
    for (final Contact contact in widget.controller.contacts) {
      if (contact.id.value == contactId) {
        return contact;
      }
    }
    return null;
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

  Future<void> _call(Contact contact) async {
    if (CallScope.controllerOf(context) == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Las llamadas no están disponibles.')),
      );
      return;
    }
    await Navigator.of(context).push<void>(
      CallPageRoute<void>(
        builder: (_) => CallScreen(contact: contact, start: true),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final CallLogController log = widget.controller.callLog;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Llamadas'),
        actions: <Widget>[
          QbolaAppBarMenu(
            controller: widget.controller,
            conversations: widget.conversations,
            onOpenContacts: widget.onOpenContacts,
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[
          log,
          widget.controller.profilePhoto,
        ]),
        builder: (BuildContext context, Widget? _) {
          if (log.isEmpty) {
            return const QbolaEmptyState(
              icon: Icons.call_outlined,
              title: 'Aún no hay llamadas',
              message: 'Aquí verás tus llamadas salientes, entrantes y perdidas.',
            );
          }
          final List<CallLogEntry> entries = log.entries;
          return ListView.builder(
            padding: const EdgeInsets.only(top: QbolaSpacing.xs),
            itemCount: entries.length,
            itemBuilder: (BuildContext context, int index) {
              final CallLogEntry entry = entries[index];
              final Contact? contact = _contactOf(entry.contactId);
              final Uint8List? bytes = widget.controller.profilePhoto
                  .contactPhoto(entry.contactId);
              return QbolaListTile(
                onTap: contact == null ? null : () => _openChat(contact),
                leading: QbolaAvatar(
                  label: entry.alias,
                  image: bytes == null ? null : MemoryImage(bytes),
                ),
                title: Text(
                  entry.alias.isEmpty ? 'Contacto' : entry.alias,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                subtitle: _Subtitle(entry: entry),
                trailing: IconButton(
                  onPressed: contact == null ? null : () => _call(contact),
                  tooltip: 'Llamar',
                  icon: const Icon(Icons.call_outlined),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

/// Subtítulo de una fila de llamada: icono de sentido + descripción + hora.
class _Subtitle extends StatelessWidget {
  const _Subtitle({required this.entry});

  final CallLogEntry entry;

  @override
  Widget build(BuildContext context) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final TextTheme textTheme = Theme.of(context).textTheme;
    final bool missed = entry.outcome.isMissed;
    final Color color = missed ? scheme.error : scheme.onSurfaceVariant;

    final IconData icon = switch (entry.outcome) {
      CallOutcome.missed || CallOutcome.noAnswer => Icons.call_missed,
      CallOutcome.rejected => Icons.call_end,
      CallOutcome.busy => Icons.phone_disabled_outlined,
      CallOutcome.canceled ||
      CallOutcome.failed => Icons.call_missed_outgoing,
      CallOutcome.completed =>
        entry.isOutgoing ? Icons.call_made : Icons.call_received,
    };

    return Row(
      children: <Widget>[
        Icon(icon, size: 16, color: color),
        const SizedBox(width: QbolaSpacing.xs),
        Expanded(
          child: Text(
            '${entry.description} · ${_callTimeLabel(entry.at)}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: textTheme.bodyMedium?.copyWith(
              color: missed ? scheme.error : scheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }
}

/// Etiqueta de hora de una llamada: `HH:mm` hoy, «Ayer», o `d/M`.
String _callTimeLabel(DateTime instant) {
  final DateTime local = instant.toLocal();
  final DateTime now = DateTime.now();
  final DateTime today = DateTime(now.year, now.month, now.day);
  final DateTime day = DateTime(local.year, local.month, local.day);
  final int diff = today.difference(day).inDays;
  if (diff == 0) {
    return _clockTime(local);
  }
  if (diff == 1) {
    return 'Ayer';
  }
  return '${local.day}/${local.month}';
}

/// Hora corta en formato `HH:mm`.
String _clockTime(DateTime instant) =>
    '${instant.hour.toString().padLeft(2, '0')}:'
    '${instant.minute.toString().padLeft(2, '0')}';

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
