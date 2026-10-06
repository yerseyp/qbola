import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qbola/app/network_monitor.dart';
import 'package:qbola/ui/components/network_indicator.dart';

void main() {
  testWidgets('muestra la velocidad y los MB de todos los chats', (
    WidgetTester tester,
  ) async {
    final NetworkMonitor monitor = NetworkMonitor();
    addTearDown(monitor.dispose);
    monitor.recordTraffic(1536, contactId: 'c1', outgoing: true);

    await tester.pumpWidget(
      NetworkScope(
        monitor: monitor,
        child: MaterialApp(
          home: Scaffold(
            appBar: AppBar(actions: const <Widget>[NetworkIndicator()]),
          ),
        ),
      ),
    );

    expect(find.text('Sin conexión · 1.5 KB'), findsOneWidget);
  });

  testWidgets('con contactId muestra solo los MB de esa conversación', (
    WidgetTester tester,
  ) async {
    final NetworkMonitor monitor = NetworkMonitor();
    addTearDown(monitor.dispose);
    monitor.recordTraffic(2048, contactId: 'c1', outgoing: true);
    monitor.recordTraffic(512, contactId: 'c2', outgoing: true);

    await tester.pumpWidget(
      NetworkScope(
        monitor: monitor,
        child: MaterialApp(
          home: Scaffold(
            appBar: AppBar(
              actions: const <Widget>[NetworkIndicator(contactId: 'c1')],
            ),
          ),
        ),
      ),
    );

    expect(find.text('Sin conexión · 2.0 KB'), findsOneWidget);
  });
}
