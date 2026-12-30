import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/data/media_store.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/models/voice_persona.dart';
import 'package:delta_mobile/ui/timeline_page.dart';
import 'package:delta_mobile/ui/lite/lite_today_page.dart';
import 'package:delta_mobile/ui/widgets/delta_scene_backdrop.dart';
import 'package:delta_mobile/ui/widgets/shared_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class Counter extends CustomPainter {
  final CustomPainter source;
  int calls = 0;
  Counter(this.source);
  @override
  void paint(Canvas c, Size s) {
    calls++;
    source.paint(c, s);
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

const date = '2026-07-15';
Widget scene(
  DeltaThemeStyle style, {
  bool dark = false,
  int hour = 12,
  bool animate = false,
}) => MaterialApp(
  home: Center(
    child: SizedBox(
      width: 390,
      height: 320,
      child: DeltaSceneBackdrop(
        style: style,
        isDark: dark,
        sceneSpec: resolveDeltaSceneSpec(
          selectedDate: date,
          now: DateTime(2026, 7, 15, hour),
          isDark: dark,
        ),
        animate: animate,
        preferVector: true,
      ),
    ),
  ),
);
Finder get basePaint => find
    .descendant(
      of: find.byType(DeltaSceneBackdrop),
      matching: find.byWidgetPredicate(
        (w) => w is CustomPaint && w.painter != null,
      ),
    )
    .first;
Future<Uint8List> pixels(WidgetTester t) async {
  final boundary = t.renderObject<RenderRepaintBoundary>(
    find
        .descendant(
          of: find.byType(DeltaSceneBackdrop),
          matching: find.byType(RepaintBoundary),
        )
        .first,
  );
  final img = (await t.runAsync(() => boundary.toImage()))!;
  final bytes = (await t.runAsync(
    () => img.toByteData(format: ui.ImageByteFormat.rawRgba),
  ))!;
  img.dispose();
  return bytes.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  testWidgets('ridge meets lake', (t) async {
    await t.pumpWidget(scene(DeltaThemeStyle.shanlan));
    await t.pumpAndSettle();
    final canvas = TestRecordingCanvas();
    final painter = t.widget<CustomPaint>(basePaint).painter!;
    painter.paint(canvas, t.getSize(basePaint));
    final ops = canvas.invocations.map((x) => x.invocation).toList();
    final clip = ops.indexWhere((x) => x.memberName == #clipRect);
    expect(clip, greaterThan(-1));
    final water = (ops[clip].positionalArguments.first as Rect).top;
    double offset = 0, scale = 1;
    int drawn = 0;
    for (final op in ops.skip(clip + 1)) {
      final a = op.positionalArguments;
      if (op.memberName == #translate) offset += scale * (a[1] as num);
      if (op.memberName == #scale) scale *= ((a[1] ?? a[0]) as num);
      if (op.memberName == #drawPath && scale < 0) {
        drawn++;
        final b = (a[0] as Path).getBounds();
        debugPrint(
          'ridge $drawn mapped bounds: ${offset + scale * b.bottom}..${offset + scale * b.top}',
        );
      }
      if (op.memberName == #restore && drawn > 0) break;
    }
    expect(drawn, 3);
    final mapped = offset + water * scale;
    debugPrint('water=$water reflected=$mapped scale=$scale');
    expect(mapped, closeTo(water, 1));
  });
  for (final style in [DeltaThemeStyle.shanlan, DeltaThemeStyle.chestnut]) {
    testWidgets('static paint during animation $style', (t) async {
      await t.pumpWidget(scene(style, hour: 15, animate: true));
      final render = t.renderObject<RenderCustomPaint>(basePaint);
      final probe = Counter(render.painter!);
      render.painter = probe;
      await t.pump();
      final initial = probe.calls;
      expect(initial, greaterThan(0));
      final first = await pixels(t);
      for (int i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 90));
      }
      final mid = await pixels(t);
      expect(mid, isNot(equals(first)));
      final n = probe.calls - initial;
      debugPrint('$style static repaints during 5 frames=$n');
      await t.pumpAndSettle();
      expect(n, 0);
    });
  }
  for (final dark in [false, true]) {
    testWidgets('chestnut lighting dark=$dark', (t) async {
      Future<Uint8List> shot(int hour) async {
        await t.pumpWidget(
          scene(DeltaThemeStyle.chestnut, dark: dark, hour: hour),
        );
        await t.pumpAndSettle();
        return pixels(t);
      }

      final noon = await shot(12);
      final dusk = await shot(18);
      final night = await shot(21);
      int diff(Uint8List a, Uint8List b) {
        int n = 0;
        for (int j = 0; j < a.length; j += 4) {
          if (a[j] != b[j] || a[j + 1] != b[j + 1] || a[j + 2] != b[j + 2]) n++;
        }
        return n;
      }

      final diffs = [diff(noon, dusk), diff(dusk, night)];
      debugPrint('dark=$dark changed pixels noon/dusk,dusk/night=$diffs');
      expect(diffs, everyElement(greaterThan(0)));
    });
  }
  for (final lite in [false, true]) {
    testWidgets('same-day resume lite=$lite', (t) async {
      t.view.physicalSize = const Size(390, 844);
      t.view.devicePixelRatio = 1;
      final tmp = Directory.systemTemp.createTempSync('u6_clock_');
      final db = (await t.runAsync(
        () => AppDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi),
      ))!;
      final media = MediaStore(tmp);
      addTearDown(() async {
        t.view.resetDevicePixelRatio();
        t.view.resetPhysicalSize();
        await t.runAsync(() => db.db.close());
        tmp.deleteSync(recursive: true);
      });
      int hour = 9;
      DateTime now() => DateTime(2026, 7, 15, hour, 59);
      const profile = UserProfile.unconfigured();
      Widget page() => lite
          ? LiteTodayPage(
              db: db,
              media: media,
              entries: const [],
              profile: profile,
              bodyTags: const {},
              bodyTagOptions: kBodyStateTags,
              dailyWeather: const {},
              dailyPoemEnabled: false,
              selectedDate: date,
              onSelectDate: (_) {},
              calendarMonth: DateTime(2026, 7),
              onChangeCalendarMonth: (_) {},
              voiceStyle: VoiceStyle.buddy,
              onVoiceStyleChanged: (_) {},
              onOpenAsk: () {},
              onRefresh: () async {},
              onToast: (_) {},
              todayProvider: () => date,
              nowProvider: now,
            )
          : TimelinePage(
              db: db,
              media: media,
              entries: const [],
              profile: profile,
              dailyPoemEnabled: false,
              filterKind: 'all',
              onFilterKindChanged: (_) {},
              selectedDate: date,
              onSelectDate: (_) {},
              calendarMonth: DateTime(2026, 7),
              onChangeCalendarMonth: (_) {},
              highlightedEntryId: null,
              jumpSequence: 0,
              openComposerSignal: 0,
              onRefresh: () async {},
              onToast: (_) {},
              todayProvider: () => date,
              nowProvider: now,
            );
      final palette = DeltaPalette.resolve(
        style: DeltaThemeStyle.chestnut,
        isDark: false,
      );
      Future<void> mount() async {
        await t.pumpWidget(
          MaterialApp(
            theme: ThemeData(extensions: [palette]),
            home: Scaffold(body: page()),
          ),
        );
        await t.pumpAndSettle();
      }

      XiaoLiPose pose() => t
          .widget<DeltaSceneBackdrop>(find.byType(DeltaSceneBackdrop).first)
          .sceneSpec!
          .pose;
      await mount();
      expect(pose(), XiaoLiPose.breakfast);
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      await t.pump();
      hour = 15;
      t.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await t.pumpAndSettle();
      final resumed = pose();
      await mount();
      final rebuilt = pose();
      debugPrint(
        'lite=$lite 09:59 breakfast -> 15:59 resume=$resumed forced rebuild=$rebuilt',
      );
      expect(rebuilt, XiaoLiPose.tea);
      expect(resumed, XiaoLiPose.tea);
    });
  }
}
