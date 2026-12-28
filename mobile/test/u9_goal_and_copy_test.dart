import 'dart:io';
import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/data/media_store.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/models/voice_persona.dart';
import 'package:delta_mobile/ui/lite/lite_today_page.dart';
import 'package:delta_mobile/ui/lite/lite_trends_page.dart';
import 'package:delta_mobile/ui/settings/personal_goal_page.dart';
import 'package:delta_mobile/ui/trends_page.dart';
import 'package:delta_mobile/ui/widgets/delta_scene_backdrop.dart';
import 'package:delta_mobile/ui/widgets/shared_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Widget _wrap({
  required DeltaThemeStyle style,
  required bool isDark,
  required Widget child,
}) {
  setDeltaPalette(style: style, isDark: isDark);
  final palette = DeltaPalette.resolve(style: style, isDark: isDark);
  return MaterialApp(
    theme: ThemeData(
      brightness: isDark ? Brightness.dark : Brightness.light,
      useMaterial3: true,
      extensions: [palette],
    ),
    home: DeltaPrefsScope(
      themeStyle: style,
      isDark: isDark,
      weightUnit: 'jin',
      fontScale: 1.0,
      child: child,
    ),
  );
}

void main() {
  sqfliteFfiInit();

  testWidgets('LiteTrendsPage unconfirmed target badge is clickable and opens goal page', (tester) async {
    var tapped = 0;
    final trends = TrendsSnapshot(
      today: const DailySummary(
        date: '2026-12-28',
        intakeKcal: 1200,
        proteinG: 80,
        carbsG: 120,
        fatG: 40,
        workoutKcal: 0,
        budgetKcal: 0,
        remainingKcal: 0,
        weightJin: 138.2,
        movingAvg7Jin: null,
        hasHighSodium: false,
        draftCount: 0,
      ),
      weightPoints: const [
        WeightPoint(date: '2026-12-28', weightJin: 138.2, movingAvg7Jin: null),
      ],
      calorieDays: const [],
    );

    await tester.pumpWidget(_wrap(
      style: DeltaThemeStyle.shanlan,
      isDark: false,
      child: Scaffold(
        body: LiteTrendsPage(
          trends: trends,
          entries: const [],
          profile: const UserProfile.unconfigured(),
          voiceStyle: VoiceStyle.warm,
          onVoiceStyleChanged: (_) {},
          onOpenAsk: () {},
          onOpenGoal: () => tapped++,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final btn = find.byKey(const ValueKey('trend-open-goal-btn'));
    expect(btn, findsOneWidget);
    expect(find.text('均线待累积 ⓘ'), findsOneWidget);
    await tester.tap(btn);
    await tester.pumpAndSettle();
    expect(tapped, 1);
  });

  testWidgets('LiteTodayPage budget sheet offers direct goal setup button when budget is unconfirmed', (tester) async {
    final tmp = Directory.systemTemp.createTempSync('delta_u9_lite_');
    final db = (await tester.runAsync(() => AppDb.openAt(
          p.join(tmp.path, 'delta.db'),
          factory: databaseFactoryFfi,
        )))!;
    final media = MediaStore(tmp);
    addTearDown(() async {
      await tester.runAsync(() => db.db.close());
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    final meal = (await tester.runAsync(() => db.insertEntry(
          occurredDate: '2026-12-28',
          occurredAt: '2026-12-28T08:00:00',
          kind: EntryKinds.meal,
          rawText: '早餐',
          summary: '燕麦牛奶',
          mediaUrls: const [],
          payload: {'kcal': 300},
          aiComment: '',
          status: EntryStatuses.confirmed,
        )))!;
    var openedGoal = 0;
    await tester.pumpWidget(_wrap(
      style: DeltaThemeStyle.chestnut,
      isDark: false,
      child: Scaffold(
        body: LiteTodayPage(
          db: db,
          media: media,
          entries: [meal],
          profile: const UserProfile.unconfigured(),
          bodyTags: const {},
          bodyTagOptions: kBodyStateTags,
          dailyWeather: const {},
          dailyPoemEnabled: false,
          selectedDate: '2026-12-28',
          onSelectDate: (_) {},
          calendarMonth: DateTime(2026, 12),
          onChangeCalendarMonth: (_) {},
          voiceStyle: VoiceStyle.warm,
          onVoiceStyleChanged: (_) {},
          onOpenAsk: () {},
          onOpenGoal: () => openedGoal++,
          onRefresh: () async {},
          onToast: (_) {},
          todayProvider: () => '2026-12-28',
          nowProvider: () => DateTime(2026, 12, 28, 12, 0),
        ),
      ),
    ));
    await tester.pumpAndSettle();

    await tester.tap(find.text('预算待确认').first);
    await tester.pumpAndSettle();

    final goalBtn = find.byKey(const ValueKey('lite-budget-sheet-open-goal-btn'));
    expect(goalBtn, findsOneWidget);
    await tester.tap(goalBtn);
    await tester.pumpAndSettle();
    expect(openedGoal, 1);
  });

  testWidgets('PersonalGoalSubPage highlights missing targetWeight even when budget is confirmed', (tester) async {
    final tmp = Directory.systemTemp.createTempSync('delta_u9_goal_');
    final db = (await tester.runAsync(() => AppDb.openAt(
          p.join(tmp.path, 'delta.db'),
          factory: databaseFactoryFfi,
        )))!;
    addTearDown(() async {
      await tester.runAsync(() => db.db.close());
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    for (final isDark in const [false, true]) {
      await tester.pumpWidget(_wrap(
        style: DeltaThemeStyle.shanlan,
        isDark: isDark,
        child: PersonalGoalSubPage(
          db: db,
          initialProfile: const UserProfile(
            dailyCalorieBudget: 1600,
            budgetConfirmed: true,
            targetWeightConfirmed: false,
          ),
          latestWeightJin: 138.2,
          onSaved: () {},
        ),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const ValueKey('personal-goal-pending-banner')), findsOneWidget);
      expect(find.text('目标体重尚未设置'), findsOneWidget);
      expect(find.text('设置目标体重'), findsOneWidget);
    }
  });

  testWidgets('TrendsPage nutrition card links directly to PersonalGoalSubPage when macro goals are unconfirmed', (tester) async {
    var opened = 0;
    final trends = TrendsSnapshot(
      today: const DailySummary(
        date: '2026-12-28',
        intakeKcal: 600,
        proteinG: 30,
        carbsG: 60,
        fatG: 20,
        workoutKcal: 0,
        budgetKcal: 0,
        remainingKcal: 0,
        weightJin: 138.2,
        movingAvg7Jin: null,
        hasHighSodium: false,
        draftCount: 0,
        hasAnyKnownProtein: true,
        hasAnyKnownCarbs: true,
        hasAnyKnownFat: true,
      ),
      weightPoints: const [],
      calorieDays: const [],
    );

    await tester.pumpWidget(_wrap(
      style: DeltaThemeStyle.shanlan,
      isDark: false,
      child: Scaffold(
        body: TrendsPage(
          trends: trends,
          targetWeightJin: 136,
          profile: const UserProfile.unconfigured(),
          onOpenGoal: () => opened++,
        ),
      ),
    ));
    await tester.pumpAndSettle();

    final link = find.byKey(const ValueKey('trends-nutrition-open-goal-btn'));
    await tester.scrollUntilVisible(
      link,
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(link, findsOneWidget);
    expect(find.textContaining('确认预算或自定义'), findsOneWidget);
    await tester.tap(link);
    await tester.pumpAndSettle();
    expect(opened, 1);
  });

  testWidgets('PersonalGoalSubPage marks derived macros as 待确认 until budget is confirmed', (tester) async {
    final tmp = Directory.systemTemp.createTempSync('delta_u9_macro_');
    final db = (await tester.runAsync(() => AppDb.openAt(
          p.join(tmp.path, 'delta.db'),
          factory: databaseFactoryFfi,
        )))!;
    addTearDown(() async {
      await tester.runAsync(() => db.db.close());
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    await tester.pumpWidget(_wrap(
      style: DeltaThemeStyle.shanlan,
      isDark: false,
      child: PersonalGoalSubPage(
        db: db,
        initialProfile: const UserProfile.unconfigured(),
        onSaved: () {},
      ),
    ));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(
      find.text('三大营养素目标（确认预算后生效）'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('三大营养素目标（确认预算后生效）'), findsOneWidget);
    expect(find.textContaining('待确认（约 '), findsNWidgets(3));
  });

  testWidgets('DeltaMacroCard honors budget-derived goals and links to goal page when unconfirmed', (tester) async {
    const energy = DailyEnergySummary(
      date: '2026-12-28',
      baseBudgetKcal: 1600,
      workoutKcal: 0,
      exerciseBonusKcal: 0,
      effectiveBudgetKcal: 1600,
      intakeKcal: 600,
      remainingKcal: 1000,
      confirmedMealCount: 1,
      hasConfirmedMeal: true,
      hasUnknownMealEnergy: false,
      hasPendingMeal: false,
    );

    // 1. Confirmed budget WITHOUT manual macro overrides must still use derived goals!
    await tester.pumpWidget(_wrap(
      style: DeltaThemeStyle.shanlan,
      isDark: false,
      child: const Scaffold(
        body: DeltaMacroCard(
          energy: energy,
          proteinG: 50,
          carbsG: 90,
          fatG: 20,
          profile: UserProfile(
            dailyCalorieBudget: 1600,
            budgetConfirmed: true,
          ),
        ),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('未设目标'), findsNothing);
    expect(find.textContaining('100g'), findsOneWidget);

    // 2. Unconfirmed profile shows clickable link to goal page.
    var opened = 0;
    await tester.pumpWidget(_wrap(
      style: DeltaThemeStyle.shanlan,
      isDark: false,
      child: Scaffold(
        body: DeltaMacroCard(
          energy: energy,
          proteinG: 50,
          carbsG: 90,
          fatG: 20,
          profile: const UserProfile.unconfigured(),
          onOpenGoal: () => opened++,
        ),
      ),
    ));
    await tester.pumpAndSettle();
    final btn = find.byKey(const ValueKey('home-macro-open-goal-btn'));
    expect(btn, findsOneWidget);
    await tester.tap(btn);
    await tester.pumpAndSettle();
    expect(opened, 1);
  });
}
