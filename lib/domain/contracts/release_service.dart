import 'package:qbola/domain/models/app_release.dart';

/// Fuente de las **novedades y versiones publicadas** de Qbolá.
///
/// Es un puerto de solo lectura: la app nunca publica versiones. Si la consulta
/// falla (sin red, relay caído), devuelve una lista vacía en lugar de lanzar:
/// las novedades no deben bloquear ni ensuciar la experiencia.
abstract interface class ReleaseService {
  /// Versiones publicadas, **la más reciente primero**.
  Future<List<AppRelease>> recent({int limit});
}
