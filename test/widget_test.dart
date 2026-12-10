import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sixer/main.dart';

void main() {
  testWidgets('Dashboard card shows its title and responds to taps',
      (WidgetTester tester) async {
    var tapped = false;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DashboardCard(
            title: 'Live Scoring',
            subtitle: 'Start or score a cricket match',
            icon: Icons.sports_cricket,
            color: Colors.green,
            onTap: () => tapped = true,
          ),
        ),
      ),
    );

    expect(find.text('Live Scoring'), findsOneWidget);
    expect(find.text('Start or score a cricket match'), findsOneWidget);

    await tester.tap(find.byType(ListTile));
    await tester.pump();

    expect(tapped, isTrue);
  });
}
