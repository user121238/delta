import 'dart:io';
import 'dart:ui' show SemanticsAction, Tristate;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/data/media_store.dart';
import 'package:delta_mobile/main.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/models/voice_persona.dart';
import 'package:delta_mobile/ui/timeline/hero_band.dart';
import 'package:delta_mobile/ui/timeline/timeline_entry_row.dart';
import 'package:delta_mobile/ui/timeline/timeline_models.dart';
import 'package:delta_mobile/ui/widgets/delta_nav_bar.dart';
import 'package:delta_mobile/ui/widgets/shared_widgets.dart';
import 'package:delta_mobile/ui/widgets/theme_style_picker.dart';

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
  bool Function() predicate, {
  Duration timeout = const Duration(seconds: 8),
  bool settle = true,
}) async {
  final deadline = DateTime.now().add(timeout);
  while (DateTime.now().isBefore(deadline)) {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 25)));
    await tester.pump(const Duration(milliseconds: 40));
    if (predicate()) {
      if (settle) {
        await tester.pumpAndSettle();
      } else {
        await tester.pump(const Duration(milliseconds: 300));
      }
      return;
    }
  }
  throw TestFailure('Timed out waiting for predicate after $timeout');
}

Future<int> _countActiveEntries(WidgetTester tester, String dbPath) async {
  return (await tester.runAsync(() async {
    final db = await databaseFactoryFfi.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
    );
    try {
      final rows = await db.rawQuery(
        'SELECT COUNT(*) AS cnt FROM entries WHERE deleted_at IS NULL',
      );
      return (rows.first['cnt'] as num).toInt();
    } finally {
      await db.close();
    }
  }))!;
}

Future<List<String>> _queryActiveEntryDatesByTitle(
  WidgetTester tester,
  String dbPath,
  String title,
) async {
  return (await tester.runAsync(() async {
    final db = await databaseFactoryFfi.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
    );
    try {
      final rows = await db.rawQuery(
        'SELECT occurred_date FROM entries WHERE deleted_at IS NULL AND summary = ? ORDER BY id ASC',
        [title],
      );
      return rows.map((r) => r['occurred_date'].toString()).toList();
    } finally {
      await db.close();
    }
  }))!;
}

double? _visibleScrollOffset(WidgetTester tester) {
  final positions = tester
      .stateList<ScrollableState>(find.byType(Scrollable))
      .map((s) => s.position)
      .where((p) => p.hasPixels && p.axis == Axis.vertical && p.maxScrollExtent > 0)
      .toList();
  if (positions.isEmpty) return null;
  return positions.first.pixels;
}

Future<void> _saveManualMealInComposer(WidgetTester tester, String title) async {
  await tester.tap(find.text('手动填写 / 详细').first);
  await _waitUntil(tester, () => find.text('保存记录').evaluate().isNotEmpty);
  final titleField = find.byWidgetPredicate(
    (w) => w is TextField && w.decoration?.hintText == '如：午餐 · 简餐',
  );
  await tester.ensureVisible(titleField);
  await tester.pumpAndSettle();
  await tester.enterText(titleField, title);
  await tester.pump();
  await tester.tap(find.text('保存记录'));
  await _waitUntil(tester, () => find.byKey(const ValueKey('composer-entry-text')).evaluate().isEmpty);
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  group('U1-A Dual Theme Tokens & Persistence', () {
    test('exact V2 handoff palette tokens for both styles in light and dark', () {
      // 山岚 · 浮光（日）
      expect(DeltaPalette.shanlanLight.canvas, const Color(0xFFF2F6FC));
      expect(DeltaPalette.shanlanLight.card, const Color(0xFFFFFFFF));
      expect(DeltaPalette.shanlanLight.ink, const Color(0xFF172943));
      expect(DeltaPalette.shanlanLight.accent, const Color(0xFF126BDB));
      expect(DeltaPalette.shanlanLight.mainButton, const Color(0xFF1078F2));
      expect(DeltaPalette.shanlanLight.cardRadius, 24.0);

      // 轻迹 · 陪伴（日）
      expect(DeltaPalette.chestnutLight.canvas, const Color(0xFFFFF7E6));
      expect(DeltaPalette.chestnutLight.card, const Color(0xFFFFFEFA));
      expect(DeltaPalette.chestnutLight.ink, const Color(0xFF472F23));
      expect(DeltaPalette.chestnutLight.accent, const Color(0xFFB34C0B));
      expect(DeltaPalette.chestnutLight.mainButton, const Color(0xFFFF922F));
      expect(DeltaPalette.chestnutLight.cardRadius, 28.0);

      // 山岚 · 浮光（夜）
      expect(DeltaPalette.shanlanDark.canvas, const Color(0xFF101A29));
      expect(DeltaPalette.shanlanDark.card, const Color(0xFF1B2A3F));
      expect(DeltaPalette.shanlanDark.ink, const Color(0xFFEEF6FF));
      expect(DeltaPalette.shanlanDark.accent, const Color(0xFF80BFFF));
      expect(DeltaPalette.shanlanDark.mainButton, const Color(0xFF1977E1));
      expect(DeltaPalette.shanlanDark.cardRadius, 24.0);

      // 轻迹 · 陪伴（夜）
      expect(DeltaPalette.chestnutDark.canvas, const Color(0xFF261E20));
      expect(DeltaPalette.chestnutDark.card, const Color(0xFF392B2B));
      expect(DeltaPalette.chestnutDark.ink, const Color(0xFFFFF3DA));
      expect(DeltaPalette.chestnutDark.accent, const Color(0xFFFFB36B));
      expect(DeltaPalette.chestnutDark.mainButton, const Color(0xFFFF9D45));
      expect(DeltaPalette.chestnutDark.cardRadius, 28.0);

      final mid = DeltaPalette.shanlanLight.lerp(DeltaPalette.chestnutLight, 0.5);
      expect(mid.cardRadius, 26.0);
      expect(mid.canvas, isNot(DeltaPalette.shanlanLight.canvas));
      expect(mid.canvas, isNot(DeltaPalette.chestnutLight.canvas));
    });

    test('theme_style persists independently from theme_mode/ui_mode and survives overwrite restore', () async {
      final tmpDir = Directory.systemTemp.createTempSync('delta_u1_prefs_');
      addTearDown(() => tmpDir.deleteSync(recursive: true));
      final dbPath = p.join(tmpDir.path, 'delta.db');

      final db1 = await AppDb.openAt(dbPath, factory: databaseFactoryFfi);
      expect(await db1.getThemeStyleSetting(), 'shanlan');
      await db1.saveThemeModeSetting('dark');
      await db1.saveUiModeSetting(UiModes.lite);
      await db1.saveFontScaleSetting(1.15);
      await db1.saveWeightUnitSetting('kg');
      await db1.saveThemeStyleSetting('chestnut');
      expect(await db1.getThemeStyleSetting(), 'chestnut');

      // Unknown values fall back to shanlan.
      await db1.saveThemeStyleSetting('unknown_style');
      expect(await db1.getThemeStyleSetting(), 'shanlan');

      // Restore chestnut and verify independence after overwrite restore + reopen.
      await db1.saveThemeStyleSetting('chestnut');
      await db1.importSnapshot(
        const ExportSnapshot(
          exportedAt: '2026-12-26T00:00:00Z',
          profile: UserProfile(),
          entries: [],
          trashEntries: [],
          messages: [],
          bodyTags: {},
        ),
        replaceExisting: true,
      );
      await db1.db.close();

      final db2 = await AppDb.openAt(dbPath, factory: databaseFactoryFfi);
      addTearDown(db2.db.close);
      expect(await db2.getThemeStyleSetting(), 'chestnut');
      expect(await db2.getThemeModeSetting(), 'dark');
      expect(await db2.getUiModeSetting(), UiModes.lite);
      expect(await db2.getFontScaleSetting(), 1.15);
      expect(await db2.getWeightUnitSetting(), 'kg');
    });

    testWidgets('representative card, list row, and bottom sheet visibly differ across styles', (tester) async {
      final tmpDir = Directory.systemTemp.createTempSync('delta_u1_visual_');
      addTearDown(() => tmpDir.deleteSync(recursive: true));
      final media = MediaStore(tmpDir);
      const entry = EntryItem(
        id: 101,
        occurredDate: '2026-12-26',
        occurredAt: '2026-12-26T12:00:00',
        kind: EntryKinds.meal,
        rawText: '牛肉面',
        mediaUrls: [],
        summary: '午餐 · 牛肉面',
        payload: {'kcal': 580, 'protein_g': 32},
        aiComment: '',
        status: EntryStatuses.confirmed,
        createdAt: '2026-12-26T12:00:00',
      );
      final rollup = computeDailyRollups([entry], profile: const UserProfile())['2026-12-26']!;

      Future<({Color cardColor, double cardRadius, Color sheetBg})> measure(DeltaPalette palette) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(useMaterial3: true, extensions: [palette]),
            home: Builder(
              builder: (ctx) => Scaffold(
                body: ListView(
                  children: [
                    HeroBand(
                      activeDateKey: '2026-12-26',
                      today: '2026-12-26',
                      rollup: rollup,
                      profile: const UserProfile(),
                      dayTags: const [],
                      onToggleTag: (_) {},
                    ),
                    TimelineEntryRow(
                      entry: entry,
                      media: media,
                      isLast: true,
                      isHighlighted: false,
                      onTap: () {},
                      onLongPress: () {},
                    ),
                    ElevatedButton(
                      onPressed: () => showDeltaBottomSheet<void>(
                        context: ctx,
                        builder: (_) => const Text('弹层内容'),
                      ),
                      child: const Text('打开弹层'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final heroDeco = tester
            .widget<Container>(find.byKey(const ValueKey('delta-hero-data-card')))
            .decoration as BoxDecoration;
        await tester.scrollUntilVisible(
          find.text('打开弹层'),
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('打开弹层'));
        await tester.pumpAndSettle();
        final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
        await tester.tapAt(const Offset(20, 20));
        await tester.pumpAndSettle();
        return (
          cardColor: heroDeco.color!,
          cardRadius: (heroDeco.borderRadius as BorderRadius).topLeft.x,
          sheetBg: sheet.backgroundColor!,
        );
      }

      final shanlan = await measure(DeltaPalette.shanlanLight);
      final chestnut = await measure(DeltaPalette.chestnutLight);
      expect(shanlan.cardColor, const Color(0xFFFFFFFF));
      expect(chestnut.cardColor, const Color(0xFFFFFEFA));
      expect(shanlan.cardRadius, 24.0);
      expect(chestnut.cardRadius, 28.0);
      expect(shanlan.sheetBg, isNot(chestnut.sheetBg));
    });
  });

  group('U1-B Adaptive Navigation Bar, Accessibility & Small Screens', () {
    testWidgets('DeltaBottomNavBar has 4 tabs + raised hit-testable record button at 320x568 with 1.5x font and insets', (tester) async {
      DeltaNavTab active = DeltaNavTab.today;
      var recordTaps = 0;

      for (final inset in [0.0, 34.0]) {
        tester.view.physicalSize = const Size(320, 568);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(extensions: const [DeltaPalette.chestnutLight]),
            home: MediaQuery(
              data: MediaQueryData(
                size: const Size(320, 568),
                padding: EdgeInsets.only(bottom: inset),
                textScaler: const TextScaler.linear(1.5),
              ),
              child: Scaffold(
                body: const Center(child: Text('内容区')),
                bottomNavigationBar: StatefulBuilder(
                  builder: (ctx, setState) => DeltaBottomNavBar(
                    activeTab: active,
                    onSelectTab: (t) => setState(() => active = t),
                    onTapRecord: () => recordTaps++,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.text('今天'), findsOneWidget);
        expect(find.text('趋势'), findsOneWidget);
        expect(find.text('复盘'), findsOneWidget);
        expect(find.text('我的'), findsOneWidget);
        expect(find.bySemanticsLabel('记一笔'), findsOneWidget);

        // Surface rounded top corners = 30
        final deco = tester
            .widget<Container>(find.byKey(const ValueKey('delta-bottom-nav-surface')))
            .decoration as BoxDecoration;
        expect((deco.borderRadius as BorderRadius).topLeft.x, 30.0);

        // Raised top portion of center '+' button MUST register taps.
        final btnRect = tester.getRect(find.byKey(const ValueKey('delta-nav-record-btn')));
        final prevTaps = recordTaps;
        await tester.tapAt(Offset(btnRect.center.dx, btnRect.top + 4));
        await tester.pump();
        expect(recordTaps, prevTaps + 1);

        // Touch target >= 44x44
        expect(btnRect.width, greaterThanOrEqualTo(44));
        expect(btnRect.height, greaterThanOrEqualTo(44));
        for (final tab in DeltaNavTab.values) {
          final r = tester.getRect(find.byKey(ValueKey('delta-nav-tab-${tab.name}')));
          expect(r.width, greaterThanOrEqualTo(44));
          expect(r.height, greaterThanOrEqualTo(44));
        }

        // Tab switching works
        await tester.tap(find.byKey(const ValueKey('delta-nav-tab-review')));
        await tester.pump();
        expect(active, DeltaNavTab.review);
      }
    });

    testWidgets('Full and Lite shells keep current tab, date, and scroll on cancel/save, prevent double open, persist theme across restart, and support wide top bar', (tester) async {
      final tmpDir = Directory.systemTemp.createTempSync('delta_u1_shell_');
      final origProvider = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _FakePathProvider(tmpDir.path);
      addTearDown(() {
        PathProviderPlatform.instance = origProvider;
        try {
          tmpDir.deleteSync(recursive: true);
        } catch (_) {}
      });

      final dbPath = p.join(tmpDir.path, 'delta.db');
      final seedDb = (await tester.runAsync(() => AppDb.openAt(dbPath, factory: databaseFactoryFfi)))!;
      final seedDate = localOffsetIso(-1);
      await tester.runAsync(() async {
        await seedDb.saveOnboardingCompleted(true);
        await seedDb.saveUiModeSetting(UiModes.full);
        await seedDb.saveThemeStyleSetting('shanlan');
        await seedDb.saveThemeModeSetting('light');
        await seedDb.saveProfile(const UserProfile());
        await seedDb.insertEntry(
          occurredDate: localTodayIso(),
          occurredAt: '${localTodayIso()}T08:00:00',
          kind: EntryKinds.meal,
          rawText: '早餐鸡蛋',
          mediaUrls: const [],
          summary: '早餐鸡蛋',
          payload: const {'kcal': 240, 'protein_g': 16},
          aiComment: '',
          status: EntryStatuses.confirmed,
        );
        await seedDb.insertEntry(
          occurredDate: seedDate,
          occurredAt: '${seedDate}T12:00:00',
          kind: EntryKinds.meal,
          rawText: '昨天午餐',
          mediaUrls: const [],
          summary: '昨天午餐',
          payload: const {'kcal': 500, 'protein_g': 25},
          aiComment: '',
          status: EntryStatuses.confirmed,
        );
        await seedDb.db.close();
      });

      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        tester.view.resetViewInsets();
      });

      await tester.pumpWidget(const DeltaApp());
      await _waitUntil(
        tester,
        () =>
            find.byKey(const ValueKey('delta-nav-tab-today')).evaluate().isNotEmpty &&
            find.byType(CircularProgressIndicator, skipOffstage: false).evaluate().isEmpty,
      );

      // Mobile renders bottom nav, NOT top nav.
      expect(find.byType(DeltaBottomNavBar), findsOneWidget);
      expect(find.byType(DeltaTopNavBar), findsNothing);

      // Select yesterday on Today so we verify target date preservation on cancel & save!
      await tester.fling(find.byKey(const ValueKey('delta-hero-data-card')), const Offset(450, 0), 1200);
      await tester.pumpAndSettle();
      final expectedDateShort = seedDate.substring(5);

      var expectedCount = await _countActiveEntries(tester, dbPath);

      Future<void> verifyAllFourTabs(String modeLabel) async {
        for (final tab in DeltaNavTab.values) {
          await tester.tap(find.byKey(ValueKey('delta-nav-tab-${tab.name}')));
          await tester.pumpAndSettle();

          // Optional scroll test if the tab exposes a scrollable vertical view.
          final verticalScrollables = tester
              .stateList<ScrollableState>(find.byType(Scrollable))
              .where((s) => s.position.axis == Axis.vertical && s.position.maxScrollExtent > 40)
              .toList();
          double? offsetBefore;
          if (verticalScrollables.isNotEmpty) {
            verticalScrollables.first.position.jumpTo(
              verticalScrollables.first.position.maxScrollExtent.clamp(0.0, 120.0),
            );
            await tester.pumpAndSettle();
            offsetBefore = verticalScrollables.first.position.pixels;
          }

          // Rapid double-tap record button at the same coordinates -> strictly ONE composer instance opens.
          final recordBtn = find.byKey(const ValueKey('delta-nav-record-btn'));
          final recordCenter = tester.getCenter(recordBtn);
          await tester.tapAt(recordCenter);
          await tester.tapAt(recordCenter);
          await _waitUntil(
            tester,
            () => find.byKey(const ValueKey('composer-entry-text')).evaluate().isNotEmpty,
          );
          expect(
            find.byKey(const ValueKey('composer-entry-text')),
            findsOneWidget,
            reason: '$modeLabel/${tab.name} must open strictly one composer',
          );
          // Target date preserved into composer (yesterday) for BOTH Full and Lite modes.
          expect(find.textContaining(expectedDateShort), findsWidgets);

          // Cancel once -> returns directly to original tab, date, scroll, and 0 new DB rows.
          await tester.tap(find.text('取消').first);
          await _waitUntil(
            tester,
            () => find.byKey(const ValueKey('composer-entry-text')).evaluate().isEmpty,
          );
          expect(find.byKey(const ValueKey('composer-entry-text')), findsNothing);
          expect(
            tester.getSemantics(find.byKey(ValueKey('delta-nav-tab-${tab.name}'))).flagsCollection.isSelected,
            Tristate.isTrue,
            reason: '$modeLabel cancel jumped away from ${tab.label}',
          );
          if (offsetBefore != null) {
            expect(_visibleScrollOffset(tester), closeTo(offsetBefore, 1.0));
          }
          expect(await _countActiveEntries(tester, dbPath), expectedCount);

          // Open again & save one manual meal -> stays on SAME tab and writes strictly 1 row!
          await tester.tap(recordBtn);
          await _waitUntil(
            tester,
            () => find.byKey(const ValueKey('composer-entry-text')).evaluate().isNotEmpty,
          );
          final title = '$modeLabel-${tab.name}-餐食';
          await _saveManualMealInComposer(tester, title);
          expectedCount++;
          final savedDates = await _queryActiveEntryDatesByTitle(tester, dbPath, title);
          expect(
            savedDates,
            [seedDate],
            reason: '$modeLabel/${tab.name} saved row must match target date $seedDate',
          );
          expect(
            await _countActiveEntries(tester, dbPath),
            expectedCount,
            reason: '$modeLabel/${tab.name} save must insert strictly 1 entry',
          );
          expect(
            tester.getSemantics(find.byKey(ValueKey('delta-nav-tab-${tab.name}'))).flagsCollection.isSelected,
            Tristate.isTrue,
            reason: '$modeLabel save jumped away from ${tab.label}',
          );
          if (offsetBefore != null) {
            expect(_visibleScrollOffset(tester), closeTo(offsetBefore, 1.0));
          }
        }
      }

      await verifyAllFourTabs('full');

      // Merged theme row in Full Settings: no duplicate '主题风格' / '外观主题'.
      expect(find.text('主题风格'), findsNothing);
      expect(find.text('外观主题'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('外观与主题'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      final settingsScrollBefore = _visibleScrollOffset(tester);
      await tester.tap(find.text('外观与主题'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('theme-style-card-chestnut')));
      await _waitUntil(tester, () => activeDeltaThemeStyle == DeltaThemeStyle.chestnut);
      await tester.tap(find.byKey(const ValueKey('theme-mode-seg-dark')));
      await _waitUntil(tester, () => isDeltaDarkMode);
      expect(activeDeltaThemeStyle, DeltaThemeStyle.chestnut);
      expect(isDeltaDarkMode, isTrue);
      await tester.tapAt(const Offset(20, 20)); // dismiss sheet
      await tester.pumpAndSettle();
      // Still on Me tab & scroll position intact after theme switch!
      expect(
        tester.getSemantics(find.byKey(const ValueKey('delta-nav-tab-me'))).flagsCollection.isSelected,
        Tristate.isTrue,
      );
      if (settingsScrollBefore != null) {
        expect(_visibleScrollOffset(tester), closeTo(settingsScrollBefore, 2.0));
      }

      // Switch to Lite mode and verify all 4 tabs (including Review reusing LocalReviewPanel).
      await tester.scrollUntilVisible(
        find.text('界面模式'),
        -200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('界面模式'));
      await _waitUntil(
        tester,
        () => find.text('说一句话，记下此刻…').evaluate().isNotEmpty,
      );

      // Verify Lite Today quick capture sheet keeps input above keyboard without double inset.
      final messengerCtx = tester.element(find.byType(Scaffold).last);
      ScaffoldMessenger.of(messengerCtx).clearSnackBars();
      await tester.pumpAndSettle();
      await tester.tap(find.text('说一句话，记下此刻…'));
      await tester.pumpAndSettle();
      final quickField = find.byType(TextField).last;
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(quickField).dy, lessThanOrEqualTo(544));
      tester.view.resetViewInsets();
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();

      await verifyAllFourTabs('lite');

      // Lite Review keyboard inset keeps BOTH input field AND send button visible, preserves draft!
      await tester.tap(find.byKey(const ValueKey('delta-nav-tab-review')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('local-review-panel')), findsOneWidget);
      final chatField = find.byType(TextField).last;
      final sendIcon = find.byIcon(Icons.send_rounded);
      await tester.showKeyboard(chatField);
      await tester.enterText(chatField, '轻量复盘草稿保留');
      tester.view.viewInsets = const FakeViewPadding(bottom: 300);
      await tester.pumpAndSettle();
      expect(tester.getBottomLeft(chatField).dy, lessThanOrEqualTo(544));
      expect(tester.getBottomLeft(sendIcon).dy, lessThanOrEqualTo(544));
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(chatField).controller?.text, '轻量复盘草稿保留');

      // Switch theme in Lite mode (chestnut+dark -> shanlan+light), unmount & simulate restart!
      await tester.tap(find.byKey(const ValueKey('delta-nav-tab-me')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('外观与主题'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('theme-style-card-shanlan')));
      await _waitUntil(tester, () => activeDeltaThemeStyle == DeltaThemeStyle.shanlan);
      await tester.tap(find.byKey(const ValueKey('theme-mode-seg-light')));
      await _waitUntil(tester, () => !isDeltaDarkMode);
      await tester.tapAt(const Offset(20, 20));
      await tester.pumpAndSettle();

      // Restart app and verify Lite mode + shanlan + light persisted!
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      await tester.pumpWidget(const DeltaApp());
      await _waitUntil(
        tester,
        () =>
            find.text('说一句话，记下此刻…').evaluate().isNotEmpty &&
            find.byType(CircularProgressIndicator, skipOffstage: false).evaluate().isEmpty,
      );
      expect(activeDeltaThemeStyle, DeltaThemeStyle.shanlan);
      expect(isDeltaDarkMode, isFalse);

      // Wide viewport switches cleanly to DeltaTopNavBar.
      tester.view.physicalSize = const Size(1024, 768);
      await tester.pumpAndSettle();
      expect(find.byType(DeltaTopNavBar), findsOneWidget);
      expect(find.byType(DeltaBottomNavBar), findsNothing);

      // Drain sqflite's 10s FakeAsync deadlock-detector timers after restart queries settle.
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 150)));
      await tester.pump(const Duration(seconds: 11));
    });

    testWidgets('navigation bars and theme mode picker execute SemanticsAction.tap cleanly without duplicate nodes', (tester) async {
      final semHandle = tester.ensureSemantics();
      try {

      for (final wide in [false, true]) {
        final calls = <DeltaNavTab>[];
        DeltaNavTab active = DeltaNavTab.today;
        tester.view.physicalSize = Size(wide ? 1024 : 390, 844);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(extensions: const [DeltaPalette.shanlanLight]),
            home: Scaffold(
              body: StatefulBuilder(
                builder: (ctx, setState) => wide
                    ? DeltaTopNavBar(
                        activeTab: active,
                        onSelectTab: (t) {
                          calls.add(t);
                          setState(() => active = t);
                        },
                        onTapRecord: () {},
                      )
                    : DeltaBottomNavBar(
                        activeTab: active,
                        onSelectTab: (t) {
                          calls.add(t);
                          setState(() => active = t);
                        },
                        onTapRecord: () {},
                      ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        for (final tab in [DeltaNavTab.trends, DeltaNavTab.review, DeltaNavTab.me]) {
          final finder = find.byKey(ValueKey('delta-${wide ? 'top' : 'nav'}-tab-${tab.name}'));
          final node = tester.getSemantics(finder);
          expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
          expect(find.bySemanticsLabel(tab.label), findsOneWidget);
          tester.binding.pipelineOwner.semanticsOwner!.performAction(
            node.id,
            SemanticsAction.tap,
          );
          await tester.pumpAndSettle();
          expect(active, tab);
          expect(calls.last, tab);
        }
        expect(calls.length, 3);
      }

      // Theme style & brightness picker sheet semantics actions
      DeltaThemeStyle style = DeltaThemeStyle.shanlan;
      ThemeMode mode = ThemeMode.system;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: const [DeltaPalette.shanlanLight]),
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showThemeStylePickerSheet(
                  ctx,
                  currentStyle: style,
                  currentMode: mode,
                  onStyleChanged: (s) => style = s,
                  onModeChanged: (m) => mode = m,
                ),
                child: const Text('打开外观'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('打开外观'));
      await tester.pumpAndSettle();

      final darkFinder = find.byKey(const ValueKey('theme-mode-seg-dark'));
      final darkNode = tester.getSemantics(darkFinder);
      expect(darkNode.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      tester.binding.pipelineOwner.semanticsOwner!.performAction(
        darkNode.id,
        SemanticsAction.tap,
      );
      await tester.pumpAndSettle();
      expect(mode, ThemeMode.dark);

      final chestnutFinder = find.byKey(const ValueKey('theme-style-card-chestnut'));
      final chestnutNode = tester.getSemantics(chestnutFinder);
      expect(chestnutNode.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
      tester.binding.pipelineOwner.semanticsOwner!.performAction(
        chestnutNode.id,
        SemanticsAction.tap,
      );
      await tester.pumpAndSettle();
      expect(style, DeltaThemeStyle.chestnut);
      } finally {
        semHandle.dispose();
      }
    });

    testWidgets('DeltaTopNavBar adapts cleanly at 820px breakpoint with 1.4x and 1.5x text scale', (tester) async {
      for (final scale in [1.4, 1.5]) {
        DeltaNavTab active = DeltaNavTab.today;
        var recordTaps = 0;
        tester.view.physicalSize = const Size(820, 660);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(extensions: const [DeltaPalette.shanlanLight]),
            home: MediaQuery(
              data: MediaQueryData(
                size: const Size(820, 660),
                textScaler: TextScaler.linear(scale),
              ),
              child: Scaffold(
                body: StatefulBuilder(
                  builder: (ctx, setState) => DeltaTopNavBar(
                    activeTab: active,
                    modeLabel: '轻量版',
                    onSelectTab: (t) => setState(() => active = t),
                    onTapRecord: () => recordTaps++,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'overflow at 820px scale=$scale');

        // Sub-label folded under crowding while all 4 tabs & record CTA stay fully inside viewport and clickable.
        expect(find.text('轻量版'), findsNothing);
        for (final tab in DeltaNavTab.values) {
          final rect = tester.getRect(find.byKey(ValueKey('delta-top-tab-${tab.name}')));
          expect(rect.width, greaterThanOrEqualTo(44.0), reason: 'tab=${tab.name} width < 44');
          expect(rect.height, greaterThanOrEqualTo(44.0), reason: 'tab=${tab.name} height < 44');
          expect(rect.right, lessThanOrEqualTo(820.0));
          await tester.tap(find.byKey(ValueKey('delta-top-tab-${tab.name}')));
          await tester.pump();
          expect(active, tab);
        }
        final recordRect = tester.getRect(find.byKey(const ValueKey('delta-top-record-btn')));
        expect(recordRect.right, lessThanOrEqualTo(820.0));
        await tester.tap(find.byKey(const ValueKey('delta-top-record-btn')));
        await tester.pump();
        expect(recordTaps, 1);
      }
    });

    testWidgets('ThemeStylePreviewGrid stacks cleanly on 320px width with 1.5x font scale', (tester) async {
      DeltaThemeStyle style = DeltaThemeStyle.shanlan;
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: const [DeltaPalette.shanlanLight]),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(320, 568),
              textScaler: TextScaler.linear(1.5),
            ),
            child: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(16),
                child: StatefulBuilder(
                  builder: (ctx, setState) => ThemeStylePreviewGrid(
                    selectedStyle: style,
                    isDark: false,
                    onSelect: (s) => setState(() => style = s),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const ValueKey('theme-style-card-chestnut')));
      await tester.pumpAndSettle();
      expect(style, DeltaThemeStyle.chestnut);
    });
  });
}
