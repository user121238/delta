import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/models/voice_persona.dart';
import 'package:delta_mobile/ui/lite/lite_trends_page.dart';
import 'package:delta_mobile/ui/trends_page.dart';
import 'package:delta_mobile/ui/widgets/delta_nav_bar.dart';
import 'package:delta_mobile/ui/widgets/delta_trends_widgets.dart';
import 'package:delta_mobile/ui/widgets/shared_widgets.dart';

Future<void> _loadFonts() async {
  for (final family in ['MiSans', 'Inter', 'JetBrainsMonoDigits']) {
    final loader = FontLoader(family);
    for (final weight
        in family == 'MiSans'
            ? ['Regular', 'Semibold']
            : ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      loader.addFont(rootBundle.load('assets/fonts/$family-$weight.ttf'));
    }
    await loader.load();
  }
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

const profile = UserProfile(
  targetWeightJin: 132,
  targetWeightConfirmed: true,
  dailyCalorieBudget: 1800,
  budgetConfirmed: true,
  exerciseBonusRatio: 0.5,
);
const today = DailySummary(
  date: '2026-12-26',
  intakeKcal: 2000,
  proteinG: 80,
  carbsG: 120,
  fatG: 60,
  workoutKcal: 202,
  budgetKcal: 1901,
  remainingKcal: -99,
  weightJin: 130,
  movingAvg7Jin: null,
  hasHighSodium: false,
  draftCount: 0,
);
const points = [
  WeightPoint(date: '2026-12-17', weightJin: 140, movingAvg7Jin: null),
  WeightPoint(date: '2026-12-18', weightJin: 138, movingAvg7Jin: null),
  WeightPoint(date: '2026-12-26', weightJin: 130, movingAvg7Jin: null),
];
final chart = find.byKey(const ValueKey('delta-weight-chart-gesture'));
String selected(WidgetTester t) => t
    .widget<Text>(find.byKey(const ValueKey('trend-selected-date-label')))
    .data!;
Future<void> showPage(
  WidgetTester t, {
  bool lite = false,
  double width = 390,
  List<WeightPoint> pts = points,
  DeltaPalette palette = DeltaPalette.chestnutLight,
}) async {
  final size = Size(width, width == 320 ? 568 : 844);
  t.view.physicalSize = size;
  t.view.devicePixelRatio = 1;
  addTearDown(() {
    t.view.resetPhysicalSize();
    t.view.resetDevicePixelRatio();
  });
  final snap = TrendsSnapshot(
    today: today,
    weightPoints: pts,
    calorieDays: [
      for (var i = 13; i <= 26; i++)
        CalorieDay(
          date: '2026-12-$i',
          intakeKcal: 2000,
          workoutKcal: 202,
          budgetKcal: 1901,
        ),
    ],
  );
  await t.pumpWidget(
    _wrap(
      palette: palette,
      size: size,
      textScale: width == 320 ? 1.4 : 1,
      bottomInset: width == 320 ? 34 : 0,
      child: lite
          ? LiteTrendsPage(
              trends: snap,
              entries: const [],
              profile: profile,
              voiceStyle: VoiceStyle.buddy,
              onVoiceStyleChanged: (_) {},
              onOpenAsk: () {},
              onWindowDaysChanged: (_) {},
            )
          : TrendsPage(
              trends: snap,
              profile: profile,
              targetWeightJin: 132,
              onWindowDaysChanged: (_) {},
              onOpenReview: () {},
              onOpenAppearance: () {},
            ),
    ),
  );
  await t.pumpAndSettle();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(_loadFonts);
  testWidgets(
    'R1.1 last intent 90 -> 14 -> 30 while initial 30 still displayed',
    (t) async {
      final requests = <int>[];
      await t.pumpWidget(
        _wrap(
          size: const Size(390, 844),
          palette: DeltaPalette.chestnutLight,
          child: StatefulBuilder(
            builder: (_, refresh) => DeltaTrendsWindowSelector(
              windowDays: 30,
              loading: requests.isNotEmpty,
              onChanged: (v) => refresh(() => requests.add(v)),
            ),
          ),
        ),
      );
      for (final n in [90, 14, 30]) {
        await t.tap(find.byKey(ValueKey('trend-window-$n')));
        await t.pump();
      }
      debugPrint('requested=$requests');
      expect(requests.last, 30);
    },
  );
  testWidgets('R1.2 history above target must not borrow latest success badge', (
    t,
  ) async {
    await showPage(t);
    expect(find.text('已达标'), findsOneWidget);
    await t.tapAt(t.getRect(chart).centerLeft + const Offset(38, 0));
    await t.pumpAndSettle();
    expect(selected(t), '12月17日');
    expect(find.text('140.0 斤'), findsOneWidget);
    debugPrint(
      'selected=${selected(t)} 140 vs 132; 已达标=${find.text("已达标").evaluate().length}',
    );
    expect(
      find.descendant(
        of: find.byType(DeltaWeightTrendCard),
        matching: find.text('已达标'),
      ),
      findsNothing,
    );
  });
  testWidgets('R1.3 realistic 180 jin vs 120 target readable Y axis', (
    t,
  ) async {
    final geom = DeltaWeightChartGeometry(
      points: const [
        WeightPoint(date: '2026-12-26', weightJin: 180, movingAvg7Jin: null),
      ],
      confirmedTargetJin: 120,
      size: const Size(320, 166),
      useKg: false,
    );
    final gap = geom.plotHeight / (geom.yTicks.length - 1);
    debugPrint('ticks=${geom.yTicks.length} spacing=$gap font=11');
    expect(gap, greaterThanOrEqualTo(11));
  });
  for (final lite in [false, true]) {
    testWidgets(
      'R1.4 vertical list scroll must not pin touched point lite=$lite',
      (t) async {
        await showPage(t, lite: lite);
        final before = selected(t);
        final rect = t.getRect(chart);
        final finger = await t.startGesture(
          rect.centerLeft + const Offset(38, 0),
        );
        await t.pump(const Duration(milliseconds: 180));
        await finger.moveBy(const Offset(0, -34));
        await t.pump();
        await finger.moveBy(const Offset(0, -45));
        await t.pump(const Duration(milliseconds: 120));
        await finger.up();
        await t.pumpAndSettle();
        debugPrint(
          'before=$before after=${selected(t)} scrolled=${rect.top - t.getRect(chart).top}',
        );
        expect(t.getRect(chart).top, lessThan(rect.top));
        expect(selected(t), before);
      },
    );
    testWidgets(
      'R1.5 actual horizontal drag, insert, switch theme and delete lite=$lite',
      (t) async {
        await showPage(t, lite: lite);
        final rect = t.getRect(chart);
        final finger = await t.startGesture(
          rect.centerRight - const Offset(14, 0),
        );
        await finger.moveBy(const Offset(-40, 0));
        await t.pump();
        await finger.moveTo(
          rect.centerLeft + Offset(38 + (rect.width - 52) / 9, 0),
        );
        await t.pump();
        await finger.up();
        await t.pumpAndSettle();
        expect(selected(t), '12月18日');
        await showPage(
          t,
          lite: lite,
          palette: DeltaPalette.shanlanDark,
          pts: [
            const WeightPoint(
              date: '2026-12-15',
              weightJin: 141,
              movingAvg7Jin: null,
            ),
            ...points,
          ],
        );
        expect(selected(t), '12月18日');
        await showPage(t, lite: lite, pts: [points.first, points.last]);
        expect(selected(t), '12月17日');
      },
    );
  }
  for (final w in [320.0, 390.0]) {
    testWidgets(
      'R1.6 14-day calorie tap size, actual scroll, selected balance width=$w',
      (t) async {
        await showPage(t, width: w);
        final button = find.byKey(
          const ValueKey('full-calorie-bar-2026-12-13'),
        );
        await t.scrollUntilVisible(
          button,
          240,
          scrollable: find.byType(Scrollable).first,
        );
        await t.pumpAndSettle();
        await t.ensureVisible(button);
        await t.pumpAndSettle();
        final size = t.getSize(button);
        await t.tap(button);
        await t.pumpAndSettle();
        final label = t
            .widget<Text>(
              find.byKey(const ValueKey('full-calorie-selected-summary')),
            )
            .data!;
        debugPrint('button=$size detail=$label');
        expect(label, contains('12-13'));
        expect(label, contains('超出 99'));
        expect(size.width, greaterThanOrEqualTo(44));
      },
    );
  }
  testWidgets('R1.7 sparse lite date axis must not put day 2 at 50 percent', (
    t,
  ) async {
    await showPage(t, lite: true);
    final rect = t.getRect(chart);
    final label = find.text('12/18');
    if (label.evaluate().isEmpty) {
      expect(find.text('12/17'), findsWidgets);
      expect(find.text('12/26'), findsWidgets);
      return;
    }
    final tick = t.getCenter(label).dx;
    final pt = rect.left + 38 + (rect.width - 52) / 9;
    debugPrint('sparse tick=$tick plotted=$pt');
    expect(tick, closeTo(pt, 12));
  });
  testWidgets('R1.8 partial historical day discloses estimate', (t) async {
    await showPage(t);
    final bar = find.byKey(const ValueKey('full-calorie-bar-2026-12-13'));
    await t.scrollUntilVisible(
      bar,
      240,
      scrollable: find.byType(Scrollable).first,
    );
    await t.pumpAndSettle();
    await t.ensureVisible(bar);
    await t.pumpAndSettle();
    await t.tap(bar);
    await t.pumpAndSettle();
    final label = t
        .widget<Text>(
          find.byKey(const ValueKey('full-calorie-selected-summary')),
        )
        .data!;
    final data = t
        .widget<TrendsPage>(find.byType(TrendsPage))
        .trends
        .calorieDays
        .first
        .resolveEnergy(profile);
    debugPrint('status=${data.dietStatus} detail=$label');
    expect(data.dietStatus, DailyDietStatus.partial);
    expect(label, contains('12-13'));
    expect(label, contains('超出 99'));
    expect(label, matches(RegExp('估算|估计|部分记录|未结算|未记完')));
  });
}
