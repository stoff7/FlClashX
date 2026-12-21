import 'package:flclashx/models/models.dart';
import 'package:flclashx/views/dashboard/widgets/telemetry_charts.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('DashboardTelemetrySettings defaults all on and round-trips JSON', () {
    const defaults = DashboardTelemetrySettings();
    expect(defaults.showSpeedChart, isTrue);
    expect(defaults.showPingChart, isTrue);
    expect(defaults.showSessionStats, isTrue);
    expect(defaults.showTopHosts, isTrue);
    expect(defaults.compactMode, isFalse);

    final custom = defaults.copyWith(showTopHosts: false, compactMode: true);
    final parsed = DashboardTelemetrySettings.fromJson(custom.toJson());
    expect(parsed, custom);
  });

  testWidgets('LiveSpeedChartCard renders without overflow', (tester) async {
    final samples = [
      Traffic(up: 1024, down: 4096),
      Traffic(up: 2048, down: 16384),
      Traffic(up: 4096, down: 32768),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            child: LiveSpeedChartCard(traffics: samples),
          ),
        ),
      ),
    );
    expect(find.text('Скорость'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('PingHistoryCard renders latency bars and ms pill', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 360,
            child: PingHistoryCard(
              serverName: 'DE-1',
              currentDelay: 48,
              samples: [42, 55, 130, 48],
            ),
          ),
        ),
      ),
    );
    expect(find.text('История пинга'), findsOneWidget);
    expect(find.text('48 ms'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
