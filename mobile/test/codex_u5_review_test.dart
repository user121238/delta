import 'package:flutter/services.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/data/media_store.dart';
import 'package:delta_mobile/main.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/models/voice_persona.dart';

import 'package:delta_mobile/ui/chat_page.dart';

import 'package:delta_mobile/ui/settings_page.dart';
import 'package:delta_mobile/ui/widgets/local_review_panel.dart';
import 'package:delta_mobile/ui/widgets/shared_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
// ignore: depend_on_referenced_packages
import 'package:plugin_platform_interface/plugin_platform_interface.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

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
  bool Function() condition, {
  String reason = 'condition timed out',
  int maxTries = 80,
}) async {
  for (var i = 0; i < maxTries; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pump(const Duration(milliseconds: 35));
    if (condition()) return;
  }
  fail(reason);
}

Future<AppDb> _openMemoryDb() =>
    AppDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);

Future<EntryItem> _insertMeal(
  AppDb db, {
  required String date,
  int? kcal,
  String summary = '测试餐食',
  String rawText = '测试原始文字',
  String status = EntryStatuses.confirmed,
}) {
  return db.insertEntry(
    occurredDate: date,
    occurredAt: '${date}T12:00:00',
    kind: EntryKinds.meal,
    rawText: rawText,
    mediaUrls: const [],
    summary: summary,
    payload: {'kcal': ?kcal},
    aiComment: '',
    status: status,
  );
}

Widget _wrapThemed({
  required Widget child,
  DeltaThemeStyle style = DeltaThemeStyle.shanlan,
  bool isDark = false,
  double textScale = 1.0,
  double bottomPadding = 0.0,
}) {
  final palette = DeltaPalette.resolve(style: style, isDark: isDark);
  return MaterialApp(
    theme: ThemeData(
      useMaterial3: true,
      fontFamily: kAppFontFamily,
      fontFamilyFallback: kAppFontFallback,
      brightness: isDark ? Brightness.dark : Brightness.light,
      extensions: [palette],
    ),
    builder: (ctx, w) => MediaQuery(
      data: MediaQuery.of(ctx).copyWith(
        textScaler: TextScaler.linear(textScale),
        padding: EdgeInsets.only(bottom: bottomPadding),
        viewPadding: EdgeInsets.only(bottom: bottomPadding),
      ),
      child: w ?? const SizedBox.shrink(),
    ),
    home: Scaffold(body: child),
  );
}

Finder keyOf(String name) => find.byKey(ValueKey(name));
Future<void> tapVisible(WidgetTester t, Finder f) async {
  await t.ensureVisible(f);
  await t.pump();
  await t.tap(f);
}

Future<void> drain(WidgetTester t) async {
  await t.runAsync(
    () => Future<void>.delayed(const Duration(milliseconds: 150)),
  );
  await t.pump();
  await t.pumpAndSettle();
}

Future<(AppDb, MediaStore)> fixture(WidgetTester t) async {
  final dir = Directory.systemTemp.createTempSync('codex_u5_');
  final db = (await t.runAsync(_openMemoryDb))!;
  addTearDown(() async {
    await t.runAsync(() => db.db.close());
    dir.deleteSync(recursive: true);
  });
  return (db, MediaStore(dir));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  setUp(() => setDeltaWeightUnit('jin'));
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
  for (final scenario in ['edited', 'late', 'monthCancel']) {
    testWidgets('AI/ $scenario', (t) async {
      final (db, media) = await fixture(t);
      const profile = UserProfile(
        dailyCalorieBudget: 1800,
        budgetConfirmed: true,
        targetWeightConfirmed: true,
        targetWeightJin: 130,
      );
      final id = (await t.runAsync(() async {
        await db.saveAiConfig(
          const AiConfig(
            baseUrl: 'https://mock.example/v1',
            apiKey: 'fake',
            model: 'mock',
          ),
        );
        await db.saveProfile(profile);
        await _insertMeal(db, date: '2026-12-22', kcal: 1600);
        await db.closeDietDay('2026-12-22');
        return (await db.insertEntry(
          occurredDate: '2026-12-22',
          occurredAt: '2026-12-22T07:00:00',
          kind: EntryKinds.weight,
          rawText: '晨重',
          mediaUrls: const [],
          summary: '晨重',
          payload: const {'jin': 140.0, 'kg': 70.0},
          aiComment: '',
          status: EntryStatuses.confirmed,
        )).id;
      }))!;
      var entries = (await t.runAsync(() => db.getEntries(limit: 20)))!;
      final closed = (await t.runAsync(() => db.getClosedDietDays()))!;
      final pending = <Completer<http.Response>>[];
      late StateSetter refresh;
      await t.pumpWidget(
        _wrapThemed(
          child: SingleChildScrollView(
            child: StatefulBuilder(
              builder: (context, update) {
                refresh = update;
                return LocalReviewPanel(
                  db: db,
                  media: media,
                  entries: entries,
                  messages: const [],
                  profile: profile,
                  bodyTags: const {},
                  dailyWeather: const {},
                  closedDietDays: closed,
                  todayDateOverride: '2027-01-03',
                  onRefresh: () async {},
                  httpClientFactory: () => MockClient((_) async {
                    final reply = Completer<http.Response>();
                    pending.add(reply);
                    return reply.future;
                  }),
                );
              },
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      final old = find.byWidgetPredicate(
        (w) => w is MarkdownBubble && w.content.contains('WEEK140'),
        description: 'weekly explanation WEEK140',
      );
      Future<void> send() async {
        final n = pending.length;
        await tapVisible(t, keyOf('btn-ai-explain'));
        final btn = find.widgetWithText(FilledButton, '同意并发送');
        await _waitUntil(
          t,
          () =>
              btn.evaluate().isNotEmpty &&
              t.widget<FilledButton>(btn).onPressed != null,
          reason: 'consent not ready',
        );
        await t.pumpAndSettle();
        await tapVisible(t, btn);
        await _waitUntil(
          t,
          () => pending.length == n + 1,
          reason: 'request not sent',
        );
        await t.pump(const Duration(milliseconds: 600));
        await t.pump();
      }

      Future<void> finish(String msg) async {
        pending.last.complete(
          http.Response(
            jsonEncode({
              'choices': [
                {
                  'message': {'content': msg},
                },
              ],
            }),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          ),
        );
        await drain(t);
      }

      expect(find.textContaining('晨重均值 140.0 斤'), findsOneWidget);
      await send();
      if (scenario != 'late') {
        await finish('WEEK140');
        expect(old, findsOneWidget);
      }
      if (scenario == 'monthCancel') {
        await tapVisible(t, keyOf('review-period-monthly'));
        await t.pumpAndSettle();
        expect(
          t.widget<Text>(keyOf('local-review-range')).data,
          '2026-12-01 至 2026-12-31',
        );
        expect(old, findsNothing);
        await send();
        final during = old.evaluate().length;
        await tapVisible(t, find.text('取消 AI 解释'));
        await t.pumpAndSettle();
        expect(find.textContaining('已取消 AI 解释'), findsOneWidget);
        final after = old.evaluate().length;
        await finish('MONTH_REPLY');
        debugPrint('month: weekly bubbles during=$during afterCancel=$after');
        expect([during, after], [0, 0]);
      } else {
        entries = (await t.runAsync(() async {
          await db.updateEntry(id, payload: const {'jin': 132.0, 'kg': 66.0});
          return db.getEntries(limit: 20);
        }))!;
        refresh(() {});
        await t.pump();
        expect(find.textContaining('晨重均值 132.0 斤'), findsOneWidget);
        if (scenario == 'late') {
          await finish('WEEK140');
        } else {
          await t.pumpAndSettle();
        }
        debugPrint(
          '$scenario id=$id 140->132 oldBubbles=${old.evaluate().length}',
        );
        expect(old, findsNothing);
      }
    });
  }
  for (final confirmed in [true, false]) {
    testWidgets('budget confirmed, target confirmed=$confirmed', (t) async {
      final (db, media) = await fixture(t);
      await t.runAsync(
        () => db.saveProfile(
          UserProfile(
            dailyCalorieBudget: 1800,
            budgetConfirmed: true,
            targetWeightJin: 132,
            targetWeightConfirmed: confirmed,
          ),
        ),
      );
      final profile = (await t.runAsync(() => db.getProfile()))!;
      expect(profile.targetWeightConfirmed, confirmed);
      expect(profile.budgetConfirmed, isTrue);
      await t.pumpWidget(
        _wrapThemed(
          child: SettingsPage(db: db, media: media, onChanged: () {}),
        ),
      );
      await _waitUntil(t, () => find.text('个人目标与偏好').evaluate().isNotEmpty);
      await drain(t);
      expect(
        find.textContaining(confirmed ? '目标 132.0 斤' : '目标待确认'),
        findsOneWidget,
      );
      expect(find.textContaining('1800 kcal'), findsWidgets);
      expect(
        find.textContaining('132.0斤'),
        confirmed ? findsOneWidget : findsNothing,
      );
    });
  }
  for (final mode in [UiModes.full, UiModes.lite]) {
    testWidgets('Me direct record $mode', (t) async {
      final tmp = Directory.systemTemp.createTempSync('codex_u5_app_');
      final path = p.join(tmp.path, 'delta.db');
      final orig = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _FakePathProvider(tmp.path);
      addTearDown(() {
        PathProviderPlatform.instance = orig;
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
        try {
          tmp.deleteSync(recursive: true);
        } on FileSystemException {
          debugPrint('temp DB still open');
        }
      });
      await t.runAsync(() async {
        final db = await AppDb.openAt(path, factory: databaseFactoryFfi);
        await db.saveOnboardingCompleted(true);
        await db.saveUiModeSetting(mode);
        await _insertMeal(db, date: localTodayIso(), kcal: 250);
        await db.db.close();
      });
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = const Size(390, 844);
      await t.pumpWidget(const DeltaApp());
      final me = keyOf('delta-nav-tab-me');
      final stats = keyOf(
        mode == UiModes.full ? 'me-profile-stats' : 'lite-me-profile-stats',
      );
      String label() => t.widget<Text>(stats).data!;
      await _waitUntil(t, () => me.evaluate().isNotEmpty);
      await t.tap(me);
      await _waitUntil(
        t,
        () => stats.evaluate().isNotEmpty && label().contains('已记 1 条'),
        reason: 'seed not loaded',
      );
      await t.pumpAndSettle();
      await t.tap(keyOf('delta-nav-record-btn'));
      final composer = keyOf('composer-entry-text');
      await _waitUntil(t, () => composer.evaluate().isNotEmpty);
      await t.pumpAndSettle();
      await tapVisible(t, find.text('手动填写 / 详细'));
      await t.pumpAndSettle();
      await t.enterText(find.byType(TextField).at(1), '补记午餐');
      await t.pumpAndSettle();
      await tapVisible(t, find.text('保存记录'));
      await _waitUntil(
        t,
        () => composer.evaluate().isEmpty,
        reason: 'composer did not close',
      );
      await drain(t);
      final count = await t.runAsync(() async {
        final db = await databaseFactoryFfi.openDatabase(
          path,
          options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
        );
        try {
          return (await db.rawQuery(
            'SELECT COUNT(*) AS n FROM entries WHERE deleted_at IS NULL',
          )).single['n'];
        } finally {
          await db.close();
        }
      });
      expect(count, 2);
      await drain(t);
      for (var i = 0; i < 80 && !label().contains('已记 2 条'); i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await t.pump(const Duration(milliseconds: 30));
      }
      final direct = label();
      await t.tap(keyOf('delta-nav-tab-review'));
      await drain(t);
      expect(stats, findsNothing);
      await t.tap(me);
      await _waitUntil(
        t,
        () => stats.evaluate().isNotEmpty && label().contains('已记 2 条'),
        reason: 'no update on reentry',
      );
      final again = label();
      debugPrint('$mode db=$count direct=$direct reenter=$again');
      await t.pumpWidget(const SizedBox.shrink());
      await drain(t);
      await t.pump(const Duration(seconds: 11));
      expect(again, contains('已记 2 条'));
      expect(direct, contains('已记 2 条'));
    });
  }
  for (final keyboard in [false, true]) {
    testWidgets('Review header or keyboard keyboard=$keyboard', (t) async {
      final (db, media) = await fixture(t);
      t.view.devicePixelRatio = 1;
      t.view.physicalSize = keyboard
          ? const Size(320, 568)
          : const Size(390, 844);
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
        t.view.resetViewInsets();
      });
      await t.pumpWidget(
        _wrapThemed(
          textScale: keyboard ? 1.4 : 1,
          child: ChatPage(
            db: db,
            media: media,
            entries: const [],
            messages: const [],
            profile: const UserProfile.unconfigured(),
            todayDateOverride: '2026-12-26',
            onOpenAppearance: () {},
            onRefresh: () async {},
          ),
        ),
      );
      await drain(t);
      if (keyboard) {
        t.view.viewInsets = const FakeViewPadding(bottom: 260);
        await t.enterText(find.byType(TextField), '测试一行\n再来一行\n第三行');
        await t.pumpAndSettle();
        final send = find.byIcon(Icons.send_rounded);
        expect(send.hitTestable(), findsOneWidget);
        expect(t.getBottomRight(send).dy, lessThanOrEqualTo(308));
        expect(t.takeException(), isNull);
      } else {
        final target = find
            .ancestor(
              of: find.textContaining('已同步本地数据'),
              matching: find.byType(InkWell),
            )
            .first;
        expect(target.hitTestable(), findsOneWidget);
        final size = t.getSize(target);
        debugPrint('header InkWell $size');
        expect(size.shortestSide, greaterThanOrEqualTo(44));
      }
    });
  }
}
