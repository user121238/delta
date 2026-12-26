import 'dart:convert';
import 'dart:io';

import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/data/media_store.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/models/voice_persona.dart';
import 'package:delta_mobile/services/ai_client.dart';
import 'package:delta_mobile/ui/chat_page.dart';
import 'package:delta_mobile/ui/lite/lite_today_page.dart';
import 'package:delta_mobile/ui/lite/lite_trends_page.dart';
import 'package:delta_mobile/ui/timeline/hero_band.dart';
import 'package:delta_mobile/ui/timeline/month_calendar_overlay.dart';
import 'package:delta_mobile/ui/timeline/timeline_models.dart';
import 'package:delta_mobile/ui/trends_page.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _date = '2024-01-20';
const _previousDate = '2024-01-19';
const _profile = UserProfile(dailyCalorieBudget: 1900, exerciseBonusRatio: 0.5);

void main() {
  sqfliteFfiInit();

  Future<AppDb> openDb() =>
      AppDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);

  Future<EntryItem> addMeal(
    AppDb db, {
    String date = _date,
    String time = '12:00:00',
    int? kcal,
    String status = EntryStatuses.confirmed,
    String summary = '合成餐食',
  }) {
    final payload = <String, dynamic>{
      'protein_g': 20.0,
      'carbs_g': 40.0,
      'fat_g': 10.0,
    };
    if (kcal != null) payload['kcal'] = kcal;
    return db.insertEntry(
      occurredDate: date,
      occurredAt: '${date}T$time',
      kind: EntryKinds.meal,
      rawText: summary,
      mediaUrls: const [],
      summary: summary,
      payload: payload,
      aiComment: '',
      status: status,
    );
  }

  Future<EntryItem> addWorkout(
    AppDb db, {
    String date = _date,
    int activeKcal = 400,
    String summary = '合成运动',
  }) {
    return db.insertEntry(
      occurredDate: date,
      occurredAt: '${date}T18:00:00',
      kind: EntryKinds.workout,
      rawText: summary,
      mediaUrls: const [],
      summary: summary,
      payload: {'active_kcal': activeKcal},
      aiComment: '',
      status: EntryStatuses.confirmed,
    );
  }

  Future<EntryItem> addMealPayload(
    AppDb db, {
    required Map<String, dynamic> payload,
    String date = _date,
    String time = '12:00:00',
    String status = EntryStatuses.confirmed,
    String summary = '原始载荷餐食',
  }) {
    return db.insertEntry(
      occurredDate: date,
      occurredAt: '${date}T$time',
      kind: EntryKinds.meal,
      rawText: summary,
      mediaUrls: const [],
      summary: summary,
      payload: payload,
      aiComment: '',
      status: status,
    );
  }

  Future<EntryItem> addPendingEntry(
    AppDb db, {
    required String kind,
    required String summary,
    Map<String, dynamic> payload = const {},
    String date = _date,
    String status = EntryStatuses.pendingAi,
  }) {
    return db.insertEntry(
      occurredDate: date,
      occurredAt: '${date}T09:00:00',
      kind: kind,
      rawText: summary,
      mediaUrls: const [],
      summary: summary,
      payload: payload,
      aiComment: '',
      status: status,
    );
  }

  Future<EntryItem> addWeight(
    AppDb db, {
    String date = _date,
    double jin = 140.0,
  }) {
    return db.insertEntry(
      occurredDate: date,
      occurredAt: '${date}T07:00:00',
      kind: EntryKinds.weight,
      rawText: '$jin斤',
      mediaUrls: const [],
      summary: '晨重 $jin 斤',
      payload: {'jin': jin},
      aiComment: '',
      status: EntryStatuses.confirmed,
    );
  }

  Future<void> setLargeViewport(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  Future<void> pumpLiteTrends(
    WidgetTester tester,
    TrendsSnapshot trends,
    List<EntryItem> entries, {
    VoiceStyle voiceStyle = VoiceStyle.plain,
  }) async {
    await setLargeViewport(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LiteTrendsPage(
            trends: trends,
            entries: entries,
            profile: _profile,
            voiceStyle: voiceStyle,
            onVoiceStyleChanged: (_) {},
            onOpenAsk: () {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pumpFullTrends(
    WidgetTester tester,
    TrendsSnapshot trends,
  ) async {
    await setLargeViewport(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TrendsPage(
            trends: trends,
            targetWeightJin: 132,
            dailyBudgetKcal: 1900,
            profile: _profile,
            windowDays: 30,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pumpHeroBand(
    WidgetTester tester,
    List<EntryItem> entries,
  ) async {
    final rollups = computeDailyRollups(entries, profile: _profile);
    await setLargeViewport(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => SizedBox(
              height: HeroBand.preferredHeight(ctx),
              child: HeroBand(
                activeDateKey: _date,
                today: _date,
                rollup: rollups[_date] ?? const DayRollup(),
                profile: _profile,
                dayTags: const [],
                onToggleTag: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  TrendsSnapshot snapshotWith(DailyEnergySummary energy) {
    return TrendsSnapshot(
      today: DailySummary(
        date: energy.date,
        intakeKcal: energy.intakeKcal,
        proteinG: energy.hasConfirmedMeal ? 20 : 0,
        carbsG: energy.hasConfirmedMeal ? 40 : 0,
        fatG: energy.hasConfirmedMeal ? 10 : 0,
        workoutKcal: energy.workoutKcal,
        budgetKcal: energy.effectiveBudgetKcal ?? 0,
        remainingKcal: energy.remainingKcal ?? 0,
        weightJin: null,
        movingAvg7Jin: null,
        hasHighSodium: false,
        draftCount: 0,
        energy: energy,
      ),
      weightPoints: const [],
      calorieDays: [
        CalorieDay(
          date: energy.date,
          intakeKcal: energy.intakeKcal,
          workoutKcal: energy.workoutKcal,
          budgetKcal: energy.effectiveBudgetKcal ?? 0,
          energy: energy,
        ),
      ],
    );
  }

  Future<void> pumpLiteToday(
    WidgetTester tester,
    AppDb db,
    MediaStore media,
    List<EntryItem> entries, {
    VoiceStyle voiceStyle = VoiceStyle.plain,
    void Function(String message)? onToast,
    Future<void> Function()? onRefresh,
    UserProfile profile = _profile,
    String selectedDate = _date,
  }) async {
    await setLargeViewport(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: LiteTodayPage(
            db: db,
            media: media,
            entries: entries,
            profile: profile,
            bodyTags: const {},
            bodyTagOptions: kBodyStateTags,
            dailyWeather: const {},
            dailyPoemEnabled: false,
            selectedDate: selectedDate,
            onSelectDate: (_) {},
            calendarMonth: DateTime(2024, 1),
            onChangeCalendarMonth: (_) {},
            voiceStyle: voiceStyle,
            onVoiceStyleChanged: (_) {},
            onOpenAsk: () {},
            onRefresh: onRefresh ?? () async {},
            onToast: onToast ?? (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'R01 empty database has no dietary evaluation or calm-day claim',
    (tester) async {
      final db = (await tester.runAsync(openDb))!;
      addTearDown(() async => tester.runAsync(() => db.db.close()));
      final trends = (await tester.runAsync(() => db.getTrends(_date)))!;
      final entries = (await tester.runAsync(() => db.getEntries()))!;

      await pumpLiteTrends(tester, trends, entries);

      expect(find.textContaining('7 天里'), findsNothing);
      expect(find.textContaining('从容'), findsNothing);
      expect(find.textContaining('尚无饮食记录'), findsWidgets);
      expect(find.textContaining('不计算剩余'), findsWidgets);
      expect(find.byKey(const ValueKey('lite-intake-$_date')), findsNothing);

      await pumpFullTrends(tester, trends);
      expect(find.byKey(const ValueKey('full-intake-$_date')), findsNothing);
    },
  );

  testWidgets('R01 weight-only keeps weight and gives no dietary evaluation', (
    tester,
  ) async {
    final db = (await tester.runAsync(openDb))!;
    addTearDown(() async => tester.runAsync(() => db.db.close()));
    await tester.runAsync(() => addWeight(db));
    final trends = (await tester.runAsync(() => db.getTrends(_date)))!;
    final entries = (await tester.runAsync(() => db.getEntries()))!;

    await pumpLiteTrends(tester, trends, entries);

    expect(trends.weightPoints, hasLength(1));
    expect(trends.weightPoints.single.weightJin, 140.0);
    expect(find.textContaining('7 天里'), findsNothing);
    expect(find.textContaining('从容'), findsNothing);
    expect(find.textContaining('尚无饮食记录'), findsWidgets);
    expect(find.textContaining('140.0 斤'), findsWidgets);
    await pumpLiteTrends(tester, trends, entries, voiceStyle: VoiceStyle.buddy);
    final weightOnlyLetter = tester
        .widget<Text>(find.byKey(const ValueKey('weekly-letter')))
        .data!;
    expect(weightOnlyLetter, contains('没有运动记录'));
    expect(weightOnlyLetter, contains('没有饮食记录'));
    expect(weightOnlyLetter, isNot(contains('这周有运动记录')));

    await pumpFullTrends(tester, trends);
    expect(find.byKey(const ValueKey('full-intake-$_date')), findsNothing);
    expect(find.textContaining('晨重'), findsWidgets);
  });

  testWidgets(
    'R01 workout-only leaves intake bar empty and keeps workout visible',
    (tester) async {
      final db = (await tester.runAsync(openDb))!;
      addTearDown(() async => tester.runAsync(() => db.db.close()));
      await tester.runAsync(() => addWorkout(db));
      final trends = (await tester.runAsync(() => db.getTrends(_date)))!;
      final entries = (await tester.runAsync(() => db.getEntries()))!;

      await pumpLiteTrends(tester, trends, entries);

      expect(trends.today.workoutKcal, 400);
      expect(find.byKey(const ValueKey('lite-intake-$_date')), findsNothing);
      expect(find.byKey(const ValueKey('lite-workout-$_date')), findsOneWidget);
      expect(find.textContaining('运动消耗 400 kcal'), findsWidgets);
      expect(find.textContaining('从容'), findsNothing);

      await pumpFullTrends(tester, trends);
      expect(find.byKey(const ValueKey('full-intake-$_date')), findsNothing);
      expect(find.byKey(const ValueKey('full-workout-$_date')), findsOneWidget);
    },
  );

  testWidgets(
    'R01 pending and draft meals do not enter intake or calm denominator',
    (tester) async {
      final db = (await tester.runAsync(openDb))!;
      addTearDown(() async => tester.runAsync(() => db.db.close()));
      await tester.runAsync(() async {
        await addMeal(
          db,
          kcal: 500,
          status: EntryStatuses.pendingAi,
          summary: '待整理午餐',
        );
        await addMeal(
          db,
          kcal: 600,
          status: EntryStatuses.draft,
          summary: '草稿晚餐',
        );
      });
      final trends = (await tester.runAsync(() => db.getTrends(_date)))!;
      final entries = (await tester.runAsync(() => db.getEntries()))!;

      await pumpLiteTrends(tester, trends, entries);

      expect(trends.today.intakeKcal, 0);
      expect(find.textContaining('从容'), findsNothing);
      expect(find.textContaining('7 天里'), findsNothing);
      expect(find.textContaining('尚无饮食记录'), findsWidgets);
      expect(find.byKey(const ValueKey('lite-intake-$_date')), findsNothing);

      await pumpFullTrends(tester, trends);
      expect(find.byKey(const ValueKey('full-intake-$_date')), findsNothing);
    },
  );

  test('R01 weekly letter in all tones stays factual for empty records', () {
    for (final style in VoiceStyle.values) {
      final persona = VoicePersona(style);
      final emptyLetter = persona.weeklyLetter(
        workoutKm7: 0,
        workoutCount7: 0,
        highSodiumDays7: 0,
        dietRecordedDays7: 0,
      );
      expect(emptyLetter, contains('没有运动记录'));
      expect(emptyLetter, contains('没有饮食记录'));
      expect(emptyLetter, isNot(contains('这周有运动记录')));
      expect(emptyLetter, isNot(contains('过关')));
      expect(emptyLetter, isNot(contains('缺口')));
      expect(emptyLetter, isNot(contains('出勤')));
      expect(emptyLetter, isNot(contains('坚持记录')));
    }
  });

  test('R01 weekly letter in all tones stays factual for a single meal', () {
    for (final style in VoiceStyle.values) {
      final persona = VoicePersona(style);
      final singleMealLetter = persona.weeklyLetter(
        workoutKm7: 0,
        workoutCount7: 0,
        highSodiumDays7: 0,
        dietRecordedDays7: 1,
      );
      expect(singleMealLetter, contains('1 天'));
      expect(singleMealLetter, contains('按已记内容估算'));
      expect(singleMealLetter, isNot(contains('过关')));
      expect(singleMealLetter, isNot(contains('缺口')));
      expect(singleMealLetter, isNot(contains('出勤')));
      expect(singleMealLetter, isNot(contains('目标真不远')));
      expect(singleMealLetter, isNot(contains('继续这么稳')));
      expect(singleMealLetter, isNot(contains('保持记录连续性')));

      final unknownLetter = persona.weeklyLetter(
        workoutKm7: 0,
        workoutCount7: 0,
        highSodiumDays7: 0,
        dietRecordedDays7: 1,
        hasUnknownMealEnergy7: true,
      );
      expect(unknownLetter, contains('1 天'));
      expect(unknownLetter, contains('热量待补充'));
      expect(unknownLetter, contains('已知小计'));
      expect(unknownLetter, isNot(contains('过关')));
      expect(unknownLetter, isNot(contains('缺口')));

      final overLetter = persona.weeklyLetter(
        workoutKm7: 0,
        workoutCount7: 0,
        highSodiumDays7: 0,
        dietRecordedDays7: 1,
        overBudgetDays7: 1,
      );
      expect(overLetter, contains('1 天'));
      expect(overLetter, contains('超出有效预算'));
      expect(overLetter, isNot(contains('过关')));
      expect(overLetter, isNot(contains('缺口')));
    }
  });

  testWidgets(
    'R01 single unknown or over-budget meal weekly letter does not claim a gap or pass',
    (tester) async {
      final unknownEnergy = DailyEnergySummary.fromTotals(
        date: _date,
        baseBudgetKcal: 1900,
        exerciseBonusRatio: 0.5,
        workoutKcal: 0,
        knownIntakeKcal: 0,
        confirmedMealCount: 1,
        hasConfirmedMeal: true,
        hasUnknownMealEnergy: true,
      );
      final overEnergy = DailyEnergySummary.fromTotals(
        date: _date,
        baseBudgetKcal: 1900,
        exerciseBonusRatio: 0.0,
        workoutKcal: 0,
        knownIntakeKcal: 2000,
        confirmedMealCount: 1,
        hasConfirmedMeal: true,
      );
      for (final snapshot in [
        snapshotWith(unknownEnergy),
        snapshotWith(overEnergy),
      ]) {
        await pumpLiteTrends(
          tester,
          snapshot,
          const [],
          voiceStyle: VoiceStyle.coach,
        );
        expect(find.textContaining('保持当前出勤和缺口'), findsNothing);
        expect(find.textContaining('整体算你过了'), findsNothing);
        expect(find.textContaining('过关'), findsNothing);
      }
    },
  );

  testWidgets(
    'R01 explicit non-meal pending stays neutral while unclassified pending can be a meal',
    (tester) async {
      final db = (await tester.runAsync(openDb))!;
      addTearDown(() async => tester.runAsync(() => db.db.close()));
      await tester.runAsync(() async {
        await addPendingEntry(
          db,
          kind: EntryKinds.weight,
          summary: '待整理晨重',
          payload: {'jin': 140},
        );
        await addPendingEntry(
          db,
          kind: EntryKinds.workout,
          summary: '待整理运动',
          payload: {'active_kcal': 300},
        );
      });
      var trends = (await tester.runAsync(() => db.getTrends(_date)))!;
      var entries = (await tester.runAsync(() => db.getEntries()))!;
      expect(trends.today.energy!.hasPendingMeal, isFalse);
      await pumpHeroBand(tester, entries);
      expect(find.text('未记录饮食'), findsOneWidget);
      expect(find.textContaining('饮食记录待确认'), findsNothing);

      await tester.runAsync(() async {
        await addPendingEntry(db, kind: EntryKinds.note, summary: '午餐面条');
      });
      trends = (await tester.runAsync(() => db.getTrends(_date)))!;
      entries = (await tester.runAsync(() => db.getEntries()))!;
      expect(trends.today.energy!.hasPendingMeal, isTrue);
      await pumpHeroBand(tester, entries);
      expect(find.text('饮食待确认'), findsOneWidget);
      expect(find.textContaining('饮食记录待确认'), findsOneWidget);
    },
  );

  test(
    'R02 database and pre-send local AI summary use effective budget 2100 and remaining 100',
    () async {
      final db = await openDb();
      addTearDown(db.db.close);
      await db.saveProfile(_profile);
      await addMeal(db, kcal: 2000);
      await addWorkout(db, activeKcal: 400);

      final trends = await db.getTrends(_date);
      expect(trends.today.intakeKcal, 2000);
      expect(trends.today.workoutKcal, 400);
      expect(trends.today.budgetKcal, 2100);
      expect(trends.today.remainingKcal, 100);

      final snapshot = await db.buildDynamicContextSnapshot(_date);
      expect(snapshot, contains('有效预算 2100 kcal'));
      expect(snapshot, contains('剩余额度 100 kcal'));
      expect(snapshot, contains('按已记内容估算'));
      expect(snapshot, contains('按当前设置回算'));

      final nextMeal = AiClient.buildNextMealPrompt(
        hour: 12,
        summary: trends.today,
        profile: _profile,
        todayTags: const [],
        todayWeather: null,
      );
      expect(nextMeal, contains('已记小计 2,000 kcal'));
      expect(nextMeal, contains('有效预算 2,100 kcal'));
      expect(nextMeal, contains('剩余热量额度：100 kcal'));
    },
  );

  testWidgets('R02 full mode HeroBand, TrendsPage, and month calendar agree', (
    tester,
  ) async {
    final db = (await tester.runAsync(openDb))!;
    addTearDown(() async => tester.runAsync(() => db.db.close()));
    await tester.runAsync(() async {
      await db.saveProfile(_profile);
      await addMeal(db, kcal: 2000);
      await addWorkout(db, activeKcal: 400);
    });
    final entries = (await tester.runAsync(() => db.getEntries()))!;
    final trends = (await tester.runAsync(() => db.getTrends(_date)))!;
    final rollups = computeDailyRollups(entries);
    await setLargeViewport(tester);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => SizedBox(
              height: HeroBand.preferredHeight(ctx, hasWorkout: true),
              child: HeroBand(
                activeDateKey: _date,
                today: _date,
                rollup: rollups[_date]!,
                profile: _profile,
                dayTags: const [],
                onToggleTag: (_) {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('100'), findsOneWidget);
    expect(find.textContaining('按已记内容估算'), findsOneWidget);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TrendsPage(
            trends: trends,
            targetWeightJin: 132,
            dailyBudgetKcal: 1900,
            profile: _profile,
            windowDays: 30,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('今日预算 2,100 kcal'), findsOneWidget);
    expect(find.text('100'), findsOneWidget);
    expect(find.textContaining('有效预算 2,100'), findsWidgets);

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: ElevatedButton(
                onPressed: () => showMonthCalendarSheet(
                  context: ctx,
                  initialMonth: DateTime(2024, 1),
                  rollups: rollups,
                  dailyWeather: const {},
                  initialSelectedDate: _date,
                  today: _date,
                  onChangeCalendarMonth: (_) {},
                  onSelectDate: (_) {},
                ),
                child: const Text('打开月历'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('打开月历'));
    await tester.pumpAndSettle();
    expect(find.textContaining('有效预算 2,100 kcal'), findsOneWidget);
    expect(find.textContaining('剩余 100 kcal'), findsOneWidget);
    expect(find.textContaining('按已记内容估算'), findsOneWidget);
  });

  testWidgets('R02 lite Today and Trends agree with database', (tester) async {
    final db = (await tester.runAsync(openDb))!;
    final tempDir = Directory.systemTemp.createTempSync('delta_d14_lite_');
    final media = MediaStore(tempDir);
    addTearDown(() async {
      await tester.runAsync(() => db.db.close());
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });
    await tester.runAsync(() async {
      await db.saveProfile(_profile);
      await addMeal(db, kcal: 2000);
      await addWorkout(db, activeKcal: 400);
    });
    final entries = (await tester.runAsync(() => db.getEntries()))!;
    final trends = (await tester.runAsync(() => db.getTrends(_date)))!;

    await pumpLiteToday(tester, db, media, entries);
    expect(find.textContaining('有效预算 2,100'), findsOneWidget);
    expect(find.textContaining('剩余 100'), findsWidgets);
    expect(find.text('有效预算 2,100 · 剩余 100'), findsOneWidget);
    expect(find.textContaining('按已记内容估算'), findsWidgets);
    expect(find.text('按已记内容估算 · 按当前设置回算'), findsOneWidget);

    await pumpLiteTrends(tester, trends, entries);
    expect(find.textContaining('有效预算 2,100 kcal'), findsWidgets);
    expect(find.textContaining('剩余 100 kcal'), findsWidgets);
    expect(find.textContaining('按已记内容估算'), findsWidgets);
    expect(find.textContaining('按当前设置回算'), findsWidgets);
  });

  testWidgets(
    'E2 missing kcal stays pending in Lite row/detail and cannot be saved as zero',
    (tester) async {
      final db = (await tester.runAsync(openDb))!;
      final tempDir = Directory.systemTemp.createTempSync('delta_d14_missing_');
      addTearDown(() async {
        await tester.runAsync(() => db.db.close());
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      await tester.runAsync(() async {
        await addMealPayload(
          db,
          payload: const {'protein_g': 20.0},
          summary: '原始载荷餐食',
        );
      });
      final entries = (await tester.runAsync(() => db.getEntries()))!;
      await pumpLiteToday(tester, db, MediaStore(tempDir), entries);
      expect(find.text('待补充'), findsWidgets);
      expect(find.text('0'), findsNothing);

      await tester.tap(find.text('原始载荷餐食').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('估算热量'), findsOneWidget);
      expect(find.text('待补充'), findsWidgets);
      expect(find.text('0 kcal'), findsNothing);
      await tester.tap(find.text('记住这道菜'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pumpAndSettle();
      final foods = await tester.runAsync(() => db.listCalibratedFoods());
      expect(foods, isEmpty);
    },
  );

  testWidgets(
    'E2 invalid kcal stays pending in Lite row/detail and cannot be saved as zero',
    (tester) async {
      final db = (await tester.runAsync(openDb))!;
      final tempDir = Directory.systemTemp.createTempSync('delta_d14_invalid_');
      addTearDown(() async {
        await tester.runAsync(() => db.db.close());
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      await tester.runAsync(() async {
        await addMealPayload(
          db,
          payload: const {'kcal': 'not-a-number', 'protein_g': 20.0},
          summary: '原始载荷餐食',
        );
      });
      final entries = (await tester.runAsync(() => db.getEntries()))!;
      await pumpLiteToday(tester, db, MediaStore(tempDir), entries);
      expect(find.text('待补充'), findsWidgets);
      expect(find.text('0'), findsNothing);

      await tester.tap(find.text('原始载荷餐食').first);
      await tester.pumpAndSettle();
      expect(find.text('待补充'), findsWidgets);
      expect(find.text('0 kcal'), findsNothing);
      await tester.tap(find.text('记住这道菜'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pumpAndSettle();
      final foods = await tester.runAsync(() => db.listCalibratedFoods());
      expect(foods, isEmpty);
    },
  );

  testWidgets(
    'E1 explicit zero kcal stays valid and can be saved as zero calibration',
    (tester) async {
      final db = (await tester.runAsync(openDb))!;
      final tempDir = Directory.systemTemp.createTempSync('delta_d14_zero_');
      addTearDown(() async {
        await tester.runAsync(() => db.db.close());
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      await tester.runAsync(() async {
        await addMealPayload(
          db,
          payload: const {'kcal': 0, 'protein_g': 0.0},
          summary: '明确零热量',
        );
      });
      final entries = (await tester.runAsync(() => db.getEntries()))!;
      await pumpLiteToday(tester, db, MediaStore(tempDir), entries);
      expect(find.byKey(const ValueKey('home-lite-intake-$_date')), findsOneWidget);
      expect(find.text('0'), findsNWidgets(2));
      expect(find.text('待补充'), findsNothing);

      await tester.tap(find.text('明确零热量').first);
      await tester.pumpAndSettle();
      expect(find.text('0 kcal'), findsOneWidget);
      await tester.tap(find.text('记住这道菜'));
      List<CalibratedFood> foods = const [];
      for (var i = 0; i < 80; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump();
        foods = (await tester.runAsync(() => db.listCalibratedFoods()))!;
        if (foods.isNotEmpty) break;
      }
      await tester.pumpAndSettle();
      expect(foods, hasLength(1));
      expect(foods.single.kcal, 0);
    },
  );

  testWidgets(
    'E2 mixed known 300 plus unknown kcal keeps subtotal and blocks unknown calibration',
    (tester) async {
      final db = (await tester.runAsync(openDb))!;
      final tempDir = Directory.systemTemp.createTempSync('delta_d14_mixed_');
      addTearDown(() async {
        await tester.runAsync(() => db.db.close());
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      await tester.runAsync(() async {
        await addMealPayload(
          db,
          payload: const {'protein_g': 20.0},
          summary: '原始载荷餐食',
        );
        await addMeal(db, kcal: 300, time: '18:00:00', summary: '已知小计');
      });
      final entries = (await tester.runAsync(() => db.getEntries()))!;
      await pumpLiteToday(tester, db, MediaStore(tempDir), entries);
      expect(find.text('待补充'), findsWidgets);
      expect(find.text('300'), findsWidgets);

      await tester.tap(find.text('原始载荷餐食').first);
      await tester.pumpAndSettle();
      expect(find.text('待补充'), findsWidgets);
      await tester.tap(find.text('记住这道菜'));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
      await tester.pumpAndSettle();
      final foods = await tester.runAsync(() => db.listCalibratedFoods());
      expect(foods, isEmpty);
    },
  );

  test(
    'E2 partner quick capture fallback and both pre-send prompts distinguish overage, zero, and unknown',
    () async {
      final buddy = const VoicePersona(VoiceStyle.buddy);
      final overReaction = buddy.captureReaction(
        'default',
        remainingKcal: -100,
      );
      expect(overReaction, contains('超出'));
      expect(overReaction, contains('100'));
      expect(overReaction, isNot(contains('剩余 0')));
      expect(overReaction, isNot(contains('还留着约 0')));
      final zeroReaction = buddy.captureReaction('default', remainingKcal: 0);
      expect(zeroReaction, contains('0 kcal'));
      expect(zeroReaction, isNot(contains('超出')));
      final unknownReaction = buddy.captureReaction(
        'default',
        remainingKcal: null,
      );
      expect(unknownReaction, isNot(contains('kcal')));
      expect(unknownReaction, contains('不急着算剩余'));

      final overEnergy = DailyEnergySummary.fromTotals(
        date: _date,
        baseBudgetKcal: 1900,
        exerciseBonusRatio: 0.0,
        workoutKcal: 0,
        knownIntakeKcal: 2000,
        confirmedMealCount: 1,
        hasConfirmedMeal: true,
      );
      final overSummary = snapshotWith(overEnergy).today;
      final nextOver = AiClient.buildNextMealPrompt(
        hour: 12,
        summary: overSummary,
        profile: _profile,
        todayTags: const [],
        todayWeather: null,
      );
      final gapOver = AiClient.buildNutritionGapPrompt(
        summary: overSummary,
        profile: _profile,
      );
      for (final prompt in [nextOver, gapOver]) {
        expect(prompt, contains('超出 100 kcal'));
        expect(prompt, isNot(contains('剩余 -100')));
        expect(prompt, isNot(contains('剩余 0 kcal')));
      }

      final zeroEnergy = DailyEnergySummary.fromTotals(
        date: _date,
        baseBudgetKcal: 1900,
        exerciseBonusRatio: 0.0,
        workoutKcal: 0,
        knownIntakeKcal: 1900,
        confirmedMealCount: 1,
        hasConfirmedMeal: true,
      );
      final zeroSummary = snapshotWith(zeroEnergy).today;
      final nextZero = AiClient.buildNextMealPrompt(
        hour: 12,
        summary: zeroSummary,
        profile: _profile,
        todayTags: const [],
        todayWeather: null,
      );
      final gapZero = AiClient.buildNutritionGapPrompt(
        summary: zeroSummary,
        profile: _profile,
      );
      expect(nextZero, contains('剩余热量额度：0 kcal'));
      expect(gapZero, contains('剩余额度：0 kcal'));
      expect(nextZero, isNot(contains('超出')));
      expect(gapZero, isNot(contains('超出')));

      final unknownEnergy = DailyEnergySummary.fromTotals(
        date: _date,
        baseBudgetKcal: 1900,
        exerciseBonusRatio: 0.5,
        workoutKcal: 0,
        knownIntakeKcal: 300,
        confirmedMealCount: 1,
        hasConfirmedMeal: true,
        hasUnknownMealEnergy: true,
      );
      final unknownSummary = snapshotWith(unknownEnergy).today;
      final nextUnknown = AiClient.buildNextMealPrompt(
        hour: 12,
        summary: unknownSummary,
        profile: _profile,
        todayTags: const [],
        todayWeather: null,
      );
      final gapUnknown = AiClient.buildNutritionGapPrompt(
        summary: unknownSummary,
        profile: _profile,
      );
      for (final prompt in [nextUnknown, gapUnknown]) {
        expect(prompt, contains('额度：未确定'));
        expect(
          RegExp(r'剩余(?:额度|热量额度)：?\s*[-+]?[\d,]+').hasMatch(prompt),
          isFalse,
        );
      }
    },
  );

  testWidgets(
    'R04 both trend views distinguish raw readings from moving means',
    (tester) async {
      final db = (await tester.runAsync(openDb))!;
      addTearDown(db.db.close);
      final snapshot = (await tester.runAsync(() async {
        await addWeight(db, date: '2024-01-18', jin: 150);
        await addWeight(db, jin: 148);
        return db.getTrends(_date);
      }))!;
      await pumpFullTrends(tester, snapshot);
      expect(find.textContaining('2/7 天'), findsWidgets);
      expect(find.textContaining('拟合速率'), findsNothing);
      expect(find.textContaining('预计'), findsNothing);
      expect(find.text('7日均线'), findsNothing);
      for (final voice in VoiceStyle.values) {
        await pumpLiteTrends(tester, snapshot, const [], voiceStyle: voice);
        expect(find.textContaining('2/7 天'), findsWidgets);
        expect(find.textContaining('晨重'), findsWidgets);
        expect(find.textContaining('均线 '), findsNothing);
        expect(find.textContaining('预计'), findsNothing);
      }
    },
  );

  testWidgets(
    'A05 lite confirm uses the selected unit and cancel leaves the DB unchanged',
    (tester) async {
      final db = (await tester.runAsync(openDb))!;
      addTearDown(db.db.close);
      var saved = false;
      await pumpLiteToday(
        tester,
        db,
        MediaStore(Directory.systemTemp),
        const [],
        onRefresh: () async {
          saved = true;
        },
      );
      for (final accept in [false, true]) {
        await tester.tap(find.textContaining('说一句话').first);
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).last, '105');
        await tester.pump();
        await tester.tap(find.byTooltip('记下来'));
        await tester.pumpAndSettle();
        expect(find.textContaining('105 斤（52.5 kg）'), findsOneWidget);
        await tester.tap(
          find.descendant(
            of: find.byType(AlertDialog),
            matching: find.text(accept ? '确认记录' : '取消'),
          ),
        );
        await tester.pumpAndSettle();
        if (!accept) {
          expect(await tester.runAsync(() => db.getEntries()), isEmpty);
        }
      }
      for (var i = 0; i < 60 && !saved; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      expect(saved, isTrue);
      expect((await tester.runAsync(() => db.getEntries()))!.single.kg, 52.5);
    },
  );

  testWidgets('S1 meal rows distinguish unknown energy and explicit zero', (
    tester,
  ) async {
    final db = (await tester.runAsync(openDb))!;
    addTearDown(db.db.close);
    for (final raw in [null, -1, 'invalid', 0, 300]) {
      final meal = (await tester.runAsync(
        () => addMealPayload(db, payload: {'kcal': ?raw}),
      ))!;
      final known = raw == 0 || raw == 300;
      expect(formatEntryMetric(meal).$1, known ? '$raw kcal' : '待补充');
    }
  });

  testWidgets('S1 linked receipts never label missing energy as zero', (
    tester,
  ) async {
    final db = (await tester.runAsync(openDb))!;
    addTearDown(db.db.close);
    await setLargeViewport(tester);
    final meals = (await tester.runAsync(
      () async => [
        await addMeal(db),
        await addMealPayload(db, payload: {'kcal': 'wrong'}),
        await addMeal(db, kcal: 0),
        await addMeal(db, kcal: 300),
      ],
    ))!;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChatPage(
            db: db,
            media: MediaStore(Directory.systemTemp),
            entries: meals,
            messages: [
              ChatMessageItem(
                id: 1,
                role: 'assistant',
                content: '记录',
                mediaUrls: const [],
                linkedEntryIds: meals.map((e) => e.id).toList(),
                createdAt: '${_date}T12:00:00',
              ),
            ],
            onRefresh: () async {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('待补充'), findsNWidgets(2));
    expect(find.text('0'), findsOneWidget);
    expect(find.text('300'), findsOneWidget);
    expect(find.text('kcal'), findsNWidgets(2));
  });

  testWidgets('S1 energy tooltip distinguishes unknown from known subtotal', (
    tester,
  ) async {
    final db = (await tester.runAsync(openDb))!;
    addTearDown(db.db.close);
    final missing = (await tester.runAsync(() => addMeal(db)))!;
    final meal = (await tester.runAsync(() => addMeal(db, kcal: 300)))!;
    for (final list in [
      [missing],
      [meal, missing],
    ]) {
      await pumpHeroBand(tester, list);
      final tip = tester
          .widgetList<Tooltip>(find.byType(Tooltip))
          .map((e) => e.message ?? '')
          .firstWhere((m) => m.startsWith('有效预算'));
      expect(tip, contains('热量待补充'));
      expect(tip, isNot(contains('摄入 0 kcal')));
      if (list.length > 1) expect(tip, contains('已记小计 300 kcal'));
    }
  });

  test('S1 coffee and exercise fallback never invent calories or credit', () {
    for (final style in VoiceStyle.values) {
      final voice = VoicePersona(style);
      for (final kind in ['coffee', 'run']) {
        final text = voice.captureReaction(kind, remainingKcal: null);
        expect(text, isNot(contains('15 kcal')));
        expect(text, isNot(contains('加了')));
        expect(text, isNot(contains('入账')));
      }
    }
  });

  testWidgets(
    'A02 buddy quick capture with draft and empty reply reports over 100',
    (tester) async {
      final db = (await tester.runAsync(openDb))!;
      final tempDir = Directory.systemTemp.createTempSync('delta_d14_quick_');
      final previousOverrides = HttpOverrides.current;
      HttpOverrides.global = null;
      late HttpServer server;
      await tester.runAsync(() async {
        server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((request) async {
          await utf8.decoder.bind(request).join();
          final content = jsonEncode({
            'reply': '',
            'entries': [
              {
                'occurred_date': _date,
                'occurred_time': '12:00',
                'kind': EntryKinds.meal,
                'summary': '午餐面条',
                'ai_comment': '',
                'payload': {
                  'kcal': 650,
                  'protein_g': 20,
                  'carbs_g': 80,
                  'fat_g': 15,
                },
              },
            ],
          });
          request.response.statusCode = HttpStatus.ok;
          request.response.headers.contentType = ContentType.json;
          request.response.write(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': content},
                },
              ],
            }),
          );
          await request.response.close();
        });
        await db.saveProfile(
          const UserProfile(dailyCalorieBudget: 1900, exerciseBonusRatio: 0.0),
        );
        await db.saveAiConfig(
          AiConfig(
            baseUrl: 'http://127.0.0.1:${server.port}/v1',
            apiKey: 'test-key',
            model: 'mock-model',
          ),
        );
        await db.setNetworkConsent(
          NetworkConsentScopes.aiText('http://127.0.0.1:${server.port}/v1'),
          true,
        );
        await addMeal(db, kcal: 2000);
        await addWorkout(db);
      });
      addTearDown(() async {
        HttpOverrides.global = previousOverrides;
        await tester.runAsync(() async {
          await server.close(force: true);
          await db.db.close();
        });
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final entries = (await tester.runAsync(() => db.getEntries()))!;
      final toasts = <String>[];
      await pumpLiteToday(
        tester,
        db,
        MediaStore(tempDir),
        entries,
        profile: const UserProfile(exerciseBonusRatio: 0),
        voiceStyle: VoiceStyle.buddy,
        onToast: toasts.add,
      );
      final before = (await tester.runAsync(() => db.getTrends(_date)))!;
      expect(before.today.remainingKcal, -100);

      await tester.tap(find.textContaining('说一句话').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '午餐面条');
      await tester.pump();
      await tester.tap(find.byTooltip('记下来'));
      await tester.pump();

      var draftCreated = false;
      for (var i = 0; i < 80; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump();
        final rows = await tester.runAsync(() => db.getEntries());
        if (rows != null &&
            rows.any(
              (entry) =>
                  entry.summary == '午餐面条' &&
                  entry.status == EntryStatuses.draft,
            ) &&
            toasts.isNotEmpty) {
          draftCreated = true;
          break;
        }
      }
      for (var i = 0; i < 20 && find.byType(CircularProgressIndicator).evaluate().isNotEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();
      expect(draftCreated, isTrue);
      expect(toasts, isNotEmpty);
      expect(toasts.last, contains(_date));
      expect(toasts.last, contains('待确认'));
      expect(toasts.last, isNot(contains('今天')));
      expect(toasts.last, contains('超出 100 kcal'));
      expect(toasts.last, contains('100'));
      expect(toasts.last, isNot(contains('剩余 0')));
      expect(toasts.last, isNot(contains('还留着约 0')));
      final after = (await tester.runAsync(() => db.getTrends(_date)))!;
      expect(after.today.intakeKcal, 2000);
      expect(after.today.remainingKcal, -100);
    },
  );

  test('A02 ratios 0/50/100 and split workouts round once via AppDb', () async {
    final expected = <double, ({int budget, int remaining})>{
      0.0: (budget: 1900, remaining: -100),
      0.5: (budget: 2100, remaining: 100),
      1.0: (budget: 2300, remaining: 300),
    };
    for (final entry in expected.entries) {
      final db = await openDb();
      try {
        await db.saveProfile(
          UserProfile(dailyCalorieBudget: 1900, exerciseBonusRatio: entry.key),
        );
        await addMeal(db, kcal: 2000);
        await addWorkout(db, activeKcal: 1, summary: '运动 1');
        await addWorkout(db, activeKcal: 399, summary: '运动 399');
        final trends = await db.getTrends(_date);
        expect(trends.today.budgetKcal, entry.value.budget);
        expect(trends.today.remainingKcal, entry.value.remaining);
        expect(trends.calorieDays.last.budgetKcal, entry.value.budget);
      } finally {
        await db.db.close();
      }
    }
  });

  test(
    'A03 pending -> draft -> confirmed -> duplicate confirm -> deleted -> restored',
    () async {
      final db = await openDb();
      addTearDown(db.db.close);
      final meal = await addMeal(
        db,
        kcal: 500,
        status: EntryStatuses.pendingAi,
      );

      var trends = await db.getTrends(_date);
      expect(trends.today.intakeKcal, 0);
      expect(trends.today.energy!.confirmedMealCount, 0);

      await db.updateEntry(meal.id, status: EntryStatuses.draft);
      trends = await db.getTrends(_date);
      expect(trends.today.intakeKcal, 0);
      expect(trends.today.energy!.confirmedMealCount, 0);

      await db.updateEntry(meal.id, status: EntryStatuses.confirmed);
      trends = await db.getTrends(_date);
      expect(trends.today.intakeKcal, 500);
      expect(trends.today.energy!.confirmedMealCount, 1);
      expect(
        await db.buildDynamicContextSnapshot(_date),
        contains('已确认饮食小计 500 kcal'),
      );

      await db.updateEntry(meal.id, status: EntryStatuses.confirmed);
      trends = await db.getTrends(_date);
      expect(trends.today.intakeKcal, 500);
      expect(trends.today.energy!.confirmedMealCount, 1);

      await db.deleteEntry(meal.id);
      trends = await db.getTrends(_date);
      expect(trends.today.intakeKcal, 0);
      expect(trends.today.energy!.confirmedMealCount, 0);

      await db.restoreEntry(meal.id);
      trends = await db.getTrends(_date);
      expect(trends.today.intakeKcal, 500);
      expect(trends.today.energy!.confirmedMealCount, 1);
    },
  );

  testWidgets('E1 explicit zero is recorded and differs from blank day', (
    tester,
  ) async {
    final db = (await tester.runAsync(openDb))!;
    addTearDown(() async => tester.runAsync(() => db.db.close()));
    await tester.runAsync(() => db.saveProfile(_profile));
    final blankSnapshot = (await tester.runAsync(
      () => db.buildDynamicContextSnapshot(_date),
    ))!;
    expect(blankSnapshot, contains('尚未记录已确认饮食'));
    expect(blankSnapshot, isNot(contains('剩余额度 1900 kcal')));

    await tester.runAsync(() => addMeal(db, kcal: 0, summary: '明确零热量'));
    final trends = (await tester.runAsync(() => db.getTrends(_date)))!;
    final entries = (await tester.runAsync(() => db.getEntries()))!;
    final zeroSnapshot = (await tester.runAsync(
      () => db.buildDynamicContextSnapshot(_date),
    ))!;
    expect(trends.today.intakeKcal, 0);
    expect(zeroSnapshot, contains('已确认饮食小计 0 kcal'));
    expect(zeroSnapshot, isNot(contains('尚未记录已确认饮食')));

    await pumpLiteTrends(tester, trends, entries);
    expect(find.textContaining('已记 0 kcal'), findsWidgets);
    expect(find.byKey(const ValueKey('lite-intake-$_date')), findsOneWidget);
  });

  test(
    'E2 unknown meal energy and unknown budget never report a definite balance',
    () async {
      final db = await openDb();
      addTearDown(db.db.close);
      await addMeal(db, kcal: null, summary: '热量未知餐食');
      await addMeal(db, kcal: 300, time: '18:00:00', summary: '已知小计');

      final trends = await db.getTrends(_date);
      expect(trends.today.intakeKcal, 300);
      expect(trends.today.energy!.remainingKcal, isNull);
      final snapshot = await db.buildDynamicContextSnapshot(_date);
      expect(snapshot, contains('已记小计 300 kcal'));
      expect(snapshot, contains('热量待补充'));
      expect(snapshot, contains('不计算确定剩余额度'));
      expect(RegExp(r'(剩余额度|超出预算)\s*[-+]?[\d,]+').hasMatch(snapshot), isFalse);

      final nextMeal = AiClient.buildNextMealPrompt(
        hour: 18,
        summary: trends.today,
        profile: _profile,
        todayTags: const [],
        todayWeather: null,
      );
      expect(nextMeal, contains('额度：未确定'));
      expect(nextMeal, contains('已记小计 300 kcal'));
      expect(RegExp(r'剩余热量额度：\s*[-+]?[\d,]+').hasMatch(nextMeal), isFalse);
      final nutritionGap = AiClient.buildNutritionGapPrompt(
        summary: trends.today,
        profile: _profile,
      );
      expect(nutritionGap, contains('额度：未确定'));
      expect(
        RegExp(r'剩余(?:额度|热量额度)：?\s*[-+]?[\d,]+').hasMatch(nutritionGap),
        isFalse,
      );

      final noSummary = AiClient.buildNextMealPrompt(
        hour: 18,
        summary: null,
        profile: _profile,
        todayTags: const [],
        todayWeather: null,
      );
      expect(noSummary, contains('未确定'));
      expect(RegExp(r'剩余热量额度：\s*[-+]?[\d,]+').hasMatch(noSummary), isFalse);
    },
  );

  testWidgets(
    'E2 unknown budget keeps known subtotal and shows no definite balance',
    (tester) async {
      final energy = DailyEnergySummary.fromTotals(
        date: _date,
        baseBudgetKcal: null,
        exerciseBonusRatio: 0.5,
        workoutKcal: 400,
        knownIntakeKcal: 300,
        confirmedMealCount: 1,
        hasConfirmedMeal: true,
      );
      expect(energy.exerciseBonusKcal, 200);
      expect(energy.effectiveBudgetKcal, isNull);
      expect(energy.remainingKcal, isNull);

      final snapshot = TrendsSnapshot(
        today: DailySummary(
          date: _date,
          intakeKcal: 300,
          proteinG: 20,
          carbsG: 40,
          fatG: 10,
          workoutKcal: 400,
          budgetKcal: 0,
          remainingKcal: 0,
          weightJin: null,
          movingAvg7Jin: null,
          hasHighSodium: false,
          draftCount: 0,
          energy: energy,
        ),
        weightPoints: const [],
        calorieDays: [
          CalorieDay(
            date: _date,
            intakeKcal: 300,
            workoutKcal: 400,
            budgetKcal: 0,
            energy: energy,
          ),
        ],
      );

      await setLargeViewport(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TrendsPage(
              trends: snapshot,
              targetWeightJin: 132,
              profile: _profile,
              windowDays: 30,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('预算待确认'), findsWidgets);
      expect(find.textContaining('已记小计 300 kcal'), findsWidgets);
      expect(find.textContaining('不计算剩余额度'), findsWidgets);
      expect(find.textContaining('剩余 300'), findsNothing);
      final balance = find
          .ancestor(of: find.text('剩余额度'), matching: find.byType(Column))
          .first;
      expect(
        find.descendant(of: balance, matching: find.text('—')),
        findsOneWidget,
      );
      expect(find.textContaining(RegExp(r'剩余\s*[-+]?[\d,]+')), findsNothing);

      await pumpLiteTrends(tester, snapshot, const []);
      expect(find.textContaining('预算待确认'), findsWidgets);
      expect(find.textContaining('已记小计 300 kcal'), findsWidgets);
      expect(find.textContaining('剩余 300'), findsNothing);
      expect(find.textContaining(RegExp(r'剩余\s*[-+]?[\d,]+')), findsNothing);
    },
  );

  test(
    'E3 history recalculates with current settings and keeps raw intake',
    () async {
      final db = await openDb();
      addTearDown(db.db.close);
      await db.saveProfile(_profile);
      await addMeal(db, date: _previousDate, kcal: 2000);
      await addWorkout(db, date: _previousDate, activeKcal: 400);

      var trends = await db.getTrends(_date);
      var historical = trends.calorieDays.firstWhere(
        (d) => d.date == _previousDate,
      );
      expect(historical.budgetKcal, 2100);

      await db.saveProfile(
        const UserProfile(dailyCalorieBudget: 2200, exerciseBonusRatio: 0.0),
      );
      trends = await db.getTrends(_date);
      historical = trends.calorieDays.firstWhere(
        (d) => d.date == _previousDate,
      );
      expect(historical.budgetKcal, 2200);
      final rawMeal = (await db.getEntries()).firstWhere(
        (entry) => entry.kind == EntryKinds.meal,
      );
      expect(rawMeal.kcal, 2000);

      final snapshot = await db.buildDynamicContextSnapshot(_previousDate);
      expect(snapshot, contains('有效预算 2200 kcal'));
      expect(snapshot, contains('剩余额度 200 kcal'));
      expect(snapshot, contains('按当前设置回算'));
    },
  );
}
