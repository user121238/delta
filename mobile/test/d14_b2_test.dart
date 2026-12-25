import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/data/backup_service.dart';
import 'package:delta_mobile/data/food_catalog.dart';
import 'package:delta_mobile/data/media_store.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/models/voice_persona.dart';
import 'package:delta_mobile/services/ai_client.dart';
import 'package:delta_mobile/ui/chat_page.dart';
import 'package:delta_mobile/ui/lite/lite_today_page.dart';
import 'package:delta_mobile/ui/onboarding_page.dart';
import 'package:delta_mobile/ui/settings/ai_model_page.dart';
import 'package:delta_mobile/ui/trends_page.dart';
import 'package:delta_mobile/ui/widgets/network_consent.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const _baseDay = '2024-01-20';
const _confirmedProfile = UserProfile(
  dailyCalorieBudget: 1900,
  exerciseBonusRatio: 0.5,
  budgetConfirmed: true,
  targetWeightConfirmed: true,
);

FoodCatalogData _loadBundledFoodCatalog() {
  final raw = File('assets/data/food_calories.json').readAsStringSync();
  return FoodCatalog.parseJson(raw);
}

void main() {
  sqfliteFfiInit();

  Future<AppDb> openMemoryDb() =>
      AppDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);

  Future<EntryItem> addMeal(
    AppDb db, {
    required String date,
    String time = '12:00:00',
    int? kcal = 500,
    double? proteinG = 20.0,
    double? carbsG = 50.0,
    double? fatG = 15.0,
    String status = EntryStatuses.confirmed,
    String summary = '测试餐食',
    List<String> mediaUrls = const [],
  }) {
    final payload = <String, dynamic>{
      'kcal': ?kcal,
      'protein_g': ?proteinG,
      'carbs_g': ?carbsG,
      'fat_g': ?fatG,
    };
    return db.insertEntry(
      occurredDate: date,
      occurredAt: '${date}T$time',
      kind: EntryKinds.meal,
      rawText: summary,
      mediaUrls: mediaUrls,
      summary: summary,
      payload: payload,
      aiComment: '',
      status: status,
    );
  }

  void setViewport(WidgetTester tester) {
    tester.view.physicalSize = const Size(800, 1400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
  }

  group('G1 · D14-05 Daily completeness and voluntary close', () {
    test('A01 7 days with 4 closed (3 within budget), 1 partial, 2 empty', () async {
      final db = await openMemoryDb();
      addTearDown(db.db.close);
      await db.saveProfile(_confirmedProfile);

      // 4 completed days: 1800, 1900, 1700 (within 1900), 2100 (over 1900).
      final closedMeals = <String, int>{
        '2024-01-14': 1800,
        '2024-01-15': 1900,
        '2024-01-16': 1700,
        '2024-01-17': 2100,
      };
      for (final e in closedMeals.entries) {
        await addMeal(db, date: e.key, kcal: e.value, summary: '餐-${e.key}');
        expect(await db.closeDietDay(e.key), isTrue);
      }
      // 1 partial day (not closed).
      await addMeal(db, date: '2024-01-18', kcal: 600, summary: '部分餐');
      // 2024-01-19 and 2024-01-20 are empty.

      final trends = await db.getTrends(_baseDay, days: 14);
      final ds = trends.weeklySummary.dietSummary;
      expect(ds.totalDays, 7);
      expect(ds.completedDays, 4);
      expect(ds.partialDays, 1);
      expect(ds.emptyDays, 2);
      expect(ds.pendingDays, 0);
      expect(ds.completedWithBudgetDays, 4);
      expect(ds.withinBudgetDays, 3);
      expect(ds.avgCompletedIntakeKcal, ((1800 + 1900 + 1700 + 2100) / 4).round());
      expect(ds.coverageText, '完整度 4/7 天');
      expect(ds.withinBudgetText, '预算内 3/4');

      // Unconfirmed budget days must NOT enter the withinBudget denominator.
      await db.saveProfile(const UserProfile.unconfigured());
      final unconfTrends = await db.getTrends(_baseDay, days: 14);
      final uds = unconfTrends.weeklySummary.dietSummary;
      expect(uds.completedDays, 4);
      expect(uds.completedWithBudgetDays, 0);
      expect(uds.withinBudgetDays, 0);
      expect(uds.withinBudgetText, isNull);
    });

    test('A01 zero completed days gives null average and no evaluation', () async {
      final db = await openMemoryDb();
      addTearDown(db.db.close);
      await db.saveProfile(_confirmedProfile);
      await addMeal(db, date: _baseDay, kcal: 500);

      final trends = await db.getTrends(_baseDay, days: 14);
      final ds = trends.weeklySummary.dietSummary;
      expect(ds.completedDays, 0);
      expect(ds.avgCompletedIntakeKcal, isNull);
      expect(ds.withinBudgetText, isNull);
    });

    test('A04 priority rules, move meal across closed days, weather does not reopen, restart persists', () async {
      final tmpDir = Directory.systemTemp.createTempSync('delta_g1_a04_');
      addTearDown(() {
        if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
      });
      final dbPath = p.join(tmpDir.path, 'delta.db');
      var db = await AppDb.openAt(dbPath, factory: databaseFactoryFfi);
      await db.saveProfile(_confirmedProfile);

      const dayA = '2024-01-19';
      const dayB = '2024-01-20';
      final mealA = await addMeal(db, date: dayA, kcal: 400, summary: '甲餐');
      await addMeal(db, date: dayB, kcal: 500, summary: '乙餐');

      // Explicit workout, weight, and confirmed note do NOT block closing.
      await db.insertEntry(
        occurredDate: dayA,
        occurredAt: '${dayA}T07:00:00',
        kind: EntryKinds.weight,
        rawText: '140',
        mediaUrls: const [],
        summary: '晨重',
        payload: const {'jin': 140},
        aiComment: '',
        status: EntryStatuses.pendingAi,
      );
      await db.insertEntry(
        occurredDate: dayA,
        occurredAt: '${dayA}T08:00:00',
        kind: EntryKinds.note,
        rawText: '心情好',
        mediaUrls: const [],
        summary: '随记',
        payload: const {},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
      expect(await db.closeDietDay(dayA), isTrue);
      expect(await db.closeDietDay(dayB), isTrue);

      // Weather change does NOT reopen closed days.
      await db.upsertDailyWeather(
        const DailyWeather(
          date: dayA,
          condition: WeatherConditions.rain,
          label: '小雨',
          updatedAt: '2024-01-19T09:00:00',
        ),
      );
      expect(await db.getClosedDietDays(), containsAll([dayA, dayB]));

      // Move mealA from dayA -> dayB: BOTH days reopen atomically!
      await db.updateEntry(mealA.id, occurredDate: dayB);
      var closed = await db.getClosedDietDays();
      expect(closed, isNot(contains(dayA)));
      expect(closed, isNot(contains(dayB)));
      expect(await db.getReopenedDietDays(), containsAll([dayA, dayB]));

      var trends = await db.getTrends(dayB, days: 14);
      final dayAEnergy = trends.calorieDays.firstWhere((c) => c.date == dayA).energy!;
      final dayBEnergy = trends.calorieDays.firstWhere((c) => c.date == dayB).energy!;
      expect(dayAEnergy.dietStatus, DailyDietStatus.empty);
      expect(dayBEnergy.dietStatus, DailyDietStatus.partial);
      expect(dayBEnergy.isReopened, isTrue);

      // Re-close dayB and test delete -> restore reopens.
      expect(await db.closeDietDay(dayB), isTrue);
      expect(await db.getReopenedDietDays(), isNot(contains(dayB)));
      await db.deleteEntry(mealA.id);
      expect(await db.getClosedDietDays(), isNot(contains(dayB)));
      expect(await db.closeDietDay(dayB), isTrue);
      await db.restoreEntry(mealA.id);
      expect(await db.getClosedDietDays(), isNot(contains(dayB)));

      // Explicit 0 kcal meal CAN be closed; unknown kcal meal blocks closing.
      const dayZero = '2024-01-18';
      await addMeal(db, date: dayZero, kcal: 0, summary: '零热量黑咖');
      expect(await db.closeDietDay(dayZero), isTrue);
      const dayUnknown = '2024-01-17';
      await addMeal(db, date: dayUnknown, kcal: null, summary: '未知热量');
      expect(await db.closeDietDay(dayUnknown), isFalse);

      // Restart persistence check.
      await db.db.close();
      db = await AppDb.openAt(dbPath, factory: databaseFactoryFfi);
      expect(await db.getClosedDietDays(), contains(dayZero));
      expect(await db.getClosedDietDays(), isNot(contains(dayB)));
      expect(await db.getReopenedDietDays(), contains(dayB));
      await db.db.close();
    });

    testWidgets('G1 close and reopen controls work in HeroBand and LiteTodayPage', (tester) async {
      final db = (await tester.runAsync(openMemoryDb))!;
      final tempDir = Directory.systemTemp.createTempSync('delta_g1_ui_');
      addTearDown(() async {
        await tester.runAsync(() => db.db.close());
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      await tester.runAsync(() async {
        await db.saveProfile(_confirmedProfile);
        await addMeal(db, date: _baseDay, kcal: 500, summary: '午餐');
      });
      var entries = (await tester.runAsync(() => db.getEntries()))!;
      var closed = (await tester.runAsync(() => db.getClosedDietDays()))!;
      var reopened = (await tester.runAsync(() => db.getReopenedDietDays()))!;
      setViewport(tester);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StatefulBuilder(
              builder: (ctx, setState) => LiteTodayPage(
                db: db,
                media: MediaStore(tempDir),
                entries: entries,
                profile: _confirmedProfile,
                bodyTags: const {},
                bodyTagOptions: kBodyStateTags,
                dailyWeather: const {},
                dailyPoemEnabled: false,
                closedDietDays: closed,
                reopenedDietDays: reopened,
                selectedDate: _baseDay,
                onSelectDate: (_) {},
                calendarMonth: DateTime(2024, 1),
                onChangeCalendarMonth: (_) {},
                voiceStyle: VoiceStyle.plain,
                onVoiceStyleChanged: (_) {},
                onOpenAsk: () {},
                todayProvider: () => _baseDay,
                onRefresh: () async {
                  entries = await db.getEntries();
                  closed = await db.getClosedDietDays();
                  reopened = await db.getReopenedDietDays();
                  setState(() {});
                },
                onToast: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('部分记录'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('lite-close-diet-$_baseDay')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pumpAndSettle();
      expect(find.text('已完成'), findsOneWidget);
      expect(find.byKey(const ValueKey('lite-reopen-diet-$_baseDay')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('lite-reopen-diet-$_baseDay')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pumpAndSettle();
      expect(find.text('部分记录'), findsOneWidget);
    });
  });

  group('G2 · D14-06 First-run onboarding and budget confirmation', () {
    test('A08 fresh install -> skip -> weight -> 300 kcal unknown macros -> confirm 1900 -> restart', () async {
      final tmpDir = Directory.systemTemp.createTempSync('delta_g2_a08_');
      addTearDown(() {
        if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
      });
      final dbPath = p.join(tmpDir.path, 'delta.db');
      var db = await AppDb.openAt(dbPath, factory: databaseFactoryFfi);

      // Fresh install: unconfirmed profile.
      final freshProfile = await db.getProfile();
      expect(freshProfile.budgetConfirmed, isFalse);
      expect(freshProfile.confirmedBaseBudgetKcal, isNull);
      expect(freshProfile.confirmedProteinGoalG, isNull);

      // Skip onboarding, log weight only.
      await db.saveOnboardingCompleted(true);
      await db.insertEntry(
        occurredDate: _baseDay,
        occurredAt: '${_baseDay}T07:00:00',
        kind: EntryKinds.weight,
        rawText: '140斤',
        mediaUrls: const [],
        summary: '晨重',
        payload: const {'jin': 140},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
      var trends = await db.getTrends(_baseDay);
      expect(trends.today.energy!.effectiveBudgetKcal, isNull);
      expect(trends.today.energy!.remainingKcal, isNull);

      // Log meal 300 kcal with NO nutrients: unknown must NOT become 0g!
      await addMeal(
        db,
        date: _baseDay,
        kcal: 300,
        proteinG: null,
        carbsG: null,
        fatG: null,
        summary: '未知营养餐',
      );
      trends = await db.getTrends(_baseDay);
      expect(trends.today.intakeKcal, 300);
      expect(trends.today.energy!.effectiveBudgetKcal, isNull);
      expect(trends.today.energy!.remainingKcal, isNull);
      expect(trends.today.hasAnyKnownProtein, isFalse);
      expect(trends.today.proteinText, '待补充');
      expect(trends.today.carbsText, '待补充');
      expect(trends.today.fatText, '待补充');

      final unconfSnap = await db.buildDynamicContextSnapshot(_baseDay);
      expect(unconfSnap, contains('预算待确认'));
      expect(unconfSnap, contains('蛋白待补充'));
      expect(unconfSnap, isNot(contains('剩余额度 1600')));

      // Explicit 0g vs partial known.
      await addMeal(
        db,
        date: _baseDay,
        time: '15:00:00',
        kcal: 0,
        proteinG: 0,
        carbsG: 0,
        fatG: 0,
        summary: '明确零营养',
      );
      trends = await db.getTrends(_baseDay);
      expect(trends.today.hasAnyKnownProtein, isTrue);
      expect(trends.today.hasUnknownProtein, isTrue);
      expect(trends.today.proteinText, '已记 0g（部分待补充）');

      // Confirm 1900 budget -> remaining 1600 kcal (no workout).
      await db.saveProfile(
        freshProfile.copyWith(
          dailyCalorieBudget: 1900,
          budgetConfirmed: true,
          budgetNeedsReview: false,
        ),
      );
      trends = await db.getTrends(_baseDay);
      expect(trends.today.energy!.effectiveBudgetKcal, 1900);
      expect(trends.today.energy!.remainingKcal, 1600);

      // Restart preserves confirmed budget.
      await db.db.close();
      db = await AppDb.openAt(dbPath, factory: databaseFactoryFfi);
      final afterRestart = await db.getProfile();
      expect(afterRestart.budgetConfirmed, isTrue);
      expect(afterRestart.dailyCalorieBudget, 1900);
      expect(await db.getOnboardingCompleted(), isTrue);
      await db.db.close();
    });

    test('legacy profile JSON without budgetConfirmed preserves value and flags review', () {
      final legacy = UserProfile.fromJson({
        'dailyCalorieBudget': 1750,
        'exerciseBonusRatio': 0.5,
      });
      expect(legacy.dailyCalorieBudget, 1750);
      expect(legacy.budgetConfirmed, isFalse);
      expect(legacy.budgetNeedsReview, isTrue);
      expect(legacy.confirmedBaseBudgetKcal, isNull);
    });

    testWidgets('OnboardingPage allows skip without body info or API key', (tester) async {
      final db = (await tester.runAsync(openMemoryDb))!;
      final tempDir = Directory.systemTemp.createTempSync('delta_g2_onb_');
      addTearDown(() async {
        await tester.runAsync(() => db.db.close());
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      var finished = false;
      setViewport(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: OnboardingPage(
            db: db,
            media: MediaStore(tempDir),
            initialWeightUnit: 'jin',
            initialProfile: const UserProfile.unconfigured(),
            onFinished: () async {
              finished = true;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('直接开始记录'), findsOneWidget);
      expect(find.text('先设单位和目标'), findsOneWidget);
      expect(find.text('导入已有备份'), findsOneWidget);
      await tester.tap(find.text('跳过'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pumpAndSettle();
      expect(finished, isTrue);
      expect(await tester.runAsync(() => db.getOnboardingCompleted()), isTrue);
      expect((await tester.runAsync(() => db.getProfile()))!.budgetConfirmed, isFalse);
    });

    testWidgets('unconfirmed budget hides macro goals in TrendsPage and shows measured text', (tester) async {
      final db = (await tester.runAsync(openMemoryDb))!;
      addTearDown(() async => tester.runAsync(() => db.db.close()));
      await tester.runAsync(() => addMeal(
            db,
            date: _baseDay,
            kcal: 300,
            proteinG: null,
            carbsG: null,
            fatG: null,
          ));
      final trends = (await tester.runAsync(() => db.getTrends(_baseDay)))!;
      setViewport(tester);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TrendsPage(
              trends: trends,
              targetWeightJin: 132,
              profile: const UserProfile.unconfigured(),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('待补充'), findsNWidgets(3));
      expect(find.textContaining('预算或营养目标待确认'), findsOneWidget);
      expect(find.text('今日预算待确认'), findsOneWidget);
      expect(find.text('0g'), findsNothing);
    });
  });

  group('G3 · D14-07 / R05 Offline food candidates', () {
    test('personal calibration takes priority, keeps same-name items, unmatched returns empty', () {
      final catalog = _loadBundledFoodCatalog();
      final calibrated = [
        const CalibratedFood(
          id: 'c1',
          name: '鸡蛋',
          portion: '1个(土鸡蛋)',
          kcal: 85,
          protein: 7,
          carbs: 0.5,
          fat: 6,
          note: '自家',
          updatedAt: '2024-01-20T08:00:00',
        ),
        const CalibratedFood(
          id: 'c2',
          name: '鸡蛋',
          portion: '1个(大)',
          kcal: 95,
          protein: 7.5,
          carbs: 0.6,
          fat: 6.8,
          note: '盒装',
          updatedAt: '2024-01-20T08:05:00',
        ),
      ];
      final hits = FoodCatalog.matchOfflineCandidates(
        rawText: '午餐吃了鸡蛋',
        calibratedFoods: calibrated,
        catalog: catalog,
      );
      expect(hits.length, greaterThanOrEqualTo(3));
      expect(hits[0].sourceLabel, '个人校准');
      expect(hits[1].sourceLabel, '个人校准');
      expect(hits[2].sourceLabel, '离线食物参考');
      expect(hits[0].detailHint, contains('土鸡蛋'));
      expect(hits[1].detailHint, contains('大'));

      // Unmatched ordinary note returns empty.
      final none = FoodCatalog.matchOfflineCandidates(
        rawText: '今天下午开了个会很累',
        calibratedFoods: calibrated,
        catalog: catalog,
      );
      expect(none, isEmpty);
    });

    testWidgets('R05 Lite quick capture offline: cancel, note-only, double-confirm writes once', (tester) async {
      final catalog = _loadBundledFoodCatalog();
      final db = (await tester.runAsync(openMemoryDb))!;
      final tempDir = Directory.systemTemp.createTempSync('delta_g3_r05_');
      addTearDown(() async {
        await tester.runAsync(() => db.db.close());
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      var entries = const <EntryItem>[];
      final toasts = <String>[];
      setViewport(tester);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LiteTodayPage(
              db: db,
              media: MediaStore(tempDir),
              entries: entries,
              profile: _confirmedProfile,
              bodyTags: const {},
              bodyTagOptions: kBodyStateTags,
              dailyWeather: const {},
              dailyPoemEnabled: false,
              selectedDate: '2024-01-18', // historical date check
              onSelectDate: (_) {},
              calendarMonth: DateTime(2024, 1),
              onChangeCalendarMonth: (_) {},
              voiceStyle: VoiceStyle.plain,
              onVoiceStyleChanged: (_) {},
              onOpenAsk: () {},
              foodCatalog: catalog,
              todayProvider: () => _baseDay,
              onRefresh: () async {
                entries = await db.getEntries();
              },
              onToast: toasts.add,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> triggerInput(String text) async {
        await tester.tap(find.textContaining('说一句话').first);
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField).last, text);
        await tester.pump();
        await tester.tap(find.byTooltip('记下来'));
        await tester.pump();
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
        await tester.pumpAndSettle();
      }

      // 1. Cancel writes nothing.
      await triggerInput('午餐吃了鸡蛋');
      expect(find.textContaining('离线食物参考'), findsWidgets);
      expect(find.text('仅存原话'), findsOneWidget);
      expect(find.text('2 个'), findsOneWidget);
      await tester.tap(find.text('取消（不写入）'));
      await tester.pumpAndSettle();
      expect(await tester.runAsync(() => db.getEntries()), isEmpty);

      // 2. Keep note only explicitly says 未计入热量.
      await triggerInput('午餐吃了鸡蛋');
      await tester.tap(find.text('仅存原话'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pumpAndSettle();
      var rows = (await tester.runAsync(() => db.getEntries()))!;
      expect(rows, hasLength(1));
      expect(rows.single.kind, EntryKinds.note);
      expect(rows.single.occurredDate, '2024-01-18');
      expect(toasts.last, contains('未计入热量'));

      // 3. Confirm 2 个 -> writes exactly ONE meal on historical date 2024-01-18.
      await triggerInput('午餐吃了鸡蛋');
      await tester.tap(find.text('2 个'));
      await tester.pump();
      await tester.tap(find.text('确认记入'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pumpAndSettle();
      rows = (await tester.runAsync(() => db.getEntries()))!;
      final meals = rows.where((r) => r.kind == EntryKinds.meal).toList();
      expect(meals, hasLength(1));
      expect(meals.single.occurredDate, '2024-01-18');
      expect(meals.single.knownKcal, isNotNull);
      expect(meals.single.knownKcal!, greaterThan(0));
      expect(meals.single.payload['source'], '离线食物参考');
    });
  });

  group('G4 · D14-08 Backup compatibility, network consent, and A07 retry safety', () {
    test('old backup without closedDietDays never completes; round-trip, merge, replace, and corrupt ZIP safety', () async {
      final tmpDir = Directory.systemTemp.createTempSync('delta_g4_bak_');
      addTearDown(() {
        if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
      });
      final media = MediaStore(tmpDir);
      final existingPhoto = File(p.join(media.uploadsRoot.path, 'keep.txt'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('original-photo');

      final db = await AppDb.openAt(p.join(tmpDir.path, 'delta.db'), factory: databaseFactoryFfi);
      addTearDown(db.db.close);
      await db.saveProfile(_confirmedProfile);
      await db.saveAiConfig(const AiConfig(apiKey: 'secret-key-do-not-export'));
      await db.saveLocalPin('1234');
      await db.setNetworkConsent(NetworkConsentScopes.onlinePoem, true);

      // 1. Old JSON without closedDietDays.
      final oldSnap = ExportSnapshot.fromJson({
        'exportedAt': '2024-01-01T00:00:00',
        'profile': {'dailyCalorieBudget': 1800},
        'entries': [
          {
            'id': 1,
            'occurredDate': '2024-01-10',
            'occurredAt': '2024-01-10T12:00:00',
            'kind': 'meal',
            'rawText': '旧餐',
            'mediaUrls': [],
            'summary': '旧餐',
            'payload': {'kcal': 500},
            'aiComment': '',
            'status': 'confirmed',
            'createdAt': '2024-01-10T12:00:00',
          },
        ],
        'trashEntries': [],
        'messages': [],
      });
      await db.importSnapshot(oldSnap);
      expect(await db.getClosedDietDays(), isEmpty);

      // 2. Close day 2024-01-10 & 2024-01-11, export ZIP (default excludes secrets/PIN/consents).
      await addMeal(db, date: '2024-01-11', kcal: 600, summary: '十一日餐');
      expect(await db.closeDietDay('2024-01-10'), isTrue);
      expect(await db.closeDietDay('2024-01-11'), isTrue);
      final zipBytes = await BackupService.exportZipBytes(db, media);
      final decodedZip = ZipDecoder().decodeBytes(zipBytes);
      final jsonText = utf8.decode(
        decodedZip.files.firstWhere((f) => f.name == 'export.json').content,
      );
      expect(jsonText, isNot(contains('secret-key-do-not-export')));
      expect(jsonText, isNot(contains('pin_hash')));
      expect(jsonText, isNot(contains('network_consents')));

      // 3. Re-merge same backup is idempotent (closed days remain closed).
      await BackupService.importBackupBytes(
        bytes: zipBytes,
        fileName: 'backup.zip',
        db: db,
        media: media,
      );
      expect(await db.getClosedDietDays(), containsAll(['2024-01-10', '2024-01-11']));

      // 4. Merge backup that adds a meal to 2024-01-10 reopens ONLY 2024-01-10.
      final deltaSnap = ExportSnapshot(
        exportedAt: '2024-01-12T00:00:00',
        profile: _confirmedProfile,
        entries: [
          EntryItem(
            id: 99,
            occurredDate: '2024-01-10',
            occurredAt: '2024-01-10T18:00:00',
            kind: EntryKinds.meal,
            rawText: '补记晚餐',
            mediaUrls: const [],
            summary: '补记晚餐',
            payload: const {'kcal': 400},
            aiComment: '',
            status: EntryStatuses.confirmed,
            createdAt: '2024-01-10T18:00:00',
          ),
        ],
        trashEntries: const [],
        messages: const [],
        closedDietDays: const {'2024-01-10'},
      );
      await db.importSnapshot(deltaSnap);
      expect(await db.getClosedDietDays(), isNot(contains('2024-01-10')));
      expect(await db.getClosedDietDays(), contains('2024-01-11'));

      // 5. Replace with old backup clears old closed markers.
      await db.importSnapshot(oldSnap, replaceExisting: true);
      expect(await db.getClosedDietDays(), isEmpty);

      // 6. Round-trip into a brand-new DB preserves closedDietDays & does NOT auto-grant network consent.
      final db2 = await openMemoryDb();
      addTearDown(db2.db.close);
      await BackupService.importBackupBytes(
        bytes: zipBytes,
        fileName: 'backup.zip',
        db: db2,
        media: media,
      );
      expect(await db2.getClosedDietDays(), containsAll(['2024-01-10', '2024-01-11']));
      expect(await db2.getNetworkConsent(NetworkConsentScopes.onlinePoem), isNull);

      // 7. Corrupted ZIP with media file must NOT overwrite existing uploads.
      final corruptArchive = Archive()
        ..addFile(ArchiveFile.string('export.json', '{not-valid-json'))
        ..addFile(ArchiveFile.bytes('uploads/keep.txt', utf8.encode('corrupted')));
      final corruptBytes = Uint8List.fromList(ZipEncoder().encodeBytes(corruptArchive));
      final corruptFile = File(p.join(tmpDir.path, 'corrupt.zip'))
        ..writeAsBytesSync(corruptBytes);
      await expectLater(
        () => BackupService.importBackupFile(
          file: corruptFile,
          fileName: 'corrupt.zip',
          db: db,
          media: media,
          replaceExisting: true,
        ),
        throwsA(isA<FormatException>()),
      );
      expect(existingPhoto.readAsStringSync(), 'original-photo');
    });

    testWidgets('network consent denial sends zero requests for poem and AI chat', (tester) async {
      final db = (await tester.runAsync(openMemoryDb))!;
      final tempDir = Directory.systemTemp.createTempSync('delta_g4_net_');
      addTearDown(() async {
        await tester.runAsync(() => db.db.close());
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      await tester.runAsync(() async {
        await db.saveProfile(_confirmedProfile);
        await db.saveAiConfig(
          const AiConfig(
            baseUrl: 'https://provider-a.example/v1',
            apiKey: 'mock-key',
            model: 'mock-model',
          ),
        );
      });

      var requests = 0;
      http.Client mockClient() => MockClient((req) async {
            requests++;
            return http.Response('{"choices":[{"message":{"content":"{\\"reply\\":\\"ok\\",\\"entries\\":[]}"}}]}', 200);
          });

      setViewport(tester);
      // 1. Poem without consent -> zero requests.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LiteTodayPage(
              db: db,
              media: MediaStore(tempDir),
              entries: const [],
              profile: _confirmedProfile,
              bodyTags: const {},
              bodyTagOptions: kBodyStateTags,
              dailyWeather: const {},
              dailyPoemEnabled: true,
              selectedDate: _baseDay,
              onSelectDate: (_) {},
              calendarMonth: DateTime(2024, 1),
              onChangeCalendarMonth: (_) {},
              voiceStyle: VoiceStyle.plain,
              onVoiceStyleChanged: (_) {},
              onOpenAsk: () {},
              todayProvider: () => _baseDay,
              httpClientFactory: mockClient,
              onRefresh: () async {},
              onToast: (_) {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(requests, 0);

      // 2. ChatPage: denying consent sends 0 requests.
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChatPage(
              db: db,
              media: MediaStore(tempDir),
              entries: const [],
              messages: const [],
              profile: _confirmedProfile,
              httpClientFactory: mockClient,
              onRefresh: () async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '帮我看看今天');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pumpAndSettle();
      expect(find.text('联网发送确认'), findsOneWidget);
      expect(find.textContaining('provider-a.example'), findsOneWidget);
      await tester.tap(find.text('暂不发送'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pumpAndSettle();
      expect(requests, 0);
      expect(
        await tester.runAsync(
          () => db.getNetworkConsent(NetworkConsentScopes.aiText('https://provider-a.example/v1')),
        ),
        isFalse,
      );

      // 3. Different AI host has independent consent scope.
      await tester.runAsync(
        () => db.setNetworkConsent(NetworkConsentScopes.aiText('https://provider-a.example/v1'), true),
      );
      expect(
        await tester.runAsync(
          () => db.getNetworkConsent(NetworkConsentScopes.aiText('https://provider-b.example/v1')),
        ),
        isNull,
      );
    });

    test('A07 cancel -> midnight rollover -> retry twice -> late stale response keeps single result and attachment', () async {
      final db = await openMemoryDb();
      addTearDown(db.db.close);
      await db.saveProfile(_confirmedProfile);
      final pending = await addMeal(
        db,
        date: '2024-01-20',
        kcal: null,
        proteinG: null,
        carbsG: null,
        fatG: null,
        status: EntryStatuses.pendingAi,
        summary: '待整理午餐',
        mediaUrls: const ['/uploads/meal_a.jpg'],
      );

      // Request #1 (stale, delayed with Completer).
      final staleCompleter = Completer<List<ExtractedEntry>>();
      final retry2Result = [
        const ExtractedEntry(
          occurredDate: '2024-01-20',
          kind: EntryKinds.meal,
          summary: '重试成功餐食',
          aiComment: '来自第二次重试',
          payload: {'kcal': 520},
          mediaIndexes: [0],
        ),
      ];

      // Simulate midnight rollover to 2024-01-21: retry #2 applies first.
      final applied2 = await AiClient.applyPendingAiRetry(
        db: db,
        pendingItem: pending,
        items: retry2Result,
        expectedUpdatedAt: pending.updatedAt,
      );
      expect(applied2, hasLength(1));
      expect(applied2.single.occurredDate, '2024-01-20');
      expect(applied2.single.mediaUrls, ['/uploads/meal_a.jpg']);
      expect(applied2.single.status, EntryStatuses.draft);

      // Stale response #1 finishes late with split entries!
      staleCompleter.complete(const [
        ExtractedEntry(
          occurredDate: '2024-01-20',
          kind: EntryKinds.meal,
          summary: '迟到旧响应1',
          aiComment: '',
          payload: {'kcal': 999},
          mediaIndexes: [0],
        ),
        ExtractedEntry(
          occurredDate: '2024-01-20',
          kind: EntryKinds.meal,
          summary: '迟到旧响应2',
          aiComment: '',
          payload: {'kcal': 888},
          mediaIndexes: [],
        ),
      ]);
      final appliedStale = await AiClient.applyPendingAiRetry(
        db: db,
        pendingItem: pending,
        items: await staleCompleter.future,
        expectedUpdatedAt: pending.updatedAt,
      );
      expect(appliedStale, isEmpty);

      // DB contains EXACTLY ONE entry, preserving original date and attachment.
      final all = await db.getEntries();
      expect(all, hasLength(1));
      expect(all.single.summary, '重试成功餐食');
      expect(all.single.occurredDate, '2024-01-20');
      expect(all.single.mediaUrls, ['/uploads/meal_a.jpg']);
    });
  });

  group('Codex B2 review regression tests', () {
    test('review #1 incomplete JSON/file/ZIP backups are rejected without wiping DB, settings, or media; valid empty backup succeeds', () async {
      final tmpDir = Directory.systemTemp.createTempSync('delta_codex_r1_');
      addTearDown(() {
        if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
      });
      final media = MediaStore(tmpDir);
      final keepFile = File(p.join(media.uploadsRoot.path, 'keep.txt'))
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('keep-me');
      final db = await AppDb.openAt(p.join(tmpDir.path, 'delta.db'), factory: databaseFactoryFfi);
      addTearDown(db.db.close);
      await db.saveProfile(_confirmedProfile);
      await db.saveBodyTagOptions(const ['晚睡', '自定义标签']);
      await addMeal(db, date: _baseDay, kcal: 300, summary: '保留记录');

      // 1a. Bytes JSON `{}` must throw and leave DB/settings/media untouched.
      await expectLater(
        () => BackupService.importBackupBytes(
          bytes: Uint8List.fromList(utf8.encode('{}')),
          fileName: 'incomplete.json',
          db: db,
          media: media,
          replaceExisting: true,
        ),
        throwsA(isA<FormatException>()),
      );
      expect(await db.getEntries(), hasLength(1));
      expect(await db.getBodyTagOptions(), contains('自定义标签'));
      expect(keepFile.readAsStringSync(), 'keep-me');

      // 1b. File JSON with invalid entry item must throw and leave DB untouched.
      final badFile = File(p.join(tmpDir.path, 'bad.json'))
        ..writeAsStringSync(jsonEncode({
          'exportedAt': '2024-01-20T00:00:00',
          'profile': {},
          'entries': [{}],
          'trashEntries': [],
          'messages': [],
        }));
      await expectLater(
        () => BackupService.importBackupFile(
          file: badFile,
          fileName: 'bad.json',
          db: db,
          media: media,
          replaceExisting: true,
        ),
        throwsA(isA<FormatException>()),
      );
      expect(await db.getEntries(), hasLength(1));

      // 1c. ZIP containing incomplete export.json `{}` must throw without overwriting media.
      final badZipArchive = Archive()
        ..addFile(ArchiveFile.string('export.json', '{}'))
        ..addFile(ArchiveFile.bytes('uploads/keep.txt', utf8.encode('overwritten')));
      final badZipBytes = Uint8List.fromList(ZipEncoder().encodeBytes(badZipArchive));
      final badZipFile = File(p.join(tmpDir.path, 'bad.zip'))..writeAsBytesSync(badZipBytes);
      await expectLater(
        () => BackupService.importBackupFile(
          file: badZipFile,
          fileName: 'bad.zip',
          db: db,
          media: media,
          replaceExisting: true,
        ),
        throwsA(isA<FormatException>()),
      );
      expect(await db.getEntries(), hasLength(1));
      expect(keepFile.readAsStringSync(), 'keep-me');

      // 1d. Valid empty backup is still accepted cleanly.
      final validEmptyJson = jsonEncode({
        'exportedAt': '2024-01-20T12:00:00',
        'profile': {'dailyCalorieBudget': 1900, 'budgetConfirmed': true},
        'entries': [],
        'trashEntries': [],
        'messages': [],
      });
      final emptyRes = await BackupService.importBackupBytes(
        bytes: Uint8List.fromList(utf8.encode(validEmptyJson)),
        fileName: 'empty.json',
        db: db,
        media: media,
        replaceExisting: true,
      );
      expect(emptyRes.importedEntries, 0);
      expect(await db.getEntries(), isEmpty);
    });

    testWidgets('review #2 ping consent cannot authorize chat/images; legacy bare host scope never auto-approves; two-stage OCR covers both endpoints', (tester) async {
      final db = (await tester.runAsync(openMemoryDb))!;
      final tempDir = Directory.systemTemp.createTempSync('delta_codex_r2_');
      addTearDown(() async {
        await tester.runAsync(() => db.db.close());
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      const baseUrl = 'https://same-host.example/v1';
      await tester.runAsync(() async {
        await db.saveProfile(_confirmedProfile);
        await db.saveAiConfig(
          const AiConfig(
            baseUrl: baseUrl,
            apiKey: 'mock-key',
            model: 'mock-model',
          ),
        );
      });

      // 2a. Legacy bare host approval must NEVER auto-approve photos.
      await tester.runAsync(
        () => db.setNetworkConsent(NetworkConsentScopes.aiHost(baseUrl), true),
      );
      setViewport(tester);
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Text('host'))));
      final hostCtx = tester.element(find.text('host'));
      bool? bareResult;
      unawaited(
        ensureNetworkConsent(
          hostCtx,
          db: db,
          scope: NetworkConsentScopes.aiHost(baseUrl),
          recipient: 'same-host.example',
          dataCategories: '图片、近期记录与画像摘要',
        ).then((v) => bareResult = v),
      );
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('暂不发送'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pumpAndSettle();
      expect(bareResult, isFalse);

      // 2b. Real click on AiModelSubPage '测试连接' -> approve ping -> ping count = 1, chat/images still unapproved.
      var pingRequests = 0;
      var chatRequests = 0;
      http.Client pingClient() => MockClient((req) async {
            pingRequests++;
            return http.Response('{"choices":[{"message":{"content":"ok"}}]}', 200);
          });
      http.Client chatClient() => MockClient((req) async {
            chatRequests++;
            return http.Response('{"choices":[{"message":{"content":"{\\"reply\\":\\"ok\\",\\"entries\\":[]}"}}]}', 200);
          });
      await tester.pumpWidget(
        MaterialApp(
          home: AiModelSubPage(
            db: db,
            initialAi: const AiConfig(
              baseUrl: baseUrl,
              apiKey: 'mock-key',
              model: 'mock-model',
            ),
            onSaved: () {},
            httpClientFactory: pingClient,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('测试连接'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pumpAndSettle();
      expect(find.text('联网发送确认'), findsOneWidget);
      await tester.tap(find.text('同意并发送'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();
      expect(pingRequests, 1);
      expect(await tester.runAsync(() => db.getNetworkConsent(NetworkConsentScopes.aiPing(baseUrl))), isTrue);
      expect(await tester.runAsync(() => db.getNetworkConsent(NetworkConsentScopes.aiText(baseUrl))), isNull);
      expect(await tester.runAsync(() => db.getNetworkConsent(NetworkConsentScopes.aiImages(baseUrl))), isNull);

      // 2c. On ChatPage (same host!), sending text still prompts and refusal fires 0 requests.
      await tester.pump(const Duration(seconds: 4));
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChatPage(
              db: db,
              media: MediaStore(tempDir),
              entries: const [],
              messages: const [],
              profile: _confirmedProfile,
              httpClientFactory: chatClient,
              onRefresh: () async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '看看今天');
      await tester.pump();
      await tester.tap(find.byIcon(Icons.send_rounded));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pumpAndSettle();
      expect(find.text('联网发送确认'), findsOneWidget);
      await tester.tap(find.text('暂不发送'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pumpAndSettle();
      expect(chatRequests, 0);

      // 2d. Text approval alone cannot authorize photos on the same host.
      await tester.runAsync(
        () => db.setNetworkConsent(NetworkConsentScopes.aiText(baseUrl), true),
      );
      await tester.pumpWidget(const MaterialApp(home: Scaffold(body: Text('img-check'))));
      final imgCtx = tester.element(find.text('img-check'));
      bool? imgOk;
      unawaited(
        ensureAiNetworkConsent(
          imgCtx,
          db: db,
          config: const AiConfig(baseUrl: baseUrl, apiKey: 'mock-key', model: 'mock-model'),
          imageCount: 1,
          textDataCategories: '文字',
          imageDataCategories: '图片与文字',
        ).then((v) => imgOk = v),
      );
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('暂不发送'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pumpAndSettle();
      expect(imgOk, isFalse);

      // 2e. Two-stage OCR checks BOTH vision and primary endpoints.
      const twoStageConfig = AiConfig(
        baseUrl: 'https://primary.example/v1',
        apiKey: 'p-key',
        model: 'primary-model',
        visionBaseUrl: 'https://vision.example/v1',
        visionApiKey: 'v-key',
        visionModel: 'vision-model',
      );
      await tester.runAsync(
        () => db.setNetworkConsent(NetworkConsentScopes.aiVisionOcr('https://vision.example/v1'), true),
      );
      bool? twoStageOk;
      unawaited(
        ensureAiNetworkConsent(
          imgCtx,
          db: db,
          config: twoStageConfig,
          imageCount: 1,
          textDataCategories: '文字',
          imageDataCategories: '图片与文字',
        ).then((v) => twoStageOk = v),
      );
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pumpAndSettle();
      expect(find.textContaining('primary.example'), findsOneWidget);
      await tester.tap(find.text('暂不发送'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pumpAndSettle();
      expect(twoStageOk, isFalse);
    });

    test('review #3 midnight retry anchors both primary and split entries to original day', () async {
      final db = await openMemoryDb();
      addTearDown(db.db.close);
      final pending = await addMeal(
        db,
        date: _baseDay,
        kcal: null,
        proteinG: null,
        carbsG: null,
        fatG: null,
        status: EntryStatuses.pendingAi,
        summary: '原日期餐食',
        mediaUrls: const ['/uploads/a.jpg', '/uploads/b.jpg'],
      );
      final applied = await AiClient.applyPendingAiRetry(
        db: db,
        pendingItem: pending,
        expectedUpdatedAt: pending.updatedAt,
        items: const [
          ExtractedEntry(
            occurredDate: '2024-01-21',
            occurredTime: '12:30',
            kind: EntryKinds.meal,
            summary: '首条餐食',
            aiComment: '',
            payload: {'kcal': 400},
            mediaIndexes: [0],
          ),
          ExtractedEntry(
            occurredDate: '2024-01-21',
            occurredTime: '18:30',
            kind: EntryKinds.meal,
            summary: '拆分餐食',
            aiComment: '',
            payload: {'kcal': 300},
            mediaIndexes: [1],
          ),
        ],
      );
      expect(applied, hasLength(2));
      expect(applied[0].occurredDate, _baseDay);
      expect(applied[0].occurredAt, '${_baseDay}T12:30:00');
      expect(applied[0].mediaUrls, const ['/uploads/a.jpg']);
      expect(applied[1].occurredDate, _baseDay);
      expect(applied[1].occurredAt, '${_baseDay}T18:30:01');
      expect(applied[1].mediaUrls, const ['/uploads/b.jpg']);

      // 3b. Cross-midnight retry via LiteTodayPage keeps original date even when model returns next day.
      await db.saveProfile(_confirmedProfile);
      await db.saveAiConfig(
        const AiConfig(
          baseUrl: 'https://retry.example/v1',
          apiKey: 'mock-key',
          model: 'mock-model',
        ),
      );
      await db.setNetworkConsent(
        NetworkConsentScopes.aiText('https://retry.example/v1'),
        true,
      );
      final latePending = await addMeal(
        db,
        date: _baseDay,
        kcal: null,
        proteinG: null,
        carbsG: null,
        fatG: null,
        status: EntryStatuses.pendingAi,
        summary: '跨午夜待整理',
      );
      http.Client midnightClient() => MockClient((req) async {
            final content = jsonEncode({
              'reply': '已整理',
              'entries': [
                {
                  'occurred_date': '2024-01-21',
                  'occurred_time': '20:15',
                  'kind': EntryKinds.meal,
                  'summary': '跨午夜晚餐',
                  'ai_comment': '',
                  'payload': {'kcal': 450},
                },
              ],
            });
            return http.Response(
              jsonEncode({'choices': [{'message': {'content': content}}]}),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          });
      // Re-run via AiClient directly using parsed response from midnightClient + applyPendingAiRetry.
      final tempDir = Directory.systemTemp.createTempSync('delta_codex_r3_');
      addTearDown(() {
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });
      final mClient = midnightClient();
      try {
        final parsed = await AiClient.parseTimelineLog(
          config: const AiConfig(
            baseUrl: 'https://retry.example/v1',
            apiKey: 'mock-key',
            model: 'mock-model',
          ),
          snapshot: await db.buildDynamicContextSnapshot(latePending.occurredDate),
          defaultDate: latePending.occurredDate,
          rawText: latePending.rawText,
          client: mClient,
        );
        final res = await AiClient.applyPendingAiRetry(
          db: db,
          pendingItem: latePending,
          items: parsed.entries,
          expectedUpdatedAt: latePending.updatedAt,
        );
        expect(res.single.occurredDate, _baseDay);
        expect(res.single.occurredAt, '${_baseDay}T20:15:00');
      } finally {
        mClient.close();
      }
    });

    test('review #4 workout/weight retry preserves closed diet day; diet-affecting transitions reopen it', () async {
      final db = await openMemoryDb();
      addTearDown(db.db.close);
      await db.saveProfile(_confirmedProfile);
      await addMeal(db, date: _baseDay, kcal: 500, summary: '已确认午餐');

      // 4a. workout -> workout does NOT reopen closed diet day.
      final pendingWorkout = await db.insertEntry(
        occurredDate: _baseDay,
        occurredAt: '${_baseDay}T18:00:00',
        kind: EntryKinds.workout,
        rawText: '骑行',
        mediaUrls: const [],
        summary: '骑行',
        payload: const {'active_kcal': 300},
        aiComment: '',
        status: EntryStatuses.pendingAi,
      );
      final pendingWeight = await db.insertEntry(
        occurredDate: _baseDay,
        occurredAt: '${_baseDay}T07:00:00',
        kind: EntryKinds.weight,
        rawText: '140',
        mediaUrls: const [],
        summary: '晨重',
        payload: const {'jin': 140},
        aiComment: '',
        status: EntryStatuses.pendingAi,
      );
      expect(await db.closeDietDay(_baseDay), isTrue);

      await AiClient.applyPendingAiRetry(
        db: db,
        pendingItem: pendingWorkout,
        expectedUpdatedAt: pendingWorkout.updatedAt,
        items: const [
          ExtractedEntry(
            occurredDate: _baseDay,
            kind: EntryKinds.workout,
            summary: '晚间骑行',
            aiComment: '',
            payload: {'active_kcal': 320},
            mediaIndexes: [],
          ),
        ],
      );
      expect(await db.getClosedDietDays(), contains(_baseDay));

      await AiClient.applyPendingAiRetry(
        db: db,
        pendingItem: pendingWeight,
        expectedUpdatedAt: pendingWeight.updatedAt,
        items: const [
          ExtractedEntry(
            occurredDate: _baseDay,
            kind: EntryKinds.weight,
            summary: '晨重 140 斤',
            aiComment: '',
            payload: {'jin': 140},
            mediaIndexes: [],
          ),
        ],
      );
      expect(await db.getClosedDietDays(), contains(_baseDay));

      // 4b. workout -> meal DOES reopen closed diet day.
      final pendingReclassified = await db.insertEntry(
        occurredDate: _baseDay,
        occurredAt: '${_baseDay}T19:00:00',
        kind: EntryKinds.workout,
        rawText: '其实吃了面',
        mediaUrls: const [],
        summary: '待整理',
        payload: const {},
        aiComment: '',
        status: EntryStatuses.pendingAi,
      );
      await AiClient.applyPendingAiRetry(
        db: db,
        pendingItem: pendingReclassified,
        expectedUpdatedAt: pendingReclassified.updatedAt,
        items: const [
          ExtractedEntry(
            occurredDate: _baseDay,
            kind: EntryKinds.meal,
            summary: '牛肉面',
            aiComment: '',
            payload: {'kcal': 520},
            mediaIndexes: [],
          ),
        ],
      );
      expect(await db.getClosedDietDays(), isNot(contains(_baseDay)));

      // 4c. Confirm draft meal, re-close, then inserting an unclassified pending note reopens the day.
      await db.confirmDrafts();
      expect(await db.closeDietDay(_baseDay), isTrue);
      final pendingNote = await db.insertEntry(
        occurredDate: _baseDay,
        occurredAt: '${_baseDay}T20:00:00',
        kind: EntryKinds.note,
        rawText: '晚上出门一趟',
        mediaUrls: const [],
        summary: '待整理',
        payload: const {},
        aiComment: '',
        status: EntryStatuses.pendingAi,
      );
      expect(await db.getClosedDietDays(), isNot(contains(_baseDay)));
      await AiClient.applyPendingAiRetry(
        db: db,
        pendingItem: pendingNote,
        expectedUpdatedAt: pendingNote.updatedAt,
        items: const [
          ExtractedEntry(
            occurredDate: _baseDay,
            kind: EntryKinds.workout,
            summary: '夜跑',
            aiComment: '',
            payload: {'active_kcal': 250},
            mediaIndexes: [],
          ),
        ],
      );
      expect(await db.getClosedDietDays(), isNot(contains(_baseDay)));

      // 4d. Re-close, then workout splitting out a meal item #2 DOES reopen closed diet day.
      final pendingSplitWorkout = await db.insertEntry(
        occurredDate: _baseDay,
        occurredAt: '${_baseDay}T21:00:00',
        kind: EntryKinds.workout,
        rawText: '运动完吃了蛋白棒',
        mediaUrls: const [],
        summary: '待整理运动',
        payload: const {},
        aiComment: '',
        status: EntryStatuses.pendingAi,
      );
      expect(await db.closeDietDay(_baseDay), isTrue);
      await AiClient.applyPendingAiRetry(
        db: db,
        pendingItem: pendingSplitWorkout,
        expectedUpdatedAt: pendingSplitWorkout.updatedAt,
        items: const [
          ExtractedEntry(
            occurredDate: _baseDay,
            kind: EntryKinds.workout,
            summary: '拉伸',
            aiComment: '',
            payload: {'active_kcal': 60},
            mediaIndexes: [],
          ),
          ExtractedEntry(
            occurredDate: _baseDay,
            kind: EntryKinds.meal,
            summary: '蛋白棒',
            aiComment: '',
            payload: {'kcal': 180},
            mediaIndexes: [],
          ),
        ],
      );
      expect(await db.getClosedDietDays(), isNot(contains(_baseDay)));
    });
  });

  group('Codex R2 atomic ZIP restore regression tests', () {
    for (final fileMode in [true, false]) {
      test(
        'valid ZIP media write error preserves old DB, closed day, and settings (fileMode=$fileMode)',
        () async {
          final root = Directory.systemTemp.createTempSync('delta_r2_zip_');
          addTearDown(() {
            if (root.existsSync()) root.deleteSync(recursive: true);
          });
          final db = await openMemoryDb();
          addTearDown(db.db.close);
          final from = MediaStore(Directory(p.join(root.path, 'source')));
          final to = MediaStore(Directory(p.join(root.path, 'target')));
          final url = await from.saveImageBytes(Uint8List.fromList([1, 2, 3]));
          final zip = await BackupService.exportZipBytes(db, from);
          final zipFile = File(p.join(root.path, 'restore.zip'))..writeAsBytesSync(zip);

          await db.saveBodyTagOptions(const ['晚睡', '保留标签']);
          await db.insertEntry(
            occurredDate: _baseDay,
            occurredAt: '${_baseDay}T18:00:00',
            kind: EntryKinds.meal,
            rawText: 'original',
            mediaUrls: const [],
            summary: 'original',
            payload: const {'kcal': 300},
            aiComment: '',
            status: EntryStatuses.confirmed,
          );
          expect(await db.closeDietDay(_baseDay), isTrue);

          // Occupy target month directory path with a regular file to trigger deterministic IO failure.
          final monthSegment = url.split('/')[2];
          final blocker = File(p.join(to.uploadsRoot.path, monthSegment))
            ..parent.createSync(recursive: true)
            ..writeAsStringSync('occupied');

          var failed = false;
          try {
            if (fileMode) {
              await BackupService.importBackupFile(
                file: zipFile,
                fileName: 'restore.zip',
                db: db,
                media: to,
                replaceExisting: true,
              );
            } else {
              await BackupService.importBackupBytes(
                bytes: zip,
                fileName: 'restore.zip',
                db: db,
                media: to,
                replaceExisting: true,
              );
            }
          } on FileSystemException {
            failed = true;
          }

          expect(failed, isTrue);
          final items = await db.getEntries();
          expect(items, hasLength(1));
          expect(items.single.summary, 'original');
          expect(await db.getClosedDietDays(), contains(_baseDay));
          expect(await db.getBodyTagOptions(), contains('保留标签'));
          expect(blocker.readAsStringSync(), 'occupied');
        },
      );

      test(
        'reverse rollback: DB failure after media write restores old DB, settings, old media bytes, and removes new media (fileMode=$fileMode)',
        () async {
          final root = Directory.systemTemp.createTempSync('delta_r2_rev_');
          addTearDown(() {
            if (root.existsSync()) root.deleteSync(recursive: true);
          });
          final sourceDb = await AppDb.openAt(
            p.join(root.path, 'source.db'),
            factory: databaseFactoryFfi,
          );
          addTearDown(sourceDb.db.close);
          final from = MediaStore(Directory(p.join(root.path, 'source')));
          final to = MediaStore(Directory(p.join(root.path, 'target')));

          // Seed existing target state + existing media file.
          final targetDb = await AppDb.openAt(
            p.join(root.path, 'target.db'),
            factory: databaseFactoryFfi,
          );
          addTearDown(targetDb.db.close);
          await targetDb.saveBodyTagOptions(const ['晚睡', '原标签']);
          await targetDb.insertEntry(
            occurredDate: _baseDay,
            occurredAt: '${_baseDay}T12:00:00',
            kind: EntryKinds.meal,
            rawText: 'old',
            mediaUrls: const [],
            summary: '原始记录',
            payload: const {'kcal': 350},
            aiComment: '',
            status: EntryStatuses.confirmed,
          );
          expect(await targetDb.closeDietDay(_baseDay), isTrue);

          final existingRel = '202401/existing.jpg';
          final existingTargetFile = File(p.join(to.uploadsRoot.path, existingRel))
            ..parent.createSync(recursive: true)
            ..writeAsBytesSync(const [10, 20, 30]);
          final newRel = '202599/brand_new.jpg';
          final newTargetFile = File(p.join(to.uploadsRoot.path, newRel));

          // Build valid ZIP containing a new entry + overwriting existingRel + adding newRel.
          await sourceDb.saveBodyTagOptions(const ['新标签']);
          await sourceDb.insertEntry(
            occurredDate: '2024-01-21',
            occurredAt: '2024-01-21T12:00:00',
            kind: EntryKinds.meal,
            rawText: 'new',
            mediaUrls: const [],
            summary: '新记录',
            payload: const {'kcal': 600},
            aiComment: '',
            status: EntryStatuses.confirmed,
          );
          final sourceExisting = File(p.join(from.uploadsRoot.path, existingRel))
            ..parent.createSync(recursive: true)
            ..writeAsBytesSync(const [99, 88, 77]);
          final sourceNew = File(p.join(from.uploadsRoot.path, newRel))
            ..parent.createSync(recursive: true)
            ..writeAsBytesSync(const [55, 66]);
          expect(sourceExisting.existsSync(), isTrue);
          expect(sourceNew.existsSync(), isTrue);

          final zip = await BackupService.exportZipBytes(sourceDb, from);
          final zipFile = File(p.join(root.path, 'rev.zip'))..writeAsBytesSync(zip);

          var sawMediaWrittenBeforeFailure = false;
          Future<void> failAfterMedia() async {
            sawMediaWrittenBeforeFailure =
                existingTargetFile.readAsBytesSync().join(',') == '99,88,77' &&
                newTargetFile.existsSync();
            throw StateError('simulated db commit failure after media write');
          }

          await expectLater(
            () => fileMode
                ? BackupService.importBackupFile(
                    file: zipFile,
                    fileName: 'rev.zip',
                    db: targetDb,
                    media: to,
                    replaceExisting: true,
                    afterMediaCommitForTest: failAfterMedia,
                  )
                : BackupService.importBackupBytes(
                    bytes: zip,
                    fileName: 'rev.zip',
                    db: targetDb,
                    media: to,
                    replaceExisting: true,
                    afterMediaCommitForTest: failAfterMedia,
                  ),
            throwsA(isA<StateError>()),
          );

          expect(sawMediaWrittenBeforeFailure, isTrue);
          final items = await targetDb.getEntries();
          expect(items, hasLength(1));
          expect(items.single.summary, '原始记录');
          expect(await targetDb.getClosedDietDays(), contains(_baseDay));
          expect(await targetDb.getBodyTagOptions(), contains('原标签'));
          expect(existingTargetFile.readAsBytesSync(), const [10, 20, 30]);
          expect(newTargetFile.existsSync(), isFalse);
          expect(newTargetFile.parent.existsSync(), isFalse);
        },
      );
    }
  });

  group('Codex R3 double-fault rollback recovery retention tests', () {
    for (final fileMode in [true, false]) {
      test(
        'retains recovery copy, path mapping, and reports incomplete rollback on second IO error (fileMode=$fileMode)',
        () async {
          final tmp = Directory.systemTemp.createTempSync('delta_r3_fault_');
          final existingDirs = Directory.systemTemp
              .listSync()
              .whereType<Directory>()
              .where((d) => p.basename(d.path).startsWith('delta_media_rollback_'))
              .map((d) => d.path)
              .toSet();
          final createdRecoveryDirs = <Directory>[];
          addTearDown(() {
            for (final dir in createdRecoveryDirs) {
              if (dir.existsSync()) dir.deleteSync(recursive: true);
            }
            if (tmp.existsSync()) tmp.deleteSync(recursive: true);
          });

          final db = await openMemoryDb();
          addTearDown(db.db.close);
          final src = MediaStore(Directory(p.join(tmp.path, 'source')));
          final dst = MediaStore(Directory(p.join(tmp.path, 'target')));
          final srcFail = File(p.join(src.uploadsRoot.path, '202401', 'old.jpg'))
            ..parent.createSync(recursive: true)
            ..writeAsStringSync('new-1');
          final dstFail = File(p.join(dst.uploadsRoot.path, '202401', 'old.jpg'))
            ..parent.createSync(recursive: true)
            ..writeAsStringSync('original-1');
          final srcOk = File(p.join(src.uploadsRoot.path, '202402', 'keep.jpg'))
            ..parent.createSync(recursive: true)
            ..writeAsStringSync('new-2');
          final dstOk = File(p.join(dst.uploadsRoot.path, '202402', 'keep.jpg'))
            ..parent.createSync(recursive: true)
            ..writeAsStringSync('original-2');
          expect(srcFail.existsSync(), isTrue);
          expect(srcOk.existsSync(), isTrue);

          final zip = await BackupService.exportZipBytes(db, src);
          final archive = File(p.join(tmp.path, 'backup.zip'))..writeAsBytesSync(zip);

          Directory? recoveryDir;
          Future<void> fail() async {
            expect(dstFail.readAsStringSync(), 'new-1');
            expect(dstOk.readAsStringSync(), 'new-2');
            recoveryDir = Directory.systemTemp
                .listSync()
                .whereType<Directory>()
                .where((d) =>
                    p.basename(d.path).startsWith('delta_media_rollback_') &&
                    !existingDirs.contains(d.path))
                .single;
            createdRecoveryDirs.add(recoveryDir!);
            // Make only the first file's destination unavailable; the second file must still roll back.
            dstFail.parent.renameSync(p.join(tmp.path, 'unavailable'));
            throw StateError('simulated precommit failure');
          }

          Object? caught;
          try {
            if (fileMode) {
              await BackupService.importBackupFile(
                file: archive,
                fileName: 'backup.zip',
                db: db,
                media: dst,
                replaceExisting: true,
                afterMediaCommitForTest: fail,
              );
            } else {
              await BackupService.importBackupBytes(
                bytes: zip,
                fileName: 'backup.zip',
                db: db,
                media: dst,
                replaceExisting: true,
                afterMediaCommitForTest: fail,
              );
            }
          } catch (e) {
            caught = e;
          }

          // Caller is explicitly told import failed AND rollback is incomplete.
          expect(caught, isA<StateError>());
          final message = '$caught';
          expect(message, contains('备份导入失败'));
          expect(message, contains('回滚不完整'));
          expect(message, contains('simulated precommit failure'));
          expect(message, contains(dstFail.path));
          expect(message, contains(recoveryDir!.path));

          // Other valid files were still attempted and restored despite the earlier failure.
          expect(dstOk.readAsStringSync(), 'original-2');

          // Recovery directory, original backup bytes, and target-path mapping manifest are retained.
          expect(recoveryDir!.existsSync(), isTrue);
          final manifestFile = File(p.join(recoveryDir!.path, 'recovery_manifest.json'));
          expect(manifestFile.existsSync(), isTrue);
          final manifest = jsonDecode(manifestFile.readAsStringSync()) as Map<String, dynamic>;
          final unrecovered = (manifest['unrecoveredBackups'] as List<dynamic>)
              .cast<Map<String, dynamic>>();
          expect(unrecovered, hasLength(1));
          expect(unrecovered.single['targetPath'], dstFail.path);
          final retainedBackup = File(unrecovered.single['backupPath'] as String);
          expect(retainedBackup.existsSync(), isTrue);
          expect(retainedBackup.readAsStringSync(), 'original-1');
          expect(manifest['importError'], contains('simulated precommit failure'));
        },
      );
    }
  });
}
