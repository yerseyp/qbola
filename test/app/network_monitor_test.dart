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

  test('atribuye el tráfico por tipo de operación y calcula velocidad', () {
    final NetworkMonitor monitor = NetworkMonitor();
    addTearDown(monitor.dispose);

    monitor.recordTransfer(
      kind: TransferKind.attachment,
      outgoing: true,
      bytes: 200000,
      elapsed: const Duration(seconds: 2),
    );
    monitor.recordTransfer(
      kind: TransferKind.call,
      outgoing: false,
      bytes: 50000,
    );
    monitor.recordTraffic(120, outgoing: true); // mensaje/overhead

    expect(monitor.bytesOut(TransferKind.attachment), 200000);
    expect(monitor.bytesIn(TransferKind.attachment), 0);
    expect(monitor.bytesOut(TransferKind.message), 120);
    expect(monitor.bytesIn(TransferKind.call), 50000);
    expect(monitor.sentBytes, 200120);

    final TransferSample attachment = monitor.samples.first;
    expect(attachment.kind, TransferKind.attachment);
    expect(attachment.millis, 2000);
    // 200000 bytes × 8 / 2000 ms = 800 kbps.
    expect(attachment.kbps, closeTo(800, 0.001));
  });

  test('resetSession limpia contadores y registro', () {
    final NetworkMonitor monitor = NetworkMonitor();
    addTearDown(monitor.dispose);

    monitor.recordTransfer(kind: TransferKind.call, outgoing: true, bytes: 100);
    monitor.resetSession();

    expect(monitor.totalBytes, 0);
    expect(monitor.bytesOut(TransferKind.call), 0);
    expect(monitor.samples, isEmpty);
  });

  test('el registro de transferencias está acotado en memoria', () {
    final NetworkMonitor monitor = NetworkMonitor();
    addTearDown(monitor.dispose);

    for (int i = 0; i < 400; i++) {
      monitor.recordTransfer(
        kind: TransferKind.message,
        outgoing: true,
        bytes: 1,
      );
    }

    expect(monitor.samples.length, 300);
  });
}
