import 'package:flutter/material.dart';
import 'package:qbola/app/onboarding_controller.dart';
import 'package:qbola/ui/brand/qbola_logo.dart';
import 'package:qbola/ui/onboarding/notice_banner.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// Desbloqueo de una identidad existente mediante PIN.
class UnlockScreen extends StatefulWidget {
  const UnlockScreen({super.key, required this.controller});

  final OnboardingController controller;

  @override
  State<UnlockScreen> createState() => _UnlockScreenState();
}

class _UnlockScreenState extends State<UnlockScreen> {
  final TextEditingController _pin = TextEditingController();
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    // Con el desbloqueo rápido activo se ofrece la biometría al abrir, sin que
    // el usuario tenga que tocar nada. El PIN queda como alternativa.
    if (widget.controller.biometricEnabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _unlockBiometrics());
    }
  }

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    await widget.controller.unlock(pin: _pin.text);
    if (mounted) {
      setState(() => _busy = false);
    }
  }

  Future<void> _unlockBiometrics() async {
    if (_busy) {
      return;
    }
    setState(() => _busy = true);
    await widget.controller.unlockWithBiometrics();
    if (mounted) {
      setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    final String? error = widget.controller.errorMessage;

    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(QbolaSpacing.xxl),
          child: Column(
            children: <Widget>[
              const Spacer(),
              const QbolaLogo(size: 140),
              const SizedBox(height: QbolaSpacing.xxl),
              Text('Desbloquear identidad', style: textTheme.headlineSmall),
              const SizedBox(height: QbolaSpacing.lg),
              TextField(
                controller: _pin,
                enabled: !_busy,
                obscureText: true,
                autofocus: true,
                onSubmitted: (_) => _submit(),
                decoration: const InputDecoration(labelText: 'PIN'),
              ),
              if (error != null) ...<Widget>[
                const SizedBox(height: QbolaSpacing.md),
                NoticeBanner(message: error),
              ],
              const SizedBox(height: QbolaSpacing.xxl),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _busy ? null : _submit,
                  child: _busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Desbloquear'),
                ),
              ),
              if (widget.controller.biometricEnabled) ...<Widget>[
                const SizedBox(height: QbolaSpacing.md),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _unlockBiometrics,
                    icon: const Icon(Icons.fingerprint),
                    label: const Text('Desbloquear con biometría'),
                  ),
                ),
              ],
              const Spacer(),
            ],
          ),
        ),
      ),
    );
  }
}
