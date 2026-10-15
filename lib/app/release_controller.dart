import 'package:flutter/foundation.dart';
import 'package:qbola/app/app_build.dart';
import 'package:qbola/domain/contracts/release_service.dart';
import 'package:qbola/domain/models/app_release.dart';

/// Estado de la consulta de novedades publicadas.
enum ReleaseStatus {
  /// Aún no se ha consultado.
  idle,

  /// Consultando.
  loading,

  /// Hay novedades cargadas.
  ready,

  /// No hay nada que mostrar (sin relay, sin red o sin versiones publicadas).
  unavailable,
}

/// Novedades y versión publicada más reciente de Qbolá.
///
/// Alimenta la conversación «Qbolá»: muestra el historial de cambios y avisa
/// cuando hay una versión más nueva que la instalada.
final class ReleaseController extends ChangeNotifier {
  ReleaseController(
    this._service, [
    this._readVersion = readInstalledVersion,
  ]);

  final ReleaseService? _service;
  final Future<AppVersion> Function() _readVersion;

  List<AppRelease> _releases = const <AppRelease>[];
  AppVersion _installed = const AppVersion(name: '', code: 0);
  ReleaseStatus _status = ReleaseStatus.idle;

  /// Versiones publicadas, la más reciente primero.
  List<AppRelease> get releases => _releases;

  /// Versión instalada en este dispositivo.
  AppVersion get installed => _installed;

  /// Estado de la última consulta.
  ReleaseStatus get status => _status;

  /// Versión publicada más reciente, o `null` si no hay ninguna.
  AppRelease? get latest => _releases.isEmpty ? null : _releases.first;

  /// `true` si hay una versión publicada **más nueva** que la instalada.
  bool get hasUpdate {
    final AppRelease? release = latest;
    return release != null && release.versionCode > _installed.code;
  }

  /// Relee las novedades publicadas. Nunca lanza: sin relay o sin red deja la
  /// lista vacía y el estado en [ReleaseStatus.unavailable].
  Future<void> refresh() async {
    final ReleaseService? service = _service;
    if (service == null) {
      _status = ReleaseStatus.unavailable;
      notifyListeners();
      return;
    }
    _status = ReleaseStatus.loading;
    notifyListeners();
    final AppVersion version = await _readVersion();
    final List<AppRelease> releases = await service.recent();
    _installed = version;
    _releases = releases;
    _status = releases.isEmpty ? ReleaseStatus.unavailable : ReleaseStatus.ready;
    notifyListeners();
  }
}
