import 'package:qbola/domain/models/connectivity.dart';
import 'package:qbola/domain/models/data_policy.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/policy/data_policy_engine.dart';

/// Implementación del [DataPolicyEngine] (C9.8, spec §8/§10).
///
/// Decisión **pura**: ordena el ahorro de datos y protege al usuario que presta
/// su conexión. Reglas, en orden:
///
/// 1. **Cuota diaria**: sin presupuesto restante (o si el envío lo excede) →
///    `wait`.
/// 2. **Tráfico propio** (no relay):
///    - datos móviles desactivados sobre conexión medida → `wait`;
///    - batería crítica → `wait` (se reintenta al cargar).
/// 3. **Tráfico de relay** (`isRelayTraffic`, spec §8):
///    - relay desactivado → `block`;
///    - sin Internet → `wait` (no se puede ser gateway ahora);
///    - datos móviles desactivados sobre conexión medida → `wait`;
///    - `relayChargingOnly` y no está cargando → `wait`;
///    - batería por debajo de [DataPolicy.relayMinBatteryPercent] → `wait`;
///    - batería crítica → `block`;
///    - fuera de la ventana horaria permitida → `wait`.
///
/// Nota: el relay es **ciego**, así que no puede filtrar por categoría de
/// contenido (texto/foto/vídeo); esas reglas viven en la política de adjuntos.
/// Aquí solo se aplican sobre lo observable: tamaño, cuota y condiciones.
final class DefaultDataPolicyEngine implements DataPolicyEngine {
  const DefaultDataPolicyEngine();

  @override
  PolicyDecision decide({
    required MessageContentType contentType,
    required int estimatedSizeBytes,
    required ConnectivityState connectivity,
    required DataPolicy policy,
    required BatteryLevel battery,
    bool isRelayTraffic = false,
    int? batteryPercent,
    int? hourOfDay,
  }) {
    // Cuota diaria.
    if (policy.remainingBytes <= 0 ||
        estimatedSizeBytes > policy.remainingBytes) {
      return PolicyDecision.wait;
    }

    if (isRelayTraffic) {
      if (!policy.relayEnabled) {
        return PolicyDecision.block;
      }
      if (!connectivity.hasInternet) {
        return PolicyDecision.wait;
      }
      if (!policy.allowMobileData && connectivity.isMetered) {
        return PolicyDecision.wait;
      }
      if (policy.relayChargingOnly && battery != BatteryLevel.charging) {
        return PolicyDecision.wait;
      }
      if (batteryPercent != null &&
          batteryPercent < policy.relayMinBatteryPercent) {
        return PolicyDecision.wait;
      }
      if (battery == BatteryLevel.critical) {
        return PolicyDecision.block;
      }
      if (hourOfDay != null && !_withinAllowedHours(hourOfDay, policy)) {
        return PolicyDecision.wait;
      }
      return PolicyDecision.send;
    }

    // Tráfico propio.
    if (battery == BatteryLevel.critical) {
      return PolicyDecision.wait;
    }
    if (!policy.allowMobileData && connectivity.isMetered) {
      return PolicyDecision.wait;
    }
    return PolicyDecision.send;
  }

  /// `true` si [hour] cae dentro de la ventana permitida (si hay una).
  ///
  /// La ventana es inclusiva en el inicio y exclusiva en el fin. Si
  /// `start > end`, cruza medianoche (p. ej. 22→6).
  bool _withinAllowedHours(int hour, DataPolicy policy) {
    final int? start = policy.relayStartHour;
    final int? end = policy.relayEndHour;
    if (start == null || end == null || start == end) {
      return true;
    }
    if (start < end) {
      return hour >= start && hour < end;
    }
    return hour >= start || hour < end;
  }
}
