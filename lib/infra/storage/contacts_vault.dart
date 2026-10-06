// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/contracts/contacts_vault.dart';
import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/contracts/key_store.dart';
import 'package:qbola/domain/identity/identity_fingerprint.dart';
import 'package:qbola/domain/models/contact.dart';
import 'package:qbola/domain/models/contact_wire.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/pin.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/storage/vault_container.dart';

/// `subKeyId` de la clave del vault de contactos en `qbl-lcl1` (DTO-5).
const int kContactsVaultKeySubKeyId = 2;

/// Versión del registro de contactos.
const int kContactsRecordVersion = 1;

/// Implementación en fichero del [ContactsVault].
///
/// Mismo esquema de contenedor que el vault de identidad (DMK + PIN opcional),
/// con `subKeyId=2`. `delete()` borra **solo** el fichero de contactos. Ver
/// `docs/p1-5-qr-contacto.md` §§10–11.
final class FileContactsVault implements ContactsVault {
  FileContactsVault({
    required Directory directory,
    required KeyStore keyStore,
    required CryptoProvider crypto,
    String fileName = 'contacts.vault',
  }) : _file = File('${directory.path}${Platform.pathSeparator}$fileName'),
       _keyStore = keyStore,
       _crypto = crypto,
       _container = VaultContainer(crypto);

  final File _file;
  final KeyStore _keyStore;
  final CryptoProvider _crypto;
  final VaultContainer _container;

  @override
  Future<bool> exists() => _file.exists();

  @override
  Future<bool> requiresPin() async {
    if (!await _file.exists()) {
      return false;
    }
    return _container.requiresPin(await _file.readAsBytes());
  }

  @override
  Future<void> save(List<Contact> contacts, {Pin? pin}) async {
    final Uint8List? dmk = await _keyStore.loadMasterKey();
    if (dmk == null) {
      throw const StorageFailure(
        'no hay DMK: la identidad debe existir antes de guardar contactos',
      );
    }
    final Uint8List bytes = _container.seal(
      record: _encodeContacts(contacts),
      dmk: dmk,
      vaultKeySubKeyId: kContactsVaultKeySubKeyId,
      pin: pin,
    );
    await _writeAtomic(bytes);
  }

  @override
  Future<List<Contact>?> load({Pin? pin}) async {
    if (!await _file.exists()) {
      return null;
    }
    final Uint8List? dmk = await _keyStore.loadMasterKey();
    if (dmk == null) {
      throw const StorageFailure('hay contacts.vault pero no hay DMK');
    }
    final Uint8List record = _container.open(
      bytes: await _file.readAsBytes(),
      dmk: dmk,
      vaultKeySubKeyId: kContactsVaultKeySubKeyId,
      pin: pin,
    );
    return _decodeContacts(record);
  }

  @override
  Future<void> delete() async {
    if (await _file.exists()) {
      await _file.delete();
    }
  }

  // ---------------------------------------------------------------------------

  Future<void> _writeAtomic(Uint8List bytes) async {
    final File tmp = File('${_file.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    if (await _file.exists()) {
      await _file.delete();
    }
    await tmp.rename(_file.path);
  }

  Uint8List _encodeContacts(List<Contact> contacts) {
    final BytesBuilder out = BytesBuilder(copy: false)
      ..addByte(kContactsRecordVersion);
    final ByteData count = ByteData(4)
      ..setUint32(0, contacts.length, Endian.big);
    out.add(count.buffer.asUint8List());
    for (final Contact contact in contacts) {
      final List<int> id = utf8.encode(contact.id.value);
      final List<int> alias = utf8.encode(contact.alias.value);
      if (id.isEmpty || id.length > 255) {
        throw const InvalidContact('id de contacto inválido');
      }
      if (alias.isEmpty || alias.length > 64) {
        throw const InvalidContact('alias de contacto inválido');
      }
      final ByteData times = ByteData(16)
        ..setUint64(
          0,
          contact.addedAt.toUtc().millisecondsSinceEpoch,
          Endian.big,
        )
        ..setUint64(
          8,
          contact.verifiedAt?.toUtc().millisecondsSinceEpoch ?? 0,
          Endian.big,
        );
      out
        ..addByte(id.length)
        ..add(id)
        ..addByte(alias.length)
        ..add(alias)
        ..add(contact.signingKey.bytes)
        ..add(contact.exchangeKey.bytes)
        ..addByte(contactStatusToWire(contact.status))
        ..addByte(contactSourceToWire(contact.source))
        ..add(times.buffer.asUint8List());
    }
    return out.takeBytes();
  }

  List<Contact> _decodeContacts(Uint8List record) {
    if (record.isEmpty || record[0] != kContactsRecordVersion) {
      throw const StorageFailure(
        'versión de registro de contactos no soportada',
      );
    }
    if (record.length < 5) {
      throw const IntegrityFailure('registro de contactos truncado');
    }
    final ByteData view = ByteData.sublistView(record);
    final int count = view.getUint32(1, Endian.big);
    int offset = 5;
    final List<Contact> contacts = <Contact>[];
    for (int i = 0; i < count; i++) {
      if (offset >= record.length) {
        throw const IntegrityFailure('entrada de contacto truncada');
      }
      final int idLength = record[offset];
      offset += 1;
      if (idLength == 0 || offset + idLength > record.length) {
        throw const IntegrityFailure('id de contacto truncado');
      }
      final String id = utf8.decode(
        Uint8List.sublistView(record, offset, offset + idLength),
      );
      offset += idLength;

      if (offset >= record.length) {
        throw const IntegrityFailure('entrada de contacto truncada');
      }
      final int aliasLength = record[offset];
      offset += 1;
      if (aliasLength == 0 || offset + aliasLength > record.length) {
        throw const IntegrityFailure('alias de contacto truncado');
      }
      final String alias = utf8.decode(
        Uint8List.sublistView(record, offset, offset + aliasLength),
      );
      offset += aliasLength;

      if (offset + 32 + 32 + 1 + 1 + 8 + 8 > record.length) {
        throw const IntegrityFailure('entrada de contacto incompleta');
      }
      final PublicSigningKey signingKey = PublicSigningKey(
        Uint8List.sublistView(record, offset, offset + 32),
      );
      offset += 32;
      final PublicExchangeKey exchangeKey = PublicExchangeKey(
        Uint8List.sublistView(record, offset, offset + 32),
      );
      offset += 32;
      final ContactStatus status;
      final ContactSource source;
      try {
        status = contactStatusFromWire(record[offset]);
        source = contactSourceFromWire(record[offset + 1]);
      } on InvalidContact catch (_) {
        throw const IntegrityFailure('status/source de contacto corruptos');
      }
      offset += 2;
      final int addedAtMs = view.getUint64(offset, Endian.big);
      offset += 8;
      final int verifiedAtMs = view.getUint64(offset, Endian.big);
      offset += 8;

      contacts.add(
        Contact(
          id: ContactId(id),
          alias: Alias(alias),
          signingKey: signingKey,
          exchangeKey: exchangeKey,
          fingerprint: computeIdentityFingerprint(
            signingKey: signingKey,
            crypto: _crypto,
          ),
          status: status,
          source: source,
          addedAt: DateTime.fromMillisecondsSinceEpoch(addedAtMs, isUtc: true),
          verifiedAt: verifiedAtMs == 0
              ? null
              : DateTime.fromMillisecondsSinceEpoch(verifiedAtMs, isUtc: true),
        ),
      );
    }
    if (offset != record.length) {
      throw const IntegrityFailure(
        'bytes sobrantes en el registro de contactos',
      );
    }
    return contacts;
  }
}
