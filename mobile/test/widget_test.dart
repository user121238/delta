import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/data/media_store.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/ui/search_page.dart';
import 'package:delta_mobile/ui/settings_page.dart';
import 'package:delta_mobile/ui/timeline/month_calendar_overlay.dart';
import 'package:delta_mobile/ui/timeline_page.dart';
import 'package:delta_mobile/ui/trends_page.dart';
import 'package:delta_mobile/ui/widgets/shared_widgets.dart';

Future<void> _settleDb(WidgetTester tester, {int ms = 90}) async {
  await tester.pump();
  await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
  await tester.pumpAndSettle();
}

Future<void> _waitUntil(
  WidgetTester tester,
  bool Function() predicate, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await tester.pump(const Duration(milliseconds: 40));
    if (predicate()) {
      await tester.pumpAndSettle();
      return;
    }
  }
  throw TestFailure('Timed out after $timeout waiting for settings or timeline state.');
}

void main() {
  sqfliteFfiInit();

  testWidgets('TrendsPage renders macro progress bars, pace, window switcher, and daily ledger',
      (tester) async {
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
        WeightPoint(
          date: '2026-12-18',
          weightJin: 137.8,
          movingAvg7Jin: 139.9,
          bodyTags: ['晚睡', '酸痛'],
        ),
      ],
      calorieDays: [
        CalorieDay(date: '2026-12-18', intakeKcal: 1032, workoutKcal: 405, budgetKcal: 1900),
      ],
      weeklySummary: WeeklySummary(
        distanceKm: 75.3,
        avgHr: 141,
        maDeltaJin: -0.9,
        weeklyRateJin: -0.85,
        estimatedGoalDate: '2027-01-20',
      ),
    );

    var selectedWindow = 30;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (ctx, setState) => TrendsPage(
              trends: snapshot,
              targetWeightJin: 138,
              dailyBudgetKcal: 1900,
              windowDays: selectedWindow,
              onWindowDaysChanged: (d) => setState(() => selectedWindow = d),
            ),
          ),
        ),
      ),
    );

    // Assert top cards first (U3 order: banner -> weight trend -> 7d summary -> 今日能量账本).
    expect(find.text('已达标'), findsOneWidget);
    expect(find.text('晚睡'), findsOneWidget);
    expect(find.text('酸痛'), findsOneWidget);
    expect(find.textContaining('预计 01-20 达标'), findsNothing);

    await tester.scrollUntilVisible(
      find.text('7 日均重'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('周均变化 ↓0.85 斤'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('75.3 km'),
      160,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('75.3 km'), findsOneWidget);
    expect(find.text('141'), findsOneWidget);
    expect(find.text('↓0.9 斤'), findsOneWidget);
    expect(find.text('7日均重差'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('今日能量账本'),
      260,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    expect(find.text('1,032'), findsOneWidget);
    expect(find.text('405'), findsOneWidget);
    expect(find.text('蛋白质'), findsOneWidget);
    expect(find.text('碳水化合物'), findsOneWidget);
    expect(find.textContaining('今日预算 2,102 kcal'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('90天'),
      -260,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('90天'));
    await tester.pumpAndSettle();
    expect(selectedWindow, 90);
  });

  testWidgets(
      'TimelinePage swipes, tags, detail push & edit, quick menu duplicate/delete/undo, and month grid',
      (tester) async {
    final tmpDir = Directory.systemTemp.createTempSync('delta_widget_test_');
    final db = await tester.runAsync(() => AppDb.openAt(
          p.join(tmpDir.path, 'delta.db'),
          factory: databaseFactoryFfi,
        ));
    if (db == null) fail('failed to open test db');
    final media = MediaStore(tmpDir);
    await tester.runAsync(() => db.saveProfile(const UserProfile()));

    final now = DateTime.now();
    final todayDt = DateTime(now.year, now.month, now.day);
    final today = fmtIsoDate(todayDt);
    final yesterday = fmtIsoDate(todayDt.subtract(const Duration(days: 1)));
    final earlier = fmtIsoDate(todayDt.subtract(const Duration(days: 8)));

    var selectedDate = today;
    var filterKind = 'all';
    var calendarMonth = DateTime(todayDt.year, todayDt.month);
    await tester.runAsync(() async {
      await db.insertEntry(
        occurredDate: today,
        occurredAt: '${today}T08:00:00',
        kind: EntryKinds.meal,
        rawText: '鸡蛋',
        mediaUrls: const [],
        summary: '早餐鸡蛋',
        payload: const {'kcal': 260},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
      await db.insertEntry(
        occurredDate: yesterday,
        occurredAt: '${yesterday}T08:00:00',
        kind: EntryKinds.meal,
        rawText: '燕麦',
        mediaUrls: const [],
        summary: '早餐燕麦',
        payload: const {'kcal': 310},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
      await db.insertEntry(
        occurredDate: earlier,
        occurredAt: '${earlier}T18:00:00',
        kind: EntryKinds.workout,
        rawText: '夜跑',
        mediaUrls: const [],
        summary: '夜跑 5km',
        payload: const {'active_kcal': 320},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
    });
    var entries = (await tester.runAsync(() => db.getEntries(limit: 50)))!;
    late StateSetter hostSetState;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (ctx, setState) {
              hostSetState = setState;
              return TimelinePage(
                db: db,
                media: media,
                entries: entries,
                profile: const UserProfile(),
                filterKind: filterKind,
                onFilterKindChanged: (k) => setState(() => filterKind = k),
                selectedDate: selectedDate,
                onSelectDate: (d) => setState(() {
                  selectedDate = d;
                  final parsed = DateTime.tryParse(d);
                  if (parsed != null) calendarMonth = DateTime(parsed.year, parsed.month);
                }),
                calendarMonth: calendarMonth,
                onChangeCalendarMonth: (m) => setState(() => calendarMonth = m),
                highlightedEntryId: null,
                jumpSequence: 0,
                openComposerSignal: 0,
                onRefresh: () async {
                  final fresh = await db.getEntries(limit: 50);
                  hostSetState(() => entries = fresh);
                },
                onToast: (_) {},
              );
            },
          ),
        ),
      ),
    );

    // 0a. Tapping future day in modal bottom-sheet month calendar (when today is not Sunday) is blocked.
    if (todayDt.weekday < 7) {
      await tester.tap(find.text(formatDayHeading(today)));
      await tester.pumpAndSettle();
      final tomorrowDay = '${todayDt.add(const Duration(days: 1)).day}';
      final tomorrowFinder = find.descendant(
        of: find.byType(MonthCalendarOverlay),
        matching: find.text(tomorrowDay),
      );
      await tester.tap(tomorrowFinder.first);
      await tester.pumpAndSettle();
      expect(selectedDate, today);
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();
      expect(find.byType(MonthCalendarOverlay), findsNothing);
    }

    // 0b. Toggle lightweight body-state micro tag ('晚睡') under Hero -> persists in DB & context snapshot.
    expect(find.text('+250ml'), findsNothing);
    await tester.tap(find.text('晚睡'));
    await _settleDb(tester, ms: 80);
    final savedTags = await tester.runAsync(() => db.getAllBodyTags());
    expect(savedTags?[today], contains('晚睡'));
    final snapTxt = await tester.runAsync(() => db.buildDynamicContextSnapshot(today));
    expect(snapTxt, contains('[近期身体状态标签]'));
    expect(snapTxt, contains('晚睡'));

    // 0d. Tapping a timeline node pushes read-only EntryDetailPage; Edit toggles cancel/save + meal items.
    await tester.scrollUntilVisible(
      find.text('早餐鸡蛋'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('早餐鸡蛋').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('早餐鸡蛋').last);
    await tester.pumpAndSettle();
    expect(find.text('饮食详情'), findsOneWidget);
    expect(find.text('编辑'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('保存'), findsNothing);

    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    expect(find.text('取消'), findsOneWidget);
    expect(find.text('保存'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('添加明细'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('添加明细'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('标题摘要'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byType(TextField), findsWidgets);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('饮食详情'), findsOneWidget);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.text('饮食详情'), findsNothing);

    // 0e. Flinging left on Hero today is blocked (no future swipe).
    await tester.ensureVisible(find.textContaining('今日剩余热量').first);
    await tester.pumpAndSettle();
    await tester.fling(find.textContaining('今日剩余热量').first, const Offset(-450, 0), 1200);
    await tester.pumpAndSettle();
    expect(selectedDate, today);

    // 1a. Fling right on Hero PageView -> previous day with data (yesterday), then earlier.
    await tester.fling(find.textContaining('今日剩余热量').first, const Offset(450, 0), 1200);
    await tester.pumpAndSettle();
    expect(selectedDate, yesterday);

    await tester.fling(find.textContaining('剩余热量').first, const Offset(450, 0), 1200);
    await tester.pumpAndSettle();
    expect(selectedDate, earlier);

    // 1c. Long-press timeline node opens quick menu with duplicate + delete; Undo restores.
    await tester.longPress(find.text('夜跑 5km').last);
    await tester.pumpAndSettle();
    expect(find.text('编辑'), findsOneWidget);
    expect(find.text('再记一次（复制到今天）'), findsOneWidget);
    expect(find.text('移入回收站'), findsOneWidget);
    await tester.tap(find.text('移入回收站'));
    await _waitUntil(tester, () => entries.length == 2 && find.text('撤销').evaluate().isNotEmpty);
    expect(entries.length, 2);
    expect(selectedDate, isNot(earlier));
    expect(find.text('撤销'), findsOneWidget);

    await tester.tap(find.text('撤销'));
    await _waitUntil(tester, () => entries.length == 3);
    expect(entries.length, 3);

    // 2. Fling left on TabBarView stream -> switches category 'all' -> 'meal'.
    await tester.fling(find.byType(TabBarView), const Offset(-450, 0), 1200);
    await tester.pumpAndSettle();
    expect(filterKind, 'meal');

    // 3. Modal bottom-sheet month calendar opens from card date & switches cleanly to previous month.
    await tester.ensureVisible(find.text(formatDayHeading(selectedDate)));
    await tester.pumpAndSettle();
    await tester.tap(find.text(formatDayHeading(selectedDate)));
    await tester.pumpAndSettle();
    expect(find.byType(MonthCalendarOverlay), findsOneWidget);
    expect(find.text('${calendarMonth.year}年${calendarMonth.month}月'), findsOneWidget);

    final prevMonth = DateTime(calendarMonth.year, calendarMonth.month - 1);
    await tester.tap(
      find.descendant(
        of: find.byType(MonthCalendarOverlay),
        matching: find.byIcon(Icons.chevron_left_rounded),
      ),
    );
    await tester.pumpAndSettle();
    expect(calendarMonth, prevMonth);
    expect(find.text('${prevMonth.year}年${prevMonth.month}月'), findsOneWidget);

    await tester.runAsync(() => db.db.close());
    if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
  });

  testWidgets('SearchPage filters entries across keywords and kinds', (tester) async {
    final tmpDir = Directory.systemTemp.createTempSync('delta_search_test_');
    final db = await tester.runAsync(() => AppDb.openAt(
          p.join(tmpDir.path, 'delta.db'),
          factory: databaseFactoryFfi,
        ));
    if (db == null) fail('failed to open test db');
    final media = MediaStore(tmpDir);
    await tester.runAsync(() => db.saveProfile(const UserProfile()));

    await tester.runAsync(() async {
      await db.insertEntry(
        occurredDate: '2026-12-18',
        occurredAt: '2026-12-18T12:00:00',
        kind: EntryKinds.meal,
        rawText: '烤鸡腿饭',
        mediaUrls: const [],
        summary: '午餐 · 烤鸡腿',
        payload: const {'kcal': 620},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
      await db.insertEntry(
        occurredDate: '2026-12-18',
        occurredAt: '2026-12-18T18:00:00',
        kind: EntryKinds.workout,
        rawText: '通勤骑行',
        mediaUrls: const [],
        summary: '晚高峰骑行',
        payload: const {'active_kcal': 380},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
    });

    await tester.pumpWidget(
      MaterialApp(
        home: SearchPage(
          db: db,
          media: media,
          onDataChanged: () async {},
        ),
      ),
    );
    await _settleDb(tester, ms: 100);
    expect(find.text('午餐 · 烤鸡腿'), findsOneWidget);
    expect(find.text('晚高峰骑行'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '鸡腿');
    await tester.pump(const Duration(milliseconds: 220));
    await _settleDb(tester, ms: 100);
    expect(find.text('午餐 · 烤鸡腿'), findsOneWidget);
    expect(find.text('晚高峰骑行'), findsNothing);

    await tester.runAsync(() => db.db.close());
    if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
  });

  testWidgets('SettingsPage navigates cleanly, saves immediately, and uses Push edit pages',
      (tester) async {
    final tmpDir = Directory.systemTemp.createTempSync('delta_settings_test_');
    final db = await tester.runAsync(() => AppDb.openAt(
          p.join(tmpDir.path, 'delta.db'),
          factory: databaseFactoryFfi,
        ));
    if (db == null) fail('failed to open test db');
    final media = MediaStore(tmpDir);
    await tester.runAsync(() => db.saveProfile(const UserProfile()));

    var changedCount = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SettingsPage(
            db: db,
            media: media,
            onChanged: () => changedCount++,
          ),
        ),
      ),
    );
    await _settleDb(tester, ms: 90);

    expect(find.text('个人目标与偏好'), findsOneWidget);
    expect(find.text('体重单位'), findsOneWidget);
    expect(find.text('食物热量校准库'), findsOneWidget);
    expect(find.text('每日状态标签'), findsOneWidget);
    expect(find.text('数据同步与备份'), findsNothing);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('保存'), findsNothing);

    await tester.scrollUntilVisible(
      find.text('AI 模型设置'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('AI 模型设置'), findsOneWidget);
    expect(find.text('数据备份与恢复'), findsOneWidget);
    expect(find.text('未备份'), findsOneWidget);
    expect(find.text('回收站'), findsOneWidget);
    expect(find.text('隐私锁与安全'), findsOneWidget);

    // Verify backup summary formatting & overdue warning logic.
    await tester.runAsync(() async {
      await db.saveLastBackupAt('${localTodayIso()}T09:00:00');
    });
    await tester.ensureVisible(find.text('数据备份与恢复'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('数据备份与恢复'));
    await _settleDb(tester, ms: 90);
    expect(find.text('本机备份状态'), findsOneWidget);
    expect(find.text('导出备份'), findsOneWidget);
    expect(find.text('家庭服务器（局域网 / EasyTier）'), findsNothing);
    await tester.tap(find.byTooltip('返回'));
    await _settleDb(tester, ms: 200);
    expect(find.text('今天已备份'), findsOneWidget);

    // Scroll back up to BodyTagsSubPage.
    await tester.scrollUntilVisible(
      find.text('每日状态标签'),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('每日状态标签'));
    await tester.pumpAndSettle();

    // Push BodyTagsSubPage: add a new tag and edit it, verify DB persistence.
    await tester.tap(find.text('每日状态标签'));
    await tester.pumpAndSettle();
    expect(find.text('快捷标签（点击编辑）'), findsOneWidget);
    await tester.tap(find.text('新增状态标签'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '饮酒');
    await tester.tap(find.text('确定'));
    await _waitUntil(
      tester,
      () =>
          find.byType(TextField).evaluate().isEmpty &&
          find.text('饮酒').evaluate().isNotEmpty,
    );
    expect(find.text('饮酒'), findsOneWidget);

    await tester.tap(find.text('饮酒'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '聚餐饮酒');
    await tester.tap(find.text('确定'));
    await _waitUntil(
      tester,
      () =>
          find.byType(TextField).evaluate().isEmpty &&
          find.text('聚餐饮酒').evaluate().isNotEmpty,
    );
    expect(find.text('聚餐饮酒'), findsOneWidget);
    final savedOpts = await tester.runAsync(() => db.getBodyTagOptions());
    expect(savedOpts, contains('聚餐饮酒'));
    await tester.tap(find.byTooltip('返回'));
    await _waitUntil(tester, () => find.text('5 个').evaluate().isNotEmpty);
    expect(find.text('5 个'), findsOneWidget);

    await tester.ensureVisible(find.text('个人目标与偏好'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('个人目标与偏好'));
    await tester.pumpAndSettle();
    expect(find.text('核心指标'), findsOneWidget);
    expect(find.text('保存'), findsNothing);

    await tester.tap(find.text('每日热量预算'));
    await tester.pumpAndSettle();
    expect(find.text('选择每日热量预算'), findsOneWidget);
    expect(find.byType(CupertinoPicker), findsOneWidget);

    await tester.drag(find.byType(CupertinoPicker), const Offset(0, -120));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定'));
    await _waitUntil(
      tester,
      () =>
          find.byType(CupertinoPicker).evaluate().isEmpty &&
          find.text('2,050 kcal').evaluate().isNotEmpty,
    );
    expect(find.text('2,050 kcal'), findsOneWidget);
    expect(find.textContaining('已更新每日预算'), findsOneWidget);

    await tester.tap(find.text('每日热量预算'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('切换键盘'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '2088');
    await tester.tap(find.text('确定'));
    await _waitUntil(
      tester,
      () =>
          find.byType(TextField).evaluate().isEmpty &&
          find.text('2,088 kcal').evaluate().isNotEmpty,
    );
    expect(find.text('2,088 kcal'), findsOneWidget);

    await tester.tap(find.text('运动消耗折算额度'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('切换键盘'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '75');
    await tester.tap(find.text('确定'));
    await _waitUntil(tester, () => find.byType(TextField).evaluate().isEmpty);
    await _waitUntil(tester, () => find.textContaining('75').evaluate().isNotEmpty);
    final savedProfile = await tester.runAsync(() => db.getProfile());
    expect(savedProfile?.exerciseBonusRatio, 0.75);
    expect(savedProfile?.dailyCalorieBudget, 2088);
    expect(changedCount, greaterThanOrEqualTo(3));

    // Let floating toast dismiss and scroll preferences well into view.
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    final prefFinder = find.textContaining('工作日上下班骑行通勤');
    await tester.scrollUntilVisible(prefFinder, 300, scrollable: find.byType(Scrollable).first);
    await tester.drag(find.byType(ListView).first, const Offset(0, -180));
    await tester.pumpAndSettle();
    await tester.tap(prefFinder);
    await tester.pumpAndSettle();
    expect(find.text('饮食与运动习惯'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);
    expect(find.text('保存'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '减脂偏好测试');
    await tester.tap(find.text('保存'));
    await _waitUntil(
      tester,
      () =>
          find.byType(TextField).evaluate().isEmpty &&
          find.text('减脂偏好测试').evaluate().isNotEmpty,
    );
    expect(find.text('减脂偏好测试'), findsOneWidget);
    final profileAfterPref = await tester.runAsync(() => db.getProfile());
    expect(profileAfterPref?.preferences, '减脂偏好测试');

    await tester.tap(find.byTooltip('返回'));
    await _waitUntil(tester, () => find.text('132.0斤 · 2088 kcal').evaluate().isNotEmpty);
    expect(find.text('132.0斤 · 2088 kcal'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('AI 模型设置'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('AI 模型设置'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('AI 模型设置'));
    await tester.pumpAndSettle();
    expect(find.text('供应商与预设（点选即切换）'), findsOneWidget);
    expect(find.text('保存'), findsNothing);

    final addFinder = find.text('添加自定义供应商与 Key');
    await tester.ensureVisible(addFinder);
    await tester.pumpAndSettle();
    await tester.tap(addFinder);
    await tester.pumpAndSettle();

    expect(find.text('添加自定义供应商'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);
    expect(find.text('保存'), findsOneWidget);
    final pageFields = find.byType(TextField);
    await tester.enterText(pageFields.at(0), '硅基流动');
    await tester.enterText(pageFields.at(1), 'https://api.siliconflow.cn/v1');
    await tester.enterText(pageFields.at(2), 'Qwen/Qwen2.5-72B-Instruct');
    await tester.enterText(pageFields.at(3), 'sk-custom-silicon-123');
    await tester.tap(find.text('保存'));
    await _waitUntil(
      tester,
      () =>
          find.text('添加自定义供应商').evaluate().isEmpty &&
          find.text('硅基流动').evaluate().isNotEmpty,
    );

    expect(find.text('硅基流动'), findsOneWidget);
    expect(find.text('自定义'), findsOneWidget);

    final savedAi = await tester.runAsync(() => db.getAiConfig());
    expect(savedAi?.model, 'Qwen/Qwen2.5-72B-Instruct');
    expect(savedAi?.apiKey, 'sk-custom-silicon-123');
    expect(savedAi?.customProviders.length, 1);

    final deepSeekRow = find.text('DeepSeek · Chat');
    await tester.ensureVisible(deepSeekRow);
    await tester.pumpAndSettle();
    await tester.longPress(deepSeekRow);
    await tester.pumpAndSettle();
    expect(find.text('删除供应商？'), findsOneWidget);
    await tester.tap(find.text('删除'));
    await _waitUntil(tester, () => find.text('DeepSeek · Chat').evaluate().isEmpty);
    expect(find.text('DeepSeek · Chat'), findsNothing);
    await tester.drag(find.byType(ListView), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(find.text('恢复默认预设'), findsOneWidget);

    final afterDel = await tester.runAsync(() => db.getAiConfig());
    expect(afterDel?.hiddenPresetIds, contains('deepseek-chat'));

    final apiKeyRow = find.text('主 API Key');
    await tester.ensureVisible(apiKeyRow);
    await tester.pumpAndSettle();
    await tester.tap(apiKeyRow);
    await tester.pumpAndSettle();
    expect(find.text('编辑当前端点配置'), findsOneWidget);
    expect(find.text('保存'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(2), '');
    await tester.tap(find.text('保存'));
    await _waitUntil(tester, () => find.text('编辑当前端点配置').evaluate().isEmpty);

    final testConnBtn = find.text('测试连接');
    await tester.ensureVisible(testConnBtn);
    await tester.pumpAndSettle();
    await tester.tap(testConnBtn);
    await _waitUntil(tester, () => find.text('连接失败 · 请先填写 API Key').evaluate().length >= 2);
    expect(find.text('连接失败 · 请先填写 API Key'), findsNWidgets(2));

    await tester.tap(find.byTooltip('返回'));
    await _settleDb(tester, ms: 90);
    expect(find.text('Qwen/Qwen2.5-72B-Instruct'), findsOneWidget);

    // Push secondary Trash page.
    await tester.tap(find.text('回收站'));
    await _waitUntil(tester, () => find.text('回收站为空').evaluate().isNotEmpty);
    expect(find.text('回收站为空'), findsOneWidget);
    await tester.tap(find.byTooltip('返回'));
    await _settleDb(tester, ms: 90);

    // Push About page: verify version, latest changelog expanded, and previous version expandable.
    await tester.scrollUntilVisible(
      find.text('关于 Delta'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('关于 Delta'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('关于 Delta'));
    await tester.pumpAndSettle();
    expect(find.text('v2.1.0 (Build 12)'), findsOneWidget);
    expect(find.text('最新'), findsOneWidget);
    expect(find.textContaining('14 张 Muse 高清'), findsOneWidget);
    expect(find.textContaining('交互重构：读写分离与容器分层'), findsNothing);

    await tester.ensureVisible(find.text('v1.0.2'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('v1.0.2'));
    await tester.pumpAndSettle();
    expect(find.textContaining('交互重构：读写分离与容器分层'), findsOneWidget);
    await tester.tap(find.byTooltip('返回'));
    await _settleDb(tester, ms: 90);

    // Scroll back up to 显示与氛围 section for merged appearance & theme picker, weather, and daily poem checks.
    await tester.scrollUntilVisible(
      find.text('外观与主题'),
      -200,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.text('外观与主题'));
    await tester.pumpAndSettle();
    expect(find.text('天气印记'), findsOneWidget);
    expect(find.text('每日一诗'), findsOneWidget);
    expect(find.textContaining('跟随系统'), findsOneWidget);
    await tester.tap(find.text('外观与主题'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('theme-mode-seg-dark')));
    await _waitUntil(tester, () => find.textContaining(' · 深色').evaluate().isNotEmpty);
    expect(await tester.runAsync(() => db.getThemeModeSetting()), 'dark');
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(find.textContaining(' · 深色'), findsOneWidget);

    await tester.tap(find.text('外观与主题'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('theme-mode-seg-light')));
    await _waitUntil(tester, () => find.textContaining(' · 浅色').evaluate().isNotEmpty);
    expect(await tester.runAsync(() => db.getThemeModeSetting()), 'light');
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(find.textContaining(' · 浅色'), findsOneWidget);

    // Toggle daily poem switch and verify local persistence.
    await tester.ensureVisible(find.text('每日一诗'));
    await tester.pumpAndSettle();
    expect(await tester.runAsync(() => db.getDailyPoemEnabled()), isTrue);
    await tester.tap(find.byType(Switch).first);
    await _settleDb(tester, ms: 90);
    expect(await tester.runAsync(() => db.getDailyPoemEnabled()), isFalse);

    await tester.runAsync(() => db.db.close());
    if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
  });
}
