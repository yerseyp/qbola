import 'dart:io';

import 'package:device_info_plus/device_info_plus.dart';

/// Datos del dispositivo donde corre Qbolá.
final class DeviceDescription {
  const DeviceDescription({
    required this.name,
    required this.platform,
    required this.osVersion,
    required this.isEmulator,
  });

  /// Nombre legible del dispositivo (p. ej. "Xiaomi 23100RN82L").
  final String name;

  /// Plataforma ("Android", "iOS", "Windows"…).
  final String platform;

  /// Versión del sistema.
  final String osVersion;

  /// Si corre en un emulador o simulador.
  final bool isEmulator;
}

/// Describe el dispositivo actual con lo que expone la plataforma.
///
/// Si el canal nativo falla, cae a los datos de `dart:io` para no romper la
/// pantalla que lo muestra. Es la fuente de **Seguridad → Dispositivos y
/// sesiones**.
Future<DeviceDescription> describeDevice() async {
  final DeviceInfoPlugin plugin = DeviceInfoPlugin();
  try {
    if (Platform.isAndroid) {
      final AndroidDeviceInfo info = await plugin.androidInfo;
      return DeviceDescription(
        name: '${info.manufacturer} ${info.model}'.trim(),
        platform: 'Android',
        osVersion: info.version.release,
        isEmulator: !info.isPhysicalDevice,
      );
    }
    if (Platform.isIOS) {
      final IosDeviceInfo info = await plugin.iosInfo;
      return DeviceDescription(
        name: info.name,
        platform: 'iOS',
        osVersion: info.systemVersion,
        isEmulator: !info.isPhysicalDevice,
      );
    }
    if (Platform.isWindows) {
      final WindowsDeviceInfo info = await plugin.windowsInfo;
      return DeviceDescription(
        name: info.computerName,
        platform: 'Windows',
        osVersion:
            '${info.majorVersion}.${info.minorVersion}.${info.buildNumber}',
        isEmulator: false,
      );
    }
    if (Platform.isMacOS) {
      final MacOsDeviceInfo info = await plugin.macOsInfo;
      return DeviceDescription(
        name: info.computerName,
        platform: 'macOS',
        osVersion: info.osRelease,
        isEmulator: false,
      );
    }
    if (Platform.isLinux) {
      final LinuxDeviceInfo info = await plugin.linuxInfo;
      return DeviceDescription(
        name: info.prettyName,
        platform: 'Linux',
        osVersion: info.version ?? '',
        isEmulator: false,
      );
    }
  } on Object {
    // Se usa el respaldo de `dart:io`.
  }
  return DeviceDescription(
    name: Platform.localHostname,
    platform: Platform.operatingSystem,
    osVersion: Platform.operatingSystemVersion,
    isEmulator: false,
  );
}
