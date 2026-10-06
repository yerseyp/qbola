import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:qbola/app/notifications.dart';
import 'package:qbola/app/onboarding_controller.dart';
import 'package:qbola/app/settings_controller.dart';
import 'package:qbola/domain/models/pin.dart';
import 'package:qbola/ui/components/identity_status_badge.dart';
import 'package:qbola/ui/components/qr_export.dart';
import 'package:qbola/ui/components/qr_panel.dart';
import 'package:qbola/ui/onboarding/add_contact_options_screen.dart';
import 'package:qbola/ui/onboarding/notice_banner.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Pasos del asistente de bienvenida (tras "Crear identidad").
enum _Step { terms, alias, security, backup, notifications, qr, contact, done }

/// Asistente de bienvenida: crea la identidad por pasos.
///
/// Recorre consentimiento → alias → seguridad (PIN y biometría, opcionales) →
/// respaldo → notificaciones y, ya con la identidad creada, el QR propio y el
/// primer contacto. La identidad se guarda a mitad del recorrido
/// (`createIdentity(finish: false)`) para poder mostrar el QR; el asistente se
/// cierra con [OnboardingController.finishCreation].
class CreateIdentityScreen extends StatefulWidget {
  const CreateIdentityScreen({super.key, required this.controller});

  final OnboardingController controller;

  @override
  State<CreateIdentityScreen> createState() => _CreateIdentityScreenState();
}

class _CreateIdentityScreenState extends State<CreateIdentityScreen> {
  final TextEditingController _alias = TextEditingController();
  final TextEditingController _pin = TextEditingController();

  bool _acceptedTerms = false;
  bool _usePin = false;
  bool _useBiometric = false;
  bool _notifyMessages = true;
  bool _notifySecurity = true;
  bool _busy = false;
  int _index = 0;

  static const List<_Step> _steps = _Step.values;

  _Step get _step => _steps[_index];

  /// La identidad ya se creó: los pasos finales (QR, contacto, listo) no
  /// permiten volver atrás.
  bool get _identityReady => _index > _steps.indexOf(_Step.notifications);

  @override
  void initState() {
    super.initState();
    // La disponibilidad biométrica se lee del dispositivo de forma asíncrona.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        widget.controller.refreshBiometrics();
      }
    });
  }

  @override
  void dispose() {
    _alias.dispose();
    _pin.dispose();
    super.dispose();
  }

  String get _title => switch (_step) {
    _Step.terms => 'Antes de empezar',
    _Step.alias => 'Tu alias',
    _Step.security => 'Seguridad',
    _Step.backup => 'Respaldo',
    _Step.notifications => 'Notificaciones',
    _Step.qr => 'Tu QR',
    _Step.contact => 'Tu primer contacto',
    _Step.done => '¡Listo!',
  };

  String get _primaryLabel => switch (_step) {
    _Step.notifications => 'Crear identidad',
    _Step.contact => 'Agregar un contacto',
    _Step.done => 'Empezar a usar Qbolá',
    _ => 'Continuar',
  };

  bool get _canContinue {
    if (_busy) {
      return false;
    }
    return switch (_step) {
      _Step.terms => _acceptedTerms,
      _Step.alias => _alias.text.trim().isNotEmpty,
      _Step.security => !_usePin || _pin.text.length >= Pin.minLength,
      _ => true,
    };
  }

  void _next() {
    if (_index < _steps.length - 1) {
      setState(() => _index += 1);
    }
  }

  void _goTo(_Step step) => setState(() => _index = _steps.indexOf(step));

  void _back() {
    if (_index == 0) {
      widget.controller.cancelCreate();
      return;
    }
    setState(() => _index -= 1);
  }

  Future<void> _onPrimary() async {
    if (!_canContinue) {
      return;
    }
    final _Step step = _step;
    if (step == _Step.notifications) {
      await _createIdentity();
      return;
    }
    if (step == _Step.contact) {
      await openAddContactOptions(context, widget.controller);
      if (mounted) {
        _goTo(_Step.done);
      }
      return;
    }
    if (step == _Step.done) {
      widget.controller.finishCreation();
      return;
    }
    _next();
  }

  /// Crea la identidad sin cerrar el asistente, activa la biometría si se pidió
  /// y guarda las preferencias de notificaciones.
  Future<void> _createIdentity() async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    final bool created = await widget.controller.createIdentity(
      alias: _alias.text,
      pin: _usePin ? _pin.text : null,
      finish: false,
    );
    if (!created) {
      if (mounted) {
        setState(() => _busy = false);
      }
      return;
    }
    if (_usePin && _useBiometric) {
      await widget.controller.setBiometric(true);
    }
    if (mounted) {
      final SettingsController settings = SettingsScope.of(context);
      await settings.setNotifyMessages(_notifyMessages);
      await settings.setNotifySecurity(_notifySecurity);
      // Permiso de notificaciones del sistema (Android 13+ / iOS).
      if (_notifyMessages) {
        await AppNotifications.instance?.requestPermission();
      }
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _busy = false;
      _index = _steps.indexOf(_Step.qr);
    });
  }

  Future<void> _shareQr(String qrText) async {
    try {
      await shareQrImage(qrText);
    } on GalException catch (error) {
      _snack(galMessage(error.type));
    } catch (_) {
      _snack('No se pudo compartir el código QR.');
    }
  }

  Future<void> _copyQr(String qrText) async {
    await copyQrText(qrText);
    _snack('Código copiado.');
  }

  void _snack(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String? error = widget.controller.errorMessage;

    return Scaffold(
      appBar: AppBar(
        title: Text(_title),
        leading: _identityReady
            ? null
            : IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: _busy ? null : _back,
              ),
      ),
      body: SafeArea(
        child: Column(
          children: <Widget>[
            _StepProgress(index: _index, total: _steps.length),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(QbolaSpacing.xxl),
                children: <Widget>[
                  ..._stepContent(theme),
                  if (error != null) ...<Widget>[
                    const SizedBox(height: QbolaSpacing.lg),
                    NoticeBanner(message: error),
                  ],
                ],
              ),
            ),
            _footer(),
          ],
        ),
      ),
    );
  }

  Widget _footer() => Padding(
    padding: const EdgeInsets.fromLTRB(
      QbolaSpacing.xxl,
      QbolaSpacing.sm,
      QbolaSpacing.xxl,
      QbolaSpacing.xxl,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        FilledButton(
          onPressed: _canContinue ? _onPrimary : null,
          child: _busy
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(_primaryLabel),
        ),
        if (_step == _Step.contact) ...<Widget>[
          const SizedBox(height: QbolaSpacing.sm),
          TextButton(
            onPressed: _busy ? null : () => _goTo(_Step.done),
            child: const Text('Ahora no'),
          ),
        ],
      ],
    ),
  );

  List<Widget> _stepContent(ThemeData theme) => switch (_step) {
    _Step.terms => _termsStep(theme),
    _Step.alias => _aliasStep(theme),
    _Step.security => _securityStep(theme),
    _Step.backup => _backupStep(theme),
    _Step.notifications => _notificationsStep(theme),
    _Step.qr => _qrStep(theme),
    _Step.contact => _contactStep(theme),
    _Step.done => _doneStep(theme),
  };

  // --- Pasos ---------------------------------------------------------------

  List<Widget> _termsStep(ThemeData theme) => <Widget>[
    _lead(
      theme,
      'Sin cuenta, sin teléfono y sin correo',
      'Qbolá no te pide datos personales. Tu identidad se genera en este '
          'dispositivo y solo tú la controlas.',
    ),
    const SizedBox(height: QbolaSpacing.xl),
    _bullet(theme, Icons.lock_outline, 'Tus datos no salen del dispositivo.'),
    _bullet(theme, Icons.key_outlined, 'Tu identidad son tus claves.'),
    _bullet(
      theme,
      Icons.verified_user_outlined,
      'Verificas a tus contactos en persona, con su QR.',
    ),
    const SizedBox(height: QbolaSpacing.xl),
    CheckboxListTile(
      value: _acceptedTerms,
      onChanged: _busy
          ? null
          : (bool? value) => setState(() => _acceptedTerms = value ?? false),
      contentPadding: EdgeInsets.zero,
      controlAffinity: ListTileControlAffinity.leading,
      title: Text(
        'Acepto los Términos y la Política de privacidad',
        style: theme.textTheme.bodyMedium,
      ),
      subtitle: Text(
        'Puedes leerlos cuando quieras en Ajustes.',
        style: theme.textTheme.bodySmall,
      ),
    ),
  ];

  List<Widget> _aliasStep(ThemeData theme) => <Widget>[
    _lead(
      theme,
      '¿Cómo te verán tus contactos?',
      'Elige el nombre con el que te reconocerán. No tiene que ser tu nombre '
          'real.',
    ),
    const SizedBox(height: QbolaSpacing.xl),
    TextField(
      controller: _alias,
      enabled: !_busy,
      autofocus: true,
      maxLength: 64,
      textInputAction: TextInputAction.done,
      onChanged: (_) => setState(() {}),
      decoration: const InputDecoration(
        labelText: 'Alias',
        hintText: 'Cómo te verán tus contactos',
      ),
    ),
    Text(
      'Podrás cambiarlo más tarde en Ajustes → Cuenta.',
      style: theme.textTheme.bodySmall,
    ),
  ];

  List<Widget> _securityStep(ThemeData theme) => <Widget>[
    _lead(
      theme,
      'Protege tu identidad',
      'Las dos capas son opcionales. Puedes activarlas o cambiarlas después en '
          'Ajustes → Seguridad.',
    ),
    const SizedBox(height: QbolaSpacing.xl),
    SwitchListTile(
      value: _usePin,
      onChanged: _busy ? null : (bool value) => setState(() => _usePin = value),
      contentPadding: EdgeInsets.zero,
      title: const Text('PIN'),
      subtitle: const Text('Pide un PIN al abrir Qbolá'),
    ),
    if (_usePin) ...<Widget>[
      const SizedBox(height: QbolaSpacing.sm),
      TextField(
        controller: _pin,
        enabled: !_busy,
        obscureText: true,
        onChanged: (_) => setState(() {}),
        decoration: const InputDecoration(
          labelText: 'PIN',
          hintText: 'Mínimo ${Pin.minLength} caracteres',
        ),
      ),
      const SizedBox(height: QbolaSpacing.sm),
      Text(
        'El PIN añade una capa de cifrado sobre tu identidad en este '
        'dispositivo. No se envía a ningún servidor.',
        style: theme.textTheme.bodySmall,
      ),
    ],
    const SizedBox(height: QbolaSpacing.lg),
    SwitchListTile(
      value: _useBiometric && _usePin && widget.controller.biometricAvailable,
      onChanged: (!_usePin || !widget.controller.biometricAvailable || _busy)
          ? null
          : (bool value) => setState(() => _useBiometric = value),
      contentPadding: EdgeInsets.zero,
      title: const Text('Desbloqueo con biometría'),
      subtitle: Text(_biometricSubtitle()),
    ),
  ];

  String _biometricSubtitle() {
    if (!widget.controller.biometricAvailable) {
      return 'Este dispositivo no tiene biometría disponible';
    }
    if (!_usePin) {
      return 'Activa primero un PIN';
    }
    return 'Entra con tu huella o rostro, sin teclear el PIN';
  }

  List<Widget> _backupStep(ThemeData theme) => <Widget>[
    _lead(
      theme,
      '¿Ya usabas Qbolá en otro dispositivo?',
      'El respaldo cifrado te permitirá recuperar tu identidad y tus contactos.',
    ),
    const SizedBox(height: QbolaSpacing.xl),
    const NoticeBanner(
      message:
          'Restaurar un respaldo todavía no está disponible. Por ahora empieza '
          'de cero; podrás importar tu respaldo cuando habilitemos la función.',
      isError: false,
    ),
  ];

  List<Widget> _notificationsStep(ThemeData theme) => <Widget>[
    _lead(
      theme,
      'Elige qué quieres que te avisemos',
      'Estas preferencias se guardan ya; los avisos del sistema llegarán con la '
          'mensajería.',
    ),
    const SizedBox(height: QbolaSpacing.xl),
    SwitchListTile(
      value: _notifyMessages,
      onChanged: _busy
          ? null
          : (bool value) => setState(() => _notifyMessages = value),
      contentPadding: EdgeInsets.zero,
      title: const Text('Mensajes nuevos'),
      subtitle: const Text('Avisos de mensajes entrantes'),
    ),
    SwitchListTile(
      value: _notifySecurity,
      onChanged: _busy
          ? null
          : (bool value) => setState(() => _notifySecurity = value),
      contentPadding: EdgeInsets.zero,
      title: const Text('Alertas de seguridad'),
      subtitle: const Text(
        'Por ejemplo, si la identidad de un contacto cambia',
      ),
    ),
  ];

  List<Widget> _qrStep(ThemeData theme) {
    final OnboardingController controller = widget.controller;
    final String? qrText = controller.qrText;
    final String alias = controller.identity?.alias.value ?? '';
    if (qrText == null) {
      return <Widget>[const Center(child: CircularProgressIndicator())];
    }
    return <Widget>[
      _lead(
        theme,
        'Tu identidad está creada',
        'Comparte este QR para que tus contactos te agreguen. Es tu identidad '
            'pública: no contiene tus claves secretas.',
      ),
      const SizedBox(height: QbolaSpacing.xxl),
      Center(
        child: QrPanel(
          data: qrText,
          caption: 'Muestra este QR para que te agreguen.',
        ),
      ),
      const SizedBox(height: QbolaSpacing.xl),
      Center(child: Text(alias, style: theme.textTheme.titleLarge)),
      const SizedBox(height: QbolaSpacing.sm),
      const Center(
        child: IdentityStatusBadge(state: IdentityVerificationState.verified),
      ),
      const SizedBox(height: QbolaSpacing.xl),
      FilledButton.tonalIcon(
        onPressed: _busy ? null : () => _shareQr(qrText),
        icon: const Icon(Icons.share_outlined),
        label: const Text('Compartir mi QR'),
      ),
      const SizedBox(height: QbolaSpacing.sm),
      TextButton.icon(
        onPressed: _busy ? null : () => _copyQr(qrText),
        icon: const Icon(Icons.copy),
        label: const Text('Copiar código'),
      ),
    ];
  }

  List<Widget> _contactStep(ThemeData theme) => <Widget>[
    _lead(
      theme,
      'Agrega a tu primer contacto',
      'Necesitas su QR o su código (empieza por "qbola:card:"). Podrás '
          'agregar más cuando quieras desde Contactos.',
    ),
    const SizedBox(height: QbolaSpacing.xl),
    _bullet(theme, Icons.qr_code_scanner, 'Escanea su QR con la cámara.'),
    _bullet(theme, Icons.image_outlined, 'O importa su QR desde una imagen.'),
    _bullet(
      theme,
      Icons.verified_user_outlined,
      'Compara la huella digital en persona antes de confirmar.',
    ),
  ];

  List<Widget> _doneStep(ThemeData theme) {
    final String alias = widget.controller.identity?.alias.value ?? '';
    return <Widget>[
      const SizedBox(height: QbolaSpacing.xl),
      Icon(
        Icons.check_circle_outline,
        size: QbolaSizes.iconXl,
        color: theme.colorScheme.primary,
      ),
      const SizedBox(height: QbolaSpacing.lg),
      Center(
        child: Text(
          '¡Todo listo, $alias!',
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge,
        ),
      ),
      const SizedBox(height: QbolaSpacing.md),
      Text(
        'Tu identidad vive solo en este dispositivo. Puedes empezar a '
        'conversar, y ver o compartir tu QR cuando quieras.',
        textAlign: TextAlign.center,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    ];
  }

  // --- Piezas --------------------------------------------------------------

  Widget _lead(ThemeData theme, String title, String body) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: <Widget>[
      Text(title, style: theme.textTheme.titleLarge),
      const SizedBox(height: QbolaSpacing.sm),
      Text(
        body,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    ],
  );

  Widget _bullet(ThemeData theme, IconData icon, String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: QbolaSpacing.sm),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Icon(icon, size: QbolaSizes.iconMd, color: theme.colorScheme.primary),
        const SizedBox(width: QbolaSpacing.md),
        Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
      ],
    ),
  );
}

/// Indicador "Paso X de N" con barra de progreso.
class _StepProgress extends StatelessWidget {
  const _StepProgress({required this.index, required this.total});

  final int index;
  final int total;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        QbolaSpacing.xxl,
        QbolaSpacing.sm,
        QbolaSpacing.xxl,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'Paso ${index + 1} de $total',
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: QbolaSpacing.xs),
          ClipRRect(
            borderRadius: BorderRadius.circular(QbolaRadius.pill),
            child: LinearProgressIndicator(
              value: (index + 1) / total,
              minHeight: 4,
              backgroundColor: theme.colorScheme.surfaceContainerHighest,
            ),
          ),
        ],
      ),
    );
  }
}
