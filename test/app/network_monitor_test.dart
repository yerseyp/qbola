import 'package:qbola/app/network_monitor.dart';
import 'package:test/test.dart';

void main() {
  test('acumula tráfico total y por contacto', () {
    final NetworkMonitor monitor = NetworkMonitor();
    addTearDown(monitor.dispose);

    monitor.recordTraffic(100, contactId: 'c1', outgoing: true);
    monitor.recordTraffic(40, contactId: 'c1', outgoing: false);
    monitor.recordTraffic(10, contactId: 'c2', outgoing: true);
    monitor.recordTraffic(5, outgoing: false);

    expect(monitor.sentBytes, 110);
    expect(monitor.receivedBytes, 45);
    expect(monitor.totalBytes, 155);
    expect(monitor.bytesFor('c1'), 140);
    expect(monitor.bytesFor('c2'), 10);
    expect(monitor.bytesFor('desconocido'), 0);
  });

  test('ignora tamaños no positivos', () {
    final NetworkMonitor monitor = NetworkMonitor();
    addTearDown(monitor.dispose);

    monitor.recordTraffic(0, contactId: 'c1', outgoing: true);
    monitor.recordTraffic(-5, contactId: 'c1', outgoing: true);

    expect(monitor.totalBytes, 0);
    expect(monitor.bytesFor('c1'), 0);
  });

  test('notifica a los oyentes con cada registro', () {
    final NetworkMonitor monitor = NetworkMonitor();
    addTearDown(monitor.dispose);
    int notifications = 0;
    monitor.addListener(() => notifications++);

    monitor.recordTraffic(10, contactId: 'c1', outgoing: true);
    monitor.recordTraffic(10, contactId: 'c1', outgoing: false);

    expect(notifications, 2);
  });

  test('sin latencia medida la calidad es "sin conexión"', () {
    final NetworkMonitor monitor = NetworkMonitor();
    addTearDown(monitor.dispose);

    expect(monitor.latency, isNull);
    expect(monitor.quality, ConnectionQuality.offline);
    expect(monitor.quality.label, 'Sin conexión');
  });
}
