import 'package:flutter/material.dart';
import 'package:gal/gal.dart';
import 'package:qbola/app/onboarding_controller.dart';
import 'package:qbola/ui/components/identity_status_badge.dart';
import 'package:qbola/ui/components/qr_export.dart';
import 'package:qbola/ui/components/qr_panel.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// "Mi QR": comparte la identidad local con otros usuarios de Qbolá.
///
/// Acciones (§11.7): **Compartir** (imagen por la hoja del sistema), **Guardar**
/// (imagen en la galería) y **Copiar código** (texto `qbola:card:`).
class MyQrScreen extends StatefulWidget {
  const MyQrScreen({super.key, required this.controller});

  final OnboardingController controller;

  @override
  State<MyQrScreen> createState() => _MyQrScreenState();
}

class _MyQrScreenState extends State<MyQrScreen> {
  bool _busy = false;

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final String alias = widget.controller.identity?.alias.value ?? '';
    final String? qrText = widget.controller.qrText;

    return Scaffold(
      appBar: AppBar(title: const Text('Mi QR')),
      body: SafeArea(
        child: qrText == null
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.all(QbolaSpacing.xxl),
                children: <Widget>[
                  Text(
                    'Comparte tu identidad con otros usuarios de Qbolá.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: QbolaSpacing.xxl),
                  Center(
                    child: QrPanel(
                      data: qrText,
                      caption: 'Muestra este QR para que te agreguen.',
                    ),
                  ),
                  const SizedBox(height: QbolaSpacing.xxl),
                  Center(child: Text(alias, style: theme.textTheme.titleLarge)),
                  const SizedBox(height: QbolaSpacing.sm),
                  const Center(
                    child: IdentityStatusBadge(
                      state: IdentityVerificationState.verified,
                    ),
                  ),
                  const SizedBox(height: QbolaSpacing.xxl),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: QbolaSpacing.lg,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: <Widget>[
                        FilledButton.icon(
                          onPressed: _busy ? null : () => _share(qrText),
                          icon: const Icon(Icons.share_outlined),
                          label: const Text('Compartir'),
                        ),
                        const SizedBox(height: QbolaSpacing.md),
                        OutlinedButton.icon(
                          onPressed: _busy ? null : () => _save(qrText),
                          icon: const Icon(Icons.download_outlined),
                          label: const Text('Guardar'),
                        ),
                        const SizedBox(height: QbolaSpacing.sm),
                        TextButton.icon(
                          onPressed: _busy ? null : () => _copy(qrText),
                          icon: const Icon(Icons.copy),
                          label: const Text('Copiar código'),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  /// Comparte el QR como imagen por la hoja nativa del sistema.
  Future<void> _share(String qrText) async {
    await _run(
      'No se pudo compartir el código QR.',
      () => shareQrImage(qrText),
    );
  }

  /// Guarda el QR como imagen en la galería del dispositivo.
  Future<void> _save(String qrText) async {
    await _run('No se pudo guardar el código QR.', () async {
      await saveQrImage(qrText);
      _snack('Código QR guardado en la galería.');
    });
  }

  Future<void> _copy(String qrText) async {
    await copyQrText(qrText);
    _snack('Código copiado.');
  }

  /// Ejecuta [action] bloqueando los botones mientras dura y traduciendo el
  /// error de galería a un mensaje en español.
  Future<void> _run(
    String failureMessage,
    Future<void> Function() action,
  ) async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    try {
      await action();
    } on GalException catch (error) {
      _snack(galMessage(error.type));
    } catch (_) {
      _snack(failureMessage);
    } finally {
      if (mounted) {
        setState(() => _busy = false);
      }
    }
  }

  void _snack(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }
}
