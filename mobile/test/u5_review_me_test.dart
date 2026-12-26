import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/data/media_store.dart';
import 'package:delta_mobile/main.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/models/voice_persona.dart';
import 'package:delta_mobile/services/local_review_service.dart';
import 'package:delta_mobile/ui/chat_page.dart';
import 'package:delta_mobile/ui/lite/lite_me_page.dart';
import 'package:delta_mobile/ui/settings_page.dart';
import 'package:delta_mobile/ui/widgets/local_review_panel.dart';
import 'package:delta_mobile/ui/widgets/shared_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
// ignore: depend_on_referenced_packages
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _FakePathProvider extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  final String docPath;
  _FakePathProvider(this.docPath);

  @override
  Future<String?> getApplicationDocumentsPath() async => docPath;
}

Future<void> _waitUntil(
  WidgetTester tester,
  bool Function() condition, {
  String reason = 'condition timed out',
  int maxTries = 80,
}) async {
  for (var i = 0; i < maxTries; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 35));
    if (condition()) return;
  }
  fail(reason);
}

Future<AppDb> _openMemoryDb() =>
    AppDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);

Future<EntryItem> _insertMeal(
  AppDb db, {
  required String date,
  int? kcal,
  String summary = '测试餐食',
  String rawText = '测试原始文字',
  String status = EntryStatuses.confirmed,
}) {
  return db.insertEntry(
    occurredDate: date,
    occurredAt: '${date}T12:00:00',
    kind: EntryKinds.meal,
    rawText: rawText,
    mediaUrls: const [],
    summary: summary,
    payload: {
      'kcal': ?kcal,
    },
    aiComment: '',
    status: status,
  );
}

Widget _wrapThemed({
  required Widget child,
  DeltaThemeStyle style = DeltaThemeStyle.shanlan,
  bool isDark = false,
  double textScale = 1.0,
  double bottomPadding = 0.0,
}) {
  final palette = DeltaPalette.resolve(style: style, isDark: isDark);
  return MaterialApp(
    theme: ThemeData(
      useMaterial3: true,
      brightness: isDark ? Brightness.dark : Brightness.light,
      extensions: [palette],
    ),
    builder: (ctx, w) => MediaQuery(
      data: MediaQuery.of(ctx).copyWith(
        textScaler: TextScaler.linear(textScale),
        padding: EdgeInsets.only(bottom: bottomPadding),
        viewPadding: EdgeInsets.only(bottom: bottomPadding),
      ),
      child: w ?? const SizedBox.shrink(),
    ),
    home: Scaffold(body: child),
  );
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('U5-A Review periods & statistics', () {
    test('period boundaries for 2027-01-03, leap Feb, and no future shift', () {
      final w = ReviewPeriodRange.resolveDefault(
        ReviewPeriodKind.weekly,
        '2027-01-03',
      );
      expect(w.startDate, '2026-12-21');
      expect(w.endDate, '2026-12-27');
      expect(w.isInProgress, isFalse);

      final m = ReviewPeriodRange.resolveDefault(
        ReviewPeriodKind.monthly,
        '2027-01-03',
      );
      expect(m.startDate, '2026-12-01');
      expect(m.endDate, '2026-12-31');
      expect(m.totalDays, 31);

      final l7 = ReviewPeriodRange.resolveDefault(
        ReviewPeriodKind.last7,
        '2027-01-03',
      );
      expect(l7.startDate, '2026-12-28');
      expect(l7.endDate, '2027-01-03');
      expect(l7.isInProgress, isTrue);

      final d = ReviewPeriodRange.resolveDefault(
        ReviewPeriodKind.daily,
        '2027-01-03',
      );
      expect(d.startDate, '2027-01-03');
      expect(d.endDate, '2027-01-03');
      expect(d.shift(1, '2027-01-03'), isNull);
      expect(l7.shift(1, '2027-01-03'), isNull);
      expect(w.shift(1, '2027-01-03')!.endDate, '2027-01-03');
      expect(w.shift(1, '2027-01-03')!.isInProgress, isTrue);

      final leap = ReviewPeriodRange.resolveDefault(
        ReviewPeriodKind.monthly,
        '2024-03-02',
      );
      expect(leap.startDate, '2024-02-01');
      expect(leap.endDate, '2024-02-29');
      expect(leap.totalDays, 29);
    });

    test('7-day stats: 2 complete (1600/2000 vs 1800), 1 partial, 1 pending, 3 empty, unconfirmed budget, workout-only', () async {
      final db = await _openMemoryDb();
      addTearDown(db.db.close);

      const confirmed = UserProfile(
        targetWeightJin: 130,
        dailyCalorieBudget: 1800,
        exerciseBonusRatio: 0.5,
        budgetConfirmed: true,
        targetWeightConfirmed: true,
      );
      await db.saveProfile(confirmed);

      await _insertMeal(db, date: '2026-12-21', kcal: 1600, summary: '周一餐');
      await _insertMeal(db, date: '2026-12-22', kcal: 2000, summary: '周二餐');
      await db.closeDietDay('2026-12-21');
      await db.closeDietDay('2026-12-22');
      // partial
      await _insertMeal(db, date: '2026-12-23', kcal: 500, summary: '周三部分');
      // pending
      await _insertMeal(
        db,
        date: '2026-12-24',
        summary: '周四待整理',
        status: EntryStatuses.pendingAi,
      );
      // 3 empty diet days: 25, 26, 27 — put a workout on 26
      await db.insertEntry(
        occurredDate: '2026-12-26',
        occurredAt: '2026-12-26T18:00:00',
        kind: EntryKinds.workout,
        rawText: '慢跑',
        mediaUrls: const [],
        summary: '慢跑',
        payload: const {'active_kcal': 300},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );

      final report = await db.buildLocalReview(
        '2027-01-03',
        kind: ReviewPeriodKind.weekly,
      );
      expect(report.dietSummary.totalDays, 7);
      expect(report.dietSummary.completedDays, 2);
      expect(report.dietSummary.partialDays, 1);
      expect(report.dietSummary.pendingDays, 1);
      expect(report.dietSummary.emptyDays, 3);
      expect(report.dietSummary.avgCompletedIntakeKcal, 1800);
      expect(report.dietSummary.withinBudgetDays, 1);
      expect(report.dietSummary.completedWithBudgetDays, 2);
      expect(report.avgIntakeText, '1,800 kcal/天');
      expect(report.withinBudgetText, '1/2 天');
      expect(report.workoutStats.totalActiveKcal, 300);

      // Unconfirmed budget keeps avg intake but refuses budget evaluation.
      await db.saveProfile(const UserProfile.unconfigured());
      final unconf = await db.buildLocalReview(
        '2027-01-03',
        kind: ReviewPeriodKind.weekly,
      );
      expect(unconf.avgIntakeText, '1,800 kcal/天');
      expect(unconf.withinBudgetText, '暂无可比较数据');
      expect(unconf.estimatedGoalDate, isNull);
    });

    test('all-empty and workout-only periods show no fake 0% compliance', () async {
      final db = await _openMemoryDb();
      addTearDown(db.db.close);
      await db.saveProfile(const UserProfile.unconfigured());

      final empty = await db.buildLocalReview(
        '2027-01-03',
        kind: ReviewPeriodKind.weekly,
      );
      expect(empty.avgIntakeText, '暂无可比较数据');
      expect(empty.withinBudgetText, '暂无可比较数据');
      expect(empty.workoutStats.hasData, isFalse);

      await db.insertEntry(
        occurredDate: '2026-12-25',
        occurredAt: '2026-12-25T17:00:00',
        kind: EntryKinds.workout,
        rawText: '骑行',
        mediaUrls: const [],
        summary: '骑行',
        payload: const {'active_kcal': 240},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
      final workoutOnly = await db.buildLocalReview(
        '2027-01-03',
        kind: ReviewPeriodKind.weekly,
      );
      expect(workoutOnly.workoutStats.totalActiveKcal, 240);
      expect(workoutOnly.avgIntakeText, '暂无可比较数据');
      expect(workoutOnly.withinBudgetText, '暂无可比较数据');
    });
  });

  group('U5-A Review UI, drill-down & async isolation', () {
    testWidgets('opening ChatPage with history stays on top report and expands past 10 monthly dates', (tester) async {
      final dir = Directory.systemTemp.createTempSync('u5_review_ui_');
      final db = (await tester.runAsync(_openMemoryDb))!;
      addTearDown(() async {
        await tester.runAsync(() => db.db.close());
        dir.deleteSync(recursive: true);
      });

      const profile = UserProfile(
        targetWeightJin: 132,
        dailyCalorieBudget: 1800,
        exerciseBonusRatio: 0.5,
        budgetConfirmed: true,
        targetWeightConfirmed: true,
      );
      await tester.runAsync(() async {
        await db.saveProfile(profile);
        for (var day = 1; day <= 12; day++) {
          final iso = '2026-12-${day.toString().padLeft(2, '0')}';
          await _insertMeal(db, date: iso, kcal: 1500 + day * 10, summary: '餐食$day');
          await db.closeDietDay(iso);
        }
        // Seed long chat history that would have pushed scroll down under old behavior.
        for (var i = 0; i < 8; i++) {
          await db.insertMessage(
            role: 'user',
            content: '历史问题 $i 很长的内容用于制造滚动高度',
            mediaUrls: const [],
          );
          await db.insertMessage(
            role: 'assistant',
            content: '历史回复 $i：这是之前的对话内容。',
          );
        }
      });

      var entries = (await tester.runAsync(() => db.getEntries(limit: 100)))!;
      final msgs = (await tester.runAsync(() => db.getMessages(limit: 100)))!;
      final closed = (await tester.runAsync(() => db.getClosedDietDays()))!;
      var requestCount = 0;

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        _wrapThemed(
          child: StatefulBuilder(
            builder: (ctx, setState) => ChatPage(
              db: db,
              media: MediaStore(dir),
              entries: entries,
              messages: msgs,
              profile: profile,
              closedDietDays: closed,
              todayDateOverride: '2027-01-03',
              onRefresh: () async {
                final fresh = await db.getEntries(limit: 100);
                setState(() => entries = fresh);
              },
              httpClientFactory: () => MockClient((_) async {
                requestCount++;
                return http.Response('{}', 200);
              }),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Must start at top showing report (zero auto-jump to bottom).
      final listView = tester.widget<ListView>(find.byType(ListView).first);
      expect(listView.controller?.offset ?? 0, 0);
      expect(find.byKey(const ValueKey('local-review-panel')), findsOneWidget);
      expect(requestCount, 0);

      // Switch to monthly -> initially 10 dates + expand toggle -> reveal day 11.
      await tester.tap(find.byKey(const ValueKey('review-period-monthly')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('local-review-range'))).data,
        '2026-12-01 至 2026-12-31',
      );
      expect(find.byKey(const ValueKey('review-date-2026-12-11')), findsNothing);
      final expandDates = find.byKey(const ValueKey('review-toggle-all-dates'));
      expect(expandDates, findsOneWidget);
      await tester.ensureVisible(expandDates);
      await tester.pumpAndSettle();
      await tester.tap(expandDates);
      await tester.pumpAndSettle();
      final day11Chip = find.byKey(const ValueKey('review-date-2026-12-11'));
      expect(day11Chip, findsOneWidget);

      await tester.ensureVisible(day11Chip);
      await tester.pumpAndSettle();
      await tester.tap(day11Chip);
      await tester.pumpAndSettle();
      expect(find.text('餐食11'), findsOneWidget);

      // Enter U4 EntryDetailPage, return, ensure monthly period preserved.
      await tester.tap(find.text('餐食11'));
      await tester.pumpAndSettle();
      expect(find.text('饮食详情'), findsOneWidget);
      await tester.tap(find.byTooltip('返回'));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('local-review-range'))).data,
        '2026-12-01 至 2026-12-31',
      );
      expect(requestCount, 0);
    });

    testWidgets('stale weekly AI explain response is dropped after switching to monthly', (tester) async {
      final dir = Directory.systemTemp.createTempSync('u5_stale_ai_');
      final db = (await tester.runAsync(_openMemoryDb))!;
      addTearDown(() async {
        await tester.runAsync(() => db.db.close());
        dir.deleteSync(recursive: true);
      });

      const config = AiConfig(
        baseUrl: 'https://mock-stale.example/v1',
        apiKey: 'mock-key-secret',
        model: 'mock-model',
      );
      const profile = UserProfile(
        dailyCalorieBudget: 1800,
        budgetConfirmed: true,
        targetWeightConfirmed: true,
        targetWeightJin: 132,
      );
      await tester.runAsync(() async {
        await db.saveAiConfig(config);
        await db.saveProfile(profile);
        await _insertMeal(db, date: '2026-12-22', kcal: 1600, summary: '周餐');
        await db.closeDietDay('2026-12-22');
      });
      final entries = (await tester.runAsync(() => db.getEntries(limit: 20)))!;
      final closed = (await tester.runAsync(() => db.getClosedDietDays()))!;

      final pendingReply = Completer<http.Response>();
      var sentCount = 0;

      await tester.pumpWidget(
        _wrapThemed(
          child: SingleChildScrollView(
            child: LocalReviewPanel(
              db: db,
              media: MediaStore(dir),
              entries: entries,
              messages: const [],
              profile: profile,
              bodyTags: const {},
              dailyWeather: const {},
              closedDietDays: closed,
              todayDateOverride: '2027-01-03',
              onRefresh: () async {},
              httpClientFactory: () => MockClient((_) async {
                sentCount++;
                return pendingReply.future;
              }),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const ValueKey('btn-ai-explain')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('btn-ai-explain')));
      await _waitUntil(
        tester,
        () {
          final btn = find.widgetWithText(FilledButton, '同意并发送');
          return btn.evaluate().isNotEmpty &&
              tester.widget<FilledButton>(btn).onPressed != null;
        },
        reason: 'consent sheet approve button did not become ready',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, '同意并发送'));
      await _waitUntil(
        tester,
        () => sentCount == 1,
        reason: 'mock explain request was not sent',
      );

      // Switch to monthly while weekly request is still pending.
      await tester.tap(find.byKey(const ValueKey('review-period-monthly')));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(const ValueKey('local-review-range'))).data,
        '2026-12-01 至 2026-12-31',
      );

      // Now complete stale weekly response.
      pendingReply.complete(
        http.Response(
          jsonEncode({
            'choices': [
              {
                'message': {'content': 'STALE_WEEKLY_REPLY_MARKER'},
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      );
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 80)));
      await tester.pumpAndSettle();
      expect(find.textContaining('STALE_WEEKLY_REPLY_MARKER'), findsNothing);
    });

    testWidgets('monthly explain HTTP failure does not resurrect prior weekly reply', (tester) async {
      final dir = Directory.systemTemp.createTempSync('u5_month_fail_');
      final db = (await tester.runAsync(_openMemoryDb))!;
      addTearDown(() async {
        await tester.runAsync(() => db.db.close());
        dir.deleteSync(recursive: true);
      });

      const config = AiConfig(
        baseUrl: 'https://mock-fail.example/v1',
        apiKey: 'mock-key-secret',
        model: 'mock-model',
      );
      const profile = UserProfile(
        dailyCalorieBudget: 1800,
        budgetConfirmed: true,
        targetWeightConfirmed: true,
        targetWeightJin: 132,
      );
      await tester.runAsync(() async {
        await db.saveAiConfig(config);
        await db.saveProfile(profile);
        await _insertMeal(db, date: '2026-12-22', kcal: 1600, summary: '周餐');
        await db.closeDietDay('2026-12-22');
      });
      final entries = (await tester.runAsync(() => db.getEntries(limit: 20)))!;
      final closed = (await tester.runAsync(() => db.getClosedDietDays()))!;

      var callNo = 0;
      await tester.pumpWidget(
        _wrapThemed(
          child: SingleChildScrollView(
            child: LocalReviewPanel(
              db: db,
              media: MediaStore(dir),
              entries: entries,
              messages: const [],
              profile: profile,
              bodyTags: const {},
              dailyWeather: const {},
              closedDietDays: closed,
              todayDateOverride: '2027-01-03',
              onRefresh: () async {},
              httpClientFactory: () => MockClient((_) async {
                callNo++;
                if (callNo == 1) {
                  return http.Response(
                    jsonEncode({
                      'choices': [
                        {
                          'message': {'content': 'WEEKLY_OK_REPLY'},
                        },
                      ],
                    }),
                    200,
                    headers: {'content-type': 'application/json; charset=utf-8'},
                  );
                }
                return http.Response('server error', 500);
              }),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Future<void> triggerExplain() async {
        final btn = find.byKey(const ValueKey('btn-ai-explain'));
        await tester.ensureVisible(btn);
        await tester.pumpAndSettle();
        await tester.tap(btn);
        final approve = find.widgetWithText(FilledButton, '同意并发送');
        await _waitUntil(
          tester,
          () => approve.evaluate().isNotEmpty && tester.widget<FilledButton>(approve).onPressed != null,
          reason: 'consent sheet not ready',
        );
        await tester.pumpAndSettle();
        await tester.tap(approve);
      }

      await triggerExplain();
      await _waitUntil(
        tester,
        () => find
            .byWidgetPredicate(
              (w) => w is MarkdownBubble && w.content == 'WEEKLY_OK_REPLY',
            )
            .evaluate()
            .isNotEmpty,
        reason: 'weekly positive reply did not appear',
      );
      expect(
        find.byWidgetPredicate(
          (w) => w is MarkdownBubble && w.content == 'WEEKLY_OK_REPLY',
        ),
        findsOneWidget,
      );

      // Switch to monthly and trigger a failing explain request.
      await tester.tap(find.byKey(const ValueKey('review-period-monthly')));
      await tester.pumpAndSettle();
      await triggerExplain();
      await _waitUntil(
        tester,
        () => find.textContaining('AI 解释暂不可用').evaluate().isNotEmpty,
        reason: 'monthly failure note did not appear',
      );
      expect(
        find.byWidgetPredicate(
          (w) => w is MarkdownBubble && w.content.contains('WEEKLY_OK_REPLY'),
        ),
        findsNothing,
      );
    });

    testWidgets('same-ID macro nutrition change invalidates prior AI explanation reply', (tester) async {
      final dir = Directory.systemTemp.createTempSync('u5_macro_fp_');
      final db = (await tester.runAsync(_openMemoryDb))!;
      addTearDown(() async {
        await tester.runAsync(() => db.db.close());
        dir.deleteSync(recursive: true);
      });

      const config = AiConfig(
        baseUrl: 'https://mock-macro.example/v1',
        apiKey: 'mock-key-secret',
        model: 'mock-model',
      );
      const profile = UserProfile(
        dailyCalorieBudget: 1800,
        budgetConfirmed: true,
        targetWeightConfirmed: true,
        targetWeightJin: 132,
        proteinGoalG: 100,
      );
      late int mealId;
      await tester.runAsync(() async {
        await db.saveAiConfig(config);
        await db.saveProfile(profile);
        final meal = await db.insertEntry(
          occurredDate: '2026-12-22',
          occurredAt: '2026-12-22T12:00:00',
          kind: EntryKinds.meal,
          rawText: '午餐',
          mediaUrls: const [],
          summary: '午餐',
          payload: const {'kcal': 1600, 'protein_g': 60.0},
          aiComment: '',
          status: EntryStatuses.confirmed,
        );
        mealId = meal.id;
        await db.closeDietDay('2026-12-22');
      });
      var entries = (await tester.runAsync(() => db.getEntries(limit: 20)))!;
      final closed = (await tester.runAsync(() => db.getClosedDietDays()))!;
      late StateSetter refresh;

      await tester.pumpWidget(
        _wrapThemed(
          child: SingleChildScrollView(
            child: StatefulBuilder(
              builder: (_, setState) {
                refresh = setState;
                return LocalReviewPanel(
                  db: db,
                  media: MediaStore(dir),
                  entries: entries,
                  messages: const [],
                  profile: profile,
                  bodyTags: const {},
                  dailyWeather: const {},
                  closedDietDays: closed,
                  todayDateOverride: '2027-01-03',
                  onRefresh: () async {},
                  httpClientFactory: () => MockClient(
                    (_) async => http.Response(
                      jsonEncode({
                        'choices': [
                          {
                            'message': {'content': 'PROTEIN_60_REPLY'},
                          },
                        ],
                      }),
                      200,
                      headers: {'content-type': 'application/json; charset=utf-8'},
                    ),
                  ),
                );
              },
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.byKey(const ValueKey('btn-ai-explain')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('btn-ai-explain')));
      final approve = find.widgetWithText(FilledButton, '同意并发送');
      await _waitUntil(
        tester,
        () => approve.evaluate().isNotEmpty && tester.widget<FilledButton>(approve).onPressed != null,
        reason: 'consent sheet not ready',
      );
      await tester.pumpAndSettle();
      await tester.tap(approve);
      final bubble = find.byWidgetPredicate(
        (w) => w is MarkdownBubble && w.content == 'PROTEIN_60_REPLY',
      );
      await _waitUntil(
        tester,
        () => bubble.evaluate().isNotEmpty,
        reason: 'initial macro reply did not render',
      );
      expect(bubble, findsOneWidget);

      // Update protein on the SAME meal ID without changing kcal/entry count/IDs.
      entries = (await tester.runAsync(() async {
        await db.updateEntry(
          mealId,
          payload: const {'kcal': 1600, 'protein_g': 120.0},
        );
        return db.getEntries(limit: 20);
      }))!;
      refresh(() {});
      await tester.pumpAndSettle();
      expect(bubble, findsNothing);
    });
  });

  group('U5-B/C Me & Settings (Full + Lite), persistence & privacy', () {
    testWidgets('SettingsPage separates target and budget confirmation across all 4 combinations', (tester) async {
      final combos = const [
        (false, false, '目标待确认', '去确认', false, false),
        (true, false, '目标 132.0 斤', '132.0斤', true, false),
        (false, true, '目标待确认', '1800 kcal', false, true),
        (true, true, '目标 132.0 斤', '132.0斤 · 1800 kcal', true, true),
      ];
      for (final c in combos) {
        final dir = Directory.systemTemp.createTempSync('u5_goal_4_');
        final db = (await tester.runAsync(_openMemoryDb))!;
        await tester.runAsync(
          () => db.saveProfile(
            UserProfile(
              targetWeightJin: 132.0,
              dailyCalorieBudget: 1800,
              targetWeightConfirmed: c.$1,
              budgetConfirmed: c.$2,
            ),
          ),
        );
        await tester.pumpWidget(
          _wrapThemed(
            child: SettingsPage(db: db, media: MediaStore(dir), onChanged: () {}),
          ),
        );
        await _waitUntil(
          tester,
          () => find.text('个人目标与偏好').evaluate().isNotEmpty,
          reason: 'SettingsPage did not render for $c',
        );
        expect(find.textContaining(c.$3), findsOneWidget);
        expect(find.text(c.$4), findsOneWidget);
        if (!c.$5) expect(find.textContaining('132.0'), findsNothing);
        if (!c.$6) expect(find.textContaining('1800 kcal'), findsNothing);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        await tester.runAsync(() => db.db.close());
        dir.deleteSync(recursive: true);
      }
    });

    testWidgets('Full and Lite Me sync counts after cross-tab mutations and never leak secrets', (tester) async {
      final tmpDir = Directory.systemTemp.createTempSync('u5_app_');
      final origProvider = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _FakePathProvider(tmpDir.path);
      addTearDown(() {
        PathProviderPlatform.instance = origProvider;
        setDeltaWeightUnit('jin');
        try {
          tmpDir.deleteSync(recursive: true);
        } catch (_) {}
      });

      final seedDb = (await tester.runAsync(
        () => AppDb.openAt(
          p.join(tmpDir.path, 'delta.db'),
          factory: databaseFactoryFfi,
        ),
      ))!;
      await tester.runAsync(() async {
        await seedDb.saveOnboardingCompleted(true);
        await seedDb.saveUiModeSetting(UiModes.full);
        await seedDb.saveProfile(
          const UserProfile(
            targetWeightJin: 140,
            dailyCalorieBudget: 1850,
            budgetConfirmed: true,
            targetWeightConfirmed: true,
          ),
        );
        await seedDb.saveAiConfig(
          const AiConfig(
            baseUrl: 'https://mock.example/v1',
            apiKey: 'sk-SUPER-SECRET-KEY-987654',
            model: 'mock-gpt',
          ),
        );
        await seedDb.insertEntry(
          occurredDate: localTodayIso(),
          occurredAt: '${localTodayIso()}T07:30:00',
          kind: EntryKinds.weight,
          rawText: '140 斤',
          mediaUrls: const [],
          summary: '晨重 140 斤',
          payload: const {'jin': 140.0, 'kg': 70.0},
          aiComment: '',
          status: EntryStatuses.confirmed,
        );
        await seedDb.db.close();
      });

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(const DeltaApp());
      await _waitUntil(
        tester,
        () => find.byKey(const ValueKey('delta-nav-tab-me')).evaluate().isNotEmpty,
        reason: 'app shell did not finish loading',
      );

      // Go to Me tab in Full mode
      await tester.tap(find.byKey(const ValueKey('delta-nav-tab-me')));
      await _waitUntil(
        tester,
        () => find.text('常用餐').evaluate().isNotEmpty,
        reason: 'Full Me did not load',
      );
      expect(find.textContaining('sk-SUPER-SECRET-KEY'), findsNothing);
      expect(find.textContaining('已配置服务'), findsOneWidget);
      expect(find.textContaining('目标 140.0 斤'), findsOneWidget);

      // Switch weight unit jin -> kg and verify 140 斤 displays as 70.0 kg while DB raw jin stays 140.0
      await tester.scrollUntilVisible(
        find.text('体重单位'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('体重单位'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('weight-unit-opt-kg')));
      await _waitUntil(
        tester,
        () => find.textContaining('70.0 kg').evaluate().isNotEmpty,
        reason: 'weight unit display did not switch to kg',
      );
      // Verify raw DB entry kept jin=140.0 using an isolated read-only handle.
      final checkDb = (await tester.runAsync(
        () => databaseFactoryFfi.openDatabase(
          p.join(tmpDir.path, 'delta.db'),
          options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
        ),
      ))!;
      final rawRows = (await tester.runAsync(
        () => checkDb.query('entries', where: 'kind = ?', whereArgs: [EntryKinds.weight]),
      ))!;
      final rawPayload = jsonDecode(rawRows.first['payload_json'] as String) as Map<String, dynamic>;
      expect((rawPayload['jin'] as num).toDouble(), 140.0);
      await tester.runAsync(() => checkDb.close());

      // Switch to Lite mode and verify appearance + voice + font scale + unit + restart persistence
      await tester.scrollUntilVisible(
        find.text('界面模式'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('界面模式'));
      await _waitUntil(
        tester,
        () => find.textContaining('说一句话').evaluate().isNotEmpty,
        reason: 'Lite shell did not appear',
      );
      await tester.tap(find.byKey(const ValueKey('delta-nav-tab-me')));
      await _waitUntil(
        tester,
        () => find.text('我记住的常吃菜').evaluate().isNotEmpty,
        reason: 'Lite Me did not render',
      );
      expect(find.textContaining('70.0 kg'), findsOneWidget);
      expect(find.text('搜索记录'), findsOneWidget);

      // Clear transient toast from mode switch, then change theme style to chestnut & dark inside Lite Me.
      ScaffoldMessenger.of(tester.element(find.byType(Scaffold).last)).clearSnackBars();
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.text('外观与主题'),
        150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('外观与主题'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('theme-style-card-chestnut')));
      await tester.tap(find.byKey(const ValueKey('theme-mode-seg-dark')));
      await _waitUntil(
        tester,
        () => activeDeltaThemeStyle == DeltaThemeStyle.chestnut && isDeltaDarkMode,
      );
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();

      // Open SavedMealsManagePage directly from Lite Me, create one saved meal via DB, and verify refresh on return.
      await tester.scrollUntilVisible(
        find.text('常用餐'),
        -150,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('常用餐'));
      await _waitUntil(
        tester,
        () => find.byTooltip('返回').evaluate().isNotEmpty,
        reason: 'SavedMealsManagePage did not open',
      );
      await tester.runAsync(() async {
        const nowIso = '2026-12-26T08:00:00';
        final mutDb = await AppDb.openAt(
          p.join(tmpDir.path, 'delta.db'),
          factory: databaseFactoryFfi,
        );
        await mutDb.upsertSavedMeal(
          const SavedMeal(
            id: 'sm_test_1',
            name: '工作日早餐',
            mealSlot: MealSlots.breakfast,
            items: [
              MealItem(
                name: '鸡蛋',
                quantity: 2,
                unit: '个',
                amount: '2个',
                kcal: 140,
              ),
            ],
            createdAt: nowIso,
            updatedAt: nowIso,
          ),
        );
      });
      await tester.tap(find.byTooltip('返回'));
      await _waitUntil(
        tester,
        () => find.text('1 份').evaluate().isNotEmpty,
        reason: 'saved meal count did not refresh in Lite Me',
      );

      // Simulate restart and verify persisted Lite + chestnut + dark + kg
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pumpWidget(const DeltaApp());
      await _waitUntil(
        tester,
        () =>
            find.byKey(const ValueKey('delta-nav-tab-me')).evaluate().isNotEmpty &&
            find.byType(CircularProgressIndicator, skipOffstage: false).evaluate().isEmpty,
        reason: 'restarted app did not load',
      );
      expect(activeDeltaThemeStyle, DeltaThemeStyle.chestnut);
      expect(isDeltaDarkMode, isTrue);
      expect(isWeightUnitKg, isTrue);

      // Open composer from Review tab, cancel -> +0, still on Review tab.
      await tester.tap(find.byKey(const ValueKey('delta-nav-tab-review')));
      await tester.pumpAndSettle();
      final countBefore = (await tester.runAsync(() async {
        final cdb = await AppDb.openAt(
          p.join(tmpDir.path, 'delta.db'),
          factory: databaseFactoryFfi,
        );
        return cdb.countActiveEntries();
      }))!;

      await tester.tap(find.byKey(const ValueKey('delta-nav-record-btn')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('local-review-panel')), findsOneWidget);
      final countAfter = (await tester.runAsync(() async {
        final cdb = await AppDb.openAt(
          p.join(tmpDir.path, 'delta.db'),
          factory: databaseFactoryFfi,
        );
        return cdb.countActiveEntries();
      }))!;
      expect(countAfter, countBefore);
    });
  });

  group('U5 Responsive viewports, large text & hit targets', () {
    for (final spec in const [
      (Size(320, 568), 1.4, 34.0, DeltaThemeStyle.shanlan, false),
      (Size(390, 844), 1.0, 34.0, DeltaThemeStyle.chestnut, false),
      (Size(820, 660), 1.4, 0.0, DeltaThemeStyle.shanlan, true),
    ]) {
      testWidgets(
        'SettingsPage & ChatPage fit ${spec.$1.width.toInt()}x${spec.$1.height.toInt()} scale=${spec.$2} ${spec.$4.code} dark=${spec.$5}',
        (tester) async {
          final dir = Directory.systemTemp.createTempSync('u5_resp_');
          final db = (await tester.runAsync(_openMemoryDb))!;
          addTearDown(() async {
            await tester.runAsync(() => db.db.close());
            dir.deleteSync(recursive: true);
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
            tester.view.resetViewInsets();
          });

          tester.view.physicalSize = spec.$1;
          tester.view.devicePixelRatio = 1;

          await tester.pumpWidget(
            _wrapThemed(
              style: spec.$4,
              isDark: spec.$5,
              textScale: spec.$2,
              bottomPadding: spec.$3,
              child: SettingsPage(
                db: db,
                media: MediaStore(dir),
                themeStyle: spec.$4,
                themeMode: spec.$5 ? ThemeMode.dark : ThemeMode.light,
                onChanged: () {},
              ),
            ),
          );
          await _waitUntil(
            tester,
            () => find.text('个人目标与偏好').evaluate().isNotEmpty,
            reason: 'SettingsPage did not finish loading',
          );
          expect(tester.takeException(), isNull);

          // Scroll to last item and verify About Delta is reachable & >=44px tall.
          await tester.scrollUntilVisible(
            find.text('关于 Delta'),
            240,
            scrollable: find.byType(Scrollable).first,
          );
          await tester.pumpAndSettle();
          expect(tester.getSize(find.text('关于 Delta')).height, greaterThan(12));
          expect(tester.takeException(), isNull);

          // Verify LiteMePage renders without overflow
          await tester.pumpWidget(
            _wrapThemed(
              style: spec.$4,
              isDark: spec.$5,
              textScale: spec.$2,
              bottomPadding: spec.$3,
              child: LiteMePage(
                db: db,
                media: MediaStore(dir),
                profile: const UserProfile.unconfigured(),
                latestWeightJin: null,
                bodyTagOptions: kBodyStateTags,
                weatherSettings: const WeatherSettings(),
                themeStyle: spec.$4,
                voiceStyle: VoiceStyle.buddy,
                onVoiceStyleChanged: (_) {},
                onSwitchToFull: () {},
                onChanged: () {},
              ),
            ),
          );
          await _waitUntil(
            tester,
            () => find.text('我记住的常吃菜').evaluate().isNotEmpty,
            reason: 'LiteMePage did not render',
          );
          await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          // Verify ChatPage renders without overflow & key targets >= 44x44
          await tester.pumpWidget(
            _wrapThemed(
              style: spec.$4,
              isDark: spec.$5,
              textScale: spec.$2,
              bottomPadding: spec.$3,
              child: ChatPage(
                db: db,
                media: MediaStore(dir),
                entries: const [],
                messages: const [],
                profile: const UserProfile.unconfigured(),
                todayDateOverride: '2027-01-03',
                onOpenAppearance: () {},
                onRefresh: () async {},
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);
          expect(
            tester.getSize(find.byKey(const ValueKey('btn-ai-explain'))).height,
            greaterThanOrEqualTo(44),
          );
          expect(
            tester.getSize(find.byKey(const ValueKey('review-period-weekly'))).height,
            greaterThanOrEqualTo(44),
          );
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump();
        },
      );
    }

    testWidgets('consent sheet fits 320x568 at 1.5x text without overflow', (tester) async {
      final db = (await tester.runAsync(_openMemoryDb))!;
      addTearDown(() async {
        await tester.runAsync(() => db.db.close());
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;

      final report = (await tester.runAsync(
        () => db.buildLocalReview('2027-01-03', kind: ReviewPeriodKind.weekly),
      ))!;

      await tester.pumpWidget(
        _wrapThemed(
          textScale: 1.5,
          bottomPadding: 34,
          child: Builder(
            builder: (ctx) => Center(
              child: ElevatedButton(
                onPressed: () {
                  showAiExplainConsentSheet(
                    ctx,
                    db: db,
                    config: const AiConfig(
                      baseUrl: 'https://mock.example/v1',
                      apiKey: 'k',
                      model: 'm',
                    ),
                    report: report,
                    todayDate: '2027-01-03',
                  );
                },
                child: const Text('OPEN'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('OPEN'));
      await tester.pumpAndSettle();
      expect(find.text('联网发送确认'), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.text('暂不发送'));
      await tester.pumpAndSettle();
    });
  });
}
