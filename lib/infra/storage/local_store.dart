// Los parámetros de inyección usan nombres públicos y los campos se mantienen
// privados; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:qbola/core/errors/domain_errors.dart';
import 'package:qbola/domain/contracts/crypto_provider.dart';
import 'package:qbola/domain/contracts/key_store.dart';
import 'package:qbola/domain/contracts/local_store.dart';
import 'package:qbola/domain/models/envelope_constants.dart'
    show kKdfContextLocalStorage;
import 'package:qbola/infra/storage/qbola_database.dart';

/// `subKeyId` de la clave de la BD dentro del contexto `qbl-lcl1` (M2).
///
/// Identidad = 1, contactos = 2, base de datos = 3.
const int kLocalStoreKeySubKeyId = 3;

/// Longitud de la clave de la BD (32 bytes = AES-256).
const int kLocalStoreKeyBytes = 32;

/// Nombre del fichero de la base de datos (M6).
const String kLocalStoreFileName = 'qbola.db';

/// Implementación de [LocalStore] sobre SQLite **cifrado con SQLCipher** (M1).
///
/// La clave se deriva de la DMK con `crypto_kdf(DMK, "qbl-lcl1", 3)` (M2) y se
/// inyecta con `PRAGMA key` en formato hex (`x'...'`), de modo que SQLCipher la
/// usa como clave **cruda** (32 bytes), sin volver a derivar con PBKDF2.
///
/// El fichero vive junto a los vaults (M6). Se abre de forma **perezosa**: en
/// el arranque puede no existir todavía la DMK (p. ej. instalación nueva), así
/// que `initialize()` se invoca cuando la identidad ya está disponible. Sin DMK
/// no hay apertura silenciosa: se lanza [StorageFailure].
final class SqliteLocalStore implements LocalStore {
  SqliteLocalStore({
    required Directory directory,
    required KeyStore keyStore,
    required CryptoProvider crypto,
    String fileName = kLocalStoreFileName,
  }) : _directory = directory,
       _keyStore = keyStore,
       _crypto = crypto,
       _fileName = fileName;

  final Directory _directory;
  final KeyStore _keyStore;
  final CryptoProvider _crypto;
  final String _fileName;

  QbolaDatabase? _database;

  /// `true` si la base de datos está abierta.
  bool get isOpen => _database != null;

  /// Base de datos abierta, para construir los repositorios.
  ///
  /// Lanza [StorageFailure] si aún no se ha llamado a [initialize].
  QbolaDatabase get database {
    final QbolaDatabase? db = _database;
    if (db == null) {
      throw const StorageFailure(
        'la base de datos local no está inicializada',
      );
    }
    return db;
  }

  @override
  Future<void> initialize() async {
    if (_database != null) {
      return;
    }
    final Uint8List? dmk = await _keyStore.loadMasterKey();
    if (dmk == null) {
      throw const StorageFailure(
        'no hay DMK: no se puede abrir la base de datos local',
      );
    }
    final Uint8List key = _crypto.deriveSubKey(
      masterKey: dmk,
      context: kKdfContextLocalStorage,
      subKeyId: kLocalStoreKeySubKeyId,
      length: kLocalStoreKeyBytes,
    );
    final String hex = _toHex(key);
    await _directory.create(recursive: true);
    final File file = File(
      '${_directory.path}${Platform.pathSeparator}$_fileName',
    );

    final QbolaDatabase db = QbolaDatabase(
      NativeDatabase.createInBackground(
        file,
        setup: (raw) => raw.execute('PRAGMA key = "x\'$hex\'";'),
      ),
    );

    try {
      // Fuerza la apertura y las migraciones. Si la clave es incorrecta o el
      // fichero está corrupto, SQLCipher falla aquí (no en la primera query
      // real del consumidor).
      await db
          .customSelect('SELECT count(*) AS c FROM sqlite_master')
          .getSingle();
    } catch (error) {
      await db.close();
      throw StorageFailure(
        'no se pudo abrir la base de datos local: $error',
      );
    }
    _database = db;
  }

  @override
  Future<T> runInTransaction<T>(Future<T> Function() action) {
    // Drift gestiona las transacciones por zona: las consultas de los
    // repositorios sobre esta misma instancia participan en la transacción.
    return database.transaction(action);
  }

  @override
  Future<void> close() async {
    final QbolaDatabase? db = _database;
    _database = null;
    if (db != null) {
      await db.close();
    }
  }
}

String _toHex(Uint8List bytes) =>
    bytes.map((int b) => b.toRadixString(16).padLeft(2, '0')).join();
