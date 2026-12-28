import 'dart:io';
import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/data/media_store.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/models/voice_persona.dart';
import 'package:delta_mobile/ui/chat_page.dart';
import 'package:delta_mobile/ui/entry_detail_page.dart';
import 'package:delta_mobile/ui/lite/lite_me_page.dart';
import 'package:delta_mobile/ui/lite/lite_today_page.dart';
import 'package:delta_mobile/ui/saved_meals_page.dart';
import 'package:delta_mobile/ui/settings/settings_shared.dart';
import 'package:delta_mobile/ui/settings_page.dart';
import 'package:delta_mobile/ui/timeline/hero_band.dart';
import 'package:delta_mobile/ui/timeline/record_composer_sheet.dart';
import 'package:delta_mobile/ui/timeline/timeline_models.dart';
import 'package:delta_mobile/ui/trends_page.dart';
import 'package:delta_mobile/ui/widgets/delta_nav_bar.dart';
import 'package:delta_mobile/ui/widgets/delta_scene_backdrop.dart';
import 'package:delta_mobile/ui/widgets/shared_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const UserProfile _u7Profile = UserProfile(
  targetWeightJin: 136,
  dailyCalorieBudget: 1900,
  exerciseBonusRatio: 0.5,
  proteinGoalG: 110,
  carbsGoalG: 180,
  fatGoalG: 55,
  budgetConfirmed: true,
  targetWeightConfirmed: true,
);

Future<void> _loadProjectFonts() async {
  Future<void> load(String family, List<String> paths) async {
    final loader = FontLoader(family);
    var loaded = false;
    for (final p in paths) {
      final f = File(p);
      if (f.existsSync()) {
        loader.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
        loaded = true;
      }
    }
    if (loaded) await loader.load();
  }

  final root = Directory.current.path.endsWith('mobile')
      ? Directory.current.path
      : '${Directory.current.path}/mobile';
  await load('MiSans', [
    '$root/assets/fonts/MiSans-Regular.ttf',
    '$root/assets/fonts/MiSans-Semibold.ttf',
  ]);
  await load('Inter', [
    '$root/assets/fonts/Inter-Regular.ttf',
    '$root/assets/fonts/Inter-Medium.ttf',
    '$root/assets/fonts/Inter-SemiBold.ttf',
    '$root/assets/fonts/Inter-Bold.ttf',
  ]);
  await load('JetBrainsMonoDigits', [
    '$root/assets/fonts/JetBrainsMonoDigits-Regular.ttf',
    '$root/assets/fonts/JetBrainsMonoDigits-Medium.ttf',
    '$root/assets/fonts/JetBrainsMonoDigits-SemiBold.ttf',
    '$root/assets/fonts/JetBrainsMonoDigits-Bold.ttf',
  ]);
}

double _wcagContrast(Color fg, Color bg) {
  final l1 = fg.computeLuminance();
  final l2 = bg.computeLuminance();
  final hi = l1 > l2 ? l1 : l2;
  final lo = l1 > l2 ? l2 : l1;
  return (hi + 0.05) / (lo + 0.05);
}

Future<void> _seedFixture(AppDb db) async {
  await db.saveProfile(_u7Profile);
  await db.insertEntry(
    occurredDate: '2026-07-15',
    occurredAt: '2026-07-15T12:00:00',
    kind: EntryKinds.meal,
    rawText: '鸡胸肉饭',
    mediaUrls: const [],
    summary: '鸡胸肉饭',
    payload: const {'kcal': 1056, 'protein_g': 68.0, 'carbs_g': 110.0, 'fat_g': 24.0},
    aiComment: '',
    status: EntryStatuses.confirmed,
  );
  await db.insertEntry(
    occurredDate: '2026-07-15',
    occurredAt: '2026-07-15T13:30:00',
    kind: EntryKinds.workout,
    rawText: '骑行',
    mediaUrls: const [],
    summary: '午后骑行',
    payload: const {'active_kcal': 240, 'distance_km': 7.4},
    aiComment: '',
    status: EntryStatuses.confirmed,
  );
}

void _resetView(WidgetTester t) {
  t.view.resetPhysicalSize();
  t.view.resetDevicePixelRatio();
  t.view.resetPadding();
  t.view.resetViewPadding();
  t.view.resetViewInsets();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  setUpAll(_loadProjectFonts);

  group('U7-A Lite small-screen first-fold clearance', () {
    for (final cfg in const [
      (scale: 1.4, bottom: 0.0, minGap: 8.0),
      (scale: 1.4, bottom: 34.0, minGap: 8.0),
      (scale: 1.5, bottom: 34.0, minGap: -1.0), // scroll verified readable
    ]) {
      testWidgets(
        '320x568 scale=${cfg.scale} bottom=${cfg.bottom} with real DeltaBottomNavBar',
        (tester) async {
          tester.view.physicalSize = const Size(320, 568);
          tester.view.devicePixelRatio = 1.0;
          tester.view.padding = FakeViewPadding(bottom: cfg.bottom);
          tester.view.viewPadding = FakeViewPadding(bottom: cfg.bottom);
          tester.view.viewInsets = FakeViewPadding.zero;

          final tmp = Directory.systemTemp.createTempSync('u7_a_');
          final media = MediaStore(tmp);
          final db = (await tester.runAsync(
            () => AppDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi),
          ))!;
          addTearDown(() async {
            _resetView(tester);
            await tester.runAsync(() => db.db.close());
            tmp.deleteSync(recursive: true);
          });

          await tester.runAsync(() => _seedFixture(db));
          final entries = (await tester.runAsync(() => db.getEntries(limit: 20)))!;
          final palette = DeltaPalette.resolve(style: DeltaThemeStyle.chestnut, isDark: false);
          setDeltaPalette(style: DeltaThemeStyle.chestnut, isDark: false);

          await tester.pumpWidget(
            MaterialApp(
              theme: ThemeData(
                useMaterial3: true,
                fontFamily: kAppFontFamily,
                fontFamilyFallback: kAppFontFallback,
                extensions: [palette],
              ),
              builder: (ctx, w) => MediaQuery(
                data: MediaQuery.of(ctx).copyWith(
                  textScaler: TextScaler.linear(cfg.scale),
                ),
                child: w!,
              ),
              home: Scaffold(
                backgroundColor: palette.canvas,
                body: SafeArea(
                  bottom: false,
                  child: LiteTodayPage(
                    db: db,
                    media: media,
                    entries: entries,
                    profile: _u7Profile,
                    bodyTags: const {},
                    bodyTagOptions: kBodyStateTags,
                    dailyWeather: const {},
                    dailyPoemEnabled: false,
                    selectedDate: '2026-07-15',
                    onSelectDate: (_) {},
                    calendarMonth: DateTime(2026, 7),
                    onChangeCalendarMonth: (_) {},
                    voiceStyle: VoiceStyle.buddy,
                    onVoiceStyleChanged: (_) {},
                    onOpenAsk: () {},
                    onRefresh: () async {},
                    onToast: (_) {},
                    todayProvider: () => '2026-07-15',
                    nowProvider: () => DateTime(2026, 7, 15, 15, 0),
                  ),
                ),
                bottomNavigationBar: DeltaBottomNavBar(
                  activeTab: DeltaNavTab.today,
                  onSelectTab: (_) {},
                  onTapRecord: () {},
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull);

          final sublineRect = tester.getRect(find.textContaining('按已记内容估算').first);
          final dockOuter = tester.getRect(
            find.ancestor(
              of: find.textContaining('说一句话').first,
              matching: find.byType(Material),
            ).first,
          );
          final gap = dockOuter.top - sublineRect.bottom;
          debugPrint(
            'U7-A scale=${cfg.scale} bottom=${cfg.bottom}: sublineBottom=${sublineRect.bottom.toStringAsFixed(1)} dockTop=${dockOuter.top.toStringAsFixed(1)} gap=${gap.toStringAsFixed(1)}',
          );
          if (cfg.minGap > 0) {
            expect(gap, greaterThanOrEqualTo(cfg.minGap));
            // Confirm next budget detail line becomes fully visible above the dock after gentle scroll.
            await tester.drag(find.byType(ListView).first, const Offset(0, -140));
            await tester.pumpAndSettle();
            final budgetRow = tester.getRect(find.textContaining('有效预算 2,020').first);
            expect(budgetRow.bottom, lessThanOrEqualTo(dockOuter.top));
          } else {
            // Extreme 1.5x + bottom=34 must remain fully scrollable without exception.
            await tester.drag(find.byType(ListView).first, const Offset(0, -180));
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          }
        },
      );
    }
  });

  group('U7-B Global WCAG contrast & theme tokens', () {
    test('all 4 palettes satisfy >= 4.5:1 for primary/secondary/muted/button/positive/danger pairs', () {
      for (final p in const [
        DeltaPalette.shanlanLight,
        DeltaPalette.chestnutLight,
        DeltaPalette.shanlanDark,
        DeltaPalette.chestnutDark,
      ]) {
        final pairs = <(String, Color, Color)>[
          ('ink/card', p.ink, p.card),
          ('ink/canvas', p.ink, p.canvas),
          ('sub/card', p.sub, p.card),
          ('sub/canvas', p.sub, p.canvas),
          ('muted/card', p.muted, p.card),
          ('muted/canvas', p.muted, p.canvas),
          ('muted/surface', p.muted, p.surface),
          ('accent/card', p.accent, p.card),
          ('positive/card', p.positive, p.card),
          ('danger/card', p.danger, p.card),
          ('draftFg/draftBg', p.draftFg, p.draftBg),
        ];
        for (final (name, fg, bg) in pairs) {
          final r = _wcagContrast(fg, bg);
          expect(r, greaterThanOrEqualTo(4.5), reason: '${p.style.code} dark=${p.isDark} $name = $r');
        }
        // Verify text-labeled primary CTA token >= 4.5:1 while U1-locked mainButton stays >= 4.0:1.
        final ctaContrast = _wcagContrast(p.onMainButton, p.primaryCtaBg);
        expect(ctaContrast, greaterThanOrEqualTo(4.5), reason: '${p.style.code} dark=${p.isDark} onMain/primaryCtaBg = $ctaContrast');
        final btnContrast = _wcagContrast(p.onMainButton, p.mainButton);
        expect(btnContrast, greaterThanOrEqualTo(4.0), reason: '${p.style.code} dark=${p.isDark} onMain/mainBtn = $btnContrast');
        // Maintain visual hierarchy: sub is stronger contrast than muted on card.
        expect(
          _wcagContrast(p.sub, p.card),
          greaterThan(_wcagContrast(p.muted, p.card)),
          reason: '${p.style.code} dark=${p.isDark} sub should exceed muted',
        );
      }
      expect(DeltaPalette.shanlanLight.cardRadius, 24.0);
      expect(DeltaPalette.shanlanLight.controlRadius, 20.0);
      expect(DeltaPalette.chestnutLight.cardRadius, 28.0);
      expect(DeltaPalette.chestnutLight.controlRadius, 24.0);
      expect(DeltaPalette.shanlanLight.sectionGap, 15.0);
      expect(DeltaPalette.chestnutLight.sectionGap, 15.0);
    });
  });

  group('U7-C Navigation breakpoint, semantics, keyboard & save count', () {
    testWidgets('819->820 breakpoint switch swaps bottom/top nav exclusively and keeps state', (tester) async {
      addTearDown(() => _resetView(tester));
      var activeTab = DeltaNavTab.today;
      var recordOpens = 0;

      Widget buildApp() {
        final palette = DeltaPalette.shanlanLight;
        return MaterialApp(
          theme: ThemeData(extensions: [palette]),
          home: LayoutBuilder(
            builder: (ctx, c) {
              final wide = c.maxWidth >= kDeltaWideBreakpoint;
              return StatefulBuilder(
                builder: (sCtx, setState) => Scaffold(
                  body: Column(
                    children: [
                      if (wide)
                        DeltaTopNavBar(
                          activeTab: activeTab,
                          onSelectTab: (t) => setState(() => activeTab = t),
                          onTapRecord: () => recordOpens++,
                        ),
                      Expanded(child: Center(child: Text('tab=${activeTab.name}'))),
                    ],
                  ),
                  bottomNavigationBar: wide
                      ? null
                      : DeltaBottomNavBar(
                          activeTab: activeTab,
                          onSelectTab: (t) => setState(() => activeTab = t),
                          onTapRecord: () => recordOpens++,
                        ),
                ),
              );
            },
          ),
        );
      }

      tester.view.devicePixelRatio = 1.0;
      tester.view.physicalSize = const Size(819, 660);
      await tester.pumpWidget(buildApp());
      await tester.pumpAndSettle();
      expect(find.byType(DeltaBottomNavBar), findsOneWidget);
      expect(find.byType(DeltaTopNavBar), findsNothing);

      // Verify >= 44x44 hit targets and raised center button top tap.
      final centerBtn = find.byKey(const ValueKey('delta-nav-record-btn'));
      final centerRect = tester.getRect(centerBtn);
      expect(centerRect.width, greaterThanOrEqualTo(44));
      expect(centerRect.height, greaterThanOrEqualTo(44));
      await tester.tapAt(Offset(centerRect.center.dx, centerRect.top + 6));
      await tester.pump();
      expect(recordOpens, 1);

      // Perform actual SemanticsAction.tap on the view's active SemanticsOwner.
      final handle = tester.ensureSemantics();
      final trendsFinder = find.byKey(const ValueKey('delta-nav-tab-trends'));
      final trendsNode = tester.getSemantics(trendsFinder);
      expect(trendsNode.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      final semOwner = tester.renderObject(find.byType(DeltaBottomNavBar)).owner!.semanticsOwner!;
      semOwner.performAction(trendsNode.id, SemanticsAction.tap);
      await tester.pumpAndSettle();
      expect(activeTab, DeltaNavTab.trends);
      handle.dispose();

      // Switch across breakpoint 819 -> 820 on the SAME mounted tree!
      tester.view.physicalSize = const Size(820, 660);
      await tester.pumpAndSettle();
      expect(find.byType(DeltaTopNavBar), findsOneWidget);
      expect(find.byType(DeltaBottomNavBar), findsNothing);
      expect(find.text('tab=trends'), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Verify wide top-bar "记一笔" text button contrast >= 4.5:1 on both shanlan light & dark.
      for (final isDark in [false, true]) {
        final sp = DeltaPalette.resolve(style: DeltaThemeStyle.shanlan, isDark: isDark);
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: isDark ? Brightness.dark : Brightness.light, extensions: [sp]),
            home: Scaffold(
              body: DeltaTopNavBar(
                activeTab: DeltaNavTab.today,
                onSelectTab: (_) {},
                onTapRecord: () {},
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final topBtn = find.byKey(const ValueKey('delta-top-record-btn'));
        final mat = tester.widget<Material>(
          find.descendant(of: topBtn, matching: find.byType(Material)).first,
        );
        final rt = tester.widget<RichText>(
          find.descendant(of: topBtn, matching: find.byType(RichText)).first,
        );
        final ratio = _wcagContrast(Color.alphaBlend(rt.text.style!.color!, mat.color!), mat.color!);
        expect(ratio, greaterThanOrEqualTo(4.5), reason: 'top record btn dark=$isDark ratio=$ratio');
      }
    });

    testWidgets('composer & review handle 260px simulated keyboard with 3-line draft without overflow', (tester) async {
      final tmp = Directory.systemTemp.createTempSync('u7_kb_');
      final media = MediaStore(tmp);
      final db = (await tester.runAsync(
        () => AppDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi),
      ))!;
      addTearDown(() async {
        _resetView(tester);
        await tester.runAsync(() => db.db.close());
        tmp.deleteSync(recursive: true);
      });

      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      tester.view.padding = FakeViewPadding.zero;
      tester.view.viewPadding = FakeViewPadding.zero;
      tester.view.viewInsets = const FakeViewPadding(bottom: 260);

      final palette = DeltaPalette.chestnutLight;
      setDeltaPalette(style: DeltaThemeStyle.chestnut, isDark: false);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            useMaterial3: true,
            fontFamily: kAppFontFamily,
            fontFamilyFallback: kAppFontFallback,
            extensions: [palette],
          ),
          builder: (ctx, w) => MediaQuery(
            data: MediaQuery.of(ctx).copyWith(
              textScaler: const TextScaler.linear(1.4),
              disableAnimations: true,
            ),
            child: w!,
          ),
          home: Scaffold(
            resizeToAvoidBottomInset: true,
            body: ChatPage(
              db: db,
              media: media,
              entries: const [],
              messages: const [],
              profile: _u7Profile,
              todayDateOverride: '2026-07-15',
              onRefresh: () async {},
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '第一行复盘\n第二行记录\n第三行感想');
      await tester.pumpAndSettle();
      final fieldBottom = tester.getRect(find.byType(TextField).last).bottom;
      expect(fieldBottom, lessThanOrEqualTo(568 - 260 + 1));
      expect(tester.takeException(), isNull);

      // Verify composer opens, cancels cleanly, and writes zero DB rows.
      final beforeCount = (await tester.runAsync(() => db.getEntries(limit: 50)))!.length;
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: [palette]),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showRecordComposerSheet(
                    context: ctx,
                    db: db,
                    media: media,
                    initialDate: '2026-07-15',
                    initialWeightJin: 136,
                    onRefresh: () async {},
                    onToast: (_) {},
                  ),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      final afterCount = (await tester.runAsync(() => db.getEntries(limit: 50)))!.length;
      expect(afterCount, equals(beforeCount));
      expect(tester.takeException(), isNull);
    });

    testWidgets('TrendsPage and SettingsPage render cleanly at 390x844 and reach last row', (tester) async {
      final tmp = Directory.systemTemp.createTempSync('u7_settings_');
      final media = MediaStore(tmp);
      final db = (await tester.runAsync(
        () => AppDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi),
      ))!;
      addTearDown(() async {
        _resetView(tester);
        await tester.runAsync(() => db.db.close());
        tmp.deleteSync(recursive: true);
      });

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      tester.view.padding = const FakeViewPadding(bottom: 34);
      tester.view.viewPadding = const FakeViewPadding(bottom: 34);

      final palette = DeltaPalette.shanlanDark;
      setDeltaPalette(style: DeltaThemeStyle.shanlan, isDark: true);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: Brightness.dark, extensions: [palette]),
          home: Scaffold(
            body: SettingsPage(
              db: db,
              media: media,
              onChanged: () {},
            ),
            bottomNavigationBar: DeltaBottomNavBar(
              activeTab: DeltaNavTab.me,
              onSelectTab: (_) {},
              onTapRecord: () {},
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();
      await tester.drag(find.byType(ListView).first, const Offset(0, -1200));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(brightness: Brightness.dark, extensions: [palette]),
          home: Scaffold(
            body: TrendsPage(
              trends: const TrendsSnapshot(
                today: DailySummary(
                  date: '2026-07-15',
                  intakeKcal: 1056,
                  proteinG: 68,
                  carbsG: 110,
                  fatG: 24,
                  workoutKcal: 240,
                  budgetKcal: 2020,
                  remainingKcal: 964,
                  weightJin: 138.6,
                  movingAvg7Jin: 139.0,
                  hasHighSodium: false,
                  draftCount: 0,
                ),
                weightPoints: [
                  WeightPoint(date: '2026-07-13', weightJin: 139.4, movingAvg7Jin: 139.2),
                  WeightPoint(date: '2026-07-15', weightJin: 138.6, movingAvg7Jin: 139.0),
                ],
                calorieDays: [
                  CalorieDay(
                    date: '2026-07-15',
                    intakeKcal: 1056,
                    workoutKcal: 240,
                    budgetKcal: 2020,
                  ),
                ],
              ),
              targetWeightJin: 136,
              dailyBudgetKcal: 1900,
              profile: _u7Profile,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('U7-D Xiao Li dusk sun height & daisy avoidance', () {
    testWidgets('dusk sun center is visibly lower than noon sun center on identical viewport', (tester) async {
      Future<double> measureSunY(int hour) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Center(
              child: SizedBox(
                width: 390,
                height: 320,
                child: DeltaSceneBackdrop(
                  style: DeltaThemeStyle.chestnut,
                  isDark: true,
                  sceneSpec: resolveDeltaSceneSpec(
                    selectedDate: '2026-07-15',
                    now: DateTime(2026, 7, 15, hour, 0),
                    isDark: true,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final painter = tester
            .widget<CustomPaint>(
              find
                  .descendant(
                    of: find.byType(DeltaSceneBackdrop),
                    matching: find.byWidgetPredicate((w) => w is CustomPaint && w.painter != null),
                  )
                  .first,
            )
            .painter!;
        final canvas = TestRecordingCanvas();
        painter.paint(canvas, const Size(390, 320));
        final circles = canvas.invocations
            .map((e) => e.invocation)
            .where((inv) => inv.memberName == #drawCircle)
            .toList();
        // Solid sun disk has radius ~23px (between radial glow ~78px and daisy petals <= 4.5px).
        final sunDisk = circles.firstWhere((inv) {
          final radius = (inv.positionalArguments[1] as num).toDouble();
          return radius >= 15.0 && radius <= 35.0;
        });
        return (sunDisk.positionalArguments[0] as Offset).dy;
      }

      final noonSunY = await measureSunY(12);
      final duskSunY = await measureSunY(18);
      debugPrint('U7-D Xiao Li sun center Y: noon=$noonSunY dusk=$duskSunY');
      expect(duskSunY, greaterThan(noonSunY + 20));
    });

    testWidgets('320px large-font historical header hit boxes >=44, 保存记录 contrast >=4.5, real save writes +1', (tester) async {
      final tmp = Directory.systemTemp.createTempSync('u7_r1_save_');
      final media = MediaStore(tmp);
      final db = (await tester.runAsync(
        () => AppDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi),
      ))!;
      addTearDown(() async {
        _resetView(tester);
        await tester.runAsync(() => db.db.close());
        tmp.deleteSync(recursive: true);
      });

      var dateTapped = 0;
      var backTapped = 0;
      var weatherTapped = 0;
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1.0;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: [DeltaPalette.chestnutLight]),
          builder: (ctx, w) => MediaQuery(
            data: MediaQuery.of(ctx).copyWith(textScaler: const TextScaler.linear(1.4)),
            child: w!,
          ),
          home: Scaffold(
            body: HeroBand(
              activeDateKey: '2026-07-14',
              today: '2026-07-15',
              rollup: const DayRollup(intakeKcal: 600, entryCount: 1),
              profile: _u7Profile,
              dayTags: const [],
              onToggleTag: (_) {},
              weather: const DailyWeather(
                date: '2026-07-14',
                condition: WeatherConditions.sunny,
                label: '晴',
                tempCurrent: 24,
                isManual: true,
                updatedAt: '2026-07-14T12:00:00',
              ),
              onTapDate: () => dateTapped++,
              onBackToToday: () => backTapped++,
              onTapWeather: () => weatherTapped++,
              nowProvider: () => DateTime(2026, 7, 15, 15, 0),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      for (final (finder, cbCheck) in [
        (find.ancestor(of: find.textContaining('7月14日').first, matching: find.byType(InkWell)).first, () => dateTapped),
        (find.ancestor(of: find.text('回今天').first, matching: find.byType(InkWell)).first, () => backTapped),
        (find.ancestor(of: find.textContaining('24').first, matching: find.byType(GestureDetector)).first, () => weatherTapped),
      ]) {
        final rect = tester.getRect(finder);
        expect(rect.width, greaterThanOrEqualTo(44.0));
        expect(rect.height, greaterThanOrEqualTo(44.0));
        await tester.tapAt(Offset(rect.center.dx, rect.top + 4));
        await tester.pump();
        expect(cbCheck(), 1);
      }

      // Verify composer real manual save ("保存记录") contrast >= 4.5:1 on shanlanLight & writes exactly +1 DB row.
      tester.view.physicalSize = const Size(390, 844);
      final beforeSave = (await tester.runAsync(() => db.getEntries(limit: 50)))!.length;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: [DeltaPalette.shanlanLight]),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: Center(
                child: ElevatedButton(
                  onPressed: () => showRecordComposerSheet(
                    context: ctx,
                    db: db,
                    media: media,
                    initialDate: '2026-07-15',
                    initialWeightJin: 138.6,
                    onRefresh: () async {},
                    onToast: (_) {},
                  ),
                  child: const Text('open-save'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open-save'));
      await tester.pumpAndSettle();
      // Empty submit keeps composer open and writes zero rows.
      await tester.tap(find.byKey(const ValueKey('composer-submit-btn')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('composer-submit-btn')), findsOneWidget);
      expect((await tester.runAsync(() => db.getEntries(limit: 50)))!.length, beforeSave);
      // Switch to manual workout entry -> verify "保存记录" button contrast >= 4.5:1 -> save once -> +1 row.
      await tester.tap(find.text('手动填写 / 详细'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('运动'));
      await tester.pumpAndSettle();
      final saveBtn = find.byKey(const ValueKey('composer-submit-btn'));
      expect(find.text('保存记录'), findsOneWidget);
      final mat = tester.widget<Material>(
        find.descendant(of: saveBtn, matching: find.byType(Material)).first,
      );
      final rt = tester.widget<RichText>(
        find.descendant(of: saveBtn, matching: find.byType(RichText)).first,
      );
      expect(
        _wcagContrast(Color.alphaBlend(rt.text.style!.color!, mat.color!), mat.color!),
        greaterThanOrEqualTo(4.5),
      );
      final title = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == '如：晚间骑行',
      );
      await tester.enterText(title, '慢跑半小时');
      await tester.tap(saveBtn);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();
      expect((await tester.runAsync(() => db.getEntries(limit: 50)))!.length, beforeSave + 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('night meadow excludes daisies from Xiao Li foot/shadow footprint', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Center(
            child: SizedBox(
              width: 390,
              height: 320,
              child: DeltaSceneBackdrop(
                style: DeltaThemeStyle.chestnut,
                isDark: true,
                sceneSpec: resolveDeltaSceneSpec(
                  selectedDate: '2026-07-15',
                  now: DateTime(2026, 7, 15, 21, 0),
                  isDark: true,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final painter = tester
          .widget<CustomPaint>(
            find
                .descendant(
                  of: find.byType(DeltaSceneBackdrop),
                  matching: find.byWidgetPredicate((w) => w is CustomPaint && w.painter != null),
                )
                .first,
          )
          .painter!;
      final canvas = TestRecordingCanvas();
      painter.paint(canvas, const Size(390, 320));
      final ops = canvas.invocations.map((e) => e.invocation).toList();

      // Track nested save/translate/restore calls to measure daisy center coordinates in scene space.
      final stack = <Offset>[];
      var offset = Offset.zero;
      final daisyCenters = <Offset>[];
      for (final op in ops) {
        if (op.memberName == #save) {
          stack.add(offset);
        } else if (op.memberName == #restore) {
          if (stack.isNotEmpty) offset = stack.removeLast();
        } else if (op.memberName == #translate) {
          offset = offset + Offset((op.positionalArguments[0] as num).toDouble(), (op.positionalArguments[1] as num).toDouble());
        } else if (op.memberName == #drawCircle) {
          final paint = op.positionalArguments[2] as Paint;
          final r = (op.positionalArguments[1] as num).toDouble();
          // Daisy yellow center dot has exact color 0xFFF6AE32 and radius 3.5.
          if (paint.color.toARGB32() == 0xFFF6AE32 && (r - 3.5).abs() < 0.1) {
            daisyCenters.add(offset);
          }
        }
      }
      // Xiao Li companion footprint at 390x320: bodyX=304.2, bodyY=170.0, scale=0.80, shadowY=60, shadowW=146.
      const avoidLeft = 304.2 - (146 * 0.80 * 0.56 + 10);
      const avoidRight = 304.2 + (146 * 0.80 * 0.56 + 10);
      const avoidTop = 170.0 + 60 * 0.80 - 22 * 0.80;
      const avoidBottom = 170.0 + 60 * 0.80 + 20 * 0.80;
      final insideFootprint = daisyCenters.where(
        (c) => c.dx >= avoidLeft && c.dx <= avoidRight && c.dy >= avoidTop && c.dy <= avoidBottom,
      );
      debugPrint('U7-D daisyCenters=$daisyCenters inside=${insideFootprint.length}');
      expect(daisyCenters, isNotEmpty, reason: 'Meadow should keep daisies outside character footprint');
      expect(insideFootprint, isEmpty, reason: 'Zero daisies may overlap Xiao Li feet or contact shadow');
      expect(tester.takeException(), isNull);
    });

    testWidgets('R2 residual text controls (preset pill, 切完整版, 再记一次, save meal) satisfy >= 4.5:1', (tester) async {
      final tmp = Directory.systemTemp.createTempSync('u7_r2_cta_');
      final media = MediaStore(tmp);
      final db = (await tester.runAsync(
        () => AppDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi),
      ))!;
      addTearDown(() async {
        _resetView(tester);
        await tester.runAsync(() => db.db.close());
        tmp.deleteSync(recursive: true);
      });

      final meal = (await tester.runAsync(
        () => db.insertEntry(
          occurredDate: '2026-07-15',
          occurredAt: '2026-07-15T12:00:00',
          kind: EntryKinds.meal,
          rawText: '鸡胸肉饭',
          mediaUrls: const [],
          summary: '鸡胸肉饭',
          payload: const {'kcal': 520, 'protein_g': 40.0, 'carbs_g': 50.0, 'fat_g': 12.0},
          aiComment: '',
          status: EntryStatuses.confirmed,
        ),
      ))!;

      double filledContrast(Finder btn) {
        final mat = tester.widget<Material>(
          find.descendant(of: btn, matching: find.byType(Material)).first,
        );
        final rt = tester.widget<RichText>(
          find.descendant(of: btn, matching: find.byType(RichText)).first,
        );
        final fg = rt.text.style!.color!;
        final bg = mat.color!;
        return _wcagContrast(Color.alphaBlend(fg, bg), bg);
      }

      for (final palette in const [DeltaPalette.shanlanLight, DeltaPalette.shanlanDark]) {
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump();
        // 1. Font scale sheet selected preset pill ("标准")
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              useMaterial3: true,
              brightness: palette.isDark ? Brightness.dark : Brightness.light,
              extensions: [palette],
            ),
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => showFontScalePickerSheet(ctx, currentScale: 1.0),
                    child: const Text('open-font'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open-font'));
        await tester.pumpAndSettle();
        final presetText = tester.widget<Text>(find.text('标准'));
        final presetContainer = tester.widget<Container>(
          find.ancestor(of: find.text('标准'), matching: find.byType(Container)).first,
        );
        final presetBg = (presetContainer.decoration! as BoxDecoration).color!;
        expect(
          _wcagContrast(presetText.style!.color!, presetBg),
          greaterThanOrEqualTo(4.5),
          reason: 'font preset pill dark=${palette.isDark}',
        );
        await tester.tap(find.text('取消'));
        await tester.pumpAndSettle();

        // 2. LiteMePage "切完整版"
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              useMaterial3: true,
              brightness: palette.isDark ? Brightness.dark : Brightness.light,
              extensions: [palette],
            ),
            home: Scaffold(
              body: LiteMePage(
                db: db,
                media: media,
                profile: _u7Profile,
                latestWeightJin: 138.6,
                bodyTagOptions: kBodyStateTags,
                weatherSettings: const WeatherSettings(),
                themeStyle: palette.style,
                voiceStyle: VoiceStyle.buddy,
                onVoiceStyleChanged: (_) {},
                onSwitchToFull: () {},
                onChanged: () {},
              ),
            ),
          ),
        );
        await tester.pump();
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pumpAndSettle();
        expect(
          filledContrast(find.widgetWithText(FilledButton, '切完整版')),
          greaterThanOrEqualTo(4.5),
          reason: 'LiteMe 切完整版 dark=${palette.isDark}',
        );

        // 3. EntryDetailPage "再记一次"
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              useMaterial3: true,
              brightness: palette.isDark ? Brightness.dark : Brightness.light,
              extensions: [palette],
            ),
            home: EntryDetailPage(
              db: db,
              media: media,
              initialEntry: meal,
              onDuplicateToToday: (_) async {},
              onChanged: () async {},
            ),
          ),
        );
        await tester.pump();
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
        await tester.pumpAndSettle();
        expect(
          filledContrast(find.widgetWithText(FilledButton, '再记一次')),
          greaterThanOrEqualTo(4.5),
          reason: 'EntryDetail 再记一次 dark=${palette.isDark}',
        );

        // 4. SaveAsSavedMealSheet primary FilledButton
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              useMaterial3: true,
              brightness: palette.isDark ? Brightness.dark : Brightness.light,
              extensions: [palette],
            ),
            home: Builder(
              builder: (ctx) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () => showSaveAsSavedMealSheet(
                      context: ctx,
                      db: db,
                      entry: meal,
                    ),
                    child: const Text('open-saved'),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('open-saved'));
        await tester.pumpAndSettle();
        final savedBtn = find.widgetWithText(FilledButton, '保存常用餐');
        expect(savedBtn, findsOneWidget);
        expect(
          filledContrast(savedBtn),
          greaterThanOrEqualTo(4.5),
          reason: 'SaveAsSavedMealSheet CTA dark=${palette.isDark}',
        );
      }

      // Guardrail: verify local_review_panel.dart AI consent/confirm buttons use primaryCtaBg (not mainButton).
      final reviewPanelSrc = File('lib/ui/widgets/local_review_panel.dart').readAsStringSync();
      expect(reviewPanelSrc.contains('palette.mainButton'), isFalse);
      expect(reviewPanelSrc.contains('palette.primaryCtaBg'), isTrue);
      expect(tester.takeException(), isNull);
    });
  });
}
