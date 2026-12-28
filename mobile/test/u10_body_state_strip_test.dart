import 'dart:io';
import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/ui/settings/body_tags_page.dart';
import 'package:delta_mobile/ui/timeline/hero_band.dart';
import 'package:delta_mobile/ui/timeline/timeline_models.dart';
import 'package:delta_mobile/ui/widgets/delta_body_state_strip.dart';
import 'package:delta_mobile/ui/widgets/shared_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Widget _wrap(
  DeltaPalette palette,
  Widget child, {
  Size size = const Size(390, 844),
  double textScale = 1.0,
}) {
  setDeltaPalette(style: palette.style, isDark: palette.isDark);
  return MaterialApp(
    theme: ThemeData(
      brightness: palette.isDark ? Brightness.dark : Brightness.light,
      useMaterial3: true,
      extensions: [palette],
    ),
    builder: (context, inner) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        size: size,
        textScaler: TextScaler.linear(textScale),
      ),
      child: inner ?? const SizedBox.shrink(),
    ),
    home: DeltaPrefsScope(
      themeStyle: palette.style,
      isDark: palette.isDark,
      weightUnit: 'jin',
      fontScale: 1.0,
      child: Scaffold(body: child),
    ),
  );
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  testWidgets('DeltaBodyStateStrip meets 44x44 targets and exposes semantics',
      (tester) async {
    final toggled = <String>[];
    var managed = false;

    await tester.pumpWidget(
      _wrap(
        DeltaPalette.shanlanLight,
        DeltaBodyStateStrip(
          dayTags: const ['晚睡'],
          tagOptions: kBodyStateTags,
          onToggleTag: toggled.add,
          onManageTags: () => managed = true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('状态'), findsOneWidget);
    for (final tag in kBodyStateTags) {
      final sz = tester.getSize(find.byKey(ValueKey('body-state-chip-$tag')));
      expect(sz.width, greaterThanOrEqualTo(44.0), reason: '$tag width');
      expect(sz.height, greaterThanOrEqualTo(44.0), reason: '$tag height');
    }
    final manageSz =
        tester.getSize(find.byKey(const ValueKey('manage-body-tags-btn')));
    expect(manageSz.width, greaterThanOrEqualTo(44.0));
    expect(manageSz.height, greaterThanOrEqualTo(44.0));

    // Active fluctuation hint for 晚睡
    expect(find.text('明早秤面可能因此波动'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('body-state-chip-酸痛')));
    await tester.tap(find.byKey(const ValueKey('manage-body-tags-btn')));
    await tester.pumpAndSettle();
    expect(toggled, ['酸痛']);
    expect(managed, isTrue);
  });

  testWidgets('High-sodium meal offers one-tap sync hint and clears after sync',
      (tester) async {
    var tags = <String>[];

    await tester.pumpWidget(
      StatefulBuilder(
        builder: (context, setState) => _wrap(
          DeltaPalette.chestnutDark,
          DeltaBodyStateStrip(
            dayTags: tags,
            tagOptions: kBodyStateTags,
            hasHighSodiumMeal: true,
            isToday: true,
            onToggleTag: (t) => setState(() {
              if (tags.contains(t)) {
                tags = List<String>.from(tags)..remove(t);
              } else {
                tags = [...tags, t];
              }
            }),
          ),
          size: const Size(320, 700),
          textScale: 1.45,
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    final syncHint = find.byKey(const ValueKey('body-state-sync-hint'));
    expect(syncHint, findsOneWidget);
    await tester.tap(syncHint);
    await tester.pumpAndSettle();

    expect(tags, ['高钠']);
    expect(syncHint, findsNothing);
    expect(find.text('明早秤面可能因此波动'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Soreness-only hint and empty state render cleanly',
      (tester) async {
    await tester.pumpWidget(
      _wrap(
        DeltaPalette.shanlanDark,
        DeltaBodyStateStrip(
          dayTags: const [],
          tagOptions: kBodyStateTags,
          onToggleTag: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('明早秤面可能因此波动'), findsNothing);
    expect(find.text('恢复期体重可能短暂浮升'), findsNothing);

    await tester.pumpWidget(
      _wrap(
        DeltaPalette.shanlanDark,
        DeltaBodyStateStrip(
          dayTags: const ['酸痛'],
          tagOptions: kBodyStateTags,
          onToggleTag: (_) {},
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('恢复期体重可能短暂浮升'), findsOneWidget);
  });

  testWidgets('HeroBand renders upgraded strip with hint without overflow',
      (tester) async {
    var managed = false;
    final rollup = DayRollup(
      intakeKcal: 800,
      hasHighSodiumMeal: true,
      energy: DailyEnergySummary.fromTotals(
        date: '2026-12-28',
        baseBudgetKcal: 1800,
        exerciseBonusRatio: 0.5,
        workoutKcal: 0,
        knownIntakeKcal: 800,
        confirmedMealCount: 1,
        hasConfirmedMeal: true,
      ),
    );

    await tester.pumpWidget(
      _wrap(
        DeltaPalette.shanlanLight,
        Builder(
          builder: (ctx) => SizedBox(
            height: HeroBand.preferredHeight(
              ctx,
              hasWeight: false,
              showDietAction: true,
              hasBodyStateHint: true,
            ),
            child: HeroBand(
              activeDateKey: '2026-12-28',
              today: '2026-12-28',
              rollup: rollup,
              profile: const UserProfile(
                dailyCalorieBudget: 1800,
                budgetConfirmed: true,
              ),
              dayTags: const [],
              onToggleTag: (_) {},
              onManageTags: () => managed = true,
            ),
          ),
        ),
        size: const Size(320, 800),
        textScale: 1.4,
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const ValueKey('body-state-sync-hint')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('manage-body-tags-btn')));
    await tester.pumpAndSettle();
    expect(managed, isTrue);
  });

  testWidgets('BodyTagsSubPage uses dual theme and 44x44 row action buttons',
      (tester) async {
    final tmp = Directory.systemTemp.createTempSync('delta_u10_tags_');
    final db = await tester.runAsync(() => AppDb.openAt(p.join(tmp.path, 'delta.db')));
    expect(db, isNotNull);
    addTearDown(() async {
      await tester.runAsync(() => db!.db.close());
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    await tester.pumpWidget(
      _wrap(
        DeltaPalette.shanlanDark,
        BodyTagsSubPage(
          db: db!,
          initialOptions: kBodyStateTags,
          onSaved: () {},
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('晚睡'), findsOneWidget);
    final editSz = tester.getSize(find.byTooltip('编辑').first);
    final delSz = tester.getSize(find.byTooltip('删除').first);
    expect(editSz.width, greaterThanOrEqualTo(44.0));
    expect(editSz.height, greaterThanOrEqualTo(44.0));
    expect(delSz.width, greaterThanOrEqualTo(44.0));
    expect(delSz.height, greaterThanOrEqualTo(44.0));
  });
}
