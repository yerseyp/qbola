// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/contracts/key_store.dart';
import 'package:qbola/domain/contracts/peer_authorization_store.dart';
import 'package:qbola/domain/models/identifiers.dart';
import 'package:qbola/domain/models/nearby_authorization.dart';
import 'package:qbola/domain/models/pin.dart';
import 'package:qbola/domain/models/value_types.dart';
import 'package:qbola/infra/storage/vault_container.dart';

/// `subKeyId` de la clave del vault de autorizaciones en `qbl-lcl1`.
///
/// Reservados: 1 = identidad, 2 = contactos, 3 = base de datos local.
const int kPeerAuthorizationVaultKeySubKeyId = 4;

/// Versión del registro de autorizaciones.
const int kPeerAuthorizationRecordVersion = 1;

/// Flags de permiso (bit a bit).
const int _flagAllowConnect = 0x01;
const int _flagAllowRelay = 0x02;

/// Implementación en fichero del [PeerAuthorizationStore] (C9.3).
///
/// Mismo esquema de contenedor que los vaults de identidad y contactos
/// (DMK + PIN opcional), con `subKeyId=4`. `delete()` borra **solo** el fichero
/// de autorizaciones.
final class FilePeerAuthorizationStore implements PeerAuthorizationStore {
  FilePeerAuthorizationStore({
    required Directory directory,
    required KeyStore keyStore,
    required CryptoProvider crypto,
    String fileName = 'peer_authorizations.vault',
  }) : _file = File('${directory.path}${Platform.pathSeparator}$fileName'),
       _keyStore = keyStore,
       _container = VaultContainer(crypto);

  final File _file;
  final KeyStore _keyStore;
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
  Future<void> save(
    List<NearbyPeerAuthorization> authorizations, {
    Pin? pin,
  }) async {
    final Uint8List? dmk = await _keyStore.loadMasterKey();
    if (dmk == null) {
      throw const StorageFailure(
        'no hay DMK: la identidad debe existir antes de guardar autorizaciones',
      );
    }
    final Uint8List bytes = _container.seal(
      record: _encode(authorizations),
      dmk: dmk,
      vaultKeySubKeyId: kPeerAuthorizationVaultKeySubKeyId,
      pin: pin,
    );
    await _writeAtomic(bytes);
  }

  @override
  Future<List<NearbyPeerAuthorization>?> load({Pin? pin}) async {
    if (!await _file.exists()) {
      return null;
    }
    final Uint8List? dmk = await _keyStore.loadMasterKey();
    if (dmk == null) {
      throw const StorageFailure(
        'hay peer_authorizations.vault pero no hay DMK',
      );
    }
    final Uint8List record = _container.open(
      bytes: await _file.readAsBytes(),
      dmk: dmk,
      vaultKeySubKeyId: kPeerAuthorizationVaultKeySubKeyId,
      pin: pin,
    );
    return _decode(record);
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

  Uint8List _encode(List<NearbyPeerAuthorization> authorizations) {
    final BytesBuilder out = BytesBuilder(copy: false)
      ..addByte(kPeerAuthorizationRecordVersion);
    final ByteData count = ByteData(4)
      ..setUint32(0, authorizations.length, Endian.big);
    out.add(count.buffer.asUint8List());
    for (final NearbyPeerAuthorization authorization in authorizations) {
      final List<int> id = utf8.encode(authorization.peerId.value);
      if (id.isEmpty || id.length > 255) {
        throw const StorageFailure('id de peer inválido');
      }
      int flags = 0;
      if (authorization.allowConnect) {
        flags |= _flagAllowConnect;
      }
      if (authorization.allowRelay) {
        flags |= _flagAllowRelay;
      }
      final ByteData times = ByteData(16)
        ..setUint64(
          0,
          authorization.createdAt.toUtc().millisecondsSinceEpoch,
          Endian.big,
        )
        ..setUint64(
          8,
          authorization.lastSeen?.toUtc().millisecondsSinceEpoch ?? 0,
          Endian.big,
        );
      out
        ..addByte(id.length)
        ..add(id)
        ..add(authorization.signingKey.bytes)
        ..addByte(flags)
        ..add(times.buffer.asUint8List());
    }
    return out.takeBytes();
  }

  List<NearbyPeerAuthorization> _decode(Uint8List record) {
    if (record.isEmpty || record[0] != kPeerAuthorizationRecordVersion) {
      throw const StorageFailure(
        'versión de registro de autorizaciones no soportada',
      );
    }
    if (record.length < 5) {
      throw const IntegrityFailure('registro de autorizaciones truncado');
    }
    final ByteData view = ByteData.sublistView(record);
    final int count = view.getUint32(1, Endian.big);
    int offset = 5;
    final List<NearbyPeerAuthorization> authorizations =
        <NearbyPeerAuthorization>[];
    for (int i = 0; i < count; i++) {
      if (offset >= record.length) {
        throw const IntegrityFailure('entrada de autorización truncada');
      }
      final int idLength = record[offset];
      offset += 1;
      if (idLength == 0 || offset + idLength > record.length) {
        throw const IntegrityFailure('id de peer truncado');
      }
      final String id = utf8.decode(
        Uint8List.sublistView(record, offset, offset + idLength),
      );
      offset += idLength;

      if (offset + 32 + 1 + 8 + 8 > record.length) {
        throw const IntegrityFailure('entrada de autorización incompleta');
      }
      final PublicSigningKey signingKey = PublicSigningKey(
        Uint8List.sublistView(record, offset, offset + 32),
      );
      offset += 32;
      final int flags = record[offset];
      offset += 1;
      if ((flags & ~(_flagAllowConnect | _flagAllowRelay)) != 0) {
        throw const IntegrityFailure('flags de autorización no soportados');
      }
      final int createdAtMs = view.getUint64(offset, Endian.big);
      offset += 8;
      final int lastSeenMs = view.getUint64(offset, Endian.big);
      offset += 8;

      authorizations.add(
        NearbyPeerAuthorization(
          peerId: IdentityId(id),
          signingKey: signingKey,
          allowConnect: (flags & _flagAllowConnect) != 0,
          allowRelay: (flags & _flagAllowRelay) != 0,
          createdAt: DateTime.fromMillisecondsSinceEpoch(
            createdAtMs,
            isUtc: true,
          ),
          lastSeen: lastSeenMs == 0
              ? null
              : DateTime.fromMillisecondsSinceEpoch(lastSeenMs, isUtc: true),
        ),
      );
    }
    if (offset != record.length) {
      throw const IntegrityFailure(
        'bytes sobrantes en el registro de autorizaciones',
      );
    }
    return authorizations;
  }
}
