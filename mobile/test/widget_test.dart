import 'dart:io';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/data/media_store.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/ui/settings_page.dart';
import 'package:delta_mobile/ui/timeline_page.dart';
import 'package:delta_mobile/ui/trends_page.dart';

Future<void> _settleDb(WidgetTester tester, {int ms = 90}) async {
  await tester.pump();
  await tester.runAsync(() => Future<void>.delayed(Duration(milliseconds: ms)));
  await tester.pumpAndSettle();
}

void main() {
  sqfliteFfiInit();

  testWidgets('TrendsPage renders macro progress bars and daily ledger cleanly', (tester) async {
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
      weeklySummary: WeeklySummary(distanceKm: 75.3, avgHr: 141, maDeltaJin: -0.9),
    );

    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: TrendsPage(trends: snapshot, targetWeightJin: 138, dailyBudgetKcal: 1900),
        ),
      ),
    );

    expect(find.text('1,032'), findsOneWidget);
    expect(find.text('405'), findsOneWidget);
    expect(find.text('蛋白质'), findsOneWidget);
    expect(find.text('碳水化合物'), findsOneWidget);
    expect(find.text('75.3 km'), findsOneWidget);
    expect(find.text('141'), findsOneWidget);
    expect(find.text('↓0.9 斤'), findsOneWidget);
    expect(find.text('已达标'), findsOneWidget);
    expect(find.text('晚睡'), findsOneWidget);
    expect(find.text('酸痛'), findsOneWidget);
  });

  testWidgets(
      'TimelinePage swipes, allows past empty backfill, detail push, quick menu delete/undo, and month grid',
      (tester) async {
    final tmpDir = Directory.systemTemp.createTempSync('delta_widget_test_');
    final db = await tester.runAsync(() => AppDb.openAt(
          p.join(tmpDir.path, 'delta.db'),
          factory: databaseFactoryFfi,
        ));
    if (db == null) fail('failed to open test db');
    final media = MediaStore(tmpDir);

    var selectedDate = '2026-12-18';
    var filterKind = 'all';
    var monthCalendarOpen = false;
    var calendarMonth = DateTime(2026, 12);
    await tester.runAsync(() async {
      await db.insertEntry(
        occurredDate: '2026-12-18',
        occurredAt: '2026-12-18T08:00:00',
        kind: EntryKinds.meal,
        rawText: '鸡蛋',
        mediaUrls: const [],
        summary: '早餐鸡蛋',
        payload: const {'kcal': 260},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
      await db.insertEntry(
        occurredDate: '2026-12-17',
        occurredAt: '2026-12-17T08:00:00',
        kind: EntryKinds.meal,
        rawText: '燕麦',
        mediaUrls: const [],
        summary: '早餐燕麦',
        payload: const {'kcal': 310},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
      await db.insertEntry(
        occurredDate: '2026-12-10',
        occurredAt: '2026-12-10T18:00:00',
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
                monthCalendarOpen: monthCalendarOpen,
                onToggleMonthCalendar: (v) =>
                    setState(() => monthCalendarOpen = v ?? !monthCalendarOpen),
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

    // 0a. Tapping future date (19) is still blocked.
    await tester.tap(find.text('19'));
    await tester.pumpAndSettle();
    expect(selectedDate, '2026-12-18');

    // 0b. Past empty date (16) is now selectable for backfill.
    await tester.tap(find.text('16'));
    await tester.pumpAndSettle();
    expect(selectedDate, '2026-12-16');

    // Return to today.
    await tester.tap(find.text('18'));
    await tester.pumpAndSettle();
    expect(selectedDate, '2026-12-18');

    // 0c. Toggle lightweight body-state micro tag ('晚睡') under Hero -> persists in DB & context snapshot.
    await tester.tap(find.text('晚睡'));
    await _settleDb(tester, ms: 80);
    final savedTags = await tester.runAsync(() => db.getAllBodyTags());
    expect(savedTags?['2026-12-18'], contains('晚睡'));
    final snapTxt = await tester.runAsync(() => db.buildDynamicContextSnapshot('2026-12-18'));
    expect(snapTxt, contains('[近期身体状态标签]'));
    expect(snapTxt, contains('晚睡'));

    // 0d. Tapping a timeline node pushes read-only EntryDetailPage; Edit toggles cancel/save.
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
    expect(find.byType(TextField), findsWidgets);

    await tester.tap(find.text('取消'));
    await tester.pumpAndSettle();
    expect(find.text('饮食详情'), findsOneWidget);
    await tester.tap(find.byTooltip('返回'));
    await tester.pumpAndSettle();
    expect(find.text('饮食详情'), findsNothing);

    // 0e. Flinging left on Hero today is blocked (no future swipe).
    await tester.fling(find.text('空腹体重'), const Offset(-450, 0), 1200);
    await tester.pumpAndSettle();
    expect(selectedDate, '2026-12-18');

    // 1a. Fling right on Hero PageView -> previous day with data (2026-12-17).
    await tester.fling(find.text('空腹体重'), const Offset(450, 0), 1200);
    await tester.pumpAndSettle();
    expect(selectedDate, '2026-12-17');

    // 1b. Fling right -> pinned empty 16, then right again -> 2026-12-10.
    await tester.fling(find.text('空腹体重'), const Offset(450, 0), 1200);
    await tester.pumpAndSettle();
    expect(selectedDate, '2026-12-16');
    await tester.fling(find.text('空腹体重'), const Offset(450, 0), 1200);
    await tester.pumpAndSettle();
    expect(selectedDate, '2026-12-10');

    // 1c. Long-press timeline node opens quick menu; delete sole entry resolves cleanly + Undo restores.
    await tester.longPress(find.text('夜跑 5km').last);
    await tester.pumpAndSettle();
    expect(find.text('编辑'), findsOneWidget);
    expect(find.text('移入回收站'), findsOneWidget);
    await tester.tap(find.text('移入回收站'));
    await _settleDb(tester, ms: 150);
    expect(entries.length, 2);
    expect(selectedDate, isNot('2026-12-10'));
    expect(find.text('撤销'), findsOneWidget);

    await tester.tap(find.text('撤销'));
    await _settleDb(tester, ms: 100);
    expect(entries.length, 3);

    // 2. Fling left on TabBarView stream -> switches category 'all' -> 'meal'.
    await tester.fling(find.byType(TabBarView), const Offset(-450, 0), 1200);
    await tester.pumpAndSettle();
    expect(filterKind, 'meal');

    // 3. Route strip has no redundant '月历' button; floating month calendar swipes 5->6 rows cleanly.
    expect(find.text('月历'), findsNothing);
    hostSetState(() => monthCalendarOpen = true);
    await tester.pumpAndSettle();
    expect(monthCalendarOpen, isTrue);
    expect(find.text('2026年12月'), findsOneWidget);

    await tester.fling(find.text('15').last, const Offset(450, 0), 1200);
    await tester.pumpAndSettle();
    expect(calendarMonth, DateTime(2026, 11));
    expect(find.text('2026年11月'), findsOneWidget);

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

    // Level 1: pure navigation list, no inputs or save buttons.
    expect(find.text('个人目标与偏好'), findsOneWidget);
    expect(find.text('AI 模型设置'), findsOneWidget);
    expect(find.text('数据同步与备份'), findsOneWidget);
    expect(find.text('回收站'), findsOneWidget);
    expect(find.text('隐私锁与安全'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('保存'), findsNothing);

    // Push Personal Goal page (immediate save on picker confirm, no bottom save bar).
    await tester.tap(find.text('个人目标与偏好'));
    await tester.pumpAndSettle();
    expect(find.text('核心指标（选定即保存）'), findsOneWidget);
    expect(find.text('保存'), findsNothing);

    await tester.tap(find.text('每日热量预算'));
    await tester.pumpAndSettle();
    expect(find.text('选择每日热量预算'), findsOneWidget);
    expect(find.byType(CupertinoPicker), findsOneWidget);

    // Drag up 3 items (itemExtent = 40 -> -120px) from 1900 -> 2050 kcal, confirms & auto-saves.
    await tester.drag(find.byType(CupertinoPicker), const Offset(0, -120));
    await tester.pumpAndSettle();
    await tester.tap(find.text('确定'));
    await _settleDb(tester, ms: 100);
    expect(find.text('2,050 kcal'), findsOneWidget);
    expect(find.textContaining('已更新每日预算'), findsOneWidget);

    // Keyboard entry via wheel sheet toggle -> 2088 kcal auto-saves.
    await tester.tap(find.text('每日热量预算'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('切换键盘'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '2088');
    await tester.tap(find.text('确定'));
    await _settleDb(tester, ms: 100);
    expect(find.text('2,088 kcal'), findsOneWidget);

    // Exercise bonus ratio auto-saves on tap.
    await tester.tap(find.text('100% 全吃回').first);
    await _settleDb(tester, ms: 100);
    final savedProfile = await tester.runAsync(() => db.getProfile());
    expect(savedProfile?.exerciseBonusRatio, 1.0);
    expect(savedProfile?.dailyCalorieBudget, 2088);
    expect(changedCount, greaterThanOrEqualTo(3));

    // Long-text preferences are read-only summary on the page; editing uses Push page with 取消/保存.
    await tester.tap(find.textContaining('工作日上下班骑行通勤'));
    await tester.pumpAndSettle();
    expect(find.text('编辑 AI 上下文偏好'), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);
    expect(find.text('保存'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, '减脂偏好测试');
    await tester.tap(find.text('保存'));
    await _settleDb(tester, ms: 100);
    expect(find.text('减脂偏好测试'), findsOneWidget);
    final profileAfterPref = await tester.runAsync(() => db.getProfile());
    expect(profileAfterPref?.preferences, '减脂偏好测试');

    // Pop back to Level 1 and confirm summary updated.
    await tester.tap(find.byTooltip('返回'));
    await _settleDb(tester, ms: 90);
    expect(find.text('132.0斤 · 2088 kcal'), findsOneWidget);

    // Push AI Model page: no bottom save bar; add custom provider via Push edit page.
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
    await _settleDb(tester, ms: 100);

    expect(find.text('硅基流动'), findsOneWidget);
    expect(find.text('自定义'), findsOneWidget);

    final savedAi = await tester.runAsync(() => db.getAiConfig());
    expect(savedAi?.model, 'Qwen/Qwen2.5-72B-Instruct');
    expect(savedAi?.apiKey, 'sk-custom-silicon-123');
    expect(savedAi?.customProviders.length, 1);

    // Long-press a built-in default preset -> confirm dialog delete -> auto-saves + restore option.
    final deepSeekRow = find.text('DeepSeek · Chat');
    await tester.ensureVisible(deepSeekRow);
    await tester.pumpAndSettle();
    await tester.longPress(deepSeekRow);
    await tester.pumpAndSettle();
    expect(find.text('删除供应商？'), findsOneWidget);
    await tester.tap(find.text('删除'));
    await _settleDb(tester, ms: 100);
    expect(find.text('DeepSeek · Chat'), findsNothing);
    await tester.drag(find.byType(ListView), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(find.text('恢复默认预设'), findsOneWidget);

    final afterDel = await tester.runAsync(() => db.getAiConfig());
    expect(afterDel?.hiddenPresetIds, contains('deepseek-chat'));

    // Current endpoint is read-only summary; tap opens Push edit page. Clear key & test connection error.
    final apiKeyRow = find.text('主 API Key');
    await tester.ensureVisible(apiKeyRow);
    await tester.pumpAndSettle();
    await tester.tap(apiKeyRow);
    await tester.pumpAndSettle();
    expect(find.text('编辑当前端点配置'), findsOneWidget);
    expect(find.text('保存'), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(2), '');
    await tester.tap(find.text('保存'));
    await _settleDb(tester, ms: 100);

    final testConnBtn = find.text('测试连接');
    await tester.ensureVisible(testConnBtn);
    await tester.pumpAndSettle();
    await tester.tap(testConnBtn);
    await _settleDb(tester, ms: 60);
    expect(find.text('连接失败 · 请先填写 API Key'), findsNWidgets(2));

    await tester.tap(find.byTooltip('返回'));
    await _settleDb(tester, ms: 90);
    expect(find.text('Qwen/Qwen2.5-72B-Instruct'), findsOneWidget);

    // Push secondary Trash page.
    await tester.tap(find.text('回收站'));
    await _settleDb(tester, ms: 100);
    expect(find.text('回收站为空'), findsOneWidget);

    await tester.runAsync(() => db.db.close());
    if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
  });
}
