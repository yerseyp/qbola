import 'package:flutter/material.dart';
import 'package:qbola/app/conversations_controller.dart';
import 'package:qbola/app/onboarding_controller.dart';
import 'package:qbola/domain/contact/contact_request_policy.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/username.dart';
import 'package:qbola/domain/username/username_policy.dart';
import 'package:qbola/ui/components/qbola_value.dart';
import 'package:qbola/ui/onboarding/notice_banner.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Alta de contacto → **Buscar por @usuario** (FASE 4 · solicitud en FASE 5).
///
/// Resuelve un `@usuario` **exacto** a la `IdentityCard` firmada de su dueño y
/// envía una **solicitud de contacto** (FASE 5): el contacto se guarda como
/// «sin verificar» y el primer mensaje es la solicitud.
/// La resolución no revela si el nombre existe pero no es descubrible: ambos
/// casos responden lo mismo.
///
/// Ver `docs/username-discovery.md` §20.
class SearchUsernameScreen extends StatefulWidget {
  const SearchUsernameScreen({
    super.key,
    required this.controller,
    this.conversations,
  });

  final OnboardingController controller;

  /// Conversaciones de la app; si se indica, al confirmar se abre el chat.
  final ConversationsController? conversations;

  @override
  State<SearchUsernameScreen> createState() => _SearchUsernameScreenState();
}

class _SearchUsernameScreenState extends State<SearchUsernameScreen> {
  final TextEditingController _field = TextEditingController();
  bool _busy = false;

  /// Identidad encontrada por el último `@usuario` buscado.
  UsernameResolution? _found;

  /// `true` si la identidad encontrada ya está entre mis contactos.
  bool _alreadyContact = false;

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  Future<void> _search() async {
    final String normalized = normalizeUsername(_field.text);
    if (!isValidUsername(normalized)) {
      _snack('Ese @usuario no es válido.');
      return;
    }
    setState(() {
      _busy = true;
      _found = null;
    });
    final UsernameLookup lookup = await widget.controller.username.resolve(
      normalized,
    );
    if (!mounted) {
      return;
    }
    final UsernameResolution? resolution = lookup.resolution;
    setState(() {
      _busy = false;
      _found = resolution;
      _alreadyContact =
          resolution != null &&
          widget.controller.contacts.any(
            (Contact c) => c.id.value == resolution.card.id.value,
          );
    });
    if (resolution == null) {
      _snack(_messageFor(lookup.status));
    }
  }

  /// Envía la **solicitud de contacto**: registra el contacto como
  /// `requested` (sin verificar) y manda el primer mensaje.
  Future<void> _request() async {
    final UsernameResolution? found = _found;
    if (found == null || _busy) {
      return;
    }
    final ConversationsController? conversations = widget.conversations;
    if (conversations == null) {
      _snack('Necesitás la app conectada para enviar la solicitud.');
      return;
    }
    setState(() => _busy = true);
    final ContactRequestResult result = await widget.controller.requestContact(
      found.card,
    );
    if (!mounted) {
      return;
    }
    if (result.status == ContactRequestStatus.sent) {
      // El cuerpo del primer mensaje **es** la solicitud: quien lo recibe la ve
      // como un contacto pendiente que puede aceptar o bloquear.
      await conversations.sendText(
        result.contact!,
        'Hola, te encontré por @${found.username} en Qbolá. '
        '¿Nos agregamos?',
      );
    }
    if (!mounted) {
      return;
    }
    setState(() => _busy = false);
    switch (result.status) {
      case ContactRequestStatus.sent:
        _snack('Solicitud enviada a @${found.username}.');
        Navigator.of(context).pop();
      case ContactRequestStatus.alreadyContact:
        _snack('Ya tenías a @${found.username} entre tus contactos.');
        Navigator.of(context).pop();
      case ContactRequestStatus.cooldown:
        _snack(
          'Ya le enviaste una solicitud hace poco. Podés volver a intentarlo '
          'en ${_humanRetry(result.retryIn)}.',
        );
      case ContactRequestStatus.rateLimited:
        _snack('Enviaste demasiadas solicitudes seguidas. Probá más tarde.');
      case ContactRequestStatus.failed:
        _snack(
          widget.controller.errorMessage ?? 'No se pudo enviar la solicitud.',
        );
    }
  }

  /// Tiempo restante legible ("3 h", "20 min").
  static String _humanRetry(Duration? remaining) {
    if (remaining == null) {
      return 'un rato';
    }
    if (remaining.inHours >= 1) {
      return '${remaining.inHours} h';
    }
    if (remaining.inMinutes >= 1) {
      return '${remaining.inMinutes} min';
    }
    return 'unos segundos';
  }

  void _snack(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  static String _messageFor(UsernameLookupStatus status) => switch (status) {
    UsernameLookupStatus.found => '',
    UsernameLookupStatus.notFound =>
      'No encontramos ese @usuario. Puede que no exista o que no sea '
          'descubrible.',
    UsernameLookupStatus.limited =>
      'Demasiadas búsquedas seguidas. Probá dentro de un rato.',
    UsernameLookupStatus.unavailable =>
      'No se pudo buscar. Revisá tu conexión e intentá de nuevo.',
  };

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    final UsernameResolution? found = _found;
    return Scaffold(
      appBar: AppBar(title: const Text('Buscar por @usuario')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(QbolaSpacing.xxl),
          children: <Widget>[
            Text(
              'Escribí el @usuario exacto de la persona. Si lo permite, '
              'verás su identidad y podrás enviarle una solicitud de contacto.',
              style: textTheme.bodyMedium,
            ),
            const SizedBox(height: QbolaSpacing.lg),
            TextField(
              controller: _field,
              autofocus: true,
              enabled: !_busy,
              maxLength: kUsernameMaxLength + 1,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
              decoration: const InputDecoration(
                labelText: '@usuario',
                hintText: 'tu_nombre',
                prefixText: '@',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: QbolaSpacing.sm),
            FilledButton.icon(
              onPressed: _busy ? null : _search,
              icon: _busy
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.search),
              label: const Text('Buscar'),
            ),
            if (found != null) ...<Widget>[
              const SizedBox(height: QbolaSpacing.xxl),
              Text('Identidad encontrada', style: textTheme.titleMedium),
              const SizedBox(height: QbolaSpacing.md),
              QbolaLabeledValue(
                label: 'Nombre',
                value: found.card.alias.value,
                mono: false,
              ),
              const SizedBox(height: QbolaSpacing.lg),
              QbolaLabeledValue(
                label: 'Huella digital',
                value: found.card.fingerprint.value,
              ),
              const SizedBox(height: QbolaSpacing.lg),
              const NoticeBanner(
                message:
                    'Todavía no verificaste esta identidad en persona. Podés '
                    'conversar, pero confirmá su huella cuando puedas.',
                isError: false,
              ),
              const SizedBox(height: QbolaSpacing.lg),
              FilledButton.icon(
                onPressed: _busy ? null : _request,
                icon: const Icon(Icons.person_add_alt),
                label: Text(
                  _alreadyContact ? 'Ya es contacto' : 'Solicitar contacto',
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
