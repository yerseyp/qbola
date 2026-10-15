// El parámetro de inyección usa un nombre público y el campo se mantiene
// privado; el lint `prefer_initializing_formals` no aplica.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:qbola/domain/models/call_log.dart';
import 'package:qbola/infra/storage/call_log_store.dart';

/// **Registro de llamadas** en memoria, respaldado por [CallLogStore].
///
/// Lo alimenta el [CallController] al terminar cada llamada y lo consumen la
/// pestaña Llamadas y la conversación. Se mantiene en memoria para que la UI lea
/// de forma síncrona y se notifica en cada cambio.
final class CallLogController extends ChangeNotifier {
  CallLogController({required CallLogStore store}) : _store = store;

  final CallLogStore _store;

  /// Entradas, de la más reciente a la más antigua.
  List<CallLogEntry> _entries = <CallLogEntry>[];

  bool _loaded = false;

  /// Todas las llamadas, de la más reciente a la más antigua.
  List<CallLogEntry> get entries => List<CallLogEntry>.unmodifiable(_entries);

  /// `true` si todavía no hay ninguna llamada registrada.
  bool get isEmpty => _entries.isEmpty;

  /// Llamadas con [contactId], de la más reciente a la más antigua.
  List<CallLogEntry> forContact(String contactId) => _entries
      .where((CallLogEntry e) => e.contactId == contactId)
      .toList(growable: false);

  /// Lee el registro del disco (una sola vez).
  Future<void> load() async {
    if (_loaded) {
      return;
    }
    _loaded = true;
    _entries = await _store.readAll();
    notifyListeners();
  }

  /// Registra una llamada terminada.
  ///
  /// Es idempotente por [CallLogEntry.id]: repetir el mismo evento no duplica la
  /// entrada.
  Future<void> record(CallLogEntry entry) async {
    if (_entries.any((CallLogEntry e) => e.id == entry.id)) {
      return;
    }
    _entries = <CallLogEntry>[entry, ..._entries];
    notifyListeners();
    await _store.append(entry);
  }

  /// Vacía el registro (útil desde Ajustes/diagnóstico).
  Future<void> clear() async {
    _entries = <CallLogEntry>[];
    notifyListeners();
    await _store.clear();
  }
}
