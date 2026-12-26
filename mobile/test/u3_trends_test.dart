import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
// ignore: depend_on_referenced_packages
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/main.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/models/voice_persona.dart';
import 'package:delta_mobile/ui/lite/lite_trends_page.dart';
import 'package:delta_mobile/ui/trends_page.dart';
import 'package:delta_mobile/ui/widgets/delta_nav_bar.dart';
import 'package:delta_mobile/ui/widgets/delta_trends_widgets.dart';
import 'package:delta_mobile/ui/widgets/shared_widgets.dart';

class _FakePathProvider extends Fake
    with MockPlatformInterfaceMixin
    implements PathProviderPlatform {
  final String docPath;
  _FakePathProvider(this.docPath);

  @override
  Future<String?> getApplicationDocumentsPath() async => docPath;
}

Future<AppDb> _openMemoryDb() =>
    AppDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);

Future<void> _loadFonts() async {
  for (final family in ['MiSans', 'Inter', 'JetBrainsMonoDigits']) {
    final loader = FontLoader(family);
    for (final weight in family == 'MiSans'
        ? ['Regular', 'Semibold']
        : ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      loader.addFont(rootBundle.load('assets/fonts/$family-$weight.ttf'));
    }
    await loader.load();
  }
}

Future<void> _waitUntil(
  WidgetTester tester,
  bool Function() predicate, {
  Duration timeout = const Duration(seconds: 5),
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pump(const Duration(milliseconds: 40));
    if (predicate()) return;
  }
  fail('Timed out waiting for condition after $timeout');
}

Widget _wrap({
  required DeltaPalette palette,
  required Widget child,
  required Size size,
  double textScale = 1.0,
  double bottomInset = 0,
  String weightUnit = 'jin',
  bool withBottomNav = true,
}) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      fontFamily: kAppFontFamily,
      fontFamilyFallback: kAppFontFallback,
      useMaterial3: true,
      extensions: [palette],
    ),
    builder: (context, nav) => DeltaPrefsScope(
      themeStyle: palette.style,
      isDark: palette.isDark,
      weightUnit: weightUnit,
      fontScale: textScale,
      child: MediaQuery(
        data: MediaQuery.of(context).copyWith(
          size: size,
          padding: EdgeInsets.only(bottom: bottomInset),
          textScaler: TextScaler.linear(textScale),
        ),
        child: nav!,
      ),
    ),
    home: Scaffold(
      backgroundColor: palette.canvas,
      body: child,
      bottomNavigationBar: withBottomNav && size.width < 820
          ? DeltaBottomNavBar(
              activeTab: DeltaNavTab.trends,
              onSelectTab: (_) {},
              onTapRecord: () {},
            )
          : null,
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  setUpAll(_loadFonts);

  tearDown(() {
    setDeltaWeightUnit('jin');
  });

  group('U3-A Geometry & Date-Key Selection', () {
    test('calendar-day X spacing has exact 1:8 ratio for days 1, 2, and 10', () {
      const pts = [
        WeightPoint(date: '2026-12-01', weightJin: 140.0, movingAvg7Jin: null),
        WeightPoint(date: '2026-12-02', weightJin: 139.5, movingAvg7Jin: null),
        WeightPoint(date: '2026-12-10', weightJin: 138.0, movingAvg7Jin: null),
      ];
      final geom = DeltaWeightChartGeometry(
        points: pts,
        confirmedTargetJin: null,
        size: const Size(360, 166),
        useKg: false,
      );
      final x0 = geom.xOfIndex(0);
      final x1 = geom.xOfIndex(1);
      final x2 = geom.xOfIndex(2);
      expect((x2 - x1) / (x1 - x0), closeTo(8.0, 1e-6));
      expect(geom.hitTestIndex(x0 - 20), 0);
      expect(geom.hitTestIndex(x1), 1);
      expect(geom.hitTestIndex(x2 + 20), 2);
      // Midpoint between day 2 and day 10 is day 6, closer to day 2 at x1 + 3/9 span
      expect(geom.hitTestIndex(x1 + (x2 - x1) * 0.4), 1);
      expect(geom.hitTestIndex(x1 + (x2 - x1) * 0.6), 2);
    });

    test('constant weight values guard against divide-by-zero and unconfirmed target does not stretch Y axis', () {
      const pts = [
        WeightPoint(date: '2026-12-01', weightJin: 140.0, movingAvg7Jin: 140.0),
        WeightPoint(date: '2026-12-05', weightJin: 140.0, movingAvg7Jin: 140.0),
      ];
      final withoutTarget = DeltaWeightChartGeometry(
        points: pts,
        confirmedTargetJin: null,
        size: const Size(360, 166),
        useKg: false,
      );
      expect(withoutTarget.yOfJin(140.0).isFinite, isTrue);
      expect(withoutTarget.maxVal - withoutTarget.minVal, greaterThan(0));
      expect(withoutTarget.minVal, greaterThan(130.0));

      final withTarget = DeltaWeightChartGeometry(
        points: pts,
        confirmedTargetJin: 120.0,
        size: const Size(360, 166),
        useKg: false,
      );
      expect(withTarget.minVal, lessThanOrEqualTo(120.0));
    });

    test('resolveSelectedWeightDate keeps pinned date, falls back to nearest on delete, and clears on empty', () {
      const base = [
        WeightPoint(date: '2026-12-01', weightJin: 140.0, movingAvg7Jin: null),
        WeightPoint(date: '2026-12-05', weightJin: 139.0, movingAvg7Jin: null),
        WeightPoint(date: '2026-12-10', weightJin: 138.0, movingAvg7Jin: null),
      ];
      expect(
        resolveSelectedWeightDate(points: const [], selectedDate: '2026-12-05', userPinned: true),
        isNull,
      );
      expect(
        resolveSelectedWeightDate(points: base, selectedDate: null, userPinned: false),
        '2026-12-10',
      );
      // Inserting an earlier day does NOT drift pinned middle date
      const withInsertedBefore = [
        WeightPoint(date: '2026-11-28', weightJin: 141.0, movingAvg7Jin: null),
        ...base,
      ];
      expect(
        resolveSelectedWeightDate(
          points: withInsertedBefore,
          selectedDate: '2026-12-05',
          userPinned: true,
        ),
        '2026-12-05',
      );
      // Deleting pinned date falls back to nearest calendar day (Dec 1 is 4d away, Dec 10 is 5d away)
      const deletedMiddle = [
        WeightPoint(date: '2026-12-01', weightJin: 140.0, movingAvg7Jin: null),
        WeightPoint(date: '2026-12-10', weightJin: 138.0, movingAvg7Jin: null),
      ];
      expect(
        resolveSelectedWeightDate(
          points: deletedMiddle,
          selectedDate: '2026-12-05',
          userPinned: true,
        ),
        '2026-12-01',
      );
    });
  });

  group('U3-C Data Integrity & Reconciliation', () {
    test('multi-same-day ignores drafts/deleted, two 7-day windows compute -2 jin (-1 kg), and window retains prior 6d MA context', () async {
      final db = await _openMemoryDb();
      addTearDown(db.db.close);
      await db.saveProfile(const UserProfile(
        dailyCalorieBudget: 1800,
        exerciseBonusRatio: 0.5,
        budgetConfirmed: true,
        targetWeightJin: 132,
        targetWeightConfirmed: true,
      ));

      // Prev 7 days (days 1..7): Dec 13, 16, 19 -> 140, 139, 138 (mean 139)
      // Curr 7 days (days 8..14): Dec 20, 23, 26 -> 138, 137, 136 (mean 137)
      final samples = [
        ('2026-12-13', 140.0),
        ('2026-12-16', 139.0),
        ('2026-12-19', 138.0),
        ('2026-12-20', 138.0),
        ('2026-12-23', 137.0),
      ];
      for (final s in samples) {
        await db.insertEntry(
          occurredDate: s.$1,
          occurredAt: '${s.$1}T07:30:00',
          kind: EntryKinds.weight,
          rawText: '${s.$2}',
          mediaUrls: const [],
          summary: '${s.$2} 斤',
          payload: {'jin': s.$2, 'kg': s.$2 * 0.5},
          aiComment: '',
          status: EntryStatuses.confirmed,
        );
      }
      // Same-day Dec 26: earlier 141, confirmed latest 136, plus a draft 130 and deleted 125
      await db.insertEntry(
        occurredDate: '2026-12-26',
        occurredAt: '2026-12-26T07:00:00',
        kind: EntryKinds.weight,
        rawText: '141',
        mediaUrls: const [],
        summary: '141 斤',
        payload: const {'jin': 141.0, 'kg': 70.5},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
      await db.insertEntry(
        occurredDate: '2026-12-26',
        occurredAt: '2026-12-26T08:00:00',
        kind: EntryKinds.weight,
        rawText: '136',
        mediaUrls: const [],
        summary: '136 斤',
        payload: const {'jin': 136.0, 'kg': 68.0},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
      await db.insertEntry(
        occurredDate: '2026-12-26',
        occurredAt: '2026-12-26T09:00:00',
        kind: EntryKinds.weight,
        rawText: '130',
        mediaUrls: const [],
        summary: '草稿',
        payload: const {'jin': 130.0, 'kg': 65.0},
        aiComment: '',
        status: EntryStatuses.draft,
      );
      final delId = await db.insertEntry(
        occurredDate: '2026-12-26',
        occurredAt: '2026-12-26T10:00:00',
        kind: EntryKinds.weight,
        rawText: '125',
        mediaUrls: const [],
        summary: '已删',
        payload: const {'jin': 125.0, 'kg': 62.5},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
      await db.deleteEntry(delId.id);

      // Add exact energy reconciliation day on 2026-12-26: 1800 base, 101+101 workout @ 50%, 2000 meal -> eff 1901, over 99
      await db.insertEntry(
        occurredDate: '2026-12-26',
        occurredAt: '2026-12-26T09:30:00',
        kind: EntryKinds.workout,
        rawText: 'run1',
        mediaUrls: const [],
        summary: '晨跑',
        payload: const {'active_kcal': 101},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
      await db.insertEntry(
        occurredDate: '2026-12-26',
        occurredAt: '2026-12-26T18:00:00',
        kind: EntryKinds.workout,
        rawText: 'run2',
        mediaUrls: const [],
        summary: '夜跑',
        payload: const {'active_kcal': 101},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
      await db.insertEntry(
        occurredDate: '2026-12-26',
        occurredAt: '2026-12-26T12:30:00',
        kind: EntryKinds.meal,
        rawText: 'lunch',
        mediaUrls: const [],
        summary: '午餐',
        payload: const {'kcal': 2000},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );

      final snap30 = await db.getTrends('2026-12-26', days: 30);
      final snap14 = await db.getTrends('2026-12-26', days: 14);
      // Same-day latest confirmed wins
      expect(snap30.weightPoints.last.weightJin, 136.0);
      // 139 -> 137 = -2 jin (-1 kg)
      expect(snap30.today.movingAvg7Jin, 137.0);
      expect(snap30.weeklySummary.currentWeightDays, 3);
      expect(snap30.weeklySummary.previousWeightDays, 3);
      expect(snap30.weeklySummary.weeklyRateJin, -2.0);
      // First point in 14d window (Dec 13) retains identical MA context to 30d window
      expect(
        snap14.weightPoints.first.movingAvg7Jin,
        snap30.weightPoints.first.movingAvg7Jin,
      );
      // Exact energy reconciliation
      final e = snap30.today.energy!;
      expect(e.workoutKcal, 202);
      expect(e.exerciseBonusKcal, 101);
      expect(e.effectiveBudgetKcal, 1901);
      expect(e.remainingKcal, -99);

      // Remove one entry in prev week -> only 2 days left -> delta becomes null
      final dec13 = (await db.getEntries(fromDate: '2026-12-13', toDate: '2026-12-13')).first;
      await db.deleteEntry(dec13.id);
      final snapAfter = await db.getTrends('2026-12-26', days: 30);
      expect(snapAfter.weeklySummary.previousWeightDays, 2);
      expect(snapAfter.weeklySummary.weeklyRateJin, isNull);
    });
  });

  group('U3-B Widget Behavior, Target Honesty & Viewport Matrix', () {
    testWidgets('unconfirmed target hides goal badges/line and predicted date is never displayed (Full & Lite)', (tester) async {
      const snap = TrendsSnapshot(
        today: DailySummary(
          date: '2026-12-26',
          intakeKcal: 2000,
          proteinG: 80,
          carbsG: 180,
          fatG: 50,
          workoutKcal: 202,
          budgetKcal: 1901,
          remainingKcal: -99,
          weightJin: 136,
          movingAvg7Jin: 137,
          hasHighSodium: false,
          draftCount: 0,
        ),
        weightPoints: [
          WeightPoint(date: '2026-12-13', weightJin: 140, movingAvg7Jin: null, sampleDays: 1),
          WeightPoint(date: '2026-12-26', weightJin: 136, movingAvg7Jin: 137, sampleDays: 3),
        ],
        calorieDays: [
          CalorieDay(date: '2026-12-26', intakeKcal: 2000, workoutKcal: 202, budgetKcal: 1901),
        ],
        weeklySummary: WeeklySummary(
          currentWeightDays: 3,
          previousWeightDays: 3,
          maDeltaJin: -2.0,
          weeklyRateJin: -2.0,
          estimatedGoalDate: '2027-02-01',
        ),
      );
      const unconfirmedProfile = UserProfile.unconfigured();

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      for (final isLite in [false, true]) {
        await tester.pumpWidget(
          _wrap(
            palette: DeltaPalette.chestnutLight,
            size: const Size(390, 844),
            child: isLite
                ? LiteTrendsPage(
                    trends: snap,
                    entries: const [],
                    profile: unconfirmedProfile,
                    voiceStyle: VoiceStyle.buddy,
                    onVoiceStyleChanged: (_) {},
                    onOpenAsk: () {},
                    windowDays: 3650,
                    onWindowDaysChanged: (_) {},
                  )
                : TrendsPage(
                    trends: snap,
                    targetWeightJin: 120,
                    profile: unconfirmedProfile,
                    windowDays: 3650,
                    onWindowDaysChanged: (_) {},
                  ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('目标待确认'), findsOneWidget);
        expect(find.text('已达标'), findsNothing);
        expect(find.textContaining('距目标'), findsNothing);
        expect(find.textContaining('2027'), findsNothing);
        expect(find.textContaining('预计'), findsNothing);
        expect(find.text('最多显示近 3650 天内的记录'), findsOneWidget);
        // Window selector buttons >= 44 tall
        for (final w in [14, 30, 90, 3650]) {
          expect(tester.getSize(find.byKey(ValueKey('trend-window-$w'))).height, greaterThanOrEqualTo(44));
        }
      }
    });

    testWidgets('kg unit display, tap/drag/stepper selection, and cross-day non-mutation', (tester) async {
      setDeltaWeightUnit('kg');
      const snap = TrendsSnapshot(
        today: DailySummary(
          date: '2026-12-26',
          intakeKcal: 1500,
          proteinG: 70,
          carbsG: 150,
          fatG: 40,
          workoutKcal: 0,
          budgetKcal: 1800,
          remainingKcal: 300,
          weightJin: 136,
          movingAvg7Jin: 137,
          hasHighSodium: false,
          draftCount: 0,
        ),
        weightPoints: [
          WeightPoint(date: '2026-11-28', weightJin: 140, movingAvg7Jin: null, sampleDays: 1),
          WeightPoint(date: '2026-12-05', weightJin: 138, movingAvg7Jin: null, sampleDays: 2),
          WeightPoint(date: '2026-12-26', weightJin: 136, movingAvg7Jin: 137, sampleDays: 3),
        ],
        calorieDays: [
          CalorieDay(date: '2026-12-26', intakeKcal: 1500, workoutKcal: 0, budgetKcal: 1800),
        ],
        weeklySummary: WeeklySummary(
          currentWeightDays: 3,
          previousWeightDays: 0,
        ),
      );
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        _wrap(
          palette: DeltaPalette.shanlanLight,
          size: const Size(390, 844),
          weightUnit: 'kg',
          child: const TrendsPage(
            trends: snap,
            targetWeightJin: 130,
            profile: UserProfile(targetWeightJin: 130, targetWeightConfirmed: true, budgetConfirmed: true),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // 136 jin = 68.0 kg
      expect(find.textContaining('68.0 kg'), findsOneWidget);

      // Step backward to 12/05 (69.0 kg)
      final prevBtn = find.byKey(const ValueKey('trend-weight-prev'));
      expect(tester.getSize(prevBtn).shortestSide, greaterThanOrEqualTo(44));
      await tester.ensureVisible(prevBtn);
      await tester.tap(prevBtn);
      await tester.pumpAndSettle();
      expect(find.textContaining('69.0 kg'), findsOneWidget);
      expect(find.text('12月5日'), findsOneWidget);
      // Today nutrition card STILL stays labeled 今日 · 2026-12-26
      expect(find.text('今日 · 2026-12-26'), findsOneWidget);

      // Ensure chart is on screen and tap left edge to hit 11/28 (70.0 kg)
      final chartFinder = find.byKey(const ValueKey('delta-weight-chart-gesture'));
      await tester.ensureVisible(chartFinder);
      await tester.pumpAndSettle();
      final chartRect = tester.getRect(chartFinder);
      await tester.tapAt(Offset(chartRect.left + 40, chartRect.center.dy));
      await tester.pumpAndSettle();
      expect(find.textContaining('70.0 kg'), findsOneWidget);
      expect(find.text('11月28日'), findsOneWidget);
    });

    testWidgets('real viewport matrix 320x568 / 390x844 / 820x660 with 1.0x/1.4x/1.5x & inset 0/34 has zero overflow', (tester) async {
      const snap = TrendsSnapshot(
        today: DailySummary(
          date: '2026-12-26',
          intakeKcal: 2000,
          proteinG: 80,
          carbsG: 180,
          fatG: 50,
          workoutKcal: 202,
          budgetKcal: 1901,
          remainingKcal: -99,
          weightJin: 136,
          movingAvg7Jin: 137,
          hasHighSodium: true,
          draftCount: 0,
        ),
        weightPoints: [
          WeightPoint(date: '2026-12-13', weightJin: 140, movingAvg7Jin: null, sampleDays: 1),
          WeightPoint(date: '2026-12-16', weightJin: 139, movingAvg7Jin: null, sampleDays: 2),
          WeightPoint(date: '2026-12-19', weightJin: 138, movingAvg7Jin: 139, sampleDays: 3),
          WeightPoint(date: '2026-12-26', weightJin: 136, movingAvg7Jin: 137, sampleDays: 3),
        ],
        calorieDays: [
          CalorieDay(date: '2026-12-25', intakeKcal: 1600, workoutKcal: 120, budgetKcal: 1860),
          CalorieDay(date: '2026-12-26', intakeKcal: 2000, workoutKcal: 202, budgetKcal: 1901),
        ],
        weeklySummary: WeeklySummary(
          distanceKm: 18.4,
          avgHr: 146,
          currentWeightDays: 3,
          previousWeightDays: 3,
          maDeltaJin: -2.0,
          weeklyRateJin: -2.0,
        ),
      );
      const profile = UserProfile(
        dailyCalorieBudget: 1800,
        exerciseBonusRatio: 0.5,
        budgetConfirmed: true,
        targetWeightJin: 132,
        targetWeightConfirmed: true,
      );

      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final configs = <(Size, double, double)>[
        (const Size(320, 568), 1.4, 0),
        (const Size(320, 568), 1.4, 34),
        (const Size(320, 568), 1.5, 34),
        (const Size(390, 844), 1.0, 0),
        (const Size(390, 844), 1.4, 34),
        (const Size(820, 660), 1.4, 0),
      ];

      for (final cfg in configs) {
        tester.view.physicalSize = cfg.$1;
        tester.view.devicePixelRatio = 1.0;
        for (final isLite in [false, true]) {
          for (final palette in [DeltaPalette.chestnutLight, DeltaPalette.shanlanDark]) {
            await tester.pumpWidget(
              _wrap(
                palette: palette,
                size: cfg.$1,
                textScale: cfg.$2,
                bottomInset: cfg.$3,
                child: isLite
                    ? LiteTrendsPage(
                        trends: snap,
                        entries: const [],
                        profile: profile,
                        voiceStyle: VoiceStyle.buddy,
                        onVoiceStyleChanged: (_) {},
                        onOpenAsk: () {},
                        windowDays: 30,
                        onWindowDaysChanged: (_) {},
                      )
                    : TrendsPage(
                        trends: snap,
                        targetWeightJin: 132,
                        profile: profile,
                        windowDays: 30,
                        onWindowDaysChanged: (_) {},
                      ),
              ),
            );
            await tester.pumpAndSettle();
            expect(
              tester.takeException(),
              isNull,
              reason: 'overflow size=${cfg.$1} scale=${cfg.$2} inset=${cfg.$3} lite=$isLite style=${palette.style.code}',
            );
          }
        }
      }
    });

    testWidgets('DeltaApp stays on Trends tab after cancel (+0 DB) and real save (+1 DB, refreshed)', (tester) async {
      final tmpDir = Directory.systemTemp.createTempSync('delta_u3_shell_');
      final dbPath = p.join(tmpDir.path, 'delta.db');
      final origProvider = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _FakePathProvider(tmpDir.path);
      addTearDown(() {
        PathProviderPlatform.instance = origProvider;
        try {
          tmpDir.deleteSync(recursive: true);
        } catch (_) {}
      });

      await tester.runAsync(() async {
        final db = await AppDb.openAt(dbPath, factory: databaseFactoryFfi);
        await db.saveOnboardingCompleted(true);
        await db.saveProfile(const UserProfile(dailyCalorieBudget: 1800, budgetConfirmed: true));
        await db.db.close();
      });

      Future<int> countEntries() async {
        return (await tester.runAsync(() async {
          final roDb = await databaseFactoryFfi.openDatabase(
            dbPath,
            options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
          );
          try {
            final rows = await roDb.rawQuery('SELECT COUNT(*) AS cnt FROM entries WHERE deleted_at IS NULL');
            return (rows.first['cnt'] as num?)?.toInt() ?? 0;
          } finally {
            await roDb.close();
          }
        }))!;
      }

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(const DeltaApp());
      await _waitUntil(
        tester,
        () =>
            find.byKey(const ValueKey('delta-nav-tab-trends')).evaluate().isNotEmpty &&
            find.byType(CircularProgressIndicator, skipOffstage: false).evaluate().isEmpty,
      );
      await tester.tap(find.byKey(const ValueKey('delta-nav-tab-trends')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('delta-trends-banner')), findsOneWidget);
      expect(await countEntries(), 0);

      // 1. Open composer (+) and cancel -> stays on Trends, +0 DB entries
      await tester.tap(find.byKey(const ValueKey('delta-nav-record-btn')));
      await tester.pumpAndSettle();
      await tester.tapAt(const Offset(20, 40));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('delta-trends-banner')), findsOneWidget);
      expect(await countEntries(), 0);

      // 2. Open composer (+), enter a real meal via manual mode, save -> +1 DB entry, stays on Trends!
      await tester.tap(find.byKey(const ValueKey('delta-nav-record-btn')));
      await _waitUntil(tester, () => find.text('手动填写 / 详细').evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('手动填写 / 详细').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('手动填写 / 详细').first);
      await _waitUntil(tester, () => find.text('保存记录').evaluate().isNotEmpty);
      final titleField = find.byType(TextField).at(1);
      await tester.ensureVisible(titleField);
      await tester.pumpAndSettle();
      await tester.enterText(titleField, '趋势页实测牛奶');
      await tester.pump();
      await tester.tap(find.text('保存记录'));
      await _waitUntil(tester, () => find.byKey(const ValueKey('composer-entry-text')).evaluate().isEmpty);
      await _waitUntil(tester, () => find.textContaining('趋势页实测牛奶').evaluate().isEmpty);
      expect(find.byKey(const ValueKey('delta-trends-banner')), findsOneWidget);
      expect(await countEntries(), 1);

      // Clean drain of sqflite timers
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pump(const Duration(seconds: 11));
    });
  });

  group('U3-R2 Hardening (coordinator races, reverse target, partial vs completed, cross-year)', () {
    TrendsSnapshot snapFor(int marker) => TrendsSnapshot(
          today: DailySummary(
            date: '2026-12-26',
            intakeKcal: marker,
            proteinG: 0,
            carbsG: 0,
            fatG: 0,
            workoutKcal: 0,
            budgetKcal: 1800,
            remainingKcal: 1800 - marker,
            weightJin: 136,
            movingAvg7Jin: null,
            hasHighSodium: false,
            draftCount: 0,
          ),
          weightPoints: const [],
          calorieDays: const [],
        );

    test('TrendWindowCoordinator handles 90->14->30 out-of-order, refresh interleave, and failure rollback', () {
      final coord = TrendWindowCoordinator(initialWindowDays: 30);
      final init = coord.beginRefresh();
      expect(coord.completeSuccess(reqId: init.reqId, days: init.days, fresh: snapFor(300)), isTrue);
      expect(coord.displayedWindowDays, 30);

      // User taps 90 -> 14 -> 30 while initial 30 is still displayed: last 30 MUST NOT be swallowed!
      final r90 = coord.beginWindowChange(90)!;
      final r14 = coord.beginWindowChange(14)!;
      final r30 = coord.beginWindowChange(30)!;
      expect(coord.requestedWindowDays, 30);
      expect(coord.isLoading, isTrue);

      // Stale 90 and 14 resolve out of order -> ignored!
      expect(coord.completeSuccess(reqId: r90.reqId, days: r90.days, fresh: snapFor(900)), isFalse);
      expect(coord.completeSuccess(reqId: r14.reqId, days: r14.days, fresh: snapFor(140)), isFalse);
      expect(coord.displayedWindowDays, 30);
      expect(coord.snapshot!.today.intakeKcal, 300);

      // Latest 30 resolves -> committed!
      expect(coord.completeSuccess(reqId: r30.reqId, days: r30.days, fresh: snapFor(301)), isTrue);
      expect(coord.displayedWindowDays, 30);
      expect(coord.snapshot!.today.intakeKcal, 301);
      expect(coord.isLoading, isFalse);

      // Refresh triggered during in-flight 90 switch preserves 90 intent!
      final req90 = coord.beginWindowChange(90)!;
      final midRefresh = coord.beginRefresh();
      expect(midRefresh.days, 90);
      expect(coord.completeSuccess(reqId: req90.reqId, days: req90.days, fresh: snapFor(901)), isFalse);
      expect(coord.completeSuccess(reqId: midRefresh.reqId, days: midRefresh.days, fresh: snapFor(902)), isTrue);
      expect(coord.displayedWindowDays, 90);
      expect(coord.snapshot!.today.intakeKcal, 902);

      // Failure on 14 keeps consistent (90, 902) pair!
      final fail14 = coord.beginWindowChange(14)!;
      expect(coord.completeFailure(reqId: fail14.reqId), isTrue);
      expect(coord.displayedWindowDays, 90);
      expect(coord.snapshot!.today.intakeKcal, 902);
      expect(coord.isLoading, isFalse);
    });

    testWidgets('reverse R1.2: historical point below target shows 已达标 only when selected; latest above target shows 还差', (tester) async {
      const snap = TrendsSnapshot(
        today: DailySummary(
          date: '2026-12-26',
          intakeKcal: 1600,
          proteinG: 80,
          carbsG: 150,
          fatG: 45,
          workoutKcal: 0,
          budgetKcal: 1800,
          remainingKcal: 200,
          weightJin: 136,
          movingAvg7Jin: null,
          hasHighSodium: false,
          draftCount: 0,
        ),
        weightPoints: [
          WeightPoint(date: '2026-12-17', weightJin: 130, movingAvg7Jin: null),
          WeightPoint(date: '2026-12-26', weightJin: 136, movingAvg7Jin: null),
        ],
        calorieDays: [],
      );
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        _wrap(
          palette: DeltaPalette.shanlanLight,
          size: const Size(390, 844),
          child: const TrendsPage(
            trends: snap,
            targetWeightJin: 132,
            profile: UserProfile(targetWeightJin: 132, targetWeightConfirmed: true, budgetConfirmed: true),
          ),
        ),
      );
      await tester.pumpAndSettle();
      // Latest (136 vs 132) -> 还差 4.0 斤, NOT 已达标
      expect(find.text('还差 4.0 斤'), findsOneWidget);
      expect(find.text('已达标'), findsNothing);

      // Select historical Dec 17 (130 vs 132) -> 已达标!
      await tester.tap(find.byKey(const ValueKey('trend-weight-prev')));
      await tester.pumpAndSettle();
      expect(find.text('已达标'), findsOneWidget);
      expect(find.textContaining('还差'), findsNothing);
    });

    testWidgets('R1.8 completed day does not show estimate label, partial day does, and weekly summary specifies 近 7 日', (tester) async {
      final completedEnergy = DailyEnergySummary.fromTotals(
        date: '2026-12-25',
        baseBudgetKcal: 1800,
        exerciseBonusRatio: 0.5,
        workoutKcal: 202,
        knownIntakeKcal: 2000,
        confirmedMealCount: 3,
        hasConfirmedMeal: true,
        isClosedByUser: true,
      );
      final partialEnergy = DailyEnergySummary.fromTotals(
        date: '2026-12-26',
        baseBudgetKcal: 1800,
        exerciseBonusRatio: 0.5,
        workoutKcal: 202,
        knownIntakeKcal: 2000,
        confirmedMealCount: 2,
        hasConfirmedMeal: true,
        isClosedByUser: false,
      );
      final snap = TrendsSnapshot(
        today: DailySummary(
          date: '2026-12-26',
          intakeKcal: 2000,
          proteinG: 80,
          carbsG: 160,
          fatG: 50,
          workoutKcal: 202,
          budgetKcal: 1901,
          remainingKcal: -99,
          weightJin: 136,
          movingAvg7Jin: null,
          hasHighSodium: false,
          draftCount: 0,
          energy: partialEnergy,
        ),
        weightPoints: const [],
        calorieDays: [
          CalorieDay(date: '2026-12-25', intakeKcal: 2000, workoutKcal: 202, budgetKcal: 1901, energy: completedEnergy),
          CalorieDay(date: '2026-12-26', intakeKcal: 2000, workoutKcal: 202, budgetKcal: 1901, energy: partialEnergy),
        ],
        weeklySummary: const WeeklySummary(
          dietSummary: WeeklyDietSummary(totalDays: 7, completedDays: 1, partialDays: 1, emptyDays: 5),
        ),
      );
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        _wrap(
          palette: DeltaPalette.chestnutLight,
          size: const Size(390, 844),
          child: TrendsPage(
            trends: snap,
            targetWeightJin: 132,
            profile: const UserProfile(
              dailyCalorieBudget: 1800,
              exerciseBonusRatio: 0.5,
              budgetConfirmed: true,
              targetWeightJin: 132,
              targetWeightConfirmed: true,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('full-weekly-diet-summary')),
        240,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      final weeklyText = tester.widget<Text>(find.byKey(const ValueKey('full-weekly-diet-summary'))).data!;
      expect(weeklyText, startsWith('近 7 日：'));

      // Default selected is 2026-12-26 (partial) -> discloses estimate
      final partialText = tester.widget<Text>(find.byKey(const ValueKey('full-calorie-selected-summary'))).data!;
      expect(partialText, contains('按已记内容估算'));

      // Tap 2026-12-25 (completed) -> does NOT mislabel as estimate/partial
      final completedBar = find.byKey(const ValueKey('full-calorie-bar-2026-12-25'));
      await tester.ensureVisible(completedBar);
      await tester.tap(completedBar);
      await tester.pumpAndSettle();
      final completedText = tester.widget<Text>(find.byKey(const ValueKey('full-calorie-selected-summary'))).data!;
      expect(completedText, contains('12-25'));
      expect(completedText, isNot(contains('估算')));
    });

    testWidgets('cross-year date axis labels include years to distinguish 2025 vs 2026', (tester) async {
      const snap = TrendsSnapshot(
        today: DailySummary(
          date: '2026-01-05',
          intakeKcal: 0,
          proteinG: 0,
          carbsG: 0,
          fatG: 0,
          workoutKcal: 0,
          budgetKcal: 1800,
          remainingKcal: 0,
          weightJin: 138,
          movingAvg7Jin: null,
          hasHighSodium: false,
          draftCount: 0,
        ),
        weightPoints: [
          WeightPoint(date: '2025-12-28', weightJin: 140, movingAvg7Jin: null),
          WeightPoint(date: '2026-01-05', weightJin: 138, movingAvg7Jin: null),
        ],
        calorieDays: [],
      );
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      await tester.pumpWidget(
        _wrap(
          palette: DeltaPalette.shanlanLight,
          size: const Size(390, 844),
          child: const TrendsPage(
            trends: snap,
            targetWeightJin: 132,
            profile: UserProfile(targetWeightJin: 132, targetWeightConfirmed: true, budgetConfirmed: true),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('25/12/28'), findsWidgets);
      expect(find.text('26/1/5'), findsWidgets);
      expect(find.text('1月5日 · 今天'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('trend-weight-prev')));
      await tester.pumpAndSettle();
      expect(find.text('2025年12月28日'), findsOneWidget);
    });

    testWidgets('R2.A blank tail auto-scrolls to middle active bar and R2.C fits 320px at 1.5x (Full & Lite)', (tester) async {
      // Trailing 5 days blank -> default selected is 2026-12-21, must be visible on initial entry
      final snap = TrendsSnapshot(
        today: const DailySummary(
          date: '2026-12-26',
          intakeKcal: 0,
          proteinG: 0,
          carbsG: 0,
          fatG: 0,
          workoutKcal: 0,
          budgetKcal: 1800,
          remainingKcal: 0,
          weightJin: 130,
          movingAvg7Jin: null,
          hasHighSodium: false,
          draftCount: 0,
        ),
        weightPoints: const [
          WeightPoint(date: '2025-12-28', weightJin: 140, movingAvg7Jin: null),
          WeightPoint(date: '2026-12-26', weightJin: 130, movingAvg7Jin: null),
        ],
        calorieDays: [
          for (var d = 13; d <= 26; d++)
            CalorieDay(
              date: '2026-12-${d.toString().padLeft(2, '0')}',
              intakeKcal: d <= 21 ? 1600 : 0,
              workoutKcal: 0,
              budgetKcal: 1800,
            ),
        ],
      );
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      for (final isLite in [false, true]) {
        await tester.pumpWidget(
          _wrap(
            palette: DeltaPalette.chestnutLight,
            size: const Size(320, 568),
            textScale: 1.5,
            bottomInset: 34,
            child: isLite
                ? LiteTrendsPage(
                    trends: snap,
                    entries: const [],
                    profile: const UserProfile(targetWeightJin: 132, targetWeightConfirmed: true, budgetConfirmed: true),
                    voiceStyle: VoiceStyle.buddy,
                    onVoiceStyleChanged: (_) {},
                    onOpenAsk: () {},
                    windowDays: 3650,
                    onWindowDaysChanged: (_) {},
                  )
                : TrendsPage(
                    trends: snap,
                    targetWeightJin: 132,
                    profile: const UserProfile(targetWeightJin: 132, targetWeightConfirmed: true, budgetConfirmed: true),
                    windowDays: 3650,
                    onWindowDaysChanged: (_) {},
                  ),
          ),
        );
        await tester.pumpAndSettle();
        final tick = find.descendant(
          of: find.byType(DeltaWeightTrendCard),
          matching: find.text('26/12/26'),
        ).first;
        final axis = find.ancestor(of: tick, matching: find.byType(Stack)).first;
        expect(tester.getRect(tick).right, lessThanOrEqualTo(tester.getRect(axis).right + 0.01));
        expect(tester.getRect(tick).bottom, lessThanOrEqualTo(tester.getRect(axis).bottom + 0.01));

        if (!isLite) {
          final midBar = find.byKey(const ValueKey('full-calorie-bar-2026-12-21'));
          final summary = find.byKey(const ValueKey('full-calorie-selected-summary'));
          await tester.scrollUntilVisible(summary, 200, scrollable: find.byType(Scrollable).first);
          await tester.ensureVisible(summary);
          await tester.pumpAndSettle();
          final hView = find.ancestor(of: midBar, matching: find.byType(SingleChildScrollView)).first;
          expect(tester.widget<Text>(summary).data, contains('12-21'));
          expect(tester.getRect(midBar).left, greaterThanOrEqualTo(tester.getRect(hView).left - 0.01));
          expect(tester.getRect(midBar).right, lessThanOrEqualTo(tester.getRect(hView).right + 0.01));
        }
      }
    });
  });
}
