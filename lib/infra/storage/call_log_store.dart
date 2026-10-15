import 'dart:convert';
import 'dart:io';

import 'package:qbola/domain/models/call_log.dart';

/// Persistencia local del **registro de llamadas**.
///
/// Guarda una lista (más reciente primero) en `<datos>/call_log.json`, limitada a
/// [maxEntries] para no crecer sin fin. Las escrituras se serializan.
///
/// Nota: no se cifra (son marcas de llamadas, no contenido de audio). Si más
/// adelante se quiere cifrado, se puede migrar a la base cifrada.
final class CallLogStore {
  CallLogStore(this._directory);

  /// Nombre del archivo dentro del directorio de datos.
  static const String fileName = 'call_log.json';

  /// Máximo de entradas conservadas.
  static const int maxEntries = 500;

  final Directory _directory;

  Future<void> _lastWrite = Future<void>.value();

  File get _file => File('${_directory.path}/$fileName');

  /// Entradas del registro, de la más reciente a la más antigua.
  Future<List<CallLogEntry>> readAll() async {
    final File file = _file;
    if (!await file.exists()) {
      return <CallLogEntry>[];
    }
    try {
      final Object? decoded = jsonDecode(await file.readAsString());
      if (decoded is! List) {
        return <CallLogEntry>[];
      }
      final List<CallLogEntry> entries = <CallLogEntry>[];
      for (final Object? raw in decoded) {
        final CallLogEntry? entry = _decode(raw);
        if (entry != null) {
          entries.add(entry);
        }
      }
      return entries;
    } on FormatException {
      return <CallLogEntry>[];
    } on FileSystemException {
      return <CallLogEntry>[];
    }
  }

  /// Añade [entry] al principio y recorta a [maxEntries].
  Future<void> append(CallLogEntry entry) {
    _lastWrite = _lastWrite.then((_) async {
      final List<CallLogEntry> entries = await readAll();
      entries.insert(0, entry);
      if (entries.length > maxEntries) {
        entries.removeRange(maxEntries, entries.length);
      }
      await _directory.create(recursive: true);
      await _file.writeAsString(
        jsonEncode(entries.map(_encode).toList()),
        flush: true,
      );
    });
    return _lastWrite;
  }

  /// Vacía el registro.
  Future<void> clear() {
    _lastWrite = _lastWrite.then((_) async {
      if (await _file.exists()) {
        await _file.delete();
      }
    });
    return _lastWrite;
  }

  // --- Serialización --------------------------------------------------------

  static Map<String, Object?> _encode(CallLogEntry e) => <String, Object?>{
    'id': e.id,
    'cid': e.contactId,
    'alias': e.alias,
    'dir': e.direction.name,
    'out': e.outcome.name,
    'at': e.at.toUtc().millisecondsSinceEpoch,
    'dur': e.duration.inMilliseconds,
  };

  static CallLogEntry? _decode(Object? raw) {
    if (raw is! Map<String, dynamic>) {
      return null;
    }
    final Object? id = raw['id'];
    final Object? cid = raw['cid'];
    final Object? at = raw['at'];
    if (id is! String || cid is! String || at is! int) {
      return null;
    }
    return CallLogEntry(
      id: id,
      contactId: cid,
      alias: raw['alias'] is String ? raw['alias']! as String : '',
      direction: _directionFromWire(raw['dir']),
      outcome: _outcomeFromWire(raw['out']),
      at: DateTime.fromMillisecondsSinceEpoch(at, isUtc: true),
      duration: Duration(
        milliseconds: raw['dur'] is int ? raw['dur']! as int : 0,
      ),
    );
  }

  static CallDirection _directionFromWire(Object? value) {
    for (final CallDirection option in CallDirection.values) {
      if (option.name == value) {
        return option;
      }
    }
    return CallDirection.outgoing;
  }

  static CallOutcome _outcomeFromWire(Object? value) {
    for (final CallOutcome option in CallOutcome.values) {
      if (option.name == value) {
        return option;
      }
    }
    return CallOutcome.failed;
  }
}
