import 'package:delta_mobile/data/food_catalog.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/data/media_store.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/ui/entry_detail_page.dart';
import 'package:delta_mobile/ui/timeline/record_composer_sheet.dart';
import 'package:delta_mobile/ui/widgets/shared_widgets.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void _setViewport(
  WidgetTester tester, {
  required double width,
  required double height,
  double textScale = 1.0,
  double bottomPadding = 0.0,
  double bottomInset = 0.0,
  double dpr = 2.0,
}) {
  tester.view.devicePixelRatio = dpr;
  tester.view.physicalSize = Size(width * dpr, height * dpr);
  tester.view.padding = FakeViewPadding(bottom: bottomPadding * dpr);
  tester.view.viewPadding = FakeViewPadding(bottom: bottomPadding * dpr);
  tester.view.viewInsets = FakeViewPadding(bottom: bottomInset * dpr);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
    tester.view.resetPadding();
    tester.view.resetViewPadding();
    tester.view.resetViewInsets();
    tester.platformDispatcher.clearTextScaleFactorTestValue();
  });
}

Future<AppDb> _openMemoryDb() async {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;
  return AppDb.openAt(inMemoryDatabasePath);
}

Widget _wrapWithTheme(
  Widget child, {
  DeltaPalette palette = DeltaPalette.shanlanLight,
}) {
  return MaterialApp(
    theme: ThemeData(
      brightness: palette.isDark ? Brightness.dark : Brightness.light,
      useMaterial3: true,
      fontFamily: kAppFontFamily,
      fontFamilyFallback: kAppFontFallback,
      extensions: [palette],
    ),
    home: child,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    await FoodCatalog.load();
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
  Future<void> step(WidgetTester t, bool Function() done) async {
    for (var i = 0; i < 100; i++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump(const Duration(milliseconds: 25));
      if (done()) return;
    }
    fail('timeout waiting for operation');
  }

  final today = localTodayIso(), yesterday = localOffsetIso(-1);
  late Directory tmp;
  late AppDb db;
  Future<void> start(WidgetTester t, {double w = 390, double scale = 1}) async {
    _setViewport(
      t,
      width: w,
      height: w == 320 ? 568 : 844,
      textScale: scale,
      bottomPadding: 34,
    );
    tmp = Directory.systemTemp.createTempSync('u4audit_');
    db = (await t.runAsync(_openMemoryDb))!;
    addTearDown(() async {
      await t.runAsync(() => db.db.close());
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });
  }

  Future<void> detail(
    WidgetTester t, {
    String status = EntryStatuses.confirmed,
    bool editing = true,
    void Function()? changed,
  }) async {
    final e = (await t.runAsync(
      () => db.insertEntry(
        occurredDate: yesterday,
        occurredAt: '${yesterday}T12:30:00',
        kind: EntryKinds.meal,
        rawText: '旧餐',
        mediaUrls: const [],
        summary: '午餐',
        payload: const {'kcal': 501, 'protein_g': 28.01},
        aiComment: '',
        status: status,
      ),
    ))!;
    await t.pumpWidget(
      _wrapWithTheme(
        EntryDetailPage(
          db: db,
          media: MediaStore(tmp),
          initialEntry: e,
          initialEditing: editing,
          onChanged: () async {
            changed?.call();
          },
          onDuplicateToToday: (entry) async {
            await db.duplicateEntryToDate(entry.id, targetDate: today);
            changed?.call();
          },
          onDelete: (entry) async {
            await db.deleteEntry(entry.id);
          },
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  Future<void> composer(WidgetTester t, {bool refreshError = false}) async {
    await t.pumpWidget(
      _wrapWithTheme(
        Builder(
          builder: (ctx) => Scaffold(
            body: TextButton(
              onPressed: () => showRecordComposerSheet(
                context: ctx,
                db: db,
                media: MediaStore(tmp),
                initialDate: today,
                initialWeightJin: 140,
                onRefresh: () async {
                  if (refreshError) throw StateError('refresh failed');
                },
                onToast: (s) => debugPrint(s),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.text('open'));
    await t.pumpAndSettle();
    await step(
      t,
      () => find
          .byKey(const ValueKey('composer-entry-text'))
          .evaluate()
          .isNotEmpty,
    );
  }

  Finder key(String k) => find.byKey(ValueKey(k));
  Future<void> tap(WidgetTester t, Finder f) async {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    expect(f.hitTestable(), findsOneWidget);
    await t.tap(f);
    await t.pumpAndSettle();
  }

  Future<void> pickEgg(WidgetTester t) async {
    await composer(t);
    await tap(t, find.text('手动填写 / 详细'));
    final title = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.hintText == '如：午餐 · 简餐',
    );
    await t.enterText(title, '鸡蛋（煮）');
    await t.pumpAndSettle();
    final egg = find.textContaining('鸡蛋（煮） ·');
    await step(t, () => egg.evaluate().isNotEmpty);
    await tap(t, egg.first);
    await tap(t, find.text('填入这餐'));
    expect(find.textContaining('已选食物：'), findsOneWidget);
  }

  Future<EntryItem> save(WidgetTester t) async {
    await t.tap(key('composer-submit-btn'));
    await step(t, () => key('composer-submit-btn').evaluate().isEmpty);
    await t.pumpAndSettle();
    return (await t.runAsync(() => db.getEntries()))!.single;
  }

  for (final editWorkout in [false, true]) {
    testWidgets(
      'R2.A meal survives switching to workout (editWorkout=$editWorkout) and back through DB',
      (t) async {
        await start(t);
        await pickEgg(t);
        await tap(t, find.text('运动'));
        if (editWorkout) {
          final f = find.byWidgetPredicate(
            (w) => w is TextField && w.decoration?.hintText == '如：晚间骑行',
          );
          await t.enterText(f, '骑车');
          await t.pumpAndSettle();
        }
        await tap(t, find.text('饮食'));
        final item = await save(t);
        debugPrint(
          'editWorkout=$editWorkout saved meal: title=${item.summary} itemCount=${item.mealItems.length} kcal=${item.knownKcal} raw=${item.rawText}',
        );
        expect(item.kind, EntryKinds.meal);
        expect(item.mealItems, hasLength(1));
        expect(item.mealItems.single.name, contains('鸡蛋'));
        expect(item.knownKcal, 72);
        expect(item.payload['source'], FoodSourceLabels.offlineReference);
      },
    );
  }
  testWidgets(
    'R2.B workout must not submit egg name and generated nutrition note',
    (t) async {
      await start(t);
      await pickEgg(t);
      await tap(t, find.text('运动'));
      final title = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == '如：晚间骑行',
      );
      await t.enterText(title, '骑车');
      await t.pumpAndSettle();
      final item = await save(t);
      debugPrint(
        'workout title=${item.summary} raw=${item.rawText} payload=${item.payload}',
      );
      expect(item.kind, EntryKinds.workout);
      expect(item.summary, '骑车');
      expect(item.rawText, isNot(contains('参考成分表')));
      expect(item.payload.containsKey('items'), false);
    },
  );
  testWidgets('R2.C workout wheel must supersede quick input', (t) async {
    await start(t);
    await composer(t);
    final raw = find.byType(TextField).first;
    await t.enterText(raw, '70 kg');
    await t.pumpAndSettle();
    await tap(t, find.text('手动填写 / 详细'));
    await tap(t, find.text('运动'));
    await tap(t, raw);
    await tap(t, find.text('300 kcal'));
    final field = find.byWidgetPredicate(
      (w) => w is TextField && w.decoration?.hintText == '输入数值',
    );
    await t.enterText(field, '420');
    await t.pumpAndSettle();
    await tap(t, find.text('确定'));
    expect(find.text('420 kcal'), findsOneWidget);
    await t.tap(key('composer-submit-btn'));
    await step(
      t,
      () =>
          find.text('确认体重').evaluate().isNotEmpty ||
          key('composer-submit-btn').evaluate().isEmpty,
    );
    debugPrint(
      '420 kcal confirmed in picker; weightPrompt=${find.text("确认体重").evaluate().length}',
    );
    expect(find.text('确认体重'), findsNothing);
    final item = (await t.runAsync(() => db.getEntries()))!.single;
    expect(item.kind, EntryKinds.workout);
    expect(item.activeKcal, 420);
  });
  testWidgets('R2.D editing title alone must preserve stored macro precision', (
    t,
  ) async {
    await start(t);
    var changes = 0;
    await detail(t, changed: () => changes++);
    final before = (await t.runAsync(() => db.getEntries()))!.single;
    await t.enterText(find.byType(TextField).first, '改标题');
    await t.tap(find.text('保存'));
    await step(t, () => changes == 1);
    await t.pumpAndSettle();
    final after = (await t.runAsync(() => db.getEntries()))!.single;
    debugPrint(
      'titleOnly before=${before.knownProteinG} after=${after.knownProteinG}',
    );
    expect(after.summary, '改标题');
    expect(after.knownProteinG, before.knownProteinG);
  });
}
