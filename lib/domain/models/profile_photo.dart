/// **Foto de perfil (FASE B)** — marcador y límites.
///
/// La foto viaja por el **envío de archivos E2E** que ya existe (descriptor
/// cifrado + objeto en el relay ciego). Para que el receptor la reconozca sin
/// tocar el protocolo (la `IdentityCard` y el `MessagePayload` están
/// congelados), se marca con un **nombre de archivo reservado** que viaja dentro
/// del descriptor del adjunto.
///
/// Ver `docs/username-discovery.md` §23.
library;

/// Nombre de archivo reservado que marca una foto de perfil.
///
/// Quien recibe un adjunto con este nombre (tipo imagen) lo guarda como
/// **avatar del contacto** en lugar de tratarlo como una imagen cualquiera.
const String kProfilePhotoFileName = 'qbola-avatar.jpg';

/// Tipo MIME con el que se envía la foto de perfil.
const String kProfilePhotoMime = 'image/jpeg';

/// Tope de tamaño de una foto de perfil (2 MiB): es una imagen de avatar, no un
/// archivo cualquiera; mantenerla pequeña ahorra datos.
const int kProfilePhotoMaxBytes = 2 * 1024 * 1024;

/// Quién puede recibir mi foto de perfil.
///
/// La foto se reparte **E2E** solo a los contactos: no hay servicio de perfil en
/// el servidor (§22.6), así que la política define **a qué contactos** se envía.
enum PhotoVisibility {
  everyone(
    'Todos los que me agreguen',
    'Cualquiera que te agregue como contacto la recibe',
  ),
  contacts('Solo mis contactos', 'Se envía a los contactos que ya tenés'),
  selected('Solo los que yo elija', 'Elegís contacto por contacto'),
  nobody('Nadie', 'Tu foto no se comparte con nadie');

  const PhotoVisibility(this.label, this.description);

  /// Etiqueta visible.
  final String label;

  /// Explicación de la opción.
  final String description;

  /// `true` si la política envía la foto a algún contacto.
  bool get shares => this != nobody;
}

