// El parámetro de inyección usa un nombre público y el campo se mantiene
// privado; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals

import 'package:flutter/foundation.dart';
import 'package:qbola/core/codec/byte_utils.dart';
import 'package:qbola/domain/models/profile_photo.dart';
import 'package:qbola/infra/storage/profile_photo_store.dart';

/// **Foto de perfil** (FASE B): la mía, la política de visibilidad y las fotos
/// que me enviaron mis contactos.
///
/// No envía nada: la entrega E2E la orquesta la UI con el envío de archivos (la
/// foto viaja marcada con [kProfilePhotoFileName]). Aquí solo se guarda el
/// estado y se decide **a quién** corresponde enviarla.
///
/// Ver `docs/username-discovery.md` §23.
final class ProfilePhotoController extends ChangeNotifier {
  ProfilePhotoController({required ProfilePhotoStore store}) : _store = store;

  final ProfilePhotoStore _store;

  Uint8List? _photo;

  /// `true` una vez leído el disco (evita releer en cada build).
  bool _loaded = false;

  /// Política por defecto: la foto se comparte con **mis contactos** (FASE B).
  /// El usuario puede restringirla o desactivarla desde el avatar del perfil.
  PhotoVisibility _visibility = PhotoVisibility.contacts;
  Set<String> _selected = <String>{};

  /// Huella de la foto que se envió por última vez y a quién.
  String? _sentHash;
  Set<String> _sent = <String>{};

  /// Fotos de contacto ya cargadas en memoria (clave: id del contacto).
  final Map<String, Uint8List> _contacts = <String, Uint8List>{};

  // --- Estado ---------------------------------------------------------------

  /// Mi foto de perfil, o `null` si no tengo.
  Uint8List? get photo => _photo;

  /// `true` si tengo foto de perfil.
  bool get hasPhoto => _photo != null;

  /// Quién puede recibir mi foto.
  PhotoVisibility get visibility => _visibility;

  /// Contactos elegidos (solo relevante con [PhotoVisibility.selected]).
  Set<String> get selectedContacts => Set<String>.unmodifiable(_selected);

  /// Foto recibida de [contactId], si ya está en memoria.
  Uint8List? contactPhoto(String contactId) => _contacts[contactId];

  /// `true` si la foto actual ya se envió a [contactId].
  bool wasSentTo(String contactId) =>
      _sentHash != null && _sentHash == _hashOf(_photo) && _sent.contains(contactId);

  /// Contactos a los que corresponde enviar mi foto con la política actual.
  ///
  /// [contacts] es la lista de contactos actual (id + estado); se filtran los
  /// bloqueados. `null` si no hay foto o la política es "Nadie".
  List<String> recipientsAmong(Iterable<String> contactIds) {
    if (_photo == null || !_visibility.shares) {
      return const <String>[];
    }
    final Iterable<String> pool = _visibility == PhotoVisibility.selected
        ? _selected
        : contactIds;
    return pool.where(contactIds.toSet().contains).toList();
  }

  // --- Carga ----------------------------------------------------------------

  /// Lee del disco la foto propia y el estado (una sola vez).
  Future<void> load() async {
    if (_loaded) {
      return;
    }
    _loaded = true;
    _photo = await _store.readMine();
    final Map<String, Object?> state = await _store.readState();
    _visibility = _visibilityFromWire(state['visibility']);
    _selected = _stringSet(state['selected']);
    _sentHash = state['sentHash'] is String ? state['sentHash']! as String : null;
    _sent = _stringSet(state['sent']);
    notifyListeners();
  }

  /// Carga (y cachea) la foto de un contacto concreto.
  Future<void> loadContactPhoto(String contactId) async {
    if (_contacts.containsKey(contactId)) {
      return;
    }
    final Uint8List? bytes = await _store.readContact(contactId);
    if (bytes == null) {
      return;
    }
    _contacts[contactId] = bytes;
    notifyListeners();
  }

  // --- Cambios --------------------------------------------------------------

  /// Guarda mi foto de perfil. Al cambiar, **invalida los envíos** previos: hay
  /// que volver a repartirla.
  Future<void> setPhoto(Uint8List bytes) async {
    await _store.writeMine(bytes);
    _photo = bytes;
    // Foto nueva: lo enviado ya no representa lo que hay.
    _sentHash = null;
    _sent = <String>{};
    await _persistState();
    notifyListeners();
  }

  /// Quita mi foto de perfil (deja de compartirse).
  Future<void> removePhoto() async {
    await _store.removeMine();
    _photo = null;
    _sentHash = null;
    _sent = <String>{};
    await _persistState();
    notifyListeners();
  }

  /// Cambia quién puede ver mi foto.
  Future<void> setVisibility(PhotoVisibility value) async {
    if (value == _visibility) {
      return;
    }
    _visibility = value;
    await _persistState();
    notifyListeners();
  }

  /// Fija los contactos elegidos (política "solo los que yo elija").
  Future<void> setSelectedContacts(Set<String> ids) async {
    _selected = Set<String>.from(ids);
    await _persistState();
    notifyListeners();
  }

  /// Guarda la foto recibida de [contactId] (la usa el flujo entrante).
  Future<void> absorbContactPhoto(String contactId, Uint8List bytes) async {
    await _store.writeContact(contactId, bytes);
    _contacts[contactId] = bytes;
    notifyListeners();
  }

  /// Marca que la foto actual se envió a [contactIds].
  Future<void> markSent(Iterable<String> contactIds) async {
    final String? hash = _hashOf(_photo);
    if (hash == null) {
      return;
    }
    if (_sentHash != hash) {
      _sentHash = hash;
      _sent = <String>{};
    }
    _sent.addAll(contactIds);
    await _persistState();
    notifyListeners();
  }

  // --- Interno --------------------------------------------------------------

  Future<void> _persistState() => _store.writeState(<String, Object?>{
    'visibility': _visibility.name,
    'selected': _selected.toList(),
    'sentHash': _sentHash,
    'sent': _sent.toList(),
  });

  static String? _hashOf(Uint8List? bytes) =>
      bytes == null ? null : stableBytesFingerprint(bytes);

  static PhotoVisibility _visibilityFromWire(Object? value) {
    if (value is! String) {
      return PhotoVisibility.contacts;
    }
    for (final PhotoVisibility option in PhotoVisibility.values) {
      if (option.name == value) {
        return option;
      }
    }
    return PhotoVisibility.contacts;
  }

  static Set<String> _stringSet(Object? value) {
    if (value is List) {
      return value.whereType<String>().toSet();
    }
    return <String>{};
  }
}
