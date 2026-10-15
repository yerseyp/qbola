/// Versión publicada de Qbolá: novedades y enlace de descarga.
///
/// La publica el equipo desde el panel del relay (tabla pública `app_releases`);
/// la app solo la **lee**. No contiene datos de usuarios ni material cifrado.
final class AppRelease {
  const AppRelease({
    required this.versionCode,
    required this.versionName,
    required this.title,
    required this.notes,
    this.apkUrl = '',
    this.sizeBytes,
    this.publishedAt,
  });

  /// `versionCode` del APK. Se compara con el **instalado** para saber si hay
  /// una actualización disponible.
  final int versionCode;

  /// Versión semántica (`X.Y.Z`).
  final String versionName;

  /// Titular de la entrega.
  final String title;

  /// Notas del cambio (una viñeta por línea, opcionalmente con prefijo `- `).
  final String notes;

  /// URL directa del APK. Vacío = sin descarga dentro de la app.
  final String apkUrl;

  /// Tamaño aproximado del APK, si se conoce.
  final int? sizeBytes;

  /// Momento de publicación.
  final DateTime? publishedAt;

  /// Viñetas de [notes], sin líneas vacías ni el prefijo `- `.
  List<String> get bullets => notes
      .split('\n')
      .map((String line) => line.trim())
      .where((String line) => line.isNotEmpty)
      .map((String line) => line.startsWith('- ') ? line.substring(2) : line)
      .toList(growable: false);

  /// Construye desde una fila de PostgREST, o `null` si falta lo esencial.
  static AppRelease? fromRow(Object? row) {
    if (row is! Map) {
      return null;
    }
    final Object? code = row['version_code'];
    final Object? name = row['version_name'];
    final Object? title = row['title'];
    if (code is! num || name is! String || title is! String) {
      return null;
    }
    return AppRelease(
      versionCode: code.toInt(),
      versionName: name,
      title: title,
      notes: (row['notes'] as String?) ?? '',
      apkUrl: (row['apk_url'] as String?) ?? '',
      sizeBytes: (row['size_bytes'] as num?)?.toInt(),
      publishedAt: DateTime.tryParse((row['published_at'] as String?) ?? ''),
    );
  }
}
