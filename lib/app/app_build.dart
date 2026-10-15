import 'package:package_info_plus/package_info_plus.dart';

/// Build de la aplicación (parte `+build` de la versión en `pubspec.yaml`).
///
/// Se usa como "marca de actualización" para la revalidación de la cuarentena
/// (P0.2): un sobre se reintenta como mucho una vez por build. Si no se puede
/// leer (p. ej. en tests sin canal nativo), devuelve `0`.
Future<int> readAppBuild() async {
  try {
    final PackageInfo info = await PackageInfo.fromPlatform();
    return int.tryParse(info.buildNumber) ?? 0;
  } catch (_) {
    return 0;
  }
}

/// Versión instalada de la aplicación: nombre semántico y `versionCode`.
///
/// El `versionCode` (build) es lo que se compara con `app_releases.version_code`
/// para saber si hay una actualización publicada.
final class AppVersion {
  const AppVersion({required this.name, required this.code});

  /// Versión semántica instalada (`X.Y.Z`); vacía si no se pudo leer.
  final String name;

  /// `versionCode` instalado; `0` si no se pudo leer.
  final int code;
}

/// Lee la versión instalada desde el sistema. Si falla (tests sin canal nativo),
/// devuelve una versión vacía en lugar de lanzar.
Future<AppVersion> readInstalledVersion() async {
  try {
    final PackageInfo info = await PackageInfo.fromPlatform();
    return AppVersion(
      name: info.version,
      code: int.tryParse(info.buildNumber) ?? 0,
    );
  } catch (_) {
    return const AppVersion(name: '', code: 0);
  }
}
