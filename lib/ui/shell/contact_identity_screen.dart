import 'package:flutter/material.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/ui/components/identity_status_badge.dart';
import 'package:qbola/ui/components/qbola_avatar.dart';
import 'package:qbola/ui/components/qbola_section.dart';
import 'package:qbola/ui/components/qbola_value.dart';
import 'package:qbola/ui/onboarding/notice_banner.dart';
import 'package:qbola/ui/shell/contact_verification.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';
import 'package:share_plus/share_plus.dart';

/// Identidad de un contacto: estado, claves públicas, seguridad y acciones.
///
/// La criptografía queda por debajo de la experiencia: el usuario solo ve si
/// el contacto está verificado y su huella digital comparable en persona.
class ContactIdentityScreen extends StatelessWidget {
  const ContactIdentityScreen({
    super.key,
    required this.contact,
    this.onDelete,
    this.onReverify,
  });

  final Contact contact;

  /// Elimina el contacto y devuelve `true` si se eliminó. La pantalla se cierra
  /// solo en ese caso. Si es `null`, no se muestra la acción.
  final Future<bool> Function()? onDelete;

  /// Abre el flujo para **volver a verificar** la identidad. Solo se muestra
  /// cuando el estado es "identidad modificada"; si es `null`, no aparece.
  final VoidCallback? onReverify;

  Future<void> _confirmDelete(BuildContext context) async {
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('Eliminar contacto'),
        content: Text(
          '¿Seguro que quieres eliminar a ${contact.alias.value}? '
          'Esta acción no se puede deshacer.',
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
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );

    final Future<bool> Function()? remove = onDelete;
    if (confirmed != true || !context.mounted || remove == null) {
      return;
    }
    final bool removed = await remove();
    if (removed && context.mounted) {
      Navigator.of(context).pop();
    }
  }

  /// Comparte un resumen de identidad del contacto por la hoja del sistema.
  ///
  /// **No** es una tarjeta `qbola:card:` verificable: su `selfSignature` solo
  /// puede generarla la clave secreta del contacto, que no poseemos.
  Future<void> _share(BuildContext context) async {
    final RenderObject? renderObject = context.findRenderObject();
    final Rect? origin = renderObject is RenderBox
        ? renderObject.localToGlobal(Offset.zero) & renderObject.size
        : null;
    await SharePlus.instance.share(
      ShareParams(
        subject: 'Contacto de Qbolá',
        text: _shareText(),
        sharePositionOrigin: origin,
      ),
    );
  }

  String _shareText() =>
      'Contacto de Qbolá\n'
      'Alias: ${contact.alias.value}\n'
      'ID de Qbolá: ${contact.id.value}\n'
      'Huella digital: ${contact.fingerprint.value}\n'
      '\nVerifica la huella digital en persona antes de confiar.';

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final IdentityVerificationState state = identityStateOf(contact);
    final bool verified = state == IdentityVerificationState.verified;
    final bool changed = state == IdentityVerificationState.changed;

    return Scaffold(
      appBar: AppBar(title: const Text('Contacto')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: QbolaSpacing.lg),
          children: <Widget>[
            Center(
              child: QbolaAvatar(
                label: contact.alias.value,
                size: QbolaSizes.avatarXl,
              ),
            ),
            const SizedBox(height: QbolaSpacing.lg),
            Center(
              child: Text(
                contact.alias.value,
                style: theme.textTheme.titleLarge,
              ),
            ),
            const SizedBox(height: QbolaSpacing.sm),
            Center(child: IdentityStatusBadge(state: state)),
            if (changed) ...<Widget>[
              const SizedBox(height: QbolaSpacing.lg),
              const Padding(
                padding: EdgeInsets.symmetric(horizontal: QbolaSpacing.lg),
                child: NoticeBanner(
                  message:
                      'La identidad de este contacto cambió. Por seguridad, '
                      'Qbolá requiere que vuelvas a verificarlo antes de '
                      'continuar.',
                ),
              ),
            ],
            const SizedBox(height: QbolaSpacing.xxl),
            QbolaSectionCard(
              title: 'Identidad',
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.all(QbolaSpacing.lg),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      QbolaLabeledValue(
                        label: 'ID de Qbolá',
                        value: contact.id.value,
                      ),
                      const SizedBox(height: QbolaSpacing.lg),
                      QbolaLabeledValue(
                        label: 'Huella digital',
                        value: contact.fingerprint.value,
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: QbolaSpacing.lg),
            QbolaSectionCard(
              title: 'Seguridad',
              children: <Widget>[
                QbolaSettingsTile(
                  icon: changed
                      ? Icons.gpp_maybe
                      : (verified ? Icons.verified_user : Icons.schedule),
                  title: changed
                      ? 'Identidad modificada'
                      : (verified
                            ? 'Identidad verificada'
                            : 'Verificación pendiente'),
                  subtitle: changed
                      ? 'Requiere volver a verificarlo antes de continuar'
                      : (verified
                            ? 'Verificada en persona'
                            : 'Compara la huella digital en persona antes de '
                                  'confiar'),
                ),
                if (changed && onReverify != null)
                  QbolaSettingsTile(
                    icon: Icons.qr_code_scanner,
                    title: 'Volver a verificar',
                    subtitle:
                        'Escanea su QR nuevo y compara la huella en persona',
                    onTap: onReverify,
                  ),
              ],
            ),
            const SizedBox(height: QbolaSpacing.lg),
            QbolaSectionCard(
              children: <Widget>[
                QbolaSettingsTile(
                  icon: Icons.share_outlined,
                  title: 'Compartir contacto',
                  subtitle: 'Envía su identidad pública por texto',
                  onTap: () => _share(context),
                ),
                if (onDelete != null)
                  QbolaSettingsTile(
                    icon: Icons.delete_outline,
                    title: 'Eliminar contacto',
                    subtitle: 'Quita este contacto de este dispositivo',
                    destructive: true,
                    onTap: () => _confirmDelete(context),
                  ),
              ],
            ),
            const SizedBox(height: QbolaSpacing.lg),
          ],
        ),
      ),
    );
  }
}
