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
              windowDays: pts.first.date.startsWith('2025') ? 3650 : 30,
              onWindowDaysChanged: (_) {},
            )
          : TrendsPage(
              trends: snap,
              profile: profile,
              targetWeightJin: 132,
              windowDays: pts.first.date.startsWith('2025') ? 3650 : 30,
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
  for (final width in [320.0, 390.0]) {
    testWidgets(
      'R2.A initial selected day is visible before any horizontal gesture width=$width',
      (t) async {
        await showPage(t, width: width);
        final summary = find.byKey(
          const ValueKey('full-calorie-selected-summary'),
        );
        final last = find.byKey(const ValueKey('full-calorie-bar-2026-12-26'));
        final first = find.byKey(const ValueKey('full-calorie-bar-2026-12-13'));
        await t.scrollUntilVisible(
          summary,
          200,
          scrollable: find.byType(Scrollable).first,
        );
        await t.ensureVisible(summary);
        await t.pumpAndSettle();
        final view = find
            .ancestor(of: last, matching: find.byType(SingleChildScrollView))
            .first;
        final box = t.getRect(view);
        final label = t.widget<Text>(summary).data!;
        final start = t.getRect(last);
        debugPrint(
          'width=$width summary=$label viewport=$box last=$start firstHit=${first.hitTestable().evaluate().length}',
        );
        expect(label, contains('12-26'));
        expect(start.left, greaterThanOrEqualTo(box.left - 0.01));
        expect(start.right, lessThanOrEqualTo(box.right + 0.01));
      },
    );
    testWidgets('R2.B reach first and last by horizontal drag width=$width', (
      t,
    ) async {
      await showPage(t, width: width);
      final summary = find.byKey(
        const ValueKey('full-calorie-selected-summary'),
      );
      final last = find.byKey(const ValueKey('full-calorie-bar-2026-12-26'));
      final first = find.byKey(const ValueKey('full-calorie-bar-2026-12-13'));
      await t.scrollUntilVisible(
        summary,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await t.ensureVisible(summary);
      await t.pumpAndSettle();
      final view = find
          .ancestor(of: last, matching: find.byType(SingleChildScrollView))
          .first;
      for (final item in [(first, 500.0, '12-13'), (last, -500.0, '12-26')]) {
        await t.drag(view, Offset(item.$2, 0));
        await t.pumpAndSettle();
        expect(item.$1.hitTestable(), findsOneWidget);
        await t.tap(item.$1);
        await t.pumpAndSettle();
        expect(t.widget<Text>(summary).data, contains(item.$3));
      }
    });
    for (final lite in [false, true]) {
      testWidgets(
        'R2.C scaled date text fits its clipping stack width=$width lite=$lite',
        (t) async {
          await showPage(
            t,
            width: width,
            lite: lite,
            pts: const [
              WeightPoint(
                date: '2025-12-28',
                weightJin: 140,
                movingAvg7Jin: null,
              ),
              WeightPoint(
                date: '2026-12-26',
                weightJin: 130,
                movingAvg7Jin: null,
              ),
            ],
          );
          await t.ensureVisible(chart);
          await t.pumpAndSettle();
          final tick = find
              .descendant(
                of: find.byType(DeltaWeightTrendCard),
                matching: find.text('26/12/26'),
              )
              .first;
          final axis = find
              .ancestor(of: tick, matching: find.byType(Stack))
              .first;
          final label = t.getRect(tick);
          final box = t.getRect(axis);
          debugPrint(
            'width=$width lite=$lite tick=$label stack=$box clip=${t.widget<Stack>(axis).clipBehavior}',
          );
          expect(label.right, lessThanOrEqualTo(box.right + 0.01));
          expect(label.bottom, lessThanOrEqualTo(box.bottom + 0.01));
        },
      );
    }
  }
}
