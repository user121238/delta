import 'dart:io';
import 'dart:ui' as ui;
import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/data/media_store.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/models/voice_persona.dart';
import 'package:delta_mobile/ui/lite/lite_today_page.dart';
import 'package:delta_mobile/ui/timeline/hero_band.dart';
import 'package:delta_mobile/ui/timeline/timeline_models.dart';
import 'package:delta_mobile/ui/timeline_page.dart';
import 'package:delta_mobile/ui/widgets/delta_scene_backdrop.dart';
import 'package:delta_mobile/ui/widgets/shared_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<Uint8List> _captureRawRgba(
  WidgetTester tester,
  GlobalKey key,
) async {
  final boundary =
      key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  final img = await tester.runAsync(() => boundary.toImage(pixelRatio: 1.0));
  final bd =
      await tester.runAsync(() => img!.toByteData(format: ui.ImageByteFormat.rawRgba));
  img!.dispose();
  return bd!.buffer.asUint8List();
}

int _diffPixels(Uint8List a, Uint8List b) {
  expect(a.length, equals(b.length));
  var diffs = 0;
  for (var i = 0; i < a.length; i += 4) {
    if (a[i] != b[i] || a[i + 1] != b[i + 1] || a[i + 2] != b[i + 2] || a[i + 3] != b[i + 3]) {
      diffs++;
    }
  }
  return diffs;
}

Widget _wrapScene({
  required GlobalKey boundaryKey,
  required DeltaThemeStyle style,
  required bool isDark,
  required DeltaSceneSpec spec,
  bool compact = false,
  bool banner = false,
  bool animate = false,
  bool isVisible = true,
  bool disableAnimations = false,
  bool tickerEnabled = true,
  Size size = const Size(390, 260),
}) {
  final palette = DeltaPalette.resolve(style: style, isDark: isDark);
  return MaterialApp(
    theme: ThemeData(
      useMaterial3: true,
      brightness: isDark ? Brightness.dark : Brightness.light,
      extensions: [palette],
    ),
    builder: (ctx, w) => MediaQuery(
      data: MediaQuery.of(ctx).copyWith(disableAnimations: disableAnimations),
      child: w ?? const SizedBox.shrink(),
    ),
    home: Scaffold(
      body: Center(
        child: TickerMode(
          enabled: tickerEnabled,
          child: RepaintBoundary(
            key: boundaryKey,
            child: SizedBox(
              width: size.width,
              height: size.height,
              child: DeltaSceneBackdrop(
                style: style,
                isDark: isDark,
                compact: compact,
                banner: banner,
                sceneSpec: spec,
                animate: animate,
                isVisible: isVisible,
                preferVector: true,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    for (final family in ['MiSans', 'Inter', 'JetBrainsMonoDigits']) {
      final loader = FontLoader(family);
      for (final weight in family == 'MiSans'
          ? ['Regular', 'Semibold']
          : ['Regular', 'Medium', 'SemiBold', 'Bold']) {
        loader.addFont(rootBundle.load('assets/fonts/$family-$weight.ttf'));
      }
      await loader.load();
    }
  });

  group('U6-A/B Pure scene resolver rules', () {
    test('Xiao Li pose boundaries: 05:59/06:00, 09:59/10:00, 14:00/17:59/18:00, 21:59/22:00 & workout priority', () {
      XiaoLiPose at(int h, int m, {bool workout = false}) => resolveXiaoLiPose(
            now: DateTime(2026, 7, 15, h, m),
            hasConfirmedWorkout: workout,
          );

      expect(at(5, 59), XiaoLiPose.sleep);
      expect(at(5, 59, workout: true), XiaoLiPose.sleep);
      expect(at(6, 0), XiaoLiPose.breakfast);
      expect(at(6, 0, workout: true), XiaoLiPose.breakfast);
      expect(at(9, 59), XiaoLiPose.breakfast);
      expect(at(10, 0), XiaoLiPose.companion);
      expect(at(10, 0, workout: true), XiaoLiPose.cycling);
      expect(at(14, 0), XiaoLiPose.tea);
      expect(at(14, 0, workout: true), XiaoLiPose.cycling);
      expect(at(17, 59), XiaoLiPose.tea);
      expect(at(18, 0), XiaoLiPose.companion);
      expect(at(18, 0, workout: true), XiaoLiPose.cycling);
      expect(at(21, 59), XiaoLiPose.companion);
      expect(at(22, 0), XiaoLiPose.sleep);
      expect(at(22, 0, workout: true), XiaoLiPose.sleep);
    });

    test('seasons, leap day, cross-year, and scoped historical date weather', () {
      expect(resolveDeltaSeason('2026-02-28'), DeltaSceneSeason.winter);
      expect(resolveDeltaSeason('2024-02-29'), DeltaSceneSeason.winter);
      expect(resolveDeltaSeason('2026-03-01'), DeltaSceneSeason.spring);
      expect(resolveDeltaSeason('2026-05-31'), DeltaSceneSeason.spring);
      expect(resolveDeltaSeason('2026-06-01'), DeltaSceneSeason.summer);
      expect(resolveDeltaSeason('2026-08-31'), DeltaSceneSeason.summer);
      expect(resolveDeltaSeason('2026-09-01'), DeltaSceneSeason.autumn);
      expect(resolveDeltaSeason('2026-11-30'), DeltaSceneSeason.autumn);
      expect(resolveDeltaSeason('2026-12-31'), DeltaSceneSeason.winter);
      expect(resolveDeltaSeason('2027-01-01'), DeltaSceneSeason.winter);

      // Missing weather -> clear
      expect(resolveDeltaWeather(null), DeltaSceneWeather.clear);

      // Manual cold != snow; manual rain = rain
      expect(
        resolveDeltaWeather(
          const DailyWeather(
            date: '2026-01-15',
            condition: WeatherConditions.cold,
            label: '冷',
            isManual: true,
            updatedAt: '2026-01-15T10:00:00',
          ),
        ),
        DeltaSceneWeather.clear,
      );
      expect(
        resolveDeltaWeather(
          const DailyWeather(
            date: '2026-01-15',
            wmoCode: 73, // ignored because manual overrides!
            condition: WeatherConditions.rain,
            label: '手动雨',
            isManual: true,
            updatedAt: '2026-01-15T10:00:00',
          ),
        ),
        DeltaSceneWeather.rain,
      );

      // Automatic WMO snow codes override 'rain' bucket classification!
      for (final code in [71, 73, 75, 77, 85, 86]) {
        expect(
          resolveDeltaWeather(
            DailyWeather(
              date: '2026-01-15',
              wmoCode: code,
              condition: WeatherConditions.rain,
              label: wmoWeatherLabel(code),
              updatedAt: '2026-01-15T10:00:00',
            ),
          ),
          DeltaSceneWeather.snow,
        );
      }

      // Cold automatic weather without snow code stays clear!
      expect(
        resolveDeltaWeather(
          const DailyWeather(
            date: '2026-01-15',
            wmoCode: 0,
            condition: WeatherConditions.cold,
            label: '晴冷',
            updatedAt: '2026-01-15T10:00:00',
          ),
        ),
        DeltaSceneWeather.clear,
      );

      // Historical selectedDate ignores mismatched weather date!
      final histSpec = resolveDeltaSceneSpec(
        selectedDate: '2026-04-10',
        now: DateTime(2026, 12, 26, 15, 0),
        isDark: false,
        weather: const DailyWeather(
          date: '2026-12-26',
          wmoCode: 75,
          condition: WeatherConditions.rain,
          label: '大雪',
          updatedAt: '2026-12-26T12:00:00',
        ),
        hasConfirmedWorkout: false,
      );
      expect(histSpec.season, DeltaSceneSeason.spring);
      expect(histSpec.weather, DeltaSceneWeather.clear);
      expect(histSpec.pose, XiaoLiPose.tea);
    });
  });

  group('U6 Rendered pixel verification (poses, seasons, weather, banner, determinism)', () {
    testWidgets('determinism, 4 Xiao Li poses, 4 Shanlan seasons, and banner repaint differ cleanly', (tester) async {
      final k = GlobalKey();

      // 1. Determinism check
      final teaSpec = resolveDeltaSceneSpec(
        selectedDate: '2026-07-15',
        now: DateTime(2026, 7, 15, 15, 0),
        isDark: false,
      );
      await tester.pumpWidget(
        _wrapScene(
          boundaryKey: k,
          style: DeltaThemeStyle.chestnut,
          isDark: false,
          spec: teaSpec,
        ),
      );
      await tester.pump();
      final tea1 = await _captureRawRgba(tester, k);
      final tea2 = await _captureRawRgba(tester, k);
      expect(tea1, equals(tea2));

      // 2. All 4 Xiao Li poses differ significantly on the same mounted instance
      final poseSpecs = {
        XiaoLiPose.sleep: resolveDeltaSceneSpec(
          selectedDate: '2026-07-15',
          now: DateTime(2026, 7, 15, 23, 0),
          isDark: false,
        ),
        XiaoLiPose.breakfast: resolveDeltaSceneSpec(
          selectedDate: '2026-07-15',
          now: DateTime(2026, 7, 15, 8, 0),
          isDark: false,
        ),
        XiaoLiPose.cycling: resolveDeltaSceneSpec(
          selectedDate: '2026-07-15',
          now: DateTime(2026, 7, 15, 15, 0),
          isDark: false,
          hasConfirmedWorkout: true,
        ),
        XiaoLiPose.tea: teaSpec,
      };
      final posePngs = <XiaoLiPose, Uint8List>{};
      for (final e in poseSpecs.entries) {
        await tester.pumpWidget(
          _wrapScene(
            boundaryKey: k,
            style: DeltaThemeStyle.chestnut,
            isDark: false,
            spec: e.value,
          ),
        );
        await tester.pump();
        posePngs[e.key] = await _captureRawRgba(tester, k);
      }
      expect(_diffPixels(posePngs[XiaoLiPose.sleep]!, posePngs[XiaoLiPose.breakfast]!), greaterThan(500));
      expect(_diffPixels(posePngs[XiaoLiPose.breakfast]!, posePngs[XiaoLiPose.cycling]!), greaterThan(500));
      expect(_diffPixels(posePngs[XiaoLiPose.cycling]!, posePngs[XiaoLiPose.tea]!), greaterThan(500));
      expect(_diffPixels(posePngs[XiaoLiPose.breakfast]!, posePngs[XiaoLiPose.tea]!), greaterThan(500));

      // 3. Banner toggle on _MeadowXiaoLiPainter actually repaints!
      await tester.pumpWidget(
        _wrapScene(
          boundaryKey: k,
          style: DeltaThemeStyle.chestnut,
          isDark: false,
          spec: poseSpecs[XiaoLiPose.cycling]!,
          banner: true,
        ),
      );
      await tester.pump();
      final bannerPng = await _captureRawRgba(tester, k);
      expect(_diffPixels(bannerPng, posePngs[XiaoLiPose.cycling]!), greaterThan(500));

      // 4. All 4 Shanlan seasons at identical noon + sunny + light differ visibly!
      final seasonPngs = <DeltaSceneSeason, Uint8List>{};
      for (final d in [
        (DeltaSceneSeason.spring, '2026-04-15'),
        (DeltaSceneSeason.summer, '2026-07-15'),
        (DeltaSceneSeason.autumn, '2026-10-15'),
        (DeltaSceneSeason.winter, '2026-01-15'),
      ]) {
        final sp = resolveDeltaSceneSpec(
          selectedDate: d.$2,
          now: DateTime(2026, 7, 15, 12, 0),
          isDark: false,
        );
        await tester.pumpWidget(
          _wrapScene(
            boundaryKey: k,
            style: DeltaThemeStyle.shanlan,
            isDark: false,
            spec: sp,
          ),
        );
        await tester.pump();
        seasonPngs[d.$1] = await _captureRawRgba(tester, k);
      }
      expect(_diffPixels(seasonPngs[DeltaSceneSeason.spring]!, seasonPngs[DeltaSceneSeason.summer]!), greaterThan(500));
      expect(_diffPixels(seasonPngs[DeltaSceneSeason.summer]!, seasonPngs[DeltaSceneSeason.autumn]!), greaterThan(500));
      expect(_diffPixels(seasonPngs[DeltaSceneSeason.autumn]!, seasonPngs[DeltaSceneSeason.winter]!), greaterThan(500));
      expect(_diffPixels(seasonPngs[DeltaSceneSeason.spring]!, seasonPngs[DeltaSceneSeason.winter]!), greaterThan(500));

      // 5. Winter clear != winter falling snow!
      final winterSnow = resolveDeltaSceneSpec(
        selectedDate: '2026-01-15',
        now: DateTime(2026, 1, 15, 12, 0),
        isDark: false,
        weather: const DailyWeather(
          date: '2026-01-15',
          wmoCode: 73,
          condition: WeatherConditions.rain,
          label: '中雪',
          updatedAt: '2026-01-15T12:00:00',
        ),
      );
      await tester.pumpWidget(
        _wrapScene(
          boundaryKey: k,
          style: DeltaThemeStyle.shanlan,
          isDark: false,
          spec: winterSnow,
        ),
      );
      await tester.pump();
      final snowPng = await _captureRawRgba(tester, k);
      expect(_diffPixels(snowPng, seasonPngs[DeltaSceneSeason.winter]!), greaterThan(500));

      // 6. Full sweep across all 4 seasons x 4 light phases x 4 weathers (clear/cloudy/rain/snow)
      for (final seasonDate in const ['2026-04-15', '2026-07-15', '2026-10-15', '2026-01-15']) {
        for (final hour in const [7, 12, 18, 22]) {
          for (final w in const [
            null,
            DailyWeather(
              date: '2026-01-15',
              condition: WeatherConditions.cloudy,
              label: '多云',
              isManual: true,
              updatedAt: '2026-01-15T12:00:00',
            ),
            DailyWeather(
              date: '2026-01-15',
              condition: WeatherConditions.rain,
              label: '雨',
              isManual: true,
              updatedAt: '2026-01-15T12:00:00',
            ),
            DailyWeather(
              date: '2026-01-15',
              wmoCode: 73,
              condition: WeatherConditions.rain,
              label: '雪',
              updatedAt: '2026-01-15T12:00:00',
            ),
          ]) {
            final scopedWeather = w == null
                ? null
                : DailyWeather(
                    date: seasonDate,
                    wmoCode: w.wmoCode,
                    condition: w.condition,
                    label: w.label,
                    isManual: w.isManual,
                    updatedAt: w.updatedAt,
                  );
            final sp = resolveDeltaSceneSpec(
              selectedDate: seasonDate,
              now: DateTime(2026, 7, 15, hour, 0),
              isDark: hour == 22,
              weather: scopedWeather,
            );
            await tester.pumpWidget(
              _wrapScene(
                boundaryKey: k,
                style: DeltaThemeStyle.shanlan,
                isDark: hour == 22,
                spec: sp,
              ),
            );
            await tester.pump();
            expect(tester.takeException(), isNull);
          }
        }
      }
    });
  });

  group('U6-C Bounded micro-motion, reduced motion, visibility & semantics', () {
    testWidgets('normal mode animates once and settles; disableAnimations renders identical calm frames; hidden tab stops cleanly', (tester) async {
      final k = GlobalKey();
      final spec = resolveDeltaSceneSpec(
        selectedDate: '2026-07-15',
        now: DateTime(2026, 7, 15, 15, 0),
        isDark: false,
      );

      // Normal animation: mid frame differs from settled frame
      await tester.pumpWidget(
        _wrapScene(
          boundaryKey: k,
          style: DeltaThemeStyle.chestnut,
          isDark: false,
          spec: spec,
          animate: true,
        ),
      );
      await tester.pump(const Duration(milliseconds: 220));
      final midPng = await _captureRawRgba(tester, k);
      await tester.pump(const Duration(milliseconds: 900));
      final endPng = await _captureRawRgba(tester, k);
      expect(_diffPixels(midPng, endPng), greaterThan(0));

      // Verify zero pending animation after settle
      expect(tester.binding.hasScheduledFrame, isFalse);

      // Reduced motion: first frame and settled frame are identical
      final k2 = GlobalKey();
      await tester.pumpWidget(
        _wrapScene(
          boundaryKey: k2,
          style: DeltaThemeStyle.chestnut,
          isDark: false,
          spec: spec,
          animate: true,
          disableAnimations: true,
        ),
      );
      await tester.pump();
      final calmStart = await _captureRawRgba(tester, k2);
      await tester.pump(const Duration(milliseconds: 300));
      final calmMid = await _captureRawRgba(tester, k2);
      expect(calmStart, equals(calmMid));

      // Hidden tab stops driving cleanly and resume does not replay
      await tester.pumpWidget(
        _wrapScene(
          boundaryKey: k2,
          style: DeltaThemeStyle.chestnut,
          isDark: false,
          spec: spec,
          animate: true,
          isVisible: false,
        ),
      );
      await tester.pump();
      final hidden1 = await _captureRawRgba(tester, k2);
      await tester.pump(const Duration(milliseconds: 300));
      final hidden2 = await _captureRawRgba(tester, k2);
      expect(hidden1, equals(hidden2));

      // App lifecycle pause/resume does not crash or throw
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.takeException(), isNull);

      // Semantics ignored on decorative scene
      final sceneFinder = find.byKey(const ValueKey('delta-scene-chestnut-light'));
      expect(
        find.ancestor(of: sceneFinder, matching: find.byType(IgnorePointer)),
        findsWidgets,
      );
      expect(
        find.ancestor(of: sceneFinder, matching: find.byType(ExcludeSemantics)),
        findsWidgets,
      );
    });

    testWidgets('HeroBand renders cleanly across 320/390/820, large text, unconfirmed budget, and large numbers', (tester) async {
      for (final spec in const [
        (Size(320, 568), 1.4, DeltaThemeStyle.shanlan, false),
        (Size(320, 568), 1.4, DeltaThemeStyle.chestnut, false),
        (Size(390, 844), 1.0, DeltaThemeStyle.chestnut, true),
        (Size(820, 660), 1.0, DeltaThemeStyle.shanlan, false),
      ]) {
        tester.view.physicalSize = spec.$1;
        tester.view.devicePixelRatio = 1;
        final palette = DeltaPalette.resolve(style: spec.$3, isDark: spec.$4);
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(
              useMaterial3: true,
              fontFamily: kAppFontFamily,
              fontFamilyFallback: kAppFontFallback,
              brightness: spec.$4 ? Brightness.dark : Brightness.light,
              extensions: [palette],
            ),
            builder: (ctx, w) => MediaQuery(
              data: MediaQuery.of(ctx).copyWith(
                textScaler: TextScaler.linear(spec.$2),
              ),
              child: w ?? const SizedBox.shrink(),
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                child: HeroBand(
                  activeDateKey: '2026-07-15',
                  today: '2026-07-15',
                  rollup: const DayRollup(intakeKcal: 12480, entryCount: 4),
                  profile: const UserProfile.unconfigured(),
                  dayTags: const [],
                  onToggleTag: (_) {},
                  nowProvider: () => DateTime(2026, 7, 15, 15, 0),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      }
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    testWidgets('night scene on light theme uses light high-contrast heroInk tokens', (tester) async {
      final palette = DeltaPalette.resolve(style: DeltaThemeStyle.chestnut, isDark: false);
      final nightTokens = DeltaSceneTokens.of(palette, isNightScene: true);
      expect(nightTokens.isDark, isTrue);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(
            useMaterial3: true,
            fontFamily: kAppFontFamily,
            fontFamilyFallback: kAppFontFallback,
            brightness: Brightness.light,
            extensions: [palette],
          ),
          home: Scaffold(
            body: HeroBand(
              activeDateKey: '2026-07-15',
              today: '2026-07-15',
              rollup: const DayRollup(intakeKcal: 1056, entryCount: 1),
              profile: const UserProfile.unconfigured(),
              dayTags: const [],
              onToggleTag: (_) {},
              nowProvider: () => DateTime(2026, 7, 15, 23, 15),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final dateText = tester.widget<Text>(find.textContaining('7月15日').first);
      expect(dateText.style?.color, equals(nightTokens.heroInk));
      expect(dateText.style!.color!.computeLuminance(), greaterThan(0.7));
      expect(tester.takeException(), isNull);
    });

    testWidgets('shanlan dark mode clearly distinguishes day, dusk, and night', (tester) async {
      final k = GlobalKey();
      Future<Uint8List> shot(int hour) async {
        await tester.pumpWidget(
          _wrapScene(
            boundaryKey: k,
            style: DeltaThemeStyle.shanlan,
            isDark: true,
            spec: resolveDeltaSceneSpec(
              selectedDate: '2026-07-15',
              now: DateTime(2026, 7, 15, hour),
              isDark: true,
            ),
          ),
        );
        await tester.pumpAndSettle();
        return _captureRawRgba(tester, k);
      }

      final noon = await shot(12);
      final dusk = await shot(18);
      final night = await shot(21);
      expect(_diffPixels(noon, dusk), greaterThan(1000));
      expect(_diffPixels(dusk, night), greaterThan(1000));
      expect(_diffPixels(noon, night), greaterThan(1000));
    });

    testWidgets('date switch with confirmed, pending, and deleted workout updates pose accurately', (tester) async {
      const profile = UserProfile.unconfigured();
      final nowAfternoon = DateTime(2026, 7, 15, 15, 0);
      final confirmedWorkout = EntryItem(
        id: 1,
        occurredDate: '2026-07-14',
        occurredAt: '2026-07-14T15:00:00',
        kind: EntryKinds.workout,
        rawText: '骑行',
        mediaUrls: const [],
        summary: '骑行',
        payload: const {'active_kcal': 240},
        aiComment: '',
        status: EntryStatuses.confirmed,
        createdAt: '2026-07-14T15:00:00',
        updatedAt: '2026-07-14T15:00:00',
      );
      final pendingWorkout = EntryItem(
        id: 2,
        occurredDate: '2026-07-15',
        occurredAt: '2026-07-15T15:00:00',
        kind: EntryKinds.workout,
        rawText: '跑步',
        mediaUrls: const [],
        summary: '跑步',
        payload: const {'active_kcal': 200},
        aiComment: '',
        status: EntryStatuses.draft,
        createdAt: '2026-07-15T15:00:00',
        updatedAt: '2026-07-15T15:00:00',
      );

      final rollupsWithBoth = computeDailyRollups(
        [confirmedWorkout, pendingWorkout],
        profile: profile,
      );
      final specConfirmed = resolveDeltaSceneSpec(
        selectedDate: '2026-07-14',
        now: nowAfternoon,
        isDark: false,
        hasConfirmedWorkout: rollupsWithBoth['2026-07-14']?.workoutEntry != null,
      );
      final specPending = resolveDeltaSceneSpec(
        selectedDate: '2026-07-15',
        now: nowAfternoon,
        isDark: false,
        hasConfirmedWorkout: rollupsWithBoth['2026-07-15']?.workoutEntry != null,
      );
      expect(specConfirmed.pose, XiaoLiPose.cycling);
      expect(specPending.pose, XiaoLiPose.tea);

      final rollupsAfterDelete = computeDailyRollups(
        [pendingWorkout],
        profile: profile,
      );
      final specAfterDelete = resolveDeltaSceneSpec(
        selectedDate: '2026-07-14',
        now: nowAfternoon,
        isDark: false,
        hasConfirmedWorkout: rollupsAfterDelete['2026-07-14']?.workoutEntry != null,
      );
      expect(specAfterDelete.pose, XiaoLiPose.tea);
    });

    testWidgets('reduced motion same-day resume updates static frame without crashing', (tester) async {
      sqfliteFfiInit();
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      final tmp = Directory.systemTemp.createTempSync('u6_rm_resume_');
      final db = (await tester.runAsync(
        () => AppDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi),
      ))!;
      final media = MediaStore(tmp);
      addTearDown(() async {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        await tester.runAsync(() => db.db.close());
        tmp.deleteSync(recursive: true);
      });

      var hour = 9;
      final palette = DeltaPalette.resolve(style: DeltaThemeStyle.chestnut, isDark: false);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: [palette]),
          builder: (ctx, w) => MediaQuery(
            data: MediaQuery.of(ctx).copyWith(disableAnimations: true),
            child: w ?? const SizedBox.shrink(),
          ),
          home: Scaffold(
            body: TimelinePage(
              db: db,
              media: media,
              entries: const [],
              profile: const UserProfile.unconfigured(),
              dailyPoemEnabled: false,
              filterKind: 'all',
              onFilterKindChanged: (_) {},
              selectedDate: '2026-07-15',
              onSelectDate: (_) {},
              calendarMonth: DateTime(2026, 7),
              onChangeCalendarMonth: (_) {},
              highlightedEntryId: null,
              jumpSequence: 0,
              openComposerSignal: 0,
              onRefresh: () async {},
              onToast: (_) {},
              todayProvider: () => '2026-07-15',
              nowProvider: () => DateTime(2026, 7, 15, hour, 59),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(
        tester.widget<DeltaSceneBackdrop>(find.byType(DeltaSceneBackdrop).first).sceneSpec!.pose,
        XiaoLiPose.breakfast,
      );

      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await tester.pump();
      hour = 15;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(
        tester.widget<DeltaSceneBackdrop>(find.byType(DeltaSceneBackdrop).first).sceneSpec!.pose,
        XiaoLiPose.tea,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('Lite 320x568 at 1.4x keeps body copy scrollable above floating input dock', (tester) async {
      sqfliteFfiInit();
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      final tmp = Directory.systemTemp.createTempSync('u6_lite_scroll_');
      final db = (await tester.runAsync(
        () => AppDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi),
      ))!;
      final media = MediaStore(tmp);
      addTearDown(() async {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
        await tester.runAsync(() => db.db.close());
        tmp.deleteSync(recursive: true);
      });

      final palette = DeltaPalette.resolve(style: DeltaThemeStyle.chestnut, isDark: false);
      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: [palette]),
          builder: (ctx, w) => MediaQuery(
            data: MediaQuery.of(ctx).copyWith(textScaler: const TextScaler.linear(1.4)),
            child: w ?? const SizedBox.shrink(),
          ),
          home: Scaffold(
            body: LiteTodayPage(
              db: db,
              media: media,
              entries: const [],
              profile: const UserProfile.unconfigured(),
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
        ),
      );
      await tester.pumpAndSettle();
      final list = find.byType(ListView).first;
      await tester.drag(list, const Offset(0, -320));
      await tester.pumpAndSettle();
      final scrollable = tester.state<ScrollableState>(
        find.descendant(of: list, matching: find.byType(Scrollable)).first,
      );
      expect(scrollable.position.pixels, greaterThan(0));
      expect(tester.takeException(), isNull);
    });
  });
}
