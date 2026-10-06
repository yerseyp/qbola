import 'package:flutter/material.dart';
import 'package:qbola/app/device_info.dart';
import 'package:qbola/app/onboarding_controller.dart';
import 'package:qbola/app/settings_controller.dart';
import 'package:qbola/app/storage_usage.dart';
import 'package:qbola/ui/components/qbola_section.dart';
import 'package:qbola/ui/theme/qbola_tokens.dart';

/// **Seguridad → Protección de identidad**: estado real de las capas que
/// protegen la identidad local (almacén de claves, PIN, biometría, bloqueo).
class IdentityProtectionScreen extends StatefulWidget {
  const IdentityProtectionScreen({super.key, required this.controller});

  final OnboardingController controller;

  @override
  State<IdentityProtectionScreen> createState() =>
      _IdentityProtectionScreenState();
}

class _IdentityProtectionScreenState extends State<IdentityProtectionScreen> {
  late final Future<bool> _hardwareBacked = widget.controller
      .isKeyStoreHardwareBacked();

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Protección de identidad')),
      body: ListenableBuilder(
        listenable: widget.controller,
        builder: (BuildContext context, Widget? _) {
          final SettingsController settings = SettingsScope.of(context);
          final OnboardingController controller = widget.controller;

          return ListView(
            padding: const EdgeInsets.symmetric(vertical: QbolaSpacing.lg),
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  QbolaSpacing.lg,
                  0,
                  QbolaSpacing.lg,
                  QbolaSpacing.lg,
                ),
                child: Text(
                  'Tu identidad vive en este dispositivo. Estas son las capas '
                  'que la protegen; puedes cambiarlas desde Seguridad.',
                  style: textTheme.bodyMedium?.copyWith(
                    height: 1.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
              QbolaSectionCard(
                title: 'Protección',
                children: <Widget>[
                  FutureBuilder<bool>(
                    future: _hardwareBacked,
                    builder:
                        (BuildContext context, AsyncSnapshot<bool> snapshot) {
                          final bool? backed = snapshot.data;
                          return QbolaSettingsTile(
                            icon: Icons.memory,
                            title: 'Almacén de claves',
                            subtitle: backed == null
                                ? 'Comprobando…'
                                : backed
                                ? 'Respaldado por hardware (TEE)'
                                : 'Sin respaldo de hardware en este '
                                      'dispositivo',
                          );
                        },
                  ),
                  QbolaSettingsTile(
                    icon: Icons.pin_outlined,
                    title: 'PIN',
                    subtitle: controller.pinEnabled
                        ? 'Activado: pide el PIN al abrir Qbolá'
                        : 'Desactivado: abre sin PIN',
                  ),
                  QbolaSettingsTile(
                    icon: Icons.fingerprint,
                    title: 'Biometría',
                    subtitle: !controller.biometricAvailable
                        ? 'No disponible en este dispositivo'
                        : controller.biometricEnabled
                        ? 'Activada: desbloqueo rápido con huella o rostro'
                        : 'Desactivada',
                  ),
                  QbolaSettingsTile(
                    icon: Icons.timer_outlined,
                    title: 'Bloqueo automático',
                    subtitle: controller.pinEnabled
                        ? settings.autoLockDelay.label
                        : 'Requiere un PIN activo',
                  ),
                ],
              ),
              const SizedBox(height: QbolaSpacing.lg),
            ],
          );
        },
      ),
    );
  }
}

/// **Seguridad → Almacenamiento seguro**: qué se guarda en el dispositivo, con
/// su tamaño y si está cifrado en reposo.
class SecureStorageScreen extends StatelessWidget {
  const SecureStorageScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    final ColorScheme scheme = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Almacenamiento seguro')),
      body: FutureBuilder<List<StorageItem>>(
        future: describeAppStorage(),
        builder:
            (BuildContext context, AsyncSnapshot<List<StorageItem>> snapshot) {
              final List<StorageItem>? items = snapshot.data;

              return ListView(
                padding: const EdgeInsets.symmetric(vertical: QbolaSpacing.lg),
                children: <Widget>[
                  Padding(
                    padding: const EdgeInsets.fromLTRB(
                      QbolaSpacing.lg,
                      0,
                      QbolaSpacing.lg,
                      QbolaSpacing.lg,
                    ),
                    child: Text(
                      'La identidad, los contactos y los mensajes se guardan '
                      'cifrados con una clave que custodia el dispositivo. Los '
                      'ajustes van en claro porque no contienen datos '
                      'sensibles.',
                      style: textTheme.bodyMedium?.copyWith(
                        height: 1.5,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  QbolaSectionCard(
                    title: 'En disco',
                    children: items == null
                        ? const <Widget>[
                            QbolaSettingsTile(
                              icon: Icons.storage_outlined,
                              title: 'Calculando…',
                            ),
                          ]
                        : <Widget>[
                            for (final StorageItem item in items)
                              QbolaSettingsTile(
                                icon: item.encrypted
                                    ? Icons.lock_outline
                                    : Icons.article_outlined,
                                title: item.label,
                                subtitle: item.exists
                                    ? '${item.fileName} · '
                                          '${formatByteSize(item.bytes)}'
                                    : '${item.fileName} · aún no creado',
                                trailing: item.encrypted
                                    ? Icon(
                                        Icons.check_circle_outline,
                                        size: QbolaSizes.iconMd,
                                        color: scheme.primary,
                                      )
                                    : null,
                              ),
                          ],
                  ),
                  const SizedBox(height: QbolaSpacing.lg),
                ],
              );
            },
      ),
    );
  }
}

/// **Seguridad → Dispositivos y sesiones**.
///
/// Qbolá 1.0 guarda la identidad en **un solo dispositivo**: todavía no existe
/// la vinculación multi-dispositivo (llega con la mensajería). Esta pantalla
/// muestra el dispositivo actual y la sesión abierta, y permite cerrarla.
class DevicesScreen extends StatefulWidget {
  const DevicesScreen({super.key, required this.controller});

  final OnboardingController controller;

  @override
  State<DevicesScreen> createState() => _DevicesScreenState();
}

class _DevicesScreenState extends State<DevicesScreen> {
  late final Future<DeviceDescription> _device = describeDevice();
  late final Future<bool> _hardwareBacked = widget.controller
      .isKeyStoreHardwareBacked();

  Future<void> _lockNow() async {
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('Cerrar sesión'),
        content: const Text(
          'La identidad saldrá de memoria y volverás a la pantalla de '
          'desbloqueo. Tus datos no se borran.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Cerrar sesión'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) {
      return;
    }
    widget.controller.lock();
    // Al cerrar la sesión, cualquier ruta abierta quedaría encima de la
    // pantalla de desbloqueo: se vuelve a la raíz.
    Navigator.of(context).popUntil((Route<dynamic> route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final TextTheme textTheme = Theme.of(context).textTheme;
    final ColorScheme scheme = Theme.of(context).colorScheme;
    final OnboardingController controller = widget.controller;
    final DateTime? startedAt = controller.sessionStartedAt;

    return Scaffold(
      appBar: AppBar(title: const Text('Dispositivos y sesiones')),
      body: ListView(
        padding: const EdgeInsets.symmetric(vertical: QbolaSpacing.lg),
        children: <Widget>[
          Padding(
            padding: const EdgeInsets.fromLTRB(
              QbolaSpacing.lg,
              0,
              QbolaSpacing.lg,
              QbolaSpacing.lg,
            ),
            child: Text(
              'Tu identidad vive solo en este dispositivo. Vincular más '
              'dispositivos llegará con la mensajería.',
              style: textTheme.bodyMedium?.copyWith(
                height: 1.5,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          QbolaSectionCard(
            title: 'Este dispositivo',
            children: <Widget>[
              FutureBuilder<DeviceDescription>(
                future: _device,
                builder:
                    (
                      BuildContext context,
                      AsyncSnapshot<DeviceDescription> snapshot,
                    ) {
                      final DeviceDescription? device = snapshot.data;
                      return QbolaSettingsTile(
                        icon: Icons.smartphone,
                        title: device?.name ?? 'Dispositivo',
                        subtitle: device == null
                            ? 'Leyendo…'
                            : '${device.platform} ${device.osVersion}'
                                  '${device.isEmulator ? ' · emulador' : ''}',
                      );
                    },
              ),
              FutureBuilder<bool>(
                future: _hardwareBacked,
                builder: (BuildContext context, AsyncSnapshot<bool> snapshot) {
                  final bool? backed = snapshot.data;
                  return QbolaSettingsTile(
                    icon: Icons.memory,
                    title: 'Almacén de claves',
                    subtitle: backed == null
                        ? 'Comprobando…'
                        : backed
                        ? 'Respaldado por hardware (TEE)'
                        : 'Sin respaldo de hardware en este dispositivo',
                  );
                },
              ),
              QbolaSettingsTile(
                icon: Icons.badge_outlined,
                title: 'Identidad activa',
                subtitle: controller.identity?.alias.value ?? 'Sin identidad',
              ),
            ],
          ),
          const SizedBox(height: QbolaSpacing.lg),
          QbolaSectionCard(
            title: 'Sesión',
            children: <Widget>[
              QbolaSettingsTile(
                icon: Icons.lock_clock,
                title: 'Sesión abierta',
                subtitle: startedAt == null
                    ? 'Ninguna'
                    : 'Desbloqueada ${_elapsedSince(startedAt)}',
              ),
              QbolaSettingsTile(
                icon: Icons.logout,
                title: 'Cerrar sesión',
                subtitle: controller.pinEnabled
                    ? 'Pide el PIN o la biometría para volver a entrar'
                    : 'Necesitas un PIN activo para volver a entrar',
                onTap: controller.pinEnabled ? _lockNow : null,
              ),
            ],
          ),
          const SizedBox(height: QbolaSpacing.lg),
          QbolaSectionCard(
            title: 'Otros dispositivos',
            footer: 'La vinculación de dispositivos llegará con la mensajería.',
            children: const <Widget>[
              QbolaSettingsTile(
                icon: Icons.devices_other_outlined,
                title: 'Ninguno vinculado',
                subtitle: 'Tu identidad no está en ningún otro dispositivo',
              ),
            ],
          ),
          const SizedBox(height: QbolaSpacing.lg),
        ],
      ),
    );
  }
}

/// Tiempo transcurrido en formato corto y legible.
String _elapsedSince(DateTime start) {
  final Duration elapsed = DateTime.now().difference(start);
  if (elapsed.inMinutes < 1) {
    return 'hace unos segundos';
  }
  if (elapsed.inMinutes < 60) {
    return 'hace ${elapsed.inMinutes} min';
  }
  if (elapsed.inHours < 24) {
    return 'hace ${elapsed.inHours} h';
  }
  return 'hace ${elapsed.inDays} d';
}
