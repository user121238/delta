import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/ui/trends_page.dart';

void main() {
  testWidgets('TrendsPage renders macro strip and daily calories cleanly', (tester) async {
    const snapshot = TrendsSnapshot(
      today: DailySummary(
        date: '2026-12-18',
        intakeKcal: 1032,
        proteinG: 62.5,
        carbsG: 110,
        fatG: 34,
        workoutKcal: 405,
        budgetKcal: 2102,
        remainingKcal: 1070,
        weightJin: 140.5,
        movingAvg7Jin: 140.8,
        hasHighSodium: false,
        draftCount: 0,
      ),
      weightPoints: [
        WeightPoint(date: '2026-12-17', weightJin: 140.8, movingAvg7Jin: 140.8),
        WeightPoint(date: '2026-12-18', weightJin: 140.5, movingAvg7Jin: 140.65),
      ],
      calorieDays: [
        CalorieDay(date: '2026-12-18', intakeKcal: 1032, workoutKcal: 405, budgetKcal: 1900),
      ],
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: TrendsPage(trends: snapshot, targetWeightJin: 132),
        ),
      ),
    );

    expect(find.text('1032'), findsOneWidget);
    expect(find.text('405'), findsOneWidget);
    expect(find.text('蛋白质 62.5g'), findsOneWidget);
  });
}
