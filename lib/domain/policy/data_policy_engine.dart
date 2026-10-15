import 'package:qbola/domain/models/connectivity.dart';
import 'package:qbola/domain/models/data_policy.dart';
import 'package:qbola/domain/models/enums.dart';

/// Motor de política de datos.
///
/// Decide si una transmisión se envía, espera o se bloquea en función del tipo
/// de contenido, la conectividad, la batería, la cuota y el tamaño.
/// P0 solo define el contrato: las reglas definitivas llegan en su fase.
abstract class DataPolicyEngine {
  PolicyDecision decide({
    required MessageContentType contentType,
    required int estimatedSizeBytes,
    required ConnectivityState connectivity,
    required DataPolicy policy,
    required BatteryLevel battery,
    bool isRelayTraffic = false,

    /// Batería en porcentaje (0..100), si se conoce. Permite aplicar el umbral
    /// [DataPolicy.relayMinBatteryPercent].
    int? batteryPercent,

    /// Hora local (0..23), si se conoce. Permite aplicar la ventana horaria del
    /// relay ([DataPolicy.relayStartHour]/[DataPolicy.relayEndHour]).
    int? hourOfDay,
  });
}
