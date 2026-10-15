import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:qbola/app/app_services.dart';
import 'package:qbola/app/biometric_unlock.dart';
import 'package:qbola/app/call_log_controller.dart';
import 'package:qbola/app/profile_photo_controller.dart';
import 'package:qbola/app/username_controller.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/core/logging/startup_trace.dart';
import 'package:qbola/domain/contact/contact_card_codec.dart';
import 'package:qbola/domain/contact/contact_registrar.dart';
import 'package:qbola/domain/contact/contact_request_policy.dart';
import 'package:qbola/domain/identity/identity_fingerprint.dart';
import 'package:qbola/domain/identity/identity_material.dart';
import 'package:qbola/domain/identity/public_identity_id.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/identity.dart';
import 'package:qbola/domain/models/pin.dart';
import 'package:qbola/domain/models/username.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/domain/username/username_policy.dart';
import 'package:qbola/infra/storage/call_log_store.dart';
import 'package:qbola/infra/storage/contact_request_store.dart';
import 'package:qbola/infra/storage/profile_photo_store.dart';

/// Etapa del onboarding.
enum OnboardingStage {
  /// Comprobando si ya existe una identidad (arranque).
  checking,

  /// No hay identidad: pantalla de bienvenida.
  welcome,

  /// Formulario de creación (alias + PIN opcional).
  creating,

  /// Hay identidad en disco y exige PIN: requiere desbloqueo.
  locked,

  /// Identidad descifrada y disponible.
  ready,

  /// Error explícito (p. ej. falta la DMK tras reinicio, DTO-13).
  blocked,
}

/// Vista previa de un contacto decodificado, antes de confirmarlo.
final class ContactPreview {
  const ContactPreview({
    required this.contact,
    required this.isNew,
    required this.identityChanged,
  });

  /// Contacto candidato (todavía sin marcar como verificado).
  final Contact contact;

  /// `true` si no existía un contacto con ese `id`.
  final bool isNew;

  /// `true` si ya existía el mismo `id` con **otras** claves: no se acepta en
  /// silencio (ver `docs/p1-5-qr-contacto.md` §4).
  final bool identityChanged;
}

/// Controlador de estado del onboarding: une la UI con los servicios.
///
/// Es la única pieza de UI con lógica: mantiene el estado y delega toda la
/// criptografía y persistencia en [AppServices]. El PIN es **opcional**: si no
/// hay PIN, el vault se abre directamente (protegido solo por el keystore).
final class OnboardingController extends ChangeNotifier {
  // Los campos se asignan desde parámetros con nombre público para poder
  // inyectar la biometría en pruebas; el lint de formales no aplica.
  // ignore: prefer_initializing_formals
  OnboardingController(AppServices services, {BiometricUnlock? biometrics})
    : _services = services,
      _biometrics =
          biometrics ?? BiometricUnlock(keyStore: services.biometricKeyStore) {
    // El `@username` se construye aquí (y no en la UI) para que exista una
    // única instancia durante toda la sesión. La identidad se aporta por
    // callbacks: el controlador no custodia material secreto.
    username = UsernameController(
      service: _services.usernameService,
      cache: _services.usernameCache,
      card: () => _card!,
      signingSecretKey: () => _material!.signingSecretKey,
      crypto: _services.crypto,
    );
    // Foto de perfil (FASE B): se lee del disco al arrancar; el envío lo
    // orquesta la UI con el envío de archivos (§23).
    profilePhoto = ProfilePhotoController(
      store: ProfilePhotoStore(_services.directory),
    );
    unawaited(profilePhoto.load());
    // Registro de llamadas (bitácora local): lo alimenta el CallController al
    // terminar cada llamada; lo leen la pestaña Llamadas y el chat.
    callLog = CallLogController(store: CallLogStore(_services.directory));
    unawaited(callLog.load());
    // Anti-spam de solicitudes de contacto (FASE 7).
    _contactRequests = ContactRequestStore(_services.directory);
  }

  final AppServices _services;

  /// Registro local de solicitudes de contacto enviadas (anti-spam, FASE 7).
  late final ContactRequestStore _contactRequests;

  /// Descubrimiento por `@username` (mi nombre + resolución de los ajenos).
  /// Ver `docs/username-discovery.md` §20.
  late final UsernameController username;

  /// Foto de perfil propia y de los contactos (FASE B, §23).
  late final ProfilePhotoController profilePhoto;

  /// Registro local de llamadas terminadas. Ver `docs/call-log.md`.
  late final CallLogController callLog;

  final BiometricUnlock _biometrics;

  OnboardingStage _stage = OnboardingStage.checking;
  String? _errorMessage;
  String? _contactsWarning;
  IdentityMaterial? _material;
  IdentityCard? _card;
  List<Contact> _contacts = const <Contact>[];

  /// PIN activo en memoria (necesario para re-cifrar contactos). `null` = sin PIN.
  Pin? _pin;

  /// Estado del desbloqueo rápido con biometría.
  bool _biometricAvailable = false;
  bool _biometricEnabled = false;

  /// Momento en que se abrió la sesión actual (identidad descifrada).
  DateTime? _sessionStartedAt;

  OnboardingStage get stage => _stage;

  String? get errorMessage => _errorMessage;

  String? get contactsWarning => _contactsWarning;

  Identity? get identity => _material?.identity;

  /// El **nombre** del usuario: es a la vez el alias de su tarjeta firmada y su
  /// `@usuario` (FASE A del `@username`, `docs/username-discovery.md` §22).
  ///
  /// `null` si la identidad todavía está bloqueada.
  String? get name => _material?.identity.alias.value;

  /// Clave de firma Ed25519 desbloqueada, como proveedor (P2.2/T4: sellado
  /// saliente y alta de dispositivo en el relay). `null` si la identidad está
  /// bloqueada. La clave privada nunca sale del proceso.
  Uint8List Function()? get signingSecretKeyProvider {
    final IdentityMaterial? material = _material;
    return material == null ? null : () => material.signingSecretKey;
  }

  /// Clave de intercambio X25519 desbloqueada, como proveedor (para **abrir**
  /// sobres entrantes). `null` si la identidad está bloqueada.
  Uint8List Function()? get exchangeSecretKeyProvider {
    final IdentityMaterial? material = _material;
    return material == null ? null : () => material.exchangeSecretKey;
  }

  IdentityCard? get card => _card;

  List<Contact> get contacts => List<Contact>.unmodifiable(_contacts);

  /// Indica si la identidad está protegida con PIN.
  bool get pinEnabled => _pin != null;

  /// Indica si el dispositivo ofrece biometría (huella/rostro) utilizable.
  bool get biometricAvailable => _biometricAvailable;

  /// Indica si el desbloqueo rápido con biometría está activo.
  bool get biometricEnabled => _biometricEnabled;

  /// Desde cuándo está desbloqueada la sesión actual, o `null` si no hay
  /// ninguna abierta.
  DateTime? get sessionStartedAt => _sessionStartedAt;

  /// Texto del QR/código que representa la identidad local, o `null` si aún no
  /// hay identidad lista.
  String? get qrText => _card == null ? null : _services.qrCodec.encode(_card!);

  /// Arranque: crea identidad, la abre directamente (sin PIN) o pide el PIN.
  Future<void> initialize() async {
    StartupTrace.mark('identidad: inicio');
    _errorMessage = null;
    try {
      if (!await _services.identityVault.exists()) {
        _stage = OnboardingStage.welcome;
      } else if (await _services.identityVault.requiresPin()) {
        _stage = OnboardingStage.locked;
      } else {
        final IdentityMaterial? material = await StartupTrace.measure(
          'identityVault.load',
          _services.identityVault.load,
        );
        if (material == null) {
          _stage = OnboardingStage.welcome;
        } else {
          _material = material;
          _pin = null;
          _card = _buildCard(material);
          _contacts = await StartupTrace.measure(
            'cargar contactos',
            () => _loadContacts(null),
          );
          _sessionStartedAt = DateTime.now();
          _stage = OnboardingStage.ready;
        }
      }
    } catch (error) {
      _errorMessage = _describe(error);
      _stage = OnboardingStage.blocked;
    }
    await _loadBiometricsSilently();
    StartupTrace.mark('identidad: listo ($_stage)');
    notifyListeners();
  }

  /// Pasa de la bienvenida al formulario de creación.
  void beginCreate() {
    _errorMessage = null;
    _stage = OnboardingStage.creating;
    notifyListeners();
  }

  /// Vuelve del formulario a la bienvenida.
  void cancelCreate() {
    _errorMessage = null;
    _stage = OnboardingStage.welcome;
    notifyListeners();
  }

  /// Permite recrear la identidad desde un estado bloqueado (DTO-13).
  void requestNewIdentity() {
    _errorMessage = null;
    _stage = OnboardingStage.creating;
    notifyListeners();
  }

  /// Genera una identidad nueva y la guarda cifrada (con [pin] si se indica).
  ///
  /// Con [finish] en `false`, la identidad queda creada pero el onboarding **no**
  /// termina: el asistente puede seguir mostrando pasos (p. ej. el QR, que ya
  /// necesita la identidad) y cerrar más tarde con [finishCreation].
  Future<bool> createIdentity({
    required String alias,
    String? pin,
    bool finish = true,
  }) async {
    _errorMessage = null;
    final Alias aliasValue;
    try {
      aliasValue = Alias(alias);
    } on ArgumentError {
      _errorMessage = 'El alias no puede estar vacío.';
      notifyListeners();
      return false;
    }
    final Pin? parsedPin;
    try {
      parsedPin = _parseOptionalPin(pin);
    } on ArgumentError {
      _errorMessage = 'El PIN debe tener al menos ${Pin.minLength} caracteres.';
      notifyListeners();
      return false;
    }
    try {
      final IdentityMaterial material = _services.identityFactory.generate(
        alias: aliasValue,
      );
      await _services.identityVault.save(material, pin: parsedPin);
      // Identidad nueva: el PIN guardado para el desbloqueo rápido pertenecía a
      // la anterior, así que se olvida.
      await _biometrics.disable();
      _biometricEnabled = false;
      _pin = parsedPin;
      _material = material;
      _card = _buildCard(material);
      _contacts = const <Contact>[];
      _contactsWarning = null;
      _sessionStartedAt = DateTime.now();
      _stage = finish ? OnboardingStage.ready : OnboardingStage.creating;
      notifyListeners();
      return true;
    } catch (error) {
      _errorMessage = _describe(error);
      notifyListeners();
      return false;
    }
  }

  /// Cierra el asistente de creación (identidad ya creada con `finish: false`)
  /// y entra a la app.
  void finishCreation() {
    _errorMessage = null;
    _stage = OnboardingStage.ready;
    notifyListeners();
  }

  /// Descifra la identidad existente, con [pin] si el contenedor lo exige.
  Future<bool> unlock({String? pin}) async {
    _errorMessage = null;
    final Pin? parsedPin;
    try {
      parsedPin = _parseOptionalPin(pin);
    } on ArgumentError {
      _errorMessage = 'El PIN debe tener al menos ${Pin.minLength} caracteres.';
      notifyListeners();
      return false;
    }

    final IdentityMaterial? material;
    try {
      material = await _services.identityVault.load(pin: parsedPin);
    } on PinRequired {
      _errorMessage = 'Esta identidad requiere un PIN.';
      notifyListeners();
      return false;
    } on VaultUnlockFailed {
      _errorMessage = 'PIN incorrecto.';
      notifyListeners();
      return false;
    } on StorageFailure catch (error) {
      // DTO-13: hay vault pero no DMK (reinicio sin KeyStore hardware).
      _stage = OnboardingStage.blocked;
      _errorMessage =
          'No se pudo abrir la identidad guardada (${error.message}). '
          'En este PoC la clave del dispositivo no persiste entre reinicios; '
          'puedes crear una identidad nueva.';
      notifyListeners();
      return false;
    } catch (error) {
      _stage = OnboardingStage.blocked;
      _errorMessage = 'No se pudo abrir la identidad: ${_describe(error)}';
      notifyListeners();
      return false;
    }

    if (material == null) {
      _stage = OnboardingStage.welcome;
      notifyListeners();
      return false;
    }

    _pin = parsedPin;
    _material = material;
    _card = _buildCard(material);
    _contacts = await _loadContacts(parsedPin);
    _sessionStartedAt = DateTime.now();
    _stage = OnboardingStage.ready;
    notifyListeners();
    return true;
  }

  /// Vuelve al estado **bloqueado** (bloqueo automático por inactividad).
  ///
  /// Descarta de memoria la identidad descifrada. Sin PIN activo no hace nada:
  /// no habría forma de volver a abrir el vault.
  void lock() {
    if (!pinEnabled) {
      return;
    }
    _material = null;
    _card = null;
    _contacts = const <Contact>[];
    _contactsWarning = null;
    _pin = null;
    _errorMessage = null;
    _sessionStartedAt = null;
    _stage = OnboardingStage.locked;
    notifyListeners();
  }

  // --- Desbloqueo rápido con biometría -------------------------------------

  /// Relee disponibilidad y estado del desbloqueo rápido y notifica.
  Future<void> refreshBiometrics() async {
    await _loadBiometricsSilently();
    notifyListeners();
  }

  /// Activa o desactiva el desbloqueo rápido.
  ///
  /// Activarlo exige un PIN activo y autentica con biometría; desactivarlo
  /// olvida el PIN guardado.
  Future<bool> setBiometric(bool value) async {
    _errorMessage = null;
    if (!value) {
      await _biometrics.disable();
      _biometricEnabled = false;
      notifyListeners();
      return true;
    }
    final Pin? pin = _pin;
    if (pin == null) {
      _errorMessage = 'Activa primero un PIN para usar la biometría.';
      notifyListeners();
      return false;
    }
    if (!_biometricAvailable) {
      _errorMessage = 'Este dispositivo no tiene biometría disponible.';
      notifyListeners();
      return false;
    }
    final bool ok = await _biometrics.enable(pin);
    _biometricEnabled = ok;
    if (!ok) {
      _errorMessage = 'No se pudo activar el desbloqueo con biometría.';
    }
    notifyListeners();
    return ok;
  }

  /// Desbloquea la identidad con biometría, sin teclear el PIN.
  ///
  /// Devuelve `false` si el usuario cancela o la autenticación falla; cancelar
  /// no se trata como error (no se fija [errorMessage]).
  Future<bool> unlockWithBiometrics() async {
    _errorMessage = null;
    final Pin? pin = await _biometrics.unlock();
    if (pin == null) {
      notifyListeners();
      return false;
    }
    return unlock(pin: pin.value);
  }

  /// Relee el estado biométrico sin notificar (uso interno).
  Future<void> _loadBiometricsSilently() async {
    _biometricAvailable = await _biometrics.isAvailable();
    _biometricEnabled = await _biometrics.isEnabled();
  }

  /// Indica si el almacén de claves del dispositivo está respaldado por
  /// hardware (TEE / Secure Enclave): es la base de la protección en reposo.
  Future<bool> isKeyStoreHardwareBacked() async {
    try {
      return await _services.keyStore.isHardwareBackedAvailable();
    } on Object {
      return false;
    }
  }

  /// Decodifica y valida un código QR/tarjeta.
  ///
  /// Devuelve `null` si el código no es válido; en ese caso [errorMessage] queda
  /// fijado. No marca el contacto como verificado: eso ocurre en [acceptContact].
  ///
  /// Si un contacto ya conocido aparece con **claves distintas**, se marca el
  /// contacto guardado como [ContactStatus.changed] (el cambio no se acepta en
  /// silencio) y la vista previa devuelve la identidad **nueva** como candidata,
  /// para que el usuario la re-verifique en persona antes de confirmarla.
  Future<ContactPreview?> previewContact(String code) async {
    _errorMessage = null;
    try {
      final IdentityCard decoded = _services.qrCodec.decode(
        text: code,
        crypto: _services.crypto,
      );
      final ContactId id = ContactId(decoded.id.value);
      Contact? existing;
      for (final Contact contact in _contacts) {
        if (contact.id == id) {
          existing = contact;
          break;
        }
      }
      final ContactRegistration registration = _services.contactRegistrar
          .register(
            card: decoded,
            existing: existing,
            source: ContactSource.code,
            addedAt: _services.clock.now(),
          );
      final Contact candidate = registration.identityChanged
          ? _services.contactRegistrar.buildFromCard(
              card: decoded,
              source: ContactSource.code,
              addedAt: _services.clock.now(),
            )
          : registration.contact;
      if (registration.identityChanged && existing != null) {
        await _flagIdentityChanged(existing);
      }
      return ContactPreview(
        contact: candidate,
        isNew: existing == null,
        identityChanged: registration.identityChanged,
      );
    } on DomainError catch (error) {
      _errorMessage = 'Código no válido: ${error.message}';
      return null;
    } catch (error) {
      _errorMessage = _describe(error);
      return null;
    }
  }

  /// Marca el contacto guardado como [ContactStatus.changed] y lo persiste.
  ///
  /// Conserva las claves **anteriores**: la identidad nueva solo se adopta
  /// cuando el usuario la re-verifica en persona (entonces [acceptContact]
  /// reemplaza el contacto).
  Future<void> _flagIdentityChanged(Contact existing) async {
    final int index = _contacts.indexWhere(
      (Contact candidate) => candidate.id == existing.id,
    );
    if (index < 0 || _contacts[index].status == ContactStatus.changed) {
      return;
    }
    final List<Contact> updated = List<Contact>.from(_contacts);
    updated[index] = existing.copyWith(
      status: ContactStatus.changed,
      clearVerifiedAt: true,
    );
    try {
      await _services.contactsVault.save(updated, pin: _pin);
      _contacts = updated;
    } catch (error) {
      _contactsWarning =
          'No se pudo marcar la identidad modificada: ${_describe(error)}';
    }
    notifyListeners();
  }

  /// Confirma un contacto verificado fuera de banda y lo persiste cifrado.
  Future<bool> acceptContact(Contact contact) async {
    _errorMessage = null;
    if (_material == null) {
      _errorMessage = 'El vault no está desbloqueado.';
      notifyListeners();
      return false;
    }
    try {
      final Contact verified = _services.contactRegistrar.markVerified(
        contact,
        _services.clock.now(),
      );
      final List<Contact> updated = List<Contact>.from(_contacts);
      final int index = updated.indexWhere((Contact c) => c.id == verified.id);
      if (index >= 0) {
        updated[index] = verified;
      } else {
        updated.add(verified);
      }
      await _services.contactsVault.save(updated, pin: _pin);
      _contacts = updated;
      notifyListeners();
      return true;
    } catch (error) {
      _errorMessage = _describe(error);
      notifyListeners();
      return false;
    }
  }

  /// Añade un contacto **compartido dentro de un chat** (`qbola:contact:`).
  ///
  /// A diferencia de [acceptContact], aquí nadie ha verificado la huella en
  /// persona: se guarda como [ContactStatus.pending] y se le pide al usuario
  /// compararla. Devuelve `true` si se ha añadido; `false` si ya existía o si
  /// falló.
  Future<bool> addSharedContact(SharedContact shared) async {
    _errorMessage = null;
    if (_material == null) {
      _errorMessage = 'El vault no está desbloqueado.';
      notifyListeners();
      return false;
    }
    final ContactId id = ContactId(
      buildPublicIdentityId(
        signingKey: shared.signingKey,
        crypto: _services.crypto,
      ).value,
    );
    final int index = _contacts.indexWhere((Contact c) => c.id == id);
    if (index >= 0) {
      final Contact existing = _contacts[index];
      final bool sameKeys =
          existing.signingKey == shared.signingKey &&
          existing.exchangeKey == shared.exchangeKey;
      if (!sameKeys) {
        // Identidad distinta con el mismo id: no se adopta en silencio.
        await _flagIdentityChanged(existing);
      }
      return false;
    }
    final Contact contact = Contact(
      id: id,
      alias: shared.alias,
      signingKey: shared.signingKey,
      exchangeKey: shared.exchangeKey,
      fingerprint: computeIdentityFingerprint(
        signingKey: shared.signingKey,
        crypto: _services.crypto,
      ),
      status: ContactStatus.pending,
      source: ContactSource.direct,
      addedAt: _services.clock.now().toUtc(),
    );
    try {
      final List<Contact> updated = List<Contact>.from(_contacts)
        ..add(contact);
      await _services.contactsVault.save(updated, pin: _pin);
      _contacts = updated;
      notifyListeners();
      return true;
    } catch (error) {
      _errorMessage = _describe(error);
      notifyListeners();
      return false;
    }
  }

  /// Registra un contacto entrante en estado [ContactStatus.pending]
  /// ("solicitud de mensaje").
  ///
  /// Se invoca al recibir un mensaje de un remitente desconocido: el sobre ya
  /// viene verificado (hint + firma Ed25519) por la capa de mensajería, así que
  /// aquí solo se persiste para poder mostrarlo como solicitud y responder tras
  /// aceptarla. No degrada un contacto ya existente.
  Future<void> addPendingContact(Contact contact) async {
    if (_material == null) {
      return;
    }
    if (_contacts.any((Contact c) => c.id == contact.id)) {
      return;
    }
    try {
      final List<Contact> updated = List<Contact>.from(_contacts)..add(contact);
      await _services.contactsVault.save(updated, pin: _pin);
      _contacts = updated;
      notifyListeners();
    } catch (error) {
      _contactsWarning =
          'No se pudo registrar la solicitud de mensaje: ${_describe(error)}';
      notifyListeners();
    }
  }

  /// Registra una **solicitud de contacto** hacia la tarjeta [card] resuelta por
  /// `@usuario` (FASE 5, `docs/username-discovery.md` §24).
  ///
  /// La firma de la tarjeta ya se verificó al resolver el nombre, pero **no** se
  /// comparó la huella en persona: el contacto queda en
  /// [ContactStatus.requested] —se puede conversar, pero sigue «sin verificar»—.
  ///
  /// Devuelve el resultado ya resuelto para la UI. Si ya existía, no se vuelve a
  /// pedir; además aplica la **política anti-spam** (FASE 7,
  /// `docs/username-discovery.md` §25): cooldown por identidad y límite por
  /// ventana.
  Future<ContactRequestResult> requestContact(IdentityCard card) async {
    if (_material == null) {
      _errorMessage = 'El vault no está desbloqueado.';
      notifyListeners();
      return const ContactRequestResult(ContactRequestStatus.failed);
    }
    final ContactId id = ContactId(card.id.value);
    for (final Contact existing in _contacts) {
      if (existing.id == id) {
        return ContactRequestResult(
          ContactRequestStatus.alreadyContact,
          contact: existing,
        );
      }
    }
    final DateTime now = _services.clock.now();
    final Map<String, DateTime> sent = await _contactRequests.readAll();
    final DateTime? lastToTarget = sent[id.value];
    final ContactRequestDecision decision = decideContactRequest(
      lastRequestToTarget: lastToTarget,
      recentRequests: sent.values,
      now: now,
    );
    if (decision == ContactRequestDecision.cooldown && lastToTarget != null) {
      return ContactRequestResult(
        ContactRequestStatus.cooldown,
        retryIn: contactRequestCooldownRemaining(
          lastRequestToTarget: lastToTarget,
          now: now,
        ),
      );
    }
    if (decision == ContactRequestDecision.rateLimited) {
      return const ContactRequestResult(ContactRequestStatus.rateLimited);
    }
    try {
      final Contact requested = _services.contactRegistrar.buildFromCard(
        card: card,
        source: ContactSource.username,
        addedAt: now,
        status: ContactStatus.requested,
      );
      final List<Contact> updated = List<Contact>.from(_contacts)
        ..add(requested);
      await _services.contactsVault.save(updated, pin: _pin);
      _contacts = updated;
      await _contactRequests.record(id.value, now);
      notifyListeners();
      return ContactRequestResult(
        ContactRequestStatus.sent,
        contact: requested,
      );
    } catch (error) {
      _errorMessage = _describe(error);
      notifyListeners();
      return const ContactRequestResult(ContactRequestStatus.failed);
    }
  }

  /// Marca [contact] como bloqueado y lo persiste (solicitud rechazada).
  ///
  /// Un remitente bloqueado se descarta en la recepción y no vuelve a mostrarse
  /// como solicitud. Requiere el vault desbloqueado.
  Future<bool> blockContact(Contact contact) async {
    _errorMessage = null;
    if (_material == null) {
      _errorMessage = 'El vault no está desbloqueado.';
      notifyListeners();
      return false;
    }
    try {
      final Contact blocked = contact.copyWith(status: ContactStatus.blocked);
      final List<Contact> updated = List<Contact>.from(_contacts);
      final int index = updated.indexWhere((Contact c) => c.id == blocked.id);
      if (index >= 0) {
        updated[index] = blocked;
      } else {
        updated.add(blocked);
      }
      await _services.contactsVault.save(updated, pin: _pin);
      _contacts = updated;
      notifyListeners();
      return true;
    } catch (error) {
      _errorMessage = _describe(error);
      notifyListeners();
      return false;
    }
  }

  /// Elimina [contact] del vault cifrado.
  ///
  /// Requiere que la identidad esté desbloqueada. Devuelve `true` si la lista se
  /// persistió sin el contacto.
  Future<bool> removeContact(Contact contact) async {
    _errorMessage = null;
    if (_material == null) {
      _errorMessage = 'El vault no está desbloqueado.';
      notifyListeners();
      return false;
    }
    try {
      final List<Contact> updated = _contacts
          .where((Contact candidate) => candidate.id != contact.id)
          .toList();
      await _services.contactsVault.save(updated, pin: _pin);
      _contacts = updated;
      notifyListeners();
      return true;
    } catch (error) {
      _errorMessage = _describe(error);
      notifyListeners();
      return false;
    }
  }

  /// Cambia el **nombre** del usuario, que es a la vez el alias de la tarjeta y
  /// su `@usuario` (FASE A, `docs/username-discovery.md` §22).
  ///
  /// Es **atómico**: primero publica el nombre en el relay con una tarjeta
  /// re-firmada que aún no se guarda; solo si el servidor lo acepta se guarda
  /// la identidad renombrada. Así nunca queda un alias sin `@usuario` (ni al
  /// revés). Las claves, el ID y la huella digital **no** cambian.
  ///
  /// Requiere el vault desbloqueado. Devuelve el estado del servidor para que
  /// la UI explique el resultado (`UsernameController.messageForStatus`).
  Future<UsernameActionStatus> changeName(
    String raw, {
    required bool discoverable,
  }) async {
    _errorMessage = null;
    final String normalized = normalizeUsername(raw);
    if (!isValidUsername(normalized)) {
      _errorMessage =
          'El nombre debe tener entre $kUsernameMinLength y '
          '$kUsernameMaxLength caracteres (letras, números y «_»).';
      notifyListeners();
      return UsernameActionStatus.usernameInvalid;
    }
    final IdentityMaterial? material = _material;
    if (material == null) {
      _errorMessage = 'El vault no está desbloqueado.';
      notifyListeners();
      return UsernameActionStatus.noSession;
    }
    // Identidad con el nombre nuevo, todavía **sin guardar**: si el servidor
    // rechaza el nombre, no se toca nada.
    try {
      final IdentityMaterial renamed = _services.identityFactory.fromRootSeed(
        rootSeed: material.rootSeed,
        alias: Alias(normalized),
        version: material.identity.version,
        createdAt: material.identity.createdAt,
      );
      final IdentityCard newCard = _buildCard(renamed);
      final UsernameActionStatus status = await _services.usernameService
          .publish(
            username: normalized,
            card: newCard,
            discoverable: discoverable,
            signingSecretKey: renamed.signingSecretKey,
          );
      if (status != UsernameActionStatus.ok) {
        return status;
      }
      await _services.identityVault.save(renamed, pin: _pin);
      _material = renamed;
      _card = newCard;
      await username.adopt(normalized, discoverable: discoverable);
      notifyListeners();
      return status;
    } catch (error) {
      _errorMessage = _describe(error);
      notifyListeners();
      return UsernameActionStatus.unavailable;
    }
  }

  /// Publica el nombre actual si todavía no está publicado (FASE A §22).
  ///
  /// La publicación es **automática**: no hay un botón «Publicar». Este método
  /// se llama al arrancar y al abrir «Mi nombre», de modo que un alta que falló
  /// (sin red, nombre ocupado) se reintenta sola. No cambia la visibilidad ya
  /// elegida: si el nombre ya está publicado, no hace nada.
  ///
  /// Devuelve el estado del servidor, o `null` si no hay identidad o el nombre
  /// no sirve como `@usuario`.
  Future<UsernameActionStatus?> ensureUsernamePublished({
    bool discoverable = true,
  }) async {
    final IdentityMaterial? material = _material;
    if (material == null) {
      return null;
    }
    final String name = material.identity.alias.value;
    final String normalized = normalizeUsername(name);
    if (!isValidUsername(normalized)) {
      return null;
    }
    if (username.hasUsername && username.username == normalized) {
      return UsernameActionStatus.ok;
    }
    return username.publish(name, discoverable: discoverable);
  }

  /// Activa o desactiva la **visibilidad** del `@usuario` sin cambiar el nombre.
  ///
  /// Con `false` el servidor responde «no existe»: dejas de ser encontrable.
  Future<UsernameActionStatus> setDiscoverable(bool value) {
    final IdentityMaterial? material = _material;
    if (material == null) {
      return Future<UsernameActionStatus>.value(UsernameActionStatus.noSession);
    }
    return username.publish(material.identity.alias.value, discoverable: value);
  }

  /// Activa ([pin] no nulo) o desactiva (`null`) la protección por PIN.
  ///
  /// Re-cifra la identidad y, si existe, el vault de contactos.
  Future<bool> setPin(Pin? pin) async {
    _errorMessage = null;
    final IdentityMaterial? material = _material;
    if (material == null) {
      _errorMessage = 'El vault no está desbloqueado.';
      notifyListeners();
      return false;
    }
    try {
      await _services.identityVault.save(material, pin: pin);
      if (await _services.contactsVault.exists()) {
        await _services.contactsVault.save(_contacts, pin: pin);
      }
      _pin = pin;
      // El desbloqueo rápido depende del PIN: si se quita, se desactiva; si se
      // cambia y estaba activo, se actualiza la copia custodiada.
      if (pin == null) {
        await _biometrics.disable();
        _biometricEnabled = false;
      } else if (_biometricEnabled) {
        _biometricEnabled = await _biometrics.store(pin);
      }
      notifyListeners();
      return true;
    } catch (error) {
      _errorMessage = _describe(error);
      notifyListeners();
      return false;
    }
  }

  // ---------------------------------------------------------------------------

  /// PIN de [raw], o `null` si no se pidió PIN (vacío o ausente).
  ///
  /// Lanza [ArgumentError] si el PIN no cumple las reglas.
  Pin? _parseOptionalPin(String? raw) {
    if (raw == null || raw.isEmpty) {
      return null;
    }
    return Pin(raw);
  }

  IdentityCard _buildCard(IdentityMaterial material) =>
      _services.cardCodec.buildCard(
        signingKey: material.identity.signingKey,
        exchangeKey: material.identity.exchangeKey,
        alias: material.identity.alias,
        signingSecretKey: material.signingSecretKey,
        crypto: _services.crypto,
      );

  Future<List<Contact>> _loadContacts(Pin? pin) async {
    try {
      final List<Contact>? loaded = await _services.contactsVault.load(
        pin: pin,
      );
      _contactsWarning = null;
      return loaded ?? const <Contact>[];
    } catch (error) {
      _contactsWarning =
          'No se pudieron leer los contactos guardados: ${_describe(error)}';
      return const <Contact>[];
    }
  }

  String _describe(Object error) =>
      error is DomainError ? error.message : error.toString();

  @override
  void dispose() {
    username.dispose();
    profilePhoto.dispose();
    callLog.dispose();
    super.dispose();
  }
}
