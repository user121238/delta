import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/data/media_store.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/services/ai_client.dart';
import 'package:delta_mobile/services/local_review_service.dart';
import 'package:delta_mobile/ui/chat_page.dart';
import 'package:delta_mobile/ui/trends_page.dart';
import 'package:delta_mobile/ui/widgets/local_review_panel.dart';

const UserProfile _confirmedProfile = UserProfile(
  gender: '男',
  age: 30,
  heightCm: 172,
  bmrKcal: 1620,
  sedentaryTdeeKcal: 1940,
  targetWeightJin: 132.0,
  dailyCalorieBudget: 1750,
  exerciseBonusRatio: 0.5,
  proteinGoalG: 100,
  carbsGoalG: 180,
  fatGoalG: 55,
  preferences: 'PROFILE_SECRET_MARKER_001',
  budgetConfirmed: true,
  targetWeightConfirmed: true,
);

Future<AppDb> _openMemoryDb() => AppDb.openAt(
      inMemoryDatabasePath,
      factory: databaseFactoryFfi,
    );

Future<EntryItem> _insertMeal(
  AppDb db, {
  required String date,
  int? kcal,
  double? proteinG,
  double? carbsG,
  double? fatG,
  bool isHighSodium = false,
  String summary = '测试餐食',
  String rawText = '测试原始文字',
  String status = EntryStatuses.confirmed,
  List<Map<String, dynamic>>? items,
  List<String> mediaUrls = const [],
}) {
  return db.insertEntry(
    occurredDate: date,
    occurredAt: '${date}T12:00:00',
    kind: EntryKinds.meal,
    rawText: rawText,
    mediaUrls: mediaUrls,
    summary: summary,
    payload: {
      'kcal': ?kcal,
      'protein_g': ?proteinG,
      'carbs_g': ?carbsG,
      'fat_g': ?fatG,
      if (isHighSodium) 'is_high_sodium': true,
      'items': ?items,
    },
    aiComment: '',
    status: status,
  );
}

void main() {
  sqfliteFfiInit();

  group('D16-01 Local Review Periods & Exact Math', () {
    test('fixed date 2026-03-02, cross-year, leap month, and in-progress labels', () {
      // Fixed today = 2026-03-02 (Monday)
      final weekly = ReviewPeriodRange.resolveDefault(ReviewPeriodKind.weekly, '2026-03-02');
      expect(weekly.startDate, '2026-02-23');
      expect(weekly.endDate, '2026-03-01');
      expect(weekly.totalDays, 7);
      expect(weekly.isInProgress, isFalse);

      final monthly = ReviewPeriodRange.resolveDefault(ReviewPeriodKind.monthly, '2026-03-02');
      expect(monthly.startDate, '2026-02-01');
      expect(monthly.endDate, '2026-02-28');
      expect(monthly.totalDays, 28);
      expect(monthly.isInProgress, isFalse);

      final last7 = ReviewPeriodRange.resolveDefault(ReviewPeriodKind.last7, '2026-03-02');
      expect(last7.startDate, '2026-02-24');
      expect(last7.endDate, '2026-03-02');
      expect(last7.isInProgress, isTrue);
      expect(last7.displayLabel, contains('截至今天'));

      // Cross-year
      final crossYearWeek = ReviewPeriodRange.resolveDefault(ReviewPeriodKind.weekly, '2026-01-01');
      expect(crossYearWeek.startDate, '2025-12-22');
      expect(crossYearWeek.endDate, '2025-12-28');
      final crossYearMonth = ReviewPeriodRange.resolveDefault(ReviewPeriodKind.monthly, '2026-01-15');
      expect(crossYearMonth.startDate, '2025-12-01');
      expect(crossYearMonth.endDate, '2025-12-31');

      // Leap month (2024-02 has 29 days)
      final leapMonth = ReviewPeriodRange.resolveDefault(ReviewPeriodKind.monthly, '2024-03-02');
      expect(leapMonth.startDate, '2024-02-01');
      expect(leapMonth.endDate, '2024-02-29');
      expect(leapMonth.totalDays, 29);

      // Stepping into current week clamps to today and labels "截至今天"
      final currentWeek = weekly.shift(1, '2026-03-02')!;
      expect(currentWeek.startDate, '2026-03-02');
      expect(currentWeek.endDate, '2026-03-02');
      expect(currentWeek.isInProgress, isTrue);
      expect(currentWeek.displayLabel, contains('截至今天'));
    });

    test('empty period shows 暂无可比较数据 for all zero denominators', () async {
      final db = await _openMemoryDb();
      addTearDown(db.db.close);
      await db.saveProfile(const UserProfile.unconfigured());

      final report = await db.buildLocalReview('2026-03-02', kind: ReviewPeriodKind.weekly);
      expect(report.dietSummary.totalDays, 7);
      expect(report.dietSummary.completedDays, 0);
      expect(report.avgIntakeText, '暂无可比较数据');
      expect(report.withinBudgetText, '暂无可比较数据');
      expect(report.proteinStats.averageText, '暂无可比较数据');
      expect(report.proteinStats.goalText, '暂无可比较数据');
      expect(report.weightStats.hasData, isFalse);
      expect(report.workoutStats.hasData, isFalse);
      expect(report.optionalAction, isNull);
      expect(report.estimatedGoalDate, isNull);
    });

    test('4 complete days (1500,1700,1800,2000), 1 partial, 2 empty -> 4/7, avg 1750, budget 2/3, keeps weight/workout on incomplete days, unknown != 0', () async {
      final db = await _openMemoryDb();
      addTearDown(db.db.close);
      await db.saveProfile(_confirmedProfile);

      // Complete days: 02-23 (1500), 02-24 (1700), 02-25 (1800), 02-26 (2000)
      await _insertMeal(db, date: '2026-02-23', kcal: 1500, proteinG: 110, carbsG: 160, fatG: 0, items: [
        {'name': '鸡胸肉', 'kcal': 1500, 'source': FoodSourceLabels.packaging},
      ]);
      await _insertMeal(db, date: '2026-02-24', kcal: 1700, proteinG: 90, carbsG: null, fatG: 40, items: [
        {'name': '家常菜', 'kcal': 1700, 'source': FoodSourceLabels.personalCalibration},
      ]);
      await _insertMeal(db, date: '2026-02-25', kcal: 1800, proteinG: 120, carbsG: 190, fatG: 50, items: [
        {'name': '食堂', 'kcal': 1800, 'source': FoodSourceLabels.offlineReference},
      ]);
      await _insertMeal(db, date: '2026-02-26', kcal: 2000, proteinG: null, carbsG: 170, fatG: 60);
      for (final d in ['2026-02-23', '2026-02-24', '2026-02-25', '2026-02-26']) {
        expect(await db.closeDietDay(d), isTrue);
      }

      // 1 partial day: 02-27 (not closed)
      await _insertMeal(db, date: '2026-02-27', kcal: 600, proteinG: 30);

      // 2 empty days: 02-28, 03-01 — put valid morning weight & workout on empty/partial days!
      await db.insertEntry(
        occurredDate: '2026-02-28',
        occurredAt: '2026-02-28T07:30:00',
        kind: EntryKinds.weight,
        rawText: '140.4 斤',
        mediaUrls: const [],
        summary: '晨重 140.4 斤',
        payload: const {'jin': 140.4, 'kg': 70.2},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
      await db.insertEntry(
        occurredDate: '2026-03-01',
        occurredAt: '2026-03-01T18:00:00',
        kind: EntryKinds.workout,
        rawText: '骑行',
        mediaUrls: const [],
        summary: '通勤骑行',
        payload: const {'active_kcal': 360, 'distance_km': 12.5, 'avg_hr': 142},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );

      final report = await db.buildLocalReview(
        '2026-03-02',
        kind: ReviewPeriodKind.weekly,
        budgetOverrideByDate: const {
          '2026-02-23': 1750,
          '2026-02-24': 1750,
          '2026-02-25': 1750,
          '2026-02-26': null, // No budget on 4th completed day
        },
      );

      expect(report.dietSummary.totalDays, 7);
      expect(report.dietSummary.completedDays, 4);
      expect(report.dietSummary.partialDays, 1);
      expect(report.dietSummary.emptyDays, 2);
      expect(report.dietSummary.avgCompletedIntakeKcal, 1750);
      expect(report.dietSummary.completedWithBudgetDays, 3);
      expect(report.dietSummary.withinBudgetDays, 2);
      expect(report.coverageHeadline, contains('4/7'));
      expect(report.withinBudgetText, '2/3 天');

      // Weight & workout on empty diet days are preserved!
      expect(report.weightStats.sampleDays, 1);
      expect(report.weightStats.averageJin, 140.4);
      expect(report.workoutStats.sessionCount, 1);
      expect(report.workoutStats.totalActiveKcal, 360);
      expect(report.workoutStats.totalDistanceKm, 12.5);
      expect(report.workoutStats.avgHr, 142);

      // Macros: unknown is excluded (never zero); explicit 0 fat IS included!
      expect(report.proteinStats.completeDays, 3); // 02-26 null excluded
      expect(report.proteinStats.averageG, 106.7); // (110+90+120)/3
      expect(report.proteinStats.goalHitDays, 2); // 110 & 120 >= 100
      expect(report.proteinStats.goalComparableDays, 3);

      expect(report.carbsStats.completeDays, 3); // 02-24 null excluded
      expect(report.carbsStats.averageG, 173.3); // (160+190+170)/3

      expect(report.fatStats.completeDays, 4); // 02-23 explicit 0 INCLUDED!
      expect(report.fatStats.averageG, 37.5); // (0+40+50+60)/4

      // Food sources preserve D15 labels
      expect(report.foodSourceCounts[FoodSourceLabels.packaging], 1);
      expect(report.foodSourceCounts[FoodSourceLabels.personalCalibration], 1);
      expect(report.foodSourceCounts[FoodSourceLabels.offlineReference], 1);
      expect(report.estimatedGoalDate, isNull);
    });

    test('D16-02 life context lists adjacent-day facts non-causally and caps optional action at 1', () async {
      final db = await _openMemoryDb();
      addTearDown(db.db.close);
      await db.saveProfile(_confirmedProfile);
      await db.toggleBodyTag('2026-02-25', '晚睡');
      await _insertMeal(db, date: '2026-02-25', kcal: 1600, isHighSodium: true);
      await db.insertEntry(
        occurredDate: '2026-02-26',
        occurredAt: '2026-02-26T07:20:00',
        kind: EntryKinds.weight,
        rawText: '141.2 斤',
        mediaUrls: const [],
        summary: '晨重 141.2 斤',
        payload: const {'jin': 141.2, 'kg': 70.6},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );

      final report = await db.buildLocalReview('2026-03-02', kind: ReviewPeriodKind.weekly);
      expect(report.adjacentObservations, isNotEmpty);
      final obsText = report.adjacentObservations.first.text;
      expect(obsText, contains('02-26'));
      expect(obsText, contains('前一日（02-25）'));
      expect(obsText, contains('高钠饮食'));
      expect(obsText, contains('晚睡'));
      for (final banned in ['因为', '导致', '引起', '造成', '惩罚', '诊断']) {
        expect(obsText, isNot(contains(banned)));
        if (report.optionalAction != null) {
          expect(report.optionalAction!, isNot(contains(banned)));
        }
      }
      // Only a single optionalAction string field exists (<= 1).
      expect(report.optionalAction, isA<String>());
    });

    test('editing original entry refreshes local review and matches TrendsPage weight logic', () async {
      final db = await _openMemoryDb();
      addTearDown(db.db.close);
      await db.saveProfile(_confirmedProfile);

      final meal = await _insertMeal(db, date: '2026-03-01', kcal: 500, summary: '午餐');
      await db.closeDietDay('2026-03-01');
      await db.insertEntry(
        occurredDate: '2026-03-01',
        occurredAt: '2026-03-01T07:30:00',
        kind: EntryKinds.weight,
        rawText: '140.0',
        mediaUrls: const [],
        summary: '晨重 140.0 斤',
        payload: const {'jin': 140.0, 'kg': 70.0},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );

      final r1 = await db.buildLocalReview('2026-03-02', kind: ReviewPeriodKind.weekly);
      expect(r1.dietSummary.avgCompletedIntakeKcal, 500);

      // Edit entry & re-close -> report reflects updated kcal immediately
      await db.updateEntry(meal.id, payload: const {'kcal': 800});
      await db.closeDietDay('2026-03-01');
      final r2 = await db.buildLocalReview('2026-03-02', kind: ReviewPeriodKind.weekly);
      expect(r2.dietSummary.avgCompletedIntakeKcal, 800);

      // Cross-check with AppDb.getTrends on rolling last7
      final trends = await db.getTrends('2026-03-02', days: 14);
      final last7 = await db.buildLocalReview('2026-03-02', kind: ReviewPeriodKind.last7);
      expect(last7.dietSummary.completedDays, trends.weeklySummary.dietSummary.completedDays);
      expect(
        last7.dietSummary.avgCompletedIntakeKcal,
        trends.weeklySummary.dietSummary.avgCompletedIntakeKcal,
      );
      expect(last7.weightStats.points.last.weightJin, trends.weightPoints.last.weightJin);
    });
  });

  group('D16-03 Minimal Outbound Scope (P0)', () {
    test('every disabled category marker is absent from actual HTTP request, history, toolArgs, and attachments; positive control includes it', () async {
      final db = await _openMemoryDb();
      addTearDown(db.db.close);
      await db.saveProfile(_confirmedProfile);
      await db.toggleBodyTag('2026-02-26', 'STATE_SECRET_MARKER_004');
      await db.upsertDailyWeather(const DailyWeather(
        date: '2026-02-26',
        wmoCode: 61,
        condition: WeatherConditions.rain,
        label: 'WEATHER_SECRET_MARKER_005',
        updatedAt: '2026-02-26T08:00:00Z',
      ));
      await db.upsertCalibratedFood(const CalibratedFood(
        id: 'cal-1',
        name: '鸡胸肉',
        portion: '100g',
        kcal: 165,
        note: 'CAL_NOTE_SECRET_MARKER_006',
        updatedAt: '2026-02-26T00:00:00Z',
      ));

      final mealHighNa = await _insertMeal(
        db,
        date: '2026-02-26',
        kcal: 1500,
        summary: 'HISTORY_SECRET_MARKER_002',
        rawText: 'MEAL_RAW_SECRET_MARKER_007',
        isHighSodium: true,
        mediaUrls: const ['/uploads/HIST_IMG_SECRET_008.jpg'],
      );
      final mealClean = await _insertMeal(
        db,
        date: '2026-02-26',
        kcal: 400,
        summary: 'VERIFIED_MEAL_HISTORY_014',
        rawText: 'CLEAN_MEAL_RAW_015',
      );
      final note = await db.insertEntry(
        occurredDate: '2026-02-26',
        occurredAt: '2026-02-26T23:45:00',
        kind: EntryKinds.note,
        rawText: 'NOTE_SECRET_MARKER_009',
        mediaUrls: const [],
        summary: 'NOTE_SUMMARY_MARKER_010 晚睡',
        payload: const {'tags': ['sleep'], 'bedtime': '23:45'},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
      final history = [
        ChatMessageItem(
          id: 1,
          role: 'user',
          content: 'CHAT_HISTORY_SECRET_003',
          mediaUrls: const ['/uploads/HIST_IMG_SECRET_008.jpg'],
          linkedEntryIds: [mealClean.id],
          createdAt: '2026-02-26T10:00:00',
        ),
        const ChatMessageItem(
          id: 2,
          role: 'user',
          content: 'UNLINKED_LEGACY_SECRET_013',
          mediaUrls: [],
          linkedEntryIds: [],
          createdAt: '2026-02-26T12:00:00',
        ),
        ChatMessageItem(
          id: 3,
          role: 'user',
          content: 'LINKED_NOTE_MSG_SECRET_011',
          mediaUrls: const [],
          linkedEntryIds: [note.id],
          createdAt: '2026-02-26T23:50:00',
        ),
      ];
      const fakeImages = ['data:image/jpeg;base64,IMG_ATTACH_SECRET_012'];
      const config = AiConfig(
        baseUrl: 'https://mock-ai.example/v1',
        apiKey: 'mock-key',
        model: 'mock-model',
      );
      final report = await db.buildLocalReview('2026-03-02', kind: ReviewPeriodKind.weekly);

      Future<String> captureBody(AiSendScope scope) async {
        String captured = '';
        final client = MockClient((req) async {
          captured = req.body;
          return http.Response(
            jsonEncode({
              'choices': [
                {'message': {'content': '模拟解释完成'}}
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          );
        });
        final snapshot = await db.buildScopedContextSnapshot('2026-03-02', scope: scope);
        final payload = buildFilteredAiPayload(
          config: config,
          scope: scope,
          snapshotText: snapshot,
          reviewReport: report,
          history: history,
          imageDataUrls: fakeImages,
          noteEntryIds: {note.id},
          knownNonNoteEntryIds: {mealHighNa.id, mealClean.id},
          highSodiumEntryIds: {mealHighNa.id},
        );
        await AiClient.explainLocalReview(config: config, payload: payload, client: client);
        // Preview must come from the exact same payload!
        expect(payload.previewText.contains('PROFILE_SECRET_MARKER_001'), scope.includeProfile);
        expect(payload.previewText.contains('STATE_SECRET_MARKER_004'), scope.includeBodyState);
        expect(payload.previewText.contains('WEATHER_SECRET_MARKER_005'), scope.includeWeather);
        return captured;
      }

      // 1. ALL OFF -> zero markers leaked anywhere
      final minBody = await captureBody(AiSendScope.minimal);
      for (final marker in [
        'PROFILE_SECRET_MARKER_001',
        'HISTORY_SECRET_MARKER_002',
        'CHAT_HISTORY_SECRET_003',
        'STATE_SECRET_MARKER_004',
        'WEATHER_SECRET_MARKER_005',
        'CAL_NOTE_SECRET_MARKER_006',
        'MEAL_RAW_SECRET_MARKER_007',
        'HIST_IMG_SECRET_008',
        'NOTE_SECRET_MARKER_009',
        'NOTE_SUMMARY_MARKER_010',
        'LINKED_NOTE_MSG_SECRET_011',
        'IMG_ATTACH_SECRET_012',
        'UNLINKED_LEGACY_SECRET_013',
        'VERIFIED_MEAL_HISTORY_014',
      ]) {
        expect(minBody, isNot(contains(marker)), reason: 'leaked $marker when minimal');
      }

      // 2. Positive control: ALL ON -> every marker IS present
      final allBody = await captureBody(AiSendScope.all);
      for (final marker in [
        'PROFILE_SECRET_MARKER_001',
        'HISTORY_SECRET_MARKER_002',
        'CHAT_HISTORY_SECRET_003',
        'STATE_SECRET_MARKER_004',
        'WEATHER_SECRET_MARKER_005',
        'CAL_NOTE_SECRET_MARKER_006',
        'MEAL_RAW_SECRET_MARKER_007',
        'HIST_IMG_SECRET_008',
        'NOTE_SECRET_MARKER_009',
        'NOTE_SUMMARY_MARKER_010',
        'LINKED_NOTE_MSG_SECRET_011',
        'IMG_ATTACH_SECRET_012',
        'UNLINKED_LEGACY_SECRET_013',
        'VERIFIED_MEAL_HISTORY_014',
      ]) {
        expect(allBody, contains(marker), reason: 'positive control missing $marker');
      }

      // 3. History ON, Notes OFF -> verified non-note meal history kept,
      //    linked note turns AND unlinked legacy turns AND images excluded.
      final histNoNotes = await captureBody(const AiSendScope(
        includeProfile: false,
        includeHistory: true,
        includeBodyState: false,
        includeNotes: false,
        includeWeather: false,
        includeImages: false,
      ));
      expect(histNoNotes, contains('CHAT_HISTORY_SECRET_003'));
      expect(histNoNotes, contains('HISTORY_SECRET_MARKER_002'));
      expect(histNoNotes, contains('VERIFIED_MEAL_HISTORY_014'));
      expect(histNoNotes, isNot(contains('NOTE_SECRET_MARKER_009')));
      expect(histNoNotes, isNot(contains('NOTE_SUMMARY_MARKER_010')));
      expect(histNoNotes, isNot(contains('MEAL_RAW_SECRET_MARKER_007')));
      expect(histNoNotes, isNot(contains('LINKED_NOTE_MSG_SECRET_011')));
      expect(histNoNotes, isNot(contains('UNLINKED_LEGACY_SECRET_013')));
      expect(histNoNotes, isNot(contains('HIST_IMG_SECRET_008')));
      expect(histNoNotes, isNot(contains('IMG_ATTACH_SECRET_012')));
    });

    testWidgets('refusing consent in LocalReviewPanel sends 0 requests and keeps local numbers identical', (tester) async {
      final tmpDir = Directory.systemTemp.createTempSync('delta_d16_consent_');
      addTearDown(() => tmpDir.deleteSync(recursive: true));
      final db = (await tester.runAsync(() => AppDb.openAt(
            p.join(tmpDir.path, 'delta.db'),
            factory: databaseFactoryFfi,
          )))!;
      addTearDown(db.db.close);
      await tester.runAsync(() async {
        await db.saveProfile(_confirmedProfile);
        await db.saveAiConfig(const AiConfig(
          baseUrl: 'https://explain-test.example/v1',
          apiKey: 'mock-key',
          model: 'mock-model',
        ));
        await _insertMeal(db, date: '2026-02-26', kcal: 1600, summary: '午餐沙拉');
        await db.closeDietDay('2026-02-26');
      });
      final entries = (await tester.runAsync(() => db.getEntries(limit: 50)))!;
      final closed = (await tester.runAsync(() => db.getClosedDietDays()))!;

      var requestCount = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: LocalReviewPanel(
                db: db,
                media: MediaStore(tmpDir),
                entries: entries,
                messages: const [],
                profile: _confirmedProfile,
                bodyTags: const {},
                dailyWeather: const {},
                closedDietDays: closed,
                todayDateOverride: '2026-03-02',
                onRefresh: () async {},
                httpClientFactory: () => MockClient((req) async {
                  requestCount++;
                  return http.Response('{}', 200);
                }),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(requestCount, 0);
      expect(find.textContaining('2026-02-23 至 2026-03-01'), findsOneWidget);
      expect(find.textContaining('完整 1/7 天'), findsOneWidget);

      final btn = find.byKey(const ValueKey('btn-ai-explain'));
      await tester.ensureVisible(btn);
      await tester.pumpAndSettle();
      await tester.tap(btn);
      await tester.pumpAndSettle();
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
        await tester.pump(const Duration(milliseconds: 50));
        final approveBtn = find.widgetWithText(FilledButton, '同意并发送');
        if (approveBtn.evaluate().isNotEmpty &&
            tester.widget<FilledButton>(approveBtn).onPressed != null) {
          break;
        }
      }
      await tester.pumpAndSettle();
      expect(find.text('联网发送确认'), findsOneWidget);
      expect(find.text('接收方：explain-test.example（mock-model）'), findsOneWidget);
      expect(find.byKey(const ValueKey('ai-send-preview-text')), findsOneWidget);

      await tester.tap(find.text('暂不发送'));
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
        await tester.pump(const Duration(milliseconds: 50));
        if (find.text('联网发送确认').evaluate().isEmpty) break;
      }
      await tester.pumpAndSettle();
      expect(find.text('联网发送确认'), findsNothing);
      expect(find.byKey(const ValueKey('ai-send-preview-text')), findsNothing);
      expect(requestCount, 0);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('local-review-coverage'))).data,
        contains('完整 1/7 天'),
      );
      // Narrow explain refusal never pollutes general aiText consent.
      expect(
        await tester.runAsync(
          () => db.getNetworkConsent(NetworkConsentScopes.aiText('https://explain-test.example/v1')),
        ),
        isNull,
      );
      expect(
        await tester.runAsync(
          () => db.getNetworkConsent(
            NetworkConsentScopes.aiExplain('https://explain-test.example/v1', 'ps'),
          ),
        ),
        isFalse,
      );
    });

    test('scoped explain consent keys stay isolated across expand/shrink/restart and broader aiText', () async {
      final tmpDir = Directory.systemTemp.createTempSync('delta_d16_scope_persist_');
      addTearDown(() => tmpDir.deleteSync(recursive: true));
      final dbPath = p.join(tmpDir.path, 'delta.db');
      const url = 'https://scope-persist.example/v1';

      final db1 = await AppDb.openAt(dbPath, factory: databaseFactoryFfi);
      await db1.setNetworkConsent(NetworkConsentScopes.aiExplain(url, 'ps'), true);
      expect(await db1.getNetworkConsent(NetworkConsentScopes.aiExplain(url, 'ps')), isTrue);
      // Narrow explain approval cannot grant wider explain, chat text, or images.
      expect(await db1.getNetworkConsent(NetworkConsentScopes.aiExplain(url, 'psn')), isNull);
      expect(await db1.getNetworkConsent(NetworkConsentScopes.aiText(url)), isNull);
      expect(await db1.getNetworkConsent(NetworkConsentScopes.aiImages(url)), isNull);
      // Shrinking scope has its own explicit key too.
      expect(await db1.getNetworkConsent(NetworkConsentScopes.aiExplain(url, 'p')), isNull);
      await db1.db.close();

      // Reopen DB (simulating app restart): isolation persists.
      final db2 = await AppDb.openAt(dbPath, factory: databaseFactoryFfi);
      addTearDown(db2.db.close);
      expect(await db2.getNetworkConsent(NetworkConsentScopes.aiExplain(url, 'ps')), isTrue);
      expect(await db2.getNetworkConsent(NetworkConsentScopes.aiExplain(url, 'psn')), isNull);
      expect(await db2.getNetworkConsent(NetworkConsentScopes.aiText(url)), isNull);
    });
  });

  group('D16-04 Atomic Change Confirmation (P0)', () {
    test('refusal, double-tap/replay, stale data after preview, and 2nd-write failure rollback', () async {
      final db = await _openMemoryDb();
      addTearDown(db.db.close);
      await db.saveProfile(_confirmedProfile);

      final m1 = await _insertMeal(db, date: '2026-02-26', kcal: 500, summary: '午餐A');
      final m2 = await _insertMeal(db, date: '2026-02-27', kcal: 600, summary: '晚餐B');
      await db.closeDietDay('2026-02-26');
      await db.closeDietDay('2026-02-27');

      final parsed = AiParseResult(
        reply: '建议修改两条记录并调整预算',
        entries: [
          ExtractedEntry(
            occurredDate: '2026-02-26',
            kind: EntryKinds.meal,
            summary: '午餐A(修正)',
            aiComment: '',
            payload: const {'kcal': 420},
            mediaIndexes: const [],
            replaceEntryId: m1.id,
          ),
        ],
        restoreIds: const [],
        deleteIds: [m2.id],
        goalUpdates: const {'daily_calorie_budget': 1650},
      );

      final proposal = await AiClient.buildChangeProposal(
        db: db,
        parsed: parsed,
        rawText: '帮我改',
        proposalId: 'prop-fixed-001',
      );
      expect(proposal.affectedCount, 3);
      expect(proposal.requiresConfirmation, isTrue);

      // 1. Refusal -> never calling apply leaves DB completely untouched.
      expect((await db.getEntryById(m1.id))!.kcal, 500);
      expect((await db.getEntryById(m2.id)), isNotNull);
      expect((await db.getClosedDietDays()), containsAll(['2026-02-26', '2026-02-27']));

      // 2. 2nd-write failure -> atomic rollback leaves zero partial writes!
      await expectLater(
        () => db.applyAiChangeProposal(
          proposal,
          beforeItemWrite: (index, item) async {
            if (index == 1) throw StateError('simulated disk failure on item 2');
          },
        ),
        throwsA(isA<StateError>()),
      );
      expect((await db.getEntryById(m1.id))!.kcal, 500);
      expect((await db.getEntryById(m2.id)), isNotNull);
      expect((await db.getProfile()).dailyCalorieBudget, 1750);
      expect((await db.getClosedDietDays()), containsAll(['2026-02-26', '2026-02-27']));

      // 3. Stale data after preview -> throws AiChangeStaleException, zero writes.
      await db.updateEntry(m1.id, summary: '用户刚改了');
      // Force updated_at difference in case test runs inside the same second.
      await db.db.rawUpdate(
        'UPDATE entries SET updated_at = ? WHERE id = ?',
        ['2099-01-01 00:00:00', m1.id],
      );
      await expectLater(
        () => db.applyAiChangeProposal(proposal),
        throwsA(isA<AiChangeStaleException>()),
      );
      expect((await db.getEntryById(m2.id)), isNotNull);
      expect((await db.getProfile()).dailyCalorieBudget, 1750);

      // 4. Rebuild fresh preview -> apply once succeeds; replay/double-tap is no-op!
      final freshProposal = await AiClient.buildChangeProposal(
        db: db,
        parsed: parsed,
        rawText: '帮我改',
        proposalId: 'prop-fixed-002',
      );
      final first = await db.applyAiChangeProposal(freshProposal);
      expect(first.applied, isTrue);
      expect(first.affectedCount, 3);
      expect((await db.getEntryById(m1.id))!.kcal, 420);
      expect((await db.getEntryById(m2.id)), isNull);
      expect((await db.getDeletedEntries()).map((e) => e.id), contains(m2.id));
      expect((await db.getProfile()).dailyCalorieBudget, 1650);
      // Both affected diet dates reopened atomically
      final closedAfter = await db.getClosedDietDays();
      expect(closedAfter, isNot(contains('2026-02-26')));
      expect(closedAfter, isNot(contains('2026-02-27')));

      final replay = await db.applyAiChangeProposal(freshProposal);
      expect(replay.applied, isFalse);
      expect(replay.alreadyCommitted, isTrue);
    });

    test('offline/timeout/cancel/late explain responses never change local review numbers', () async {
      final db = await _openMemoryDb();
      addTearDown(db.db.close);
      await db.saveProfile(_confirmedProfile);
      await _insertMeal(db, date: '2026-02-26', kcal: 1600);
      await db.closeDietDay('2026-02-26');
      await db.insertEntry(
        occurredDate: '2026-02-26',
        occurredAt: '2026-02-26T07:30:00',
        kind: EntryKinds.weight,
        rawText: '140.0',
        mediaUrls: const [],
        summary: '晨重',
        payload: const {'jin': 140.0, 'kg': 70.0},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );

      final before = await db.buildLocalReview('2026-03-02', kind: ReviewPeriodKind.weekly);
      const config = AiConfig(
        baseUrl: 'https://mock-ai.example/v1',
        apiKey: 'mock-key',
        model: 'mock-model',
      );
      final payload = buildFilteredAiPayload(
        config: config,
        scope: AiSendScope.minimal,
        snapshotText: '',
        reviewReport: before,
      );

      // Timeout case
      final timeoutClient = MockClient((_) async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        return http.Response('{}', 200);
      });
      await expectLater(
        () => AiClient.explainLocalReview(
          config: config,
          payload: payload,
          timeout: const Duration(milliseconds: 20),
          client: timeoutClient,
        ),
        throwsA(isA<TimeoutException>()),
      );

      // Success case
      final okClient = MockClient((_) async => http.Response(
            jsonEncode({'choices': [{'message': {'content': '好的，本周完整 1/7 天。'}}]}),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          ));
      final okText = await AiClient.explainLocalReview(
        config: config,
        payload: payload,
        client: okClient,
      );
      expect(okText, isNotEmpty);

      final after = await db.buildLocalReview('2026-03-02', kind: ReviewPeriodKind.weekly);
      expect(after.period.rangeLabel, before.period.rangeLabel);
      expect(after.dietSummary.completedDays, before.dietSummary.completedDays);
      expect(after.dietSummary.avgCompletedIntakeKcal, before.dietSummary.avgCompletedIntakeKcal);
      expect(after.weightStats.averageJin, before.weightStats.averageJin);
    });

    test('pure batch of 2 inserts enters confirmation, rolls back atomically on 2nd failure, and commits once', () async {
      final db = await _openMemoryDb();
      addTearDown(db.db.close);
      await db.saveProfile(_confirmedProfile);
      await _insertMeal(db, date: '2026-02-26', kcal: 500, summary: '既有早餐');
      await db.closeDietDay('2026-02-26');

      final parsed = const AiParseResult(
        reply: '新增两餐',
        entries: [
          ExtractedEntry(
            occurredDate: '2026-02-26',
            kind: EntryKinds.meal,
            summary: '新餐1',
            aiComment: '',
            payload: {'kcal': 300},
            mediaIndexes: [],
          ),
          ExtractedEntry(
            occurredDate: '2026-02-26',
            kind: EntryKinds.meal,
            summary: '新餐2',
            aiComment: '',
            payload: {'kcal': 400},
            mediaIndexes: [],
          ),
        ],
        restoreIds: [],
        deleteIds: [],
      );
      expect(parsed.hasMutatingActions, isTrue);

      final proposal = await AiClient.buildChangeProposal(
        db: db,
        parsed: parsed,
        rawText: '两餐',
        proposalId: 'batch-insert-001',
      );
      expect(proposal.requiresConfirmation, isTrue);
      expect(proposal.affectedCount, 2);

      // 2nd insert failure -> full rollback, closed diet day untouched!
      await expectLater(
        () => db.applyAiChangeProposal(
          proposal,
          beforeItemWrite: (idx, _) async {
            if (idx == 1) throw StateError('disk full on 2nd insert');
          },
        ),
        throwsA(isA<StateError>()),
      );
      expect((await db.getEntries()).length, 1);
      expect(await db.getClosedDietDays(), contains('2026-02-26'));

      // Commit succeeds once, reopens diet day; replay is a no-op.
      final res = await db.applyAiChangeProposal(proposal);
      expect(res.applied, isTrue);
      expect(res.affectedCount, 2);
      expect((await db.getEntries()).length, 3);
      expect(await db.getClosedDietDays(), isNot(contains('2026-02-26')));

      final replay = await db.applyAiChangeProposal(proposal);
      expect(replay.applied, isFalse);
      expect(replay.alreadyCommitted, isTrue);
      expect((await db.getEntries()).length, 3);
    });

    testWidgets('cancelling in-flight AI explain discards delayed late response and preserves local stats', (tester) async {
      final tmpDir = Directory.systemTemp.createTempSync('delta_d16_cancel_');
      addTearDown(() => tmpDir.deleteSync(recursive: true));
      final db = (await tester.runAsync(() => AppDb.openAt(
            p.join(tmpDir.path, 'delta.db'),
            factory: databaseFactoryFfi,
          )))!;
      addTearDown(db.db.close);
      await tester.runAsync(() async {
        await db.saveProfile(_confirmedProfile);
        await db.saveAiConfig(const AiConfig(
          baseUrl: 'https://cancel-test.example/v1',
          apiKey: 'mock-key',
          model: 'mock-model',
        ));
        await _insertMeal(db, date: '2026-02-26', kcal: 1600, summary: '午餐');
        await db.closeDietDay('2026-02-26');
      });
      final entries = (await tester.runAsync(() => db.getEntries(limit: 50)))!;
      final closed = (await tester.runAsync(() => db.getClosedDietDays()))!;
      final completer = Completer<http.Response>();

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: LocalReviewPanel(
                db: db,
                media: MediaStore(tmpDir),
                entries: entries,
                messages: const [],
                profile: _confirmedProfile,
                bodyTags: const {},
                dailyWeather: const {},
                closedDietDays: closed,
                todayDateOverride: '2026-03-02',
                onRefresh: () async {},
                httpClientFactory: () => MockClient((_) => completer.future),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final btn = find.byKey(const ValueKey('btn-ai-explain'));
      await tester.ensureVisible(btn);
      await tester.pumpAndSettle();
      await tester.tap(btn);
      await tester.pumpAndSettle();
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
        await tester.pump(const Duration(milliseconds: 50));
        final approveBtn = find.widgetWithText(FilledButton, '同意并发送');
        if (approveBtn.evaluate().isNotEmpty &&
            tester.widget<FilledButton>(approveBtn).onPressed != null) {
          break;
        }
      }
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '同意并发送'));
      for (var i = 0; i < 40; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
        await tester.pump(const Duration(milliseconds: 50));
        if (find.text('取消 AI 解释').evaluate().isNotEmpty) break;
      }
      expect(find.text('取消 AI 解释'), findsOneWidget);

      await tester.tap(find.text('取消 AI 解释'));
      await tester.pump();
      expect(find.text('已取消 AI 解释，本地统计结果未变化。'), findsOneWidget);

      // Now deliver the late response after cancellation.
      completer.complete(http.Response(
        jsonEncode({'choices': [{'message': {'content': 'LATE_STALE_RESPONSE_999'}}]}),
        200,
        headers: {'content-type': 'application/json; charset=utf-8'},
      ));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pumpAndSettle();

      expect(find.textContaining('LATE_STALE_RESPONSE_999'), findsNothing);
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('local-review-coverage'))).data,
        contains('完整 1/7 天'),
      );
      expect((await tester.runAsync(() => db.getEntries()))!.length, 1);
    });
  });

  group('D16-01 Widget Drill-Down & Trends Consistency', () {
    testWidgets('user can drill down from LocalReviewPanel into original EntryDetailPage', (tester) async {
      final tmpDir = Directory.systemTemp.createTempSync('delta_d16_drill_');
      addTearDown(() => tmpDir.deleteSync(recursive: true));
      final db = (await tester.runAsync(() => AppDb.openAt(
            p.join(tmpDir.path, 'delta.db'),
            factory: databaseFactoryFfi,
          )))!;
      addTearDown(db.db.close);
      await tester.runAsync(() async {
        await db.saveProfile(_confirmedProfile);
        await _insertMeal(db, date: '2026-02-26', kcal: 1650, summary: '清蒸鱼套餐');
        await db.closeDietDay('2026-02-26');
      });
      final entries = (await tester.runAsync(() => db.getEntries(limit: 50)))!;
      final closed = (await tester.runAsync(() => db.getClosedDietDays()))!;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: LocalReviewPanel(
                db: db,
                media: MediaStore(tmpDir),
                entries: entries,
                messages: const [],
                profile: _confirmedProfile,
                bodyTags: const {},
                dailyWeather: const {},
                closedDietDays: closed,
                todayDateOverride: '2026-03-02',
                onRefresh: () async {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('review-date-2026-02-26')));
      await tester.pumpAndSettle();
      expect(find.text('2026-02-26 原始记录'), findsOneWidget);
      expect(find.text('清蒸鱼套餐'), findsOneWidget);

      await tester.tap(find.text('清蒸鱼套餐'));
      await tester.pumpAndSettle();
      expect(find.text('饮食详情'), findsOneWidget);
      expect(find.textContaining('清蒸鱼套餐'), findsWidgets);
    });

    testWidgets('ChatPage mounts LocalReviewPanel first without breaking empty chat or TrendsPage', (tester) async {
      final tmpDir = Directory.systemTemp.createTempSync('delta_d16_chat_');
      addTearDown(() => tmpDir.deleteSync(recursive: true));
      final db = (await tester.runAsync(() => AppDb.openAt(
            p.join(tmpDir.path, 'delta.db'),
            factory: databaseFactoryFfi,
          )))!;
      addTearDown(db.db.close);
      await tester.runAsync(() => db.saveProfile(_confirmedProfile));
      final trends = (await tester.runAsync(() => db.getTrends('2026-03-02', days: 14)))!;

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ChatPage(
              db: db,
              media: MediaStore(tmpDir),
              entries: const [],
              messages: const [],
              profile: _confirmedProfile,
              todaySummary: trends.today,
              onRefresh: () async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('local-review-panel')), findsOneWidget);
      expect(find.text('本地复盘（离线可用）'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TrendsPage(
              trends: trends,
              targetWeightJin: _confirmedProfile.targetWeightJin,
              dailyBudgetKcal: _confirmedProfile.dailyCalorieBudget,
              profile: _confirmedProfile,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('今日能量账本'),
        260,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text('今日能量账本'), findsOneWidget);
    });
  });

  group('D16-05 Trend Range Experiment', () {
    test('evaluates sparse, plateau, reversing, and steady cohorts with exactGoalDate always null', () {
      final results = TrendRangeEvaluator.runStandardExperiment(
        todayDate: '2026-03-02',
        targetJin: 132.0,
      );
      expect(results.length, 4);
      for (final r in results) {
        // Print cohort stats for REPORT.md traceability.
        // ignore: avoid_print
        print(
          '[D16-05] ${r.cohort.label}: observed=${r.observedDays}d '
          'windows=${r.windowSampleCounts} rates=${r.weeklyRatesJin} '
          'eligible=${r.eligibleForRange} range=${r.optimisticDays}-${r.conservativeDays} '
          'exact=${r.exactGoalDate} verdict=${r.verdict}',
        );
        expect(r.exactGoalDate, isNull);
      }

      final byCohort = {for (final r in results) r.cohort: r};
      expect(byCohort[TrendRangeCohortKind.sparse]!.eligibleForRange, isFalse);
      expect(byCohort[TrendRangeCohortKind.plateau]!.eligibleForRange, isFalse);
      expect(byCohort[TrendRangeCohortKind.reversing]!.eligibleForRange, isFalse);
      expect(byCohort[TrendRangeCohortKind.steady]!.eligibleForRange, isTrue);
      expect(byCohort[TrendRangeCohortKind.steady]!.optimisticDays, isNotNull);
      expect(byCohort[TrendRangeCohortKind.steady]!.conservativeDays, isNotNull);
    });
  });
}
