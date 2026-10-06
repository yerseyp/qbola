// Los parámetros de inyección usan nombres públicos (`crypto`, `clock`) y los
// campos se mantienen privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/contracts/identity_vault.dart';
import 'package:qbola/domain/contracts/key_store.dart';
import 'package:qbola/domain/identity/identity_factory.dart';
import 'package:qbola/domain/identity/identity_material.dart';
import 'package:qbola/domain/models/pin.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/storage/vault_container.dart';

/// `subKeyId` de la clave del vault de identidad dentro del contexto `qbl-lcl1`.
const int kIdentityVaultKeySubKeyId = 1;

/// Versión del registro interno.
const int kIdentityRecordVersion = 1;

typedef _VaultRecord = ({
  Uint8List rootSeed,
  DateTime createdAt,
  int identityVersion,
  String alias,
  String id,
});

/// Implementación en fichero del [IdentityVault], con doble envoltura
/// (DMK + PIN opcional).
///
/// El formato del contenedor vive en [VaultContainer]. Ver
/// `docs/p1-4-persistencia.md` §5.
final class FileIdentityVault implements IdentityVault {
  FileIdentityVault({
    required Directory directory,
    required KeyStore keyStore,
    required CryptoProvider crypto,
    required IdentityFactory identityFactory,
    String fileName = 'identity.vault',
  }) : _file = File('${directory.path}${Platform.pathSeparator}$fileName'),
       _keyStore = keyStore,
       _crypto = crypto,
       _factory = identityFactory,
       _container = VaultContainer(crypto);

  final File _file;
  final KeyStore _keyStore;
  final CryptoProvider _crypto;
  final IdentityFactory _factory;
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
  Future<void> save(IdentityMaterial material, {Pin? pin}) async {
    final Uint8List dmk =
        await _keyStore.loadMasterKey() ?? await _generateMasterKey();
    final Uint8List bytes = _container.seal(
      record: _encodeRecord(material),
      dmk: dmk,
      vaultKeySubKeyId: kIdentityVaultKeySubKeyId,
      pin: pin,
    );
    await _writeAtomic(bytes);
  }

  @override
  Future<IdentityMaterial?> load({Pin? pin}) async {
    if (!await _file.exists()) {
      return null;
    }
    final Uint8List? dmk = await _keyStore.loadMasterKey();
    if (dmk == null) {
      throw const StorageFailure('hay un vault de identidad pero no hay DMK');
    }
    final Uint8List record = _container.open(
      bytes: await _file.readAsBytes(),
      dmk: dmk,
      vaultKeySubKeyId: kIdentityVaultKeySubKeyId,
      pin: pin,
    );

    final _VaultRecord parsedRecord = _decodeRecord(record);
    final IdentityMaterial material = _factory.fromRootSeed(
      rootSeed: parsedRecord.rootSeed,
      alias: Alias(parsedRecord.alias),
      version: IdentityVersion(parsedRecord.identityVersion),
      createdAt: parsedRecord.createdAt,
    );
    if (material.identity.id.value != parsedRecord.id) {
      throw const IntegrityFailure(
        'el id almacenado no coincide con el derivado del RootSeed',
      );
    }
    return material;
  }

  @override
  Future<void> delete() async {
    if (await _file.exists()) {
      await _file.delete();
    }
    await _keyStore.deleteMasterKey();
  }

  // ---------------------------------------------------------------------------

  Future<Uint8List> _generateMasterKey() async {
    final Uint8List dmk = _crypto.secureRandomBytes(32);
    await _keyStore.storeMasterKey(dmk);
    return dmk;
  }

  Future<void> _writeAtomic(Uint8List bytes) async {
    final File tmp = File('${_file.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    if (await _file.exists()) {
      await _file.delete();
    }
    await tmp.rename(_file.path);
  }

  Uint8List _encodeRecord(IdentityMaterial material) {
    final List<int> alias = utf8.encode(material.identity.alias.value);
    final List<int> id = utf8.encode(material.identity.id.value);
    if (alias.length > 64) {
      throw const InvalidIdentity('el alias excede 64 bytes');
    }
    if (id.length > 255) {
      throw const InvalidIdentity('el id excede 255 bytes');
    }
    final BytesBuilder out = BytesBuilder(copy: false)
      ..addByte(kIdentityRecordVersion)
      ..add(material.rootSeed);
    final ByteData fixed = ByteData(12)
      ..setUint64(
        0,
        material.identity.createdAt.toUtc().millisecondsSinceEpoch,
        Endian.big,
      )
      ..setUint32(8, material.identity.version.value, Endian.big);
    out
      ..add(fixed.buffer.asUint8List())
      ..addByte(alias.length)
      ..add(alias)
      ..addByte(id.length)
      ..add(id);
    return out.takeBytes();
  }

  _VaultRecord _decodeRecord(Uint8List record) {
    if (record.length < 1 + 32 + 12 + 1 + 1) {
      throw const IntegrityFailure('registro de identidad truncado');
    }
    if (record[0] != kIdentityRecordVersion) {
      throw StorageFailure('versión de registro no soportada: ${record[0]}');
    }
    final Uint8List rootSeed = Uint8List.fromList(
      Uint8List.sublistView(record, 1, 33),
    );
    final ByteData view = ByteData.sublistView(record);
    final int createdAtMs = view.getUint64(33, Endian.big);
    final int identityVersion = view.getUint32(41, Endian.big);
    final int aliasLength = record[45];
    int offset = 46;
    if (offset + aliasLength + 1 > record.length) {
      throw const IntegrityFailure('alias del registro inconsistente');
    }
    final String alias = utf8.decode(
      Uint8List.sublistView(record, offset, offset + aliasLength),
    );
    offset += aliasLength;
    final int idLength = record[offset];
    offset += 1;
    if (offset + idLength != record.length) {
      throw const IntegrityFailure('id del registro inconsistente');
    }
    final String id = utf8.decode(Uint8List.sublistView(record, offset));
    return (
      rootSeed: rootSeed,
      createdAt: DateTime.fromMillisecondsSinceEpoch(createdAtMs, isUtc: true),
      identityVersion: identityVersion,
      alias: alias,
      id: id,
    );
  }
}
