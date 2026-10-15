import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:qbola/app/onboarding_controller.dart';
import 'package:qbola/app/username_controller.dart';
import 'package:qbola/domain/models/username.dart';
import 'package:qbola/domain/username/username_policy.dart';
import 'package:qbola/ui/components/qbola_section.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';
import 'package:share_plus/share_plus.dart';

/// Ajustes / Perfil → **Mi nombre** (FASE A del `@username`).
///
/// El nombre es **un solo valor**: es el alias que va dentro de la tarjeta
/// firmada (lo que ven tus contactos) **y** tu `@usuario` (como te encuentran).
/// Aquí se cambia, se activa o desactiva la descubribilidad, se copia o
/// comparte y se libera del directorio.
///
/// Ver `docs/username-discovery.md` §22.
class NameScreen extends StatefulWidget {
  const NameScreen({super.key, required this.controller});

  final OnboardingController controller;

  @override
  State<NameScreen> createState() => _NameScreenState();
}

class _NameScreenState extends State<NameScreen> {
  UsernameController get _username => widget.controller.username;

  /// `true` mientras hay una operación en curso (evita dobles toques).
  bool _busy = false;

  /// Descubribilidad elegida **antes** de publicar por primera vez (por
  /// defecto activa: la función queda disponible hasta que el usuario la quite).
  bool? _draftDiscoverable;

  @override
  void initState() {
    super.initState();
    // Relee mi @usuario del servidor al abrir (barato: una RPC que solo
    // devuelve lo mío) y **publica automáticamente** si todavía no lo estaba
    // (p. ej. si el alta falló sin red). No hay botón «Publicar».
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await _username.refresh();
      if (!mounted) {
        return;
      }
      await widget.controller.ensureUsernamePublished(
        discoverable: _discoverable,
      );
    });
  }

  String get _name => widget.controller.name ?? '';

  String get _normalized => normalizeUsername(_name);

  /// El nombre actual sirve como `@usuario`.
  bool get _valid => isValidUsername(_normalized);

  /// El nombre actual está publicado en el directorio.
  bool get _published =>
      _valid && _username.hasUsername && _username.username == _normalized;

  bool get _discoverable =>
      _published ? _username.discoverable : (_draftDiscoverable ?? true);

  void _snack(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _copy() async {
    if (_name.isEmpty) {
      return;
    }
    await Clipboard.setData(ClipboardData(text: '@$_name'));
    _snack('Copiado: @$_name');
  }

  Future<void> _share() async {
    if (_name.isEmpty) {
      return;
    }
    await SharePlus.instance.share(
      ShareParams(text: 'Encontrame en Qbolá: @$_name'),
    );
  }

  /// Cambia el nombre (= `@usuario`) y lo publica de forma atómica.
  Future<void> _change() async {
    final String? chosen = await showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(
        initial: _name,
        actionLabel: _published ? 'Cambiar' : 'Guardar',
      ),
    );
    if (chosen == null) {
      return;
    }
    setState(() => _busy = true);
    final UsernameActionStatus status = await widget.controller.changeName(
      chosen,
      discoverable: _discoverable,
    );
    if (!mounted) {
      return;
    }
    setState(() => _busy = false);
    _snack(
      status == UsernameActionStatus.ok
          ? 'Listo: @${widget.controller.name}'
          : UsernameController.messageForStatus(status),
    );
  }

  /// Activa o desactiva la descubribilidad (publicación automática).
  Future<void> _setDiscoverable(bool value) async {
    if (!_published) {
      setState(() => _draftDiscoverable = value);
      return;
    }
    setState(() => _busy = true);
    final UsernameActionStatus status = await widget.controller.setDiscoverable(
      value,
    );
    if (!mounted) {
      return;
    }
    setState(() => _busy = false);
    if (status != UsernameActionStatus.ok) {
      _snack(UsernameController.messageForStatus(status));
    }
  }

  /// Libera el nombre del directorio. No borra identidad, contactos ni chats.
  Future<void> _release() async {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('Liberar mi nombre'),
        content: const Text(
          'Tu nombre dejará de estar publicado y nadie podrá encontrarte por '
          'él. Tu identidad, tus contactos y tus chats no se tocan.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Liberar'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    setState(() => _busy = true);
    final UsernameActionStatus status = await _username.release();
    if (!mounted) {
      return;
    }
    setState(() => _busy = false);
    _snack(
      status == UsernameActionStatus.ok
          ? 'Liberaste tu nombre.'
          : UsernameController.messageForStatus(status),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Mi nombre')),
      body: ListenableBuilder(
        listenable: Listenable.merge(<Listenable>[
          widget.controller,
          _username,
        ]),
        builder: (BuildContext context, Widget? _) => _body(context),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    if (_username.syncing && !_username.hasUsername) {
      return const Center(child: CircularProgressIndicator());
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: QbolaSpacing.xxl),
      children: <Widget>[
        const SizedBox(height: QbolaSpacing.lg),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: QbolaSpacing.lg),
          child: Text(
            'Tu nombre es tu @usuario: así te ven tus contactos y así pueden '
            'buscarte. Tu identidad sigue siendo tu clave, que solo tú '
            'controlas.',
            style: textTheme.bodyMedium,
          ),
        ),
        const SizedBox(height: QbolaSpacing.lg),
        _nameCard(context, textTheme),
        const SizedBox(height: QbolaSpacing.lg),
        ..._actions(context),
      ],
    );
  }

  /// Tarjeta con el nombre y el interruptor de descubribilidad.
  Widget _nameCard(BuildContext context, TextTheme textTheme) {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final String subtitle;
    if (!_valid) {
      subtitle =
          'Este nombre no sirve como @usuario. Elegí uno nuevo (letras, '
          'números y «_», entre $kUsernameMinLength y $kUsernameMaxLength).';
    } else if (!_published) {
      subtitle =
          'Todavía no está publicado. Se publica solo cuando haya conexión.';
    } else if (_discoverable) {
      subtitle = 'Publicado: cualquiera con tu @usuario exacto puede '
          'encontrarte.';
    } else {
      subtitle = 'Publicado pero oculto: no aparecés en las búsquedas.';
    }

    return QbolaSectionCard(
      title: 'Tu nombre',
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.all(QbolaSpacing.lg),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(Icons.alternate_email, color: scheme.primary),
                  const SizedBox(width: QbolaSpacing.md),
                  Expanded(
                    child: Text('@$_name', style: textTheme.headlineSmall),
                  ),
                ],
              ),
              const SizedBox(height: QbolaSpacing.sm),
              Text(subtitle, style: textTheme.bodySmall),
            ],
          ),
        ),
        if (_valid)
          QbolaSettingsTile(
            icon: _discoverable
                ? Icons.travel_explore
                : Icons.visibility_off_outlined,
            title: 'Permitir que me encuentren',
            subtitle: _discoverable
                ? 'Aparezco cuando buscan mi @usuario exacto'
                : 'No aparezco en las búsquedas',
            trailing: Switch(
              value: _discoverable,
              onChanged: _busy ? null : _setDiscoverable,
            ),
            onTap: _busy ? null : () => _setDiscoverable(!_discoverable),
          ),
      ],
    );
  }

  /// Botones según el estado (elegir / copiar / compartir / cambiar / liberar).
  ///
  /// Ya **no** hay botón «Publicar»: la publicación es automática.
  List<Widget> _actions(BuildContext context) {
    if (!_valid) {
      return <Widget>[
        _buttonRow(
          icon: Icons.edit_outlined,
          label: 'Elegir mi nombre',
          onPressed: _busy ? null : _change,
        ),
      ];
    }
    return <Widget>[
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: QbolaSpacing.lg),
        child: Row(
          children: <Widget>[
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _busy ? null : _copy,
                icon: const Icon(Icons.copy_all_outlined),
                label: const Text('Copiar'),
              ),
            ),
            const SizedBox(width: QbolaSpacing.md),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _busy ? null : _share,
                icon: const Icon(Icons.ios_share),
                label: const Text('Compartir'),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: QbolaSpacing.lg),
      QbolaSectionCard(
        children: <Widget>[
          QbolaSettingsTile(
            icon: Icons.edit_outlined,
            title: 'Cambiar mi nombre',
            subtitle: 'Se puede cambiar con cierta frecuencia',
            onTap: _busy ? null : _change,
          ),
          QbolaSettingsTile(
            icon: Icons.link_off,
            title: 'Liberar mi nombre',
            destructive: true,
            onTap: _busy ? null : _release,
          ),
        ],
      ),
    ];
  }

  Widget _buttonRow({
    required IconData icon,
    required String label,
    required VoidCallback? onPressed,
  }) => Padding(
    padding: const EdgeInsets.symmetric(horizontal: QbolaSpacing.lg),
    child: FilledButton.icon(
      onPressed: onPressed,
      icon: _busy
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(icon),
      label: Text(label),
    ),
  );
}

/// Diálogo para elegir (o cambiar) el nombre.
class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.initial, required this.actionLabel});

  final String initial;

  /// Texto del botón de confirmación ("Guardar" o "Cambiar").
  final String actionLabel;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final TextEditingController _field = TextEditingController(
    text: widget.initial,
  );

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  String get _normalized => normalizeUsername(_field.text);

  bool get _valid => isValidUsername(_normalized);

  void _submit() {
    if (!_valid) {
      return;
    }
    Navigator.of(context).pop(_normalized);
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    final UsernamePolicyError? error = _field.text.trim().isEmpty
        ? null
        : usernamePolicyError(_normalized);
    return AlertDialog(
      title: Text(widget.actionLabel == 'Cambiar' ? 'Cambiar mi nombre' : 'Mi nombre'),
      content: SizedBox(
        width: 320,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            TextField(
              controller: _field,
              autofocus: true,
              maxLength: kUsernameMaxLength + 1,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _submit(),
              decoration: InputDecoration(
                labelText: 'Nombre',
                hintText: 'tu_nombre',
                prefixText: '@',
                border: const OutlineInputBorder(),
                errorText: error == null ? null : _policyMessage(error),
              ),
            ),
            Text(
              'Entre $kUsernameMinLength y $kUsernameMaxLength caracteres: '
              'letras, números y «_».',
              style: textTheme.bodySmall,
            ),
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _valid ? _submit : null,
          child: Text(widget.actionLabel),
        ),
      ],
    );
  }

  /// Mensaje legible para un problema de política.
  static String _policyMessage(UsernamePolicyError error) => switch (error) {
    UsernamePolicyError.empty => 'Escribí un nombre.',
    UsernamePolicyError.tooShort => 'Mínimo $kUsernameMinLength caracteres.',
    UsernamePolicyError.tooLong => 'Máximo $kUsernameMaxLength caracteres.',
    UsernamePolicyError.invalidCharacters =>
      'Solo letras, números y «_» (sin empezar ni terminar en «_»).',
    UsernamePolicyError.digitsOnly => 'No puede ser solo números.',
    UsernamePolicyError.reserved => 'Ese nombre está reservado.',
  };
}
