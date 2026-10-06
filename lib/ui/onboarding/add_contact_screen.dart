import 'package:flutter/material.dart';
import 'package:qbola/app/conversations_controller.dart';
import 'package:qbola/app/onboarding_controller.dart';
import 'package:qbola/ui/chat/chat_screen.dart';
import 'package:qbola/ui/components/qbola_value.dart';
import 'package:qbola/ui/navigation/qbola_page_transitions.dart';
import 'package:qbola/ui/onboarding/notice_banner.dart';
import 'package:qbola/ui/onboarding/scan_qr_screen.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Alta de contacto: pegar o **escanear** el código `qbola:card:`, verificarlo
/// y confirmarlo.
///
/// Con [conversations], al confirmar se cierra el alta y se abre directamente la
/// conversación con el contacto recién guardado.
class AddContactScreen extends StatefulWidget {
  const AddContactScreen({
    super.key,
    required this.controller,
    this.conversations,
    this.initialCode,
  });

  final OnboardingController controller;

  /// Conversaciones de la app; si se indica, al confirmar se abre el chat.
  final ConversationsController? conversations;

  /// Código ya disponible (escaneado o importado) que se verifica al montar.
  final String? initialCode;

  @override
  State<AddContactScreen> createState() => _AddContactScreenState();
}

class _AddContactScreenState extends State<AddContactScreen> {
  final TextEditingController _code = TextEditingController();
  ContactPreview? _preview;
  bool _busy = false;

  /// Confirmación explícita de haber comparado la huella **nueva** en persona.
  bool _reverified = false;

  /// Si se llegó con un código ya leído (escaneado o importado).
  bool get _fromCode =>
      widget.initialCode != null && widget.initialCode!.isNotEmpty;

  @override
  void initState() {
    super.initState();
    final String? initial = widget.initialCode;
    if (initial != null && initial.isNotEmpty) {
      _code.text = initial;
      WidgetsBinding.instance.addPostFrameCallback((_) => _verify());
    }
  }

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    final ContactPreview? preview = await widget.controller.previewContact(
      _code.text,
    );
    if (!mounted) {
      return;
    }
    setState(() {
      _preview = preview;
      _reverified = false;
    });
  }

  /// Abre la cámara; si devuelve un texto, lo usa como código y lo verifica.
  Future<void> _scan() async {
    final QrScanResult? result = await Navigator.of(context).push<QrScanResult>(
      QbolaPageRoute<QrScanResult>(builder: (_) => const ScanQrScreen()),
    );
    if (!mounted || result == null) {
      return;
    }
    switch (result) {
      case QrScanned(:final String text):
        _code.text = text;
        await _verify();
      case QrEnterManually():
        // El campo de código ya está en pantalla: no hay nada que hacer.
        break;
    }
  }

  Future<void> _confirm() async {
    final ContactPreview? preview = _preview;
    if (preview == null || _busy) {
      return;
    }
    // Con la identidad cambiada no basta con verificar: hay que confirmar en
    // persona que la huella nueva es la correcta (nunca se acepta en silencio).
    if (preview.identityChanged && !_reverified) {
      return;
    }
    setState(() => _busy = true);
    final bool accepted = await widget.controller.acceptContact(
      preview.contact,
    );
    if (!mounted) {
      return;
    }
    setState(() => _busy = false);
    if (!accepted) {
      return;
    }
    final ConversationsController? conversations = widget.conversations;
    if (conversations == null) {
      // Alta simple (p. ej. re-verificación o asistente de bienvenida): se
      // cierra devolviendo `true` para que el flujo de alta se cierre entero.
      Navigator.of(context).pop(true);
      return;
    }
    // Cierra toda el alta y abre la conversación con el contacto recién
    // guardado (deja solo la ruta raíz debajo).
    Navigator.of(context).pushAndRemoveUntil(
      QbolaPageRoute<void>(
        builder: (_) => ChatScreen(
          contact: preview.contact,
          conversations: conversations,
          onboarding: widget.controller,
        ),
      ),
      (Route<dynamic> route) => route.isFirst,
    );
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    final ContactPreview? preview = _preview;
    final String? error = widget.controller.errorMessage;
    // Con un código ya leído, la pantalla se limita a confirmar: se oculta el
    // campo y los botones (solo reaparecen si la verificación falló, para
    // poder reintentar).
    final bool showForm = !_fromCode || preview == null;

    return Scaffold(
      appBar: AppBar(
        title: Text(_fromCode ? 'Verificar contacto' : 'Introducir código'),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(QbolaSpacing.xxl),
          children: <Widget>[
            if (showForm) ...<Widget>[
              Text(
                'Pega el código de la otra persona (empieza por "qbola:card:") '
                'o escanéalo con la cámara.',
                style: textTheme.bodyMedium,
              ),
              const SizedBox(height: QbolaSpacing.md),
              TextField(
                controller: _code,
                enabled: !_busy,
                minLines: 3,
                maxLines: 6,
                decoration: const InputDecoration(
                  labelText: 'Código',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: QbolaSpacing.md),
              FilledButton.icon(
                onPressed: _busy ? null : _scan,
                icon: const Icon(Icons.qr_code_scanner),
                label: const Text('Escanear con cámara'),
              ),
              const SizedBox(height: QbolaSpacing.sm),
              FilledButton.tonal(
                onPressed: _busy ? null : _verify,
                child: const Text('Verificar código'),
              ),
            ],
            if (error != null) ...<Widget>[
              const SizedBox(height: QbolaSpacing.lg),
              NoticeBanner(message: error),
            ],
            if (preview != null) ...<Widget>[
              if (showForm) const SizedBox(height: QbolaSpacing.xxl),
              Text('Revisa antes de confirmar', style: textTheme.titleMedium),
              const SizedBox(height: QbolaSpacing.lg),
              QbolaLabeledValue(
                label: 'Alias',
                value: preview.contact.alias.value,
                mono: false,
              ),
              const SizedBox(height: QbolaSpacing.lg),
              QbolaLabeledValue(
                label: preview.identityChanged
                    ? 'Huella digital (nueva)'
                    : 'Huella digital',
                value: preview.contact.fingerprint.value,
              ),
              const SizedBox(height: QbolaSpacing.lg),
              if (preview.identityChanged) ...<Widget>[
                const NoticeBanner(
                  message:
                      'La identidad de este contacto cambió. Por seguridad, '
                      'Qbolá requiere que vuelvas a verificarlo en persona '
                      'antes de continuar.',
                ),
                CheckboxListTile(
                  value: _reverified,
                  onChanged: _busy
                      ? null
                      : (bool? value) =>
                            setState(() => _reverified = value ?? false),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  title: Text(
                    'Comparé esta huella digital con '
                    '${preview.contact.alias.value} en persona',
                    style: textTheme.bodyMedium,
                  ),
                ),
              ] else
                NoticeBanner(
                  message: preview.isNew
                      ? 'Nuevo contacto. Compara la huella digital en persona '
                            'antes de confirmar.'
                      : 'Este contacto ya existe con las mismas claves; '
                            'se marcará como verificado.',
                  isError: false,
                ),
              const SizedBox(height: QbolaSpacing.lg),
              FilledButton(
                onPressed: (_busy || (preview.identityChanged && !_reverified))
                    ? null
                    : _confirm,
                child: _busy
                    ? const SizedBox(
                        width: 20,
                        height: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Text('Confirmar y guardar'),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
