// C9.8 · Motor de política de datos (cuota, relay y condiciones).

import 'package:qbola/domain/models/connectivity.dart';
import 'package:qbola/domain/models/data_policy.dart';
import 'package:qbola/domain/models/enums.dart';
import 'package:qbola/domain/policy/default_data_policy_engine.dart';
import 'package:test/test.dart';

const DefaultDataPolicyEngine engine = DefaultDataPolicyEngine();

const ConnectivityState onlineWifi = ConnectivityState(
  kind: ConnectivityKind.wifi,
  hasInternet: true,
);
const ConnectivityState onlineMobile = ConnectivityState(
  kind: ConnectivityKind.mobile,
  hasInternet: true,
  isMetered: true,
);
const ConnectivityState noInternet = ConnectivityState(
  kind: ConnectivityKind.wifi,
);

PolicyDecision decide({
  int size = 1000,
  ConnectivityState connectivity = onlineWifi,
  DataPolicy? policy,
  BatteryLevel battery = BatteryLevel.discharging,
  bool relay = false,
  int? batteryPercent,
  int? hourOfDay,
}) => engine.decide(
  contentType: MessageContentType.text,
  estimatedSizeBytes: size,
  connectivity: connectivity,
  policy: policy ?? DataPolicy(dailyBudgetBytes: 50 * 1024 * 1024),
  battery: battery,
  isRelayTraffic: relay,
  batteryPercent: batteryPercent,
  hourOfDay: hourOfDay,
);

void main() {
  group('tráfico propio', () {
    test('dentro de cuota → send', () {
      expect(decide(), PolicyDecision.send);
    });

    test('sin cuota → wait', () {
      expect(
        decide(policy: DataPolicy(dailyBudgetBytes: 100, usedTodayBytes: 100)),
        PolicyDecision.wait,
      );
    });

    test('envío mayor que el presupuesto → wait', () {
      expect(
        decide(
          size: 5000,
          policy: DataPolicy(dailyBudgetBytes: 10000, usedTodayBytes: 9000),
        ),
        PolicyDecision.wait,
      );
    });

    test('datos móviles desactivados sobre conexión medida → wait', () {
      expect(
        decide(
          connectivity: onlineMobile,
          policy: DataPolicy(
            dailyBudgetBytes: 50 * 1024 * 1024,
            allowMobileData: false,
          ),
        ),
        PolicyDecision.wait,
      );
    });

    test('batería crítica → wait', () {
      expect(decide(battery: BatteryLevel.critical), PolicyDecision.wait);
    });
  });

  group('tráfico de relay', () {
    test('relay desactivado → block', () {
      expect(
        decide(
          relay: true,
          policy: DataPolicy(
            dailyBudgetBytes: 50 * 1024 * 1024,
            relayEnabled: false,
          ),
        ),
        PolicyDecision.block,
      );
    });

    test('sin Internet → wait', () {
      expect(decide(relay: true, connectivity: noInternet), PolicyDecision.wait);
    });

    test('conexión medida con datos móviles desactivados → wait', () {
      expect(
        decide(
          relay: true,
          connectivity: onlineMobile,
          policy: DataPolicy(
            dailyBudgetBytes: 50 * 1024 * 1024,
            allowMobileData: false,
          ),
        ),
        PolicyDecision.wait,
      );
    });

    test('solo cargando y no está cargando → wait', () {
      expect(
        decide(
          relay: true,
          policy: DataPolicy(
            dailyBudgetBytes: 50 * 1024 * 1024,
            relayChargingOnly: true,
          ),
        ),
        PolicyDecision.wait,
      );
    });

    test('por debajo del umbral de batería → wait', () {
      expect(
        decide(
          relay: true,
          batteryPercent: 15,
          policy: DataPolicy(
            dailyBudgetBytes: 50 * 1024 * 1024,
            relayMinBatteryPercent: 30,
          ),
        ),
        PolicyDecision.wait,
      );
    });

    test('batería crítica → block', () {
      expect(
        decide(relay: true, battery: BatteryLevel.critical),
        PolicyDecision.block,
      );
    });

    test('fuera de la ventana horaria → wait', () {
      expect(
        decide(
          relay: true,
          hourOfDay: 14,
          policy: DataPolicy(
            dailyBudgetBytes: 50 * 1024 * 1024,
            relayStartHour: 22,
            relayEndHour: 6,
          ),
        ),
        PolicyDecision.wait,
      );
    });

    test('ventana que cruza medianoche → send dentro', () {
      final policy = DataPolicy(
        dailyBudgetBytes: 50 * 1024 * 1024,
        relayStartHour: 22,
        relayEndHour: 6,
      );
      expect(decide(relay: true, hourOfDay: 23, policy: policy), PolicyDecision.send);
      expect(decide(relay: true, hourOfDay: 3, policy: policy), PolicyDecision.send);
    });

    test('condiciones correctas → send', () {
      expect(
        decide(relay: true, battery: BatteryLevel.charging),
        PolicyDecision.send,
      );
    });
  });
}
