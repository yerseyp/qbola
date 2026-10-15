import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:qbola/domain/contracts/connectivity_monitor.dart';
import 'package:qbola/domain/models/connectivity.dart';
import 'package:qbola/domain/models/enums.dart';

/// [ConnectivityMonitor] sobre `connectivity_plus`.
///
/// El plugin informa del **enlace** (Wi-Fi, móvil, ethernet…), no de si hay
/// salida real a Internet: aquí se asume que tener enlace implica Internet, y
/// se marca `isMetered` para todo lo que no sea Wi-Fi/ethernet — es la lectura
/// conservadora que interesa para el ahorro de datos (Cuba). La latencia real
/// al relay la mide, aparte, el `NetworkMonitor`.
///
/// Si el plugin no está disponible (escritorio/tests) se queda en `offline`,
/// que hace que la política de adjuntos no descargue nada por su cuenta.
final class PlatformConnectivityMonitor implements ConnectivityMonitor {
  PlatformConnectivityMonitor({Connectivity? plugin})
    : _plugin = plugin ?? Connectivity();

  final Connectivity _plugin;
  final StreamController<ConnectivityState> _changes =
      StreamController<ConnectivityState>.broadcast();

  StreamSubscription<List<ConnectivityResult>>? _subscription;
  ConnectivityState _current = ConnectivityState.offline;

  @override
  ConnectivityState get current => _current;

  @override
  Stream<ConnectivityState> get changes => _changes.stream;

  @override
  Future<void> start() async {
    try {
      _apply(await _plugin.checkConnectivity());
      _subscription ??= _plugin.onConnectivityChanged.listen(
        _apply,
        onError: (Object _) {},
      );
    } catch (_) {
      // Sin plugin: se mantiene `offline` (política conservadora).
    }
  }

  @override
  Future<void> stop() async {
    await _subscription?.cancel();
    _subscription = null;
  }

  void _apply(List<ConnectivityResult> results) {
    final ConnectivityState next = _map(results);
    if (next == _current) {
      return;
    }
    _current = next;
    if (!_changes.isClosed) {
      _changes.add(next);
    }
  }

  static ConnectivityState _map(List<ConnectivityResult> results) {
    if (results.contains(ConnectivityResult.wifi)) {
      return const ConnectivityState(
        kind: ConnectivityKind.wifi,
        hasInternet: true,
      );
    }
    if (results.contains(ConnectivityResult.ethernet)) {
      return const ConnectivityState(
        kind: ConnectivityKind.ethernet,
        hasInternet: true,
      );
    }
    if (results.contains(ConnectivityResult.mobile)) {
      return const ConnectivityState(
        kind: ConnectivityKind.mobile,
        hasInternet: true,
        isMetered: true,
      );
    }
    if (results.contains(ConnectivityResult.bluetooth)) {
      return const ConnectivityState(
        kind: ConnectivityKind.bluetooth,
        hasInternet: true,
        isMetered: true,
      );
    }
    if (results.contains(ConnectivityResult.vpn) ||
        results.contains(ConnectivityResult.other)) {
      // No se puede saber qué hay debajo: se trata como medida.
      return const ConnectivityState(
        kind: ConnectivityKind.localNetwork,
        hasInternet: true,
        isMetered: true,
      );
    }
    return ConnectivityState.offline;
  }
}
