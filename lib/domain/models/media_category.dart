/// Subcarpetas de **«Qbola Descargas»** (y agrupación de Multimedia).
///
/// Los archivos que el usuario descarga se guardan en la carpeta pública
/// `Qbola Descargas/<folder>/` del teléfono, una subcarpeta por tipo. Es puro:
/// no toca Flutter ni el sistema de archivos.
///
/// Ver `docs/qbola-descargas.md`.
library;

/// Tipo de contenido de una descarga/multimedia.
enum MediaCategory {
  fotos('Fotos', 'fotos'),
  videos('Vídeos', 'videos'),
  audio('Audio', 'audio'),
  documentos('Documentos', 'documentos'),
  apps('Apps', 'apps');

  const MediaCategory(this.label, this.folder);

  /// Etiqueta visible (p. ej. en la pantalla Multimedia).
  final String label;

  /// Nombre de la subcarpeta dentro de «Qbola Descargas».
  final String folder;
}
