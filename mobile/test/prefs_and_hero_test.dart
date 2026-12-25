import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/data/solar_terms.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/ui/timeline/hero_band.dart';
import 'package:delta_mobile/ui/timeline/timeline_models.dart';
import 'package:delta_mobile/ui/widgets/shared_widgets.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
  });

  tearDown(() {
    setDeltaWeightUnit('jin');
  });

  test('AppDb persists and clamps font_scale and weight_unit safely', () async {
    final tmpDir = Directory.systemTemp.createTempSync('delta_prefs_test_');
    final db = await AppDb.openAt(
      p.join(tmpDir.path, 'delta.db'),
      factory: databaseFactoryFfi,
    );

    expect(await db.getFontScaleSetting(), 1.0);
    expect(await db.getWeightUnitSetting(), 'jin');

    await db.saveFontScaleSetting(1.25);
    expect(await db.getFontScaleSetting(), 1.25);

    await db.saveFontScaleSetting(9.99);
    expect(await db.getFontScaleSetting(), 1.40);

    await db.saveFontScaleSetting(0.2);
    expect(await db.getFontScaleSetting(), 0.85);

    await db.saveWeightUnitSetting('kg');
    expect(await db.getWeightUnitSetting(), 'kg');

    await db.saveWeightUnitSetting('lbs');
    expect(await db.getWeightUnitSetting(), 'jin');

    await db.db.close();
    if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
  });

  test('weight unit helpers convert accurately between jin and kg', () {
    setDeltaWeightUnit('jin');
    expect(isWeightUnitKg, isFalse);
    expect(weightUnitLabel, '斤');
    expect(formatWeight(140.5), '140.5 斤');
    expect(formatWeightDeltaNum(-0.6), '0.6');
    expect(displayWeightToJin(140.5), 140.5);

    setDeltaWeightUnit('kg');
    expect(isWeightUnitKg, isTrue);
    expect(weightUnitLabel, 'kg');
    expect(jinToDisplayWeight(140.0), 70.0);
    expect(displayWeightToJin(70.25), 140.5);
    expect(formatWeight(140.5), '70.3 kg');
    expect(formatWeightDeltaNum(-0.6), '0.3');
  });

  testWidgets('HeroBand avoids overflow at 360px width + 1.38x font scale and shows tooltips', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final workout = EntryItem(
      id: 99,
      occurredDate: localTodayIso(),
      occurredAt: '${localTodayIso()}T07:30:00',
      kind: EntryKinds.workout,
      rawText: '晨骑',
      mediaUrls: const [],
      summary: '早高峰通勤骑行',
      payload: const {'active_kcal': 405, 'distance_km': 13.2},
      aiComment: '',
      status: EntryStatuses.confirmed,
      createdAt: '${localTodayIso()}T07:30:00',
    );
    final rollup = DayRollup(
      intakeKcal: 1032,
      burnKcal: 405,
      weightJin: 140.5,
      weightDelta: -0.4,
      workoutEntry: workout,
      entryCount: 3,
    );
    final today = localTodayIso();

    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          tooltipTheme: const TooltipThemeData(showDuration: Duration(seconds: 4)),
        ),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.38)),
          child: child ?? const SizedBox.shrink(),
        ),
        home: Scaffold(
          body: Builder(
            builder: (ctx) => SizedBox(
              height: HeroBand.preferredHeight(ctx, hasWeight: true),
              child: HeroBand(
                activeDateKey: today,
                today: today,
                rollup: rollup,
                profile: const UserProfile(dailyCalorieBudget: 1900, exerciseBonusRatio: 0.5),
                displayWeight: 140.5,
                displayDelta: -0.4,
                dayTags: const ['晚睡', '酸痛'],
                tagOptions: const ['晚睡', '酸痛', '偏咸', '聚餐', '恢复良好'],
                onToggleTag: (_) {},
                weather: DailyWeather(
                  date: today,
                  condition: WeatherConditions.cloudy,
                  label: '局部多云',
                  tempCurrent: 12,
                  tempMin: 9,
                  tempMax: 18,
                  isManual: false,
                  updatedAt: '${today}T08:00:00',
                ),
                solarTerm: getSolarTermForIsoDate('2026-12-22'),
                onTapDate: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);

    // Tap remaining kcal area -> shows budget/intake/burn tooltip
    await tester.tap(find.textContaining('今日剩余热量额度'));
    await tester.pumpAndSettle();
    expect(find.textContaining('有效预算 2,103 kcal'), findsOneWidget);
    expect(find.textContaining('摄入 1,032 kcal · 运动 405 kcal'), findsOneWidget);

    // Tap progress ring -> shows percentage explanation tooltip
    await tester.tap(find.text('49%'));
    await tester.pumpAndSettle();
    expect(find.textContaining('已摄入占今日有效预算的比例'), findsOneWidget);
  });
}
