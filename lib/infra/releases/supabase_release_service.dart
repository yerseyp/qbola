import 'package:qbola/domain/contracts/release_service.dart';
import 'package:qbola/domain/models/app_release.dart';
import 'package:supabase/supabase.dart';

/// Lee las novedades publicadas desde la tabla pública `app_releases` del relay.
///
/// Solo lectura: la tabla no tiene políticas de escritura (ver migración `0045`),
/// así que la sesión anónima del relay basta. Ante cualquier fallo devuelve una
/// lista vacía: las novedades nunca deben romper el arranque.
final class SupabaseReleaseService implements ReleaseService {
  SupabaseReleaseService(this._supabase);

  final SupabaseClient _supabase;

  @override
  Future<List<AppRelease>> recent({int limit = 20}) async {
    try {
      final List<dynamic> rows = await _supabase
          .from('app_releases')
          .select()
          .order('version_code', ascending: false)
          .limit(limit);
      return rows
          .map(AppRelease.fromRow)
          .whereType<AppRelease>()
          .toList(growable: false);
    } on Object {
      return const <AppRelease>[];
    }
  }
}
