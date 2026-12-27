import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vericall_app/widgets/floating_alert_popup.dart';
import 'package:vericall_app/widgets/risk_gauge.dart';

void main() {
  testWidgets('RiskGauge renders score and level badge', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: RiskGauge(score: 82, level: 'HIGH'),
        ),
      ),
    );
    expect(find.text('82%'), findsOneWidget);
    expect(find.text('HIGH RISK'), findsOneWidget);
  });

  testWidgets('FloatingAlertPopup renders actions and dismisses', (tester) async {
    var dismissed = false;
    var allowed = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FloatingAlertPopup(
            title: 'Microphone Active',
            subtitle: 'unknown_app.exe is using your mic',
            severity: 'warning',
            icon: Icons.mic_rounded,
            onAllow: () => allowed = true,
            onDismiss: () => dismissed = true,
          ),
        ),
      ),
    );
    expect(find.text('Microphone Active'), findsOneWidget);
    await tester.tap(find.text('Allow App'));
    await tester.tap(find.text('Dismiss'));
    expect(allowed, isTrue);
    expect(dismissed, isTrue);
  });
}
