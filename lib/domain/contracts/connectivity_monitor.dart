import 'package:qbola/domain/models/connectivity.dart';

/// Puerto de monitorización de conectividad.
///
/// Distingue Wi-Fi con/sin Internet, datos móviles, Bluetooth, etc. El dominio
/// usa el estado para decidir transporte y política de datos.
abstract class ConnectivityMonitor {
  /// Estado actual observado.
  ConnectivityState get current;

  /// Cambios de conectividad.
  Stream<ConnectivityState> get changes;

  Future<void> start();

  Future<void> stop();
}
