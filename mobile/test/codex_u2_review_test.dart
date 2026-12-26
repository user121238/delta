import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/data/media_store.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/models/voice_persona.dart';
import 'package:delta_mobile/ui/lite/lite_today_page.dart';
import 'package:delta_mobile/ui/timeline_page.dart';
import 'package:delta_mobile/ui/widgets/shared_widgets.dart';
import 'package:delta_mobile/ui/widgets/delta_nav_bar.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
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
  });
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  const today = '2026-12-26', past = '2026-12-25';
  Future<void> pump(
    WidgetTester tester,
    bool lite, {
    String date = today,
    double w = 390,
    double scale = 1,
    bool chestnut = true,
    int count = 1,
  }) async {
    final db = (await tester.runAsync(
      () => AppDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi),
    ))!;
    final tmp = Directory.systemTemp.createTempSync('u2review_');
    addTearDown(() async {
      await tester.runAsync(db.db.close);
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });
    final size = Size(
      w,
      w == 320
          ? 568
          : w == 820
          ? 660
          : 844,
    );
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    final media = MediaStore(tmp);
    final entries = [
      for (int i = 0; i < count; i++)
        EntryItem(
          id: i + 1,
          occurredDate: date,
          occurredAt: date + 'T07:30:00',
          kind: EntryKinds.meal,
          rawText: '早餐',
          summary: '早餐记录 $i',
          mediaUrls: const [],
          payload: const {'kcal': 300, 'protein_g': 20.0},
          aiComment: '',
          status: EntryStatuses.confirmed,
          createdAt: date + 'T07:30:00',
        ),
    ];
    const profile = UserProfile(
      dailyCalorieBudget: 1800,
      budgetConfirmed: true,
    );
    final child = lite
        ? LiteTodayPage(
            db: db,
            media: media,
            entries: entries,
            profile: profile,
            bodyTags: const {},
            bodyTagOptions: kBodyStateTags,
            dailyWeather: const {},
            dailyPoemEnabled: false,
            selectedDate: date,
            onSelectDate: (_) {},
            calendarMonth: DateTime(2026, 12),
            onChangeCalendarMonth: (_) {},
            voiceStyle: VoiceStyle.buddy,
            onVoiceStyleChanged: (_) {},
            onOpenAsk: () {},
            onOpenAppearance: () {},
            onRefresh: () async {},
            onToast: (_) {},
            todayProvider: () => today,
          )
        : TimelinePage(
            db: db,
            media: media,
            entries: entries,
            profile: profile,
            filterKind: 'all',
            onFilterKindChanged: (_) {},
            selectedDate: date,
            onSelectDate: (_) {},
            calendarMonth: DateTime(2026, 12),
            onChangeCalendarMonth: (_) {},
            highlightedEntryId: null,
            jumpSequence: 0,
            openComposerSignal: 0,
            onRefresh: () async {},
            onToast: (_) {},
            todayProvider: () => today,
            onOpenAppearance: () {},
            onOpenSearch: () {},
          );
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(
          fontFamily: kAppFontFamily,
          fontFamilyFallback: kAppFontFallback,
          useMaterial3: true,
          extensions: [
            chestnut ? DeltaPalette.chestnutLight : DeltaPalette.shanlanLight,
          ],
        ),
        builder: (context, nav) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            padding: EdgeInsets.only(bottom: w == 320 ? 34 : 0),
            textScaler: TextScaler.linear(scale),
          ),
          child: nav!,
        ),
        home: Scaffold(
          body: child,
          bottomNavigationBar: w >= 820
              ? null
              : DeltaBottomNavBar(
                  activeTab: DeltaNavTab.today,
                  onSelectTab: (_) {},
                  onTapRecord: () {},
                ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    print(
      'layout lite=$lite width=${tester.getSize(find.byType(Scaffold)).width} scale=$scale',
    );
  }

  for (final w in [390.0, 320.0, 820.0]) {
    testWidgets('lite budget sheet width=$w', (tester) async {
      await pump(
        tester,
        true,
        w: w,
        scale: w == 390 ? 1 : 1.4,
        count: 1,
        chestnut: false,
      );
      await tester.tap(find.text('有效预算').first);
      await tester.pumpAndSettle();
      expect(find.text('基础每日预算'), findsOneWidget);
    });
  }
  testWidgets('390 lite budget at 1.4x', (tester) async {
    await pump(tester, true, scale: 1.4, chestnut: false);
    await tester.tap(find.text('有效预算').first);
    await tester.pumpAndSettle();
    expect(find.text('基础每日预算'), findsOneWidget);
  });
  for (final lite in [false, true]) {
    testWidgets('past day does not claim today lite=$lite', (tester) async {
      await pump(tester, lite, date: past);
      expect(find.text('回今天'), findsOneWidget);
      expect(find.text('1,500'), findsWidgets);
      final labels = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data ?? '')
          .where(
            (s) =>
                s.contains('今天') ||
                s.contains('昨日') ||
                s.contains('昨天') ||
                s.contains('12月25日'),
          )
          .toList();
      print('past lite=$lite: $labels');
      expect(find.text('今天还剩'), findsNothing);
      expect(find.text('今天就这些了'), findsNothing);
      expect(find.text('今天的小事'), findsNothing);
    });
    testWidgets('touch area lite=$lite', (tester) async {
      await pump(tester, lite);
      final hits = <Size>[];
      for (final icon in [
        Icons.palette_outlined,
        lite ? Icons.auto_awesome_outlined : Icons.search_rounded,
      ]) {
        final ink = find
            .ancestor(of: find.byIcon(icon), matching: find.byType(InkWell))
            .first;
        hits.add(tester.getSize(ink));
      }
      final close = find.byKey(
        ValueKey(lite ? 'lite-close-diet-$today' : 'close-diet-$today'),
      );
      expect(close, findsOneWidget);
      hits.add(tester.getSize(close));
      print('tap sizes lite=$lite: $hits');
      expect(hits.every((s) => s.shortestSide >= 44), isTrue);
    });
    for (final chestnut in [true, false]) {
      testWidgets('320 real width lite=$lite chestnut=$chestnut', (
        tester,
      ) async {
        await pump(tester, lite, w: 320, scale: 1.4, chestnut: chestnut);
        expect(tester.getSize(find.byType(Scaffold)).width, 320);
      });
    }
  }
  testWidgets('820 full large font with partial macros', (tester) async {
    await pump(tester, false, w: 820, scale: 1.4);
    expect(tester.getSize(find.byType(Scaffold)).width, 820);
  });
}
