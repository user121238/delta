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
        payload: const {'kcal': 501, 'protein_g': 28.5},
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
  for (final status in [
    EntryStatuses.draft,
    EntryStatuses.pendingAi,
    EntryStatuses.confirmed,
  ]) {
    testWidgets('R1.1 detail duplicate controls by status: $status', (t) async {
      await start(t);
      var writes = 0;
      await detail(t, status: status, editing: false, changed: () => writes++);
      final action = key('detail-duplicate-btn').hitTestable();
      if (action.evaluate().isNotEmpty &&
          t.widget<FilledButton>(action).onPressed != null) {
        await t.tap(action);
        await step(
          t,
          () => writes > 0 || find.byType(AlertDialog).evaluate().isNotEmpty,
        );
      }
      final items = (await t.runAsync(
        () => db.getEntries(fromDate: today, toDate: today),
      ))!;
      debugPrint(
        'source=$status today=${items.map((e) => [e.status, e.knownKcal]).toList()}',
      );
      expect(items.length, status == EntryStatuses.confirmed ? 1 : 0);
    });
  }
  for (final field in ['kcal', 'protein']) {
    testWidgets('R1.2 nonempty invalid $field must not erase original values', (
      t,
    ) async {
      await start(t);
      int changes = 0;
      await detail(t, changed: () => changes++);
      if (field == 'protein') {
        await t.tap(key('detail-toggle-nutrition'));
        await t.pumpAndSettle();
      }
      final f = key('detail-edit-$field');
      await t.ensureVisible(f);
      await t.pumpAndSettle();
      await t.enterText(f, field == 'kcal' ? '501.5' : '28..5');
      await t.pump();
      await t.tap(find.text('保存'));
      await t.pumpAndSettle();
      for (var i = 0; i < 30 && changes == 0; i++) {
        await t.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await t.pump();
      }
      final e = (await t.runAsync(() => db.getEntries()))!.single;
      debugPrint(
        'field=$field changes=$changes kcal=${e.knownKcal} protein=${e.knownProteinG}',
      );
      expect(e.knownKcal, 501);
      expect(e.knownProteinG, 28.5);
    });
  }
  for (final scale in [1.4, 1.5]) {
    testWidgets('R1.3 detail editor narrow large text scale=$scale', (t) async {
      await start(t, w: 320, scale: scale);
      await detail(t);
      final toggle = key('detail-toggle-nutrition');
      await t.ensureVisible(toggle);
      await t.pumpAndSettle();
      await t.tap(toggle);
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(t.getSize(toggle).height, greaterThanOrEqualTo(44));
    });
  }
  testWidgets(
    'R1.4 returning to manual title after quick text selects manual submit',
    (t) async {
      await start(t);
      await composer(t);
      final raw = find.byType(TextField).first;
      await t.tap(raw);
      await t.enterText(raw, '70 kg');
      await t.pumpAndSettle();
      await t.tap(find.text('手动填写 / 详细'));
      await t.pumpAndSettle();
      await t.tap(raw);
      await t.pumpAndSettle();
      final title = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == '如：午餐 · 简餐',
      );
      if (title.evaluate().isEmpty) {
        await t.tap(find.text('手动填写 / 详细'));
        await t.pumpAndSettle();
      }
      await t.ensureVisible(title);
      await t.pumpAndSettle();
      await t.tap(title);
      await t.enterText(title, '工作午餐');
      await t.pumpAndSettle();
      await t.tap(key('composer-submit-btn'));
      await step(
        t,
        () =>
            find.text('确认体重').evaluate().isNotEmpty ||
            key('composer-submit-btn').evaluate().isEmpty,
      );
      debugPrint(
        'manual edit caused weight confirmation=${find.text("确认体重").evaluate().length}',
      );
      expect(find.text('确认体重'), findsNothing);
      final rows = (await t.runAsync(() => db.getEntries()))!;
      expect(rows.single.summary, '工作午餐');
    },
  );
  testWidgets(
    'R1.5 manual double submit + refresh exception still writes once on chosen date',
    (t) async {
      await start(t);
      await composer(t, refreshError: true);
      await t.tap(key('composer-date-pill'));
      await t.pumpAndSettle();
      await t.tap(find.textContaining('昨天（'));
      await t.pumpAndSettle();
      await t.tap(find.text('手动填写 / 详细'));
      await t.pumpAndSettle();
      final title = find.byType(TextField).at(1);
      await t.enterText(title, '补记午餐');
      await t.pumpAndSettle();
      await t.tap(key('composer-submit-btn'));
      await t.tap(key('composer-submit-btn'));
      await step(t, () => key('composer-submit-btn').evaluate().isEmpty);
      await t.pumpAndSettle();
      final rows = (await t.runAsync(() => db.getEntries()))!;
      debugPrint('manual count=${rows.length} date=${rows.first.occurredDate}');
      expect(rows.single.occurredDate, yesterday);
      expect(rows.single.summary, '补记午餐');
    },
  );
  for (final w in [320.0, 390.0]) {
    testWidgets('R1.6 date sheet opens at width=$w', (t) async {
      await start(t, w: w, scale: 1.4);
      await composer(t);
      await t.tap(key('composer-date-pill'));
      await t.pumpAndSettle();
      expect(t.takeException(), isNull);
      expect(find.textContaining('昨天（').hitTestable(), findsOneWidget);
    });
  }
  testWidgets(
    'R1.7 meal draft keeps catalog selection across workout and back',
    (t) async {
      await start(t);
      await composer(t);
      await t.tap(find.text('手动填写 / 详细'));
      await t.pumpAndSettle();
      final title = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == '如：午餐 · 简餐',
      );
      await t.enterText(title, '鸡蛋（煮）');
      await t.pumpAndSettle();
      final egg = find.textContaining('鸡蛋（煮） ·');
      await step(t, () => egg.evaluate().isNotEmpty);
      await t.ensureVisible(egg.first);
      await t.pumpAndSettle();
      await t.tap(egg.first);
      await t.pumpAndSettle();
      final fill = find.text('填入这餐');
      await t.ensureVisible(fill);
      await t.pumpAndSettle();
      await t.tap(fill);
      await t.pumpAndSettle();
      final food = find.textContaining('已选食物：');
      expect(food, findsOneWidget);
      final before = t.widget<Text>(food).data!;
      for (final name in ['运动', '饮食']) {
        final tab = find.text(name);
        await t.ensureVisible(tab);
        await t.pumpAndSettle();
        await t.tap(tab);
        await t.pumpAndSettle();
      }
      debugPrint('catalog before=$before afterCount=${food.evaluate().length}');
      expect(find.text(before), findsOneWidget);
    },
  );
  testWidgets('R1.8 normal editor nutrition toggle hit area', (t) async {
    await start(t);
    await detail(t);
    final toggle = key('detail-toggle-nutrition');
    final rect = t.getRect(toggle);
    debugPrint('toggle=$rect');
    expect(rect.height, greaterThanOrEqualTo(44));
  });
}
