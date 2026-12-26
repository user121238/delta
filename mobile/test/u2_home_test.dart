import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/data/media_store.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/models/voice_persona.dart';
import 'package:delta_mobile/ui/lite/lite_today_page.dart';
import 'package:delta_mobile/ui/timeline/hero_band.dart';
import 'package:delta_mobile/ui/timeline/timeline_models.dart';
import 'package:delta_mobile/ui/timeline_page.dart';
import 'package:delta_mobile/ui/widgets/delta_nav_bar.dart';
import 'package:delta_mobile/ui/widgets/delta_scene_backdrop.dart';
import 'package:delta_mobile/ui/widgets/shared_widgets.dart';

Future<void> _waitUntil(
  WidgetTester tester,
  bool Function() predicate, {
  Duration timeout = const Duration(seconds: 6),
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
  throw TestFailure('Timed out waiting for predicate after $timeout');
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  const fixedToday = '2026-12-26';
  const yesterday = '2026-12-25';

  Future<AppDb> openMemoryDb() =>
      AppDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);

  Widget wrapTheme(
    DeltaPalette palette,
    Widget child, {
    Size size = const Size(390, 844),
    double textScale = 1.0,
    double bottomInset = 0,
  }) {
    return MaterialApp(
      theme: ThemeData(useMaterial3: true, extensions: [palette]),
      home: MediaQuery(
        data: MediaQueryData(
          size: size,
          padding: EdgeInsets.only(bottom: bottomInset),
          textScaler: TextScaler.linear(textScale),
        ),
        child: Scaffold(backgroundColor: palette.canvas, body: child),
      ),
    );
  }

  group('U2-A Scene Isolation & Dual-Theme Differentiation', () {
    testWidgets('DeltaSceneBackdrop is non-interactive, excluded from semantics, and differs across 4 variants', (tester) async {
      final variants = [
        (DeltaThemeStyle.shanlan, false),
        (DeltaThemeStyle.shanlan, true),
        (DeltaThemeStyle.chestnut, false),
        (DeltaThemeStyle.chestnut, true),
      ];
      for (final (style, dark) in variants) {
        final palette = DeltaPalette.resolve(style: style, isDark: dark);
        await tester.pumpWidget(
          wrapTheme(
            palette,
            SizedBox(
              width: 390,
              height: 260,
              child: DeltaSceneBackdrop(style: style, isDark: dark),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(
          find.byKey(ValueKey('delta-scene-${style.code}-${dark ? 'dark' : 'light'}')),
          findsOneWidget,
        );
        expect(
          find.ancestor(
            of: find.byKey(ValueKey('delta-scene-${style.code}-${dark ? 'dark' : 'light'}')),
            matching: find.byType(IgnorePointer),
          ),
          findsWidgets,
        );
        expect(
          find.ancestor(
            of: find.byKey(ValueKey('delta-scene-${style.code}-${dark ? 'dark' : 'light'}')),
            matching: find.byType(ExcludeSemantics),
          ),
          findsWidgets,
        );
      }
    });
  });

  group('U2-B Data Matrix Across Full/Lite & Both Themes', () {
    for (final palette in [DeltaPalette.shanlanLight, DeltaPalette.chestnutLight, DeltaPalette.shanlanDark, DeltaPalette.chestnutDark]) {
      testWidgets('exact overage + bonus rounding math (${palette.style.code}/${palette.isDark ? 'dark' : 'light'})', (tester) async {
        // Base 1800, workout 101 + 101 = 202, ratio 50% -> bonus 101, effective budget 1901, intake 2000 -> over 99 kcal.
        final db = (await tester.runAsync(openMemoryDb))!;
        final tmpDir = Directory.systemTemp.createTempSync('delta_u2_math_');
        addTearDown(() async {
          await tester.runAsync(db.db.close);
          if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
        });
        const profile = UserProfile(
          dailyCalorieBudget: 1800,
          exerciseBonusRatio: 0.5,
          budgetConfirmed: true,
        );
        await tester.runAsync(() async {
          await db.saveProfile(profile);
          await db.insertEntry(
            occurredDate: fixedToday,
            occurredAt: '${fixedToday}T07:30:00',
            kind: EntryKinds.workout,
            rawText: '晨练1',
            mediaUrls: const [],
            summary: '晨练1',
            payload: const {'active_kcal': 101},
            aiComment: '',
            status: EntryStatuses.confirmed,
          );
          await db.insertEntry(
            occurredDate: fixedToday,
            occurredAt: '${fixedToday}T18:00:00',
            kind: EntryKinds.workout,
            rawText: '晚练2',
            mediaUrls: const [],
            summary: '晚练2',
            payload: const {'active_kcal': 101},
            aiComment: '',
            status: EntryStatuses.confirmed,
          );
          await db.insertEntry(
            occurredDate: fixedToday,
            occurredAt: '${fixedToday}T12:30:00',
            kind: EntryKinds.meal,
            rawText: '午餐',
            mediaUrls: const [],
            summary: '大份午餐',
            payload: const {'kcal': 2000, 'protein_g': 80.0, 'carbs_g': 240.0, 'fat_g': 65.0},
            aiComment: '',
            status: EntryStatuses.confirmed,
          );
        });
        final entries = (await tester.runAsync(db.getEntries))!;
        final rollups = computeDailyRollups(entries, profile: profile);
        final media = MediaStore(tmpDir);

        // Full HeroBand
        await tester.pumpWidget(
          wrapTheme(
            palette,
            Builder(
              builder: (ctx) => SizedBox(
                height: HeroBand.preferredHeight(ctx, hasWorkout: true),
                child: HeroBand(
                  activeDateKey: fixedToday,
                  today: fixedToday,
                  rollup: rollups[fixedToday]!,
                  profile: profile,
                  dayTags: const [],
                  onToggleTag: (_) {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('1,901'), findsOneWidget);
        expect(find.text('2,000'), findsOneWidget);
        expect(find.text('202'), findsOneWidget);
        expect(find.text('超出 99'), findsOneWidget);

        // Lite Today Page
        await tester.pumpWidget(
          wrapTheme(
            palette,
            LiteTodayPage(
              db: db,
              media: media,
              entries: entries,
              profile: profile,
              bodyTags: const {},
              bodyTagOptions: kBodyStateTags,
              dailyWeather: const {},
              dailyPoemEnabled: false,
              selectedDate: fixedToday,
              onSelectDate: (_) {},
              calendarMonth: DateTime(2026, 12),
              onChangeCalendarMonth: (_) {},
              voiceStyle: VoiceStyle.buddy,
              onVoiceStyleChanged: (_) {},
              onOpenAsk: () {},
              onRefresh: () async {},
              onToast: (_) {},
              todayProvider: () => fixedToday,
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        expect(find.text('1,901'), findsOneWidget);
        expect(find.text('2,000'), findsWidgets);
        expect(find.text('202'), findsOneWidget);
        expect(find.text('超出 99'), findsOneWidget);
      });
    }

    testWidgets('blank day, unconfirmed budget, pending/unknown kcal, and partial macros never fake zeros', (tester) async {
      final db = (await tester.runAsync(openMemoryDb))!;
      final tmpDir = Directory.systemTemp.createTempSync('delta_u2_states_');
      addTearDown(() async {
        await tester.runAsync(db.db.close);
        if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
      });
      final media = MediaStore(tmpDir);
      const unconfirmedProfile = UserProfile.unconfigured();

      // 1. Blank day with workout + weight only
      final workoutOnly = [
        const EntryItem(
          id: 1,
          occurredDate: fixedToday,
          occurredAt: '${fixedToday}T07:30:00',
          kind: EntryKinds.workout,
          rawText: '晨骑',
          mediaUrls: [],
          summary: '晨骑',
          payload: {'active_kcal': 240},
          aiComment: '',
          status: EntryStatuses.confirmed,
          createdAt: '${fixedToday}T07:30:00',
        ),
      ];
      final blankRollup = computeDailyRollups(workoutOnly, profile: unconfirmedProfile)[fixedToday]!;
      await tester.pumpWidget(
        wrapTheme(
          DeltaPalette.shanlanLight,
          Builder(
            builder: (ctx) => SizedBox(
              height: HeroBand.preferredHeight(ctx, hasWorkout: true),
              child: HeroBand(
                activeDateKey: fixedToday,
                today: fixedToday,
                rollup: blankRollup,
                profile: unconfirmedProfile,
                dayTags: const [],
                onToggleTag: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('未记录饮食'), findsOneWidget);
      expect(find.text('240'), findsOneWidget);
      expect(find.text('待确认'), findsOneWidget);
      expect(find.text('0'), findsNothing);

      // 2. Partial unknown macros + missing kcal meal -> shows '待补充' / '部分营养素待补充'
      final mixedMeals = [
        const EntryItem(
          id: 2,
          occurredDate: fixedToday,
          occurredAt: '${fixedToday}T08:15:00',
          kind: EntryKinds.meal,
          rawText: '早饭',
          mediaUrls: [],
          summary: '鸡胸三明治',
          payload: {'kcal': 380, 'protein_g': 24.0}, // carbs/fat unknown!
          aiComment: '',
          status: EntryStatuses.confirmed,
          createdAt: '${fixedToday}T08:15:00',
        ),
        const EntryItem(
          id: 3,
          occurredDate: fixedToday,
          occurredAt: '${fixedToday}T12:15:00',
          kind: EntryKinds.meal,
          rawText: '加餐',
          mediaUrls: [],
          summary: '未知甜点',
          payload: {}, // missing kcal!
          aiComment: '',
          status: EntryStatuses.confirmed,
          createdAt: '${fixedToday}T12:15:00',
        ),
        const EntryItem(
          id: 4,
          occurredDate: fixedToday,
          occurredAt: '${fixedToday}T14:00:00',
          kind: EntryKinds.note,
          rawText: '多喝水',
          mediaUrls: [],
          summary: '纯随记',
          payload: {},
          aiComment: '',
          status: EntryStatuses.confirmed,
          createdAt: '${fixedToday}T14:00:00',
        ),
      ];
      await tester.pumpWidget(
        wrapTheme(
          DeltaPalette.chestnutLight,
          TimelinePage(
            db: db,
            media: media,
            entries: mixedMeals,
            profile: unconfirmedProfile,
            filterKind: 'all',
            onFilterKindChanged: (_) {},
            selectedDate: fixedToday,
            onSelectDate: (_) {},
            calendarMonth: DateTime(2026, 12),
            onChangeCalendarMonth: (_) {},
            highlightedEntryId: null,
            jumpSequence: 0,
            openComposerSignal: 0,
            onRefresh: () async {},
            onToast: (_) {},
            todayProvider: () => fixedToday,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('部分营养素待补充'), findsOneWidget);
      expect(find.text('—'), findsWidgets);
      expect(find.text('0g'), findsNothing);
      expect(find.textContaining('380*'), findsOneWidget);
      expect(find.textContaining('热量待补充'), findsOneWidget);
    });
  });

  group('U2-C Layout Resilience, Timestamps, Long Scroll & Keyboard', () {
    testWidgets('small screen 320x568 with 1.4x/1.5x font & inset 0/34 has zero overflow', (tester) async {
      final db = (await tester.runAsync(openMemoryDb))!;
      final tmpDir = Directory.systemTemp.createTempSync('delta_u2_small_');
      addTearDown(() async {
        await tester.runAsync(db.db.close);
        if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
      });
      final media = MediaStore(tmpDir);
      final entries = [
        const EntryItem(
          id: 1,
          occurredDate: yesterday,
          occurredAt: '${yesterday}T07:30:00',
          kind: EntryKinds.meal,
          rawText: '超长标题早餐鸡蛋培根牛油果全麦吐司拿铁咖啡',
          mediaUrls: [],
          summary: '超长标题早餐鸡蛋培根牛油果全麦吐司拿铁咖啡',
          payload: {'kcal': 2200, 'protein_g': 45.0, 'carbs_g': 200.0, 'fat_g': 85.0},
          aiComment: '',
          status: EntryStatuses.confirmed,
          createdAt: '${yesterday}T07:30:00',
        ),
      ];
      const profile = UserProfile(dailyCalorieBudget: 1800, budgetConfirmed: true);

      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      for (final isLite in [false, true]) {
        for (final palette in [DeltaPalette.chestnutLight, DeltaPalette.shanlanLight]) {
          for (final scale in [1.4, 1.5]) {
            for (final inset in [0.0, 34.0]) {
              final child = isLite
                  ? LiteTodayPage(
                      db: db,
                      media: media,
                      entries: entries,
                      profile: profile,
                      bodyTags: const {},
                      bodyTagOptions: kBodyStateTags,
                      dailyWeather: const {},
                      dailyPoemEnabled: false,
                      selectedDate: yesterday,
                      onSelectDate: (_) {},
                      calendarMonth: DateTime(2026, 12),
                      onChangeCalendarMonth: (_) {},
                      voiceStyle: VoiceStyle.buddy,
                      onVoiceStyleChanged: (_) {},
                      onOpenAsk: () {},
                      onOpenAppearance: () {},
                      onRefresh: () async {},
                      onToast: (_) {},
                      todayProvider: () => fixedToday,
                    )
                  : TimelinePage(
                      db: db,
                      media: media,
                      entries: entries,
                      profile: profile,
                      filterKind: 'all',
                      onFilterKindChanged: (_) {},
                      selectedDate: yesterday,
                      onSelectDate: (_) {},
                      calendarMonth: DateTime(2026, 12),
                      onChangeCalendarMonth: (_) {},
                      highlightedEntryId: null,
                      jumpSequence: 0,
                      openComposerSignal: 0,
                      onRefresh: () async {},
                      onToast: (_) {},
                      todayProvider: () => fixedToday,
                    );
              await tester.pumpWidget(
                wrapTheme(
                  palette,
                  child,
                  size: const Size(320, 568),
                  textScale: scale,
                  bottomInset: inset,
                ),
              );
              await tester.pumpAndSettle();
              expect(
                tester.takeException(),
                isNull,
                reason: 'overflow lite=$isLite style=${palette.style.code} scale=$scale inset=$inset',
              );
              expect(
                find.textContaining('超出 400'),
                isLite ? findsWidgets : findsOneWidget,
              );
              expect(find.textContaining('回算'), findsWidgets);
              expect(find.text('今天还剩'), findsNothing);
              expect(find.text('今天就这些了'), findsNothing);
              expect(find.text('今天的小事'), findsNothing);
            }
          }
        }
      }
    });

    testWidgets('wide Lite 820x660 at 1.4x keeps 07:30 & 08:15 on single line and last row clickable after scroll', (tester) async {
      final db = (await tester.runAsync(openMemoryDb))!;
      final tmpDir = Directory.systemTemp.createTempSync('delta_u2_wide_');
      addTearDown(() async {
        await tester.runAsync(db.db.close);
        if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
      });
      final media = MediaStore(tmpDir);
      final entries = <EntryItem>[
        for (var i = 0; i < 12; i++)
          EntryItem(
            id: i + 1,
            occurredDate: fixedToday,
            occurredAt:
                '${fixedToday}T${i == 0 ? '07:30' : i == 1 ? '08:15' : '${(9 + i).toString().padLeft(2, '0')}:00'}:00',
            kind: EntryKinds.meal,
            rawText: '餐食项 #$i',
            mediaUrls: const [],
            summary: '餐食项 #$i',
            payload: {'kcal': 120 + i * 10},
            aiComment: '',
            status: EntryStatuses.confirmed,
            createdAt: '${fixedToday}T08:00:00',
          ),
      ];
      tester.view.physicalSize = const Size(820, 660);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(useMaterial3: true, extensions: const [DeltaPalette.shanlanLight]),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(820, 660),
              textScaler: TextScaler.linear(1.4),
            ),
            child: Scaffold(
              body: Column(
                children: [
                  DeltaTopNavBar(
                    activeTab: DeltaNavTab.today,
                    modeLabel: '轻量版',
                    onSelectTab: (_) {},
                    onTapRecord: () {},
                  ),
                  Expanded(
                    child: LiteTodayPage(
                      db: db,
                      media: media,
                      entries: entries,
                      profile: const UserProfile(dailyCalorieBudget: 2400, budgetConfirmed: true),
                      bodyTags: const {},
                      bodyTagOptions: kBodyStateTags,
                      dailyWeather: const {},
                      dailyPoemEnabled: false,
                      selectedDate: fixedToday,
                      onSelectDate: (_) {},
                      calendarMonth: DateTime(2026, 12),
                      onChangeCalendarMonth: (_) {},
                      voiceStyle: VoiceStyle.buddy,
                      onVoiceStyleChanged: (_) {},
                      onOpenAsk: () {},
                      onRefresh: () async {},
                      onToast: (_) {},
                      todayProvider: () => fixedToday,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      // Verify timestamps do NOT wrap mid-number (single-line height <= fontSize * 1.4 * 1.8)
      final t1Rect = tester.getRect(find.text('07:30'));
      final t2Rect = tester.getRect(find.text('08:15'));
      expect(t1Rect.height, lessThan(34.0), reason: '07:30 wrapped onto 2 lines: $t1Rect');
      expect(t2Rect.height, lessThan(34.0), reason: '08:15 wrapped onto 2 lines: $t2Rect');

      // Scroll to bottom and verify last entry title, value & tap target are visible and tappable!
      final lastItem = find.text('餐食项 #11');
      await tester.scrollUntilVisible(lastItem, 250, scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      final lastRect = tester.getRect(lastItem);
      expect(lastRect.bottom, lessThanOrEqualTo(660 - 62));
      await tester.tap(lastItem);
      await _waitUntil(tester, () => find.text('完整详情').evaluate().isNotEmpty);
      expect(find.text('完整详情'), findsOneWidget);
    });
  });

  group('U2-D R1 Review Hardening (budget sheet, past-day close, theme switch)', () {
    testWidgets('large-font Lite budget sheet scrolls to last body-state tag, toggles it, and closes', (tester) async {
      final db = (await tester.runAsync(openMemoryDb))!;
      final tmpDir = Directory.systemTemp.createTempSync('delta_u2_sheet_');
      addTearDown(() async {
        await tester.runAsync(db.db.close);
        if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final media = MediaStore(tmpDir);
      final toggled = <(String, String)>[];
      const entries = [
        EntryItem(
          id: 1,
          occurredDate: fixedToday,
          occurredAt: '${fixedToday}T08:00:00',
          kind: EntryKinds.meal,
          rawText: '早餐',
          mediaUrls: [],
          summary: '燕麦鸡蛋',
          payload: {'kcal': 380, 'protein_g': 20.0},
          aiComment: '',
          status: EntryStatuses.confirmed,
          createdAt: '${fixedToday}T08:00:00',
        ),
      ];
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;

      await tester.pumpWidget(
        wrapTheme(
          DeltaPalette.shanlanLight,
          LiteTodayPage(
            db: db,
            media: media,
            entries: entries,
            profile: const UserProfile(dailyCalorieBudget: 1800, budgetConfirmed: true),
            bodyTags: const {},
            bodyTagOptions: kBodyStateTags,
            dailyWeather: const {},
            dailyPoemEnabled: false,
            selectedDate: fixedToday,
            onSelectDate: (_) {},
            calendarMonth: DateTime(2026, 12),
            onChangeCalendarMonth: (_) {},
            voiceStyle: VoiceStyle.buddy,
            onVoiceStyleChanged: (_) {},
            onOpenAsk: () {},
            onToggleBodyTag: (d, t) async => toggled.add((d, t)),
            onRefresh: () async {},
            onToast: (_) {},
            todayProvider: () => fixedToday,
          ),
          size: const Size(390, 844),
          textScale: 1.4,
        ),
      );
      await tester.pumpAndSettle();
      // Lite large-font today retains actual date instead of only greeting
      expect(find.text('12月26日'), findsOneWidget);

      await tester.tap(find.text('有效预算').first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('基础每日预算'), findsOneWidget);

      final lastTag = kBodyStateTags.last;
      final lastChip = find.widgetWithText(ChoiceChip, lastTag);
      await tester.scrollUntilVisible(
        lastChip,
        160,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(lastChip);
      await tester.pumpAndSettle();
      expect(toggled, [(fixedToday, lastTag)]);

      // Dismiss bottom sheet cleanly
      await tester.tapAt(const Offset(20, 40));
      await tester.pumpAndSettle();
      expect(find.text('基础每日预算'), findsNothing);
    });

    testWidgets('closing and reopening yesterday only mutates yesterday and leaves today open', (tester) async {
      final db = (await tester.runAsync(openMemoryDb))!;
      final tmpDir = Directory.systemTemp.createTempSync('delta_u2_close_');
      addTearDown(() async {
        await tester.runAsync(db.db.close);
        if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.runAsync(() async {
        await db.saveProfile(const UserProfile(dailyCalorieBudget: 1800, budgetConfirmed: true));
        await db.insertEntry(
          occurredDate: yesterday,
          occurredAt: '${yesterday}T12:00:00',
          kind: EntryKinds.meal,
          rawText: '昨日午餐',
          mediaUrls: const [],
          summary: '昨日午餐',
          payload: const {'kcal': 500},
          aiComment: '',
          status: EntryStatuses.confirmed,
        );
        await db.insertEntry(
          occurredDate: fixedToday,
          occurredAt: '${fixedToday}T12:00:00',
          kind: EntryKinds.meal,
          rawText: '今日午餐',
          mediaUrls: const [],
          summary: '今日午餐',
          payload: const {'kcal': 450},
          aiComment: '',
          status: EntryStatuses.confirmed,
        );
      });
      final media = MediaStore(tmpDir);
      var entries = (await tester.runAsync(() => db.getEntries()))!;
      var closed = (await tester.runAsync(() => db.getClosedDietDays()))!;

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;

      Future<void> pumpLitePast() async {
        await tester.pumpWidget(
          wrapTheme(
            DeltaPalette.chestnutLight,
            LiteTodayPage(
              db: db,
              media: media,
              entries: entries,
              closedDietDays: closed,
              profile: const UserProfile(dailyCalorieBudget: 1800, budgetConfirmed: true),
              bodyTags: const {},
              bodyTagOptions: kBodyStateTags,
              dailyWeather: const {},
              dailyPoemEnabled: false,
              selectedDate: yesterday,
              onSelectDate: (_) {},
              calendarMonth: DateTime(2026, 12),
              onChangeCalendarMonth: (_) {},
              voiceStyle: VoiceStyle.buddy,
              onVoiceStyleChanged: (_) {},
              onOpenAsk: () {},
              onRefresh: () async {
                entries = await db.getEntries();
                closed = await db.getClosedDietDays();
              },
              onToast: (_) {},
              todayProvider: () => fixedToday,
            ),
            size: const Size(390, 844),
          ),
        );
        await tester.pumpAndSettle();
      }

      await pumpLitePast();
      expect(find.text('确认当日记录完整'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('lite-close-diet-$yesterday')));
      await _waitUntil(tester, () => closed.contains(yesterday));
      expect(closed.contains(yesterday), isTrue);
      expect(closed.contains(fixedToday), isFalse);

      await pumpLitePast();
      expect(find.byKey(const ValueKey('lite-reopen-diet-$yesterday')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('lite-reopen-diet-$yesterday')));
      await _waitUntil(tester, () => !closed.contains(yesterday));
      expect(closed.contains(yesterday), isFalse);
      expect(closed.contains(fixedToday), isFalse);
    });

    testWidgets('switching theme on TimelinePage preserves selected date, scroll offset, and updates filter bar palette', (tester) async {
      final db = (await tester.runAsync(openMemoryDb))!;
      final tmpDir = Directory.systemTemp.createTempSync('delta_u2_switch_');
      addTearDown(() async {
        await tester.runAsync(db.db.close);
        if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final media = MediaStore(tmpDir);
      final entries = <EntryItem>[
        for (var i = 0; i < 14; i++)
          EntryItem(
            id: i + 1,
            occurredDate: yesterday,
            occurredAt: '${yesterday}T${(7 + (i % 12)).toString().padLeft(2, '0')}:15:00',
            kind: EntryKinds.meal,
            rawText: '历史记录 #$i',
            mediaUrls: const [],
            summary: '历史记录 #$i',
            payload: {'kcal': 100 + i * 10},
            aiComment: '',
            status: EntryStatuses.confirmed,
            createdAt: '${yesterday}T08:00:00',
          ),
      ];
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;

      var activePalette = DeltaPalette.shanlanLight;
      late StateSetter outerSetState;
      await tester.pumpWidget(
        StatefulBuilder(
          builder: (ctx, setState) {
            outerSetState = setState;
            return wrapTheme(
              activePalette,
              TimelinePage(
                db: db,
                media: media,
                entries: entries,
                profile: const UserProfile(dailyCalorieBudget: 2400, budgetConfirmed: true),
                filterKind: 'all',
                onFilterKindChanged: (_) {},
                selectedDate: yesterday,
                onSelectDate: (_) {},
                calendarMonth: DateTime(2026, 12),
                onChangeCalendarMonth: (_) {},
                highlightedEntryId: null,
                jumpSequence: 0,
                openComposerSignal: 0,
                onRefresh: () async {},
                onToast: (_) {},
                todayProvider: () => fixedToday,
              ),
              size: const Size(390, 844),
            );
          },
        ),
      );
      await tester.pumpAndSettle();
      // Scroll vertical NestedScrollView outer/inner list down before switching theme
      await tester.drag(find.byType(TabBarView), const Offset(0, -280));
      await tester.pumpAndSettle();
      final outerScroll = find
          .descendant(
            of: find.byType(NestedScrollView),
            matching: find.byType(Scrollable),
          )
          .first;
      final posBefore = tester.state<ScrollableState>(outerScroll).position.pixels;
      expect(posBefore, greaterThan(0));

      // Switch shanlanLight -> chestnutLight -> shanlanDark
      outerSetState(() => activePalette = DeltaPalette.chestnutLight);
      await tester.pumpAndSettle();
      expect(find.text('回今天'), findsOneWidget);
      expect(find.text('当日记录'), findsOneWidget);
      expect(tester.state<ScrollableState>(outerScroll).position.pixels, closeTo(posBefore, 1.0));
      // Verify active filter pill switched immediately to chestnut orange (#FF922F)
      final chestnutPill = tester.widget<Container>(
        find.ancestor(
          of: find.text('全部').first,
          matching: find.byType(Container),
        ).first,
      );
      expect((chestnutPill.decoration as BoxDecoration).color, DeltaPalette.chestnutLight.mainButton);

      outerSetState(() => activePalette = DeltaPalette.shanlanDark);
      await tester.pumpAndSettle();
      final darkPill = tester.widget<Container>(
        find.ancestor(
          of: find.text('全部').first,
          matching: find.byType(Container),
        ).first,
      );
      expect((darkPill.decoration as BoxDecoration).color, DeltaPalette.shanlanDark.mainButton);
      expect(tester.state<ScrollableState>(outerScroll).position.pixels, closeTo(posBefore, 1.0));
    });
  });
}
