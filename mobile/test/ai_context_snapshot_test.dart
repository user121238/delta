import 'dart:io';
import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/services/ai_client.dart';
import 'package:delta_mobile/services/local_review_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  late Directory tempDir;
  late AppDb db;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('delta_ai_ctx_test_');
    db = await AppDb.openAt(
      p.join(tempDir.path, 'delta.db'),
      factory: databaseFactoryFfi,
    );
    await db.saveProfile(const UserProfile(
      dailyCalorieBudget: 1600,
      exerciseBonusRatio: 0.5,
      targetWeightJin: 136,
      proteinGoalG: 110,
      carbsGoalG: 160,
      fatGoalG: 50,
      budgetConfirmed: true,
      targetWeightConfirmed: true,
    ));
  });

  tearDown(() async {
    await db.db.close();
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  test('7-day AI snapshot keeps 12-22..12-25 workouts and meals with exact metrics even with >12 newer entries', () async {
    // 12-22 meal + workout
    await db.insertEntry(
      occurredDate: '2026-12-22',
      occurredAt: '2026-12-22T12:00:00',
      kind: EntryKinds.meal,
      rawText: '午饭牛肉面',
      summary: '牛肉面',
      mediaUrls: const [],
      payload: {'kcal': 620, 'protein_g': 32.0, 'carbs_g': 75.0, 'fat_g': 18.0},
      aiComment: '',
      status: EntryStatuses.confirmed,
    );
    await db.insertEntry(
      occurredDate: '2026-12-22',
      occurredAt: '2026-12-22T18:30:00',
      kind: EntryKinds.workout,
      rawText: '骑行通勤',
      summary: '晚高峰骑行',
      mediaUrls: const [],
      payload: {'active_kcal': 350, 'distance_km': 8.2, 'duration_min': 35},
      aiComment: '',
      status: EntryStatuses.confirmed,
    );

    // 12-24 meal (high sodium) + workout (exact screenshot case)
    await db.insertEntry(
      occurredDate: '2026-12-24',
      occurredAt: '2026-12-24T12:30:00',
      kind: EntryKinds.meal,
      rawText: '外卖盖饭很咸',
      summary: '鸡腿盖饭',
      mediaUrls: const ['/uploads/202612/meal24.jpg'],
      payload: {'kcal': 1595, 'protein_g': 65.0, 'is_high_sodium': true},
      aiComment: '',
      status: EntryStatuses.confirmed,
    );
    await db.insertEntry(
      occurredDate: '2026-12-24',
      occurredAt: '2026-12-24T18:40:00',
      kind: EntryKinds.workout,
      rawText: '晚高峰通勤骑行 10.68 公里',
      summary: '晚高峰通勤骑行',
      mediaUrls: const [],
      payload: {'active_kcal': 588, 'distance_km': 10.68, 'duration_min': 48, 'avg_hr': 136},
      aiComment: '',
      status: EntryStatuses.confirmed,
    );

    // 12-25 workout (user explicitly reported AI missed this!)
    await db.insertEntry(
      occurredDate: '2026-12-25',
      occurredAt: '2026-12-25T19:00:00',
      kind: EntryKinds.workout,
      rawText: '夜跑 6.5km',
      summary: '圣诞夜跑',
      mediaUrls: const [],
      payload: {'active_kcal': 320, 'distance_km': 6.5, 'duration_min': 36},
      aiComment: '',
      status: EntryStatuses.confirmed,
    );

    // Seed 14 newer entries across 12-26..12-28 (previously truncated 12-22..12-25 completely!).
    for (var i = 0; i < 6; i++) {
      await db.insertEntry(
        occurredDate: '2026-12-26',
        occurredAt: '2026-12-26T${(8 + i).toString().padLeft(2, '0')}:00:00',
        kind: EntryKinds.meal,
        rawText: '私密备注26_$i',
        summary: '26日餐食$i',
        mediaUrls: const [],
        payload: {'kcal': 150 + i * 10},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
    }
    for (var i = 0; i < 5; i++) {
      await db.insertEntry(
        occurredDate: '2026-12-27',
        occurredAt: '2026-12-27T${(8 + i).toString().padLeft(2, '0')}:00:00',
        kind: EntryKinds.meal,
        rawText: '27日饮食$i',
        summary: '27日餐食$i',
        mediaUrls: const [],
        payload: {'kcal': 200},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
    }
    for (var i = 0; i < 3; i++) {
      await db.insertEntry(
        occurredDate: '2026-12-28',
        occurredAt: '2026-12-28T${(7 + i).toString().padLeft(2, '0')}:00:00',
        kind: EntryKinds.meal,
        rawText: '28日饮食$i',
        summary: '28日餐食$i',
        mediaUrls: const [],
        payload: {'kcal': 140},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
    }
    await db.insertEntry(
      occurredDate: '2026-12-28',
      occurredAt: '2026-12-28T07:05:00',
      kind: EntryKinds.weight,
      rawText: '晨重 138.2斤',
      summary: '晨重',
      mediaUrls: const [],
      payload: {'jin': 138.2, 'kg': 69.1},
      aiComment: '',
      status: EntryStatuses.confirmed,
    );
    await db.insertEntry(
      occurredDate: '2026-12-26',
      occurredAt: '2026-12-26T23:30:00',
      kind: EntryKinds.note,
      rawText: '敏感随记：熬夜追剧',
      summary: '私密随记',
      mediaUrls: const [],
      payload: {'sleep_hours': 5.5},
      aiComment: '',
      status: EntryStatuses.confirmed,
    );

    final fullSnap = await db.buildDynamicContextSnapshot('2026-12-28');
    expect(fullSnap, contains('[近7天统计摘要 2026-12-22 ~ 2026-12-28]'));
    expect(fullSnap, contains('运动 3 条'));
    expect(fullSnap, contains('消耗 1258 kcal'));
    expect(fullSnap, contains('里程 25.4 km'));
    expect(fullSnap, contains('[近14天每日账本]'));
    expect(fullSnap, contains('- 12-22 [饮食部分记录] 饮食 1餐 620 kcal | 运动 1条 350 kcal (8.20km)'));
    expect(fullSnap, contains('- 12-24 [饮食部分记录] 饮食 1餐 1595 kcal | 运动 1条 588 kcal (10.68km)'));
    expect(fullSnap, contains('有效预算 1894 kcal，剩 299'));
    expect(fullSnap, contains('- 12-25 [饮食未记录] 运动 1条 320 kcal (6.50km)'));
    expect(fullSnap, contains('圣诞夜跑 (320kcal · 6.50km · 36min)'));
    expect(fullSnap, contains('晚高峰通勤骑行 (588kcal · 10.68km · 48min · 心率136)'));
    expect(fullSnap, contains('鸡腿盖饭 (1595kcal · P65g · 高钠)'));
    expect(fullSnap, contains('138.2斤'));

    // Privacy isolation checks.
    final noNotesSnap = await db.buildScopedContextSnapshot(
      '2026-12-28',
      scope: const AiSendScope(
        includeProfile: true,
        includeHistory: true,
        includeBodyState: false,
        includeNotes: false,
        includeWeather: false,
        includeImages: false,
      ),
    );
    expect(noNotesSnap, isNot(contains('敏感随记：熬夜追剧')));
    expect(noNotesSnap, isNot(contains('私密随记')));
    expect(noNotesSnap, isNot(contains('私密备注26_')));
    expect(noNotesSnap, isNot(contains('高钠')));
    expect(noNotesSnap, isNot(contains('[图:')));
    expect(noNotesSnap, contains('圣诞夜跑 (320kcal · 6.50km · 36min)'));

    final noHistorySnap = await db.buildScopedContextSnapshot(
      '2026-12-28',
      scope: const AiSendScope(
        includeProfile: true,
        includeHistory: false,
        includeBodyState: false,
        includeNotes: false,
        includeWeather: false,
        includeImages: false,
      ),
    );
    expect(noHistorySnap, isNot(contains('[近7天统计摘要')));
    expect(noHistorySnap, isNot(contains('[近14天每日账本]')));
    expect(noHistorySnap, isNot(contains('[近7天记录明细]')));
    expect(noHistorySnap, isNot(contains('圣诞夜跑')));

    // kg display preference respected in structured sections (raw user text stays verbatim).
    await db.saveWeightUnitSetting('kg');
    final kgSnap = await db.buildDynamicContextSnapshot('2026-12-28');
    expect(kgSnap, contains('[近期体重] 12-28:69.1kg'));
    expect(kgSnap, contains('体重 69.1kg'));
    expect(kgSnap, contains('晨重 (69.1kg)'));
    expect(kgSnap, isNot(contains('[近期体重] 12-28:138.2斤')));
  });

  test('buildNextMealPrompt marks unknown macros as 待补充 instead of subtracting zero', () {
    const summary = DailySummary(
      date: '2026-12-28',
      intakeKcal: 500,
      proteinG: 20,
      carbsG: 0,
      fatG: 0,
      workoutKcal: 0,
      budgetKcal: 1600,
      remainingKcal: 1100,
      weightJin: 138.2,
      movingAvg7Jin: 139.0,
      hasHighSodium: false,
      draftCount: 0,
      hasAnyKnownProtein: true,
      hasUnknownProtein: true,
      hasAnyKnownCarbs: false,
      hasUnknownCarbs: true,
      hasAnyKnownFat: false,
      hasUnknownFat: true,
    );
    const profile = UserProfile(
      dailyCalorieBudget: 1600,
      proteinGoalG: 110,
      carbsGoalG: 160,
      fatGoalG: 50,
      budgetConfirmed: true,
    );
    final prompt = AiClient.buildNextMealPrompt(
      hour: 18,
      summary: summary,
      profile: profile,
      todayTags: const [],
      todayWeather: null,
    );
    expect(prompt, contains('蛋白 待补充 / 碳水 待补充 / 脂肪 待补充'));
    expect(prompt, isNot(contains('碳水 160g')));
    expect(prompt, isNot(contains('脂肪 50g')));
  });
}
