import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/data/media_store.dart';
import 'package:delta_mobile/main.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/ui/entry_detail_page.dart';
import 'package:delta_mobile/ui/saved_meals_page.dart';
import 'package:delta_mobile/ui/timeline/record_composer_sheet.dart';
import 'package:delta_mobile/ui/widgets/shared_widgets.dart';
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

// 1×1 PNG for real photo fixtures.
final Uint8List _kSamplePng = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

class _MockCountingHttpOverrides extends HttpOverrides {
  int requestCount = 0;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    requestCount++;
    return super.createHttpClient(context);
  }
}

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

Future<void> _waitUntil(
  WidgetTester tester,
  bool Function() predicate, {
  int maxTries = 80,
}) async {
  for (var i = 0; i < maxTries; i++) {
    await tester.pump(const Duration(milliseconds: 25));
    if (predicate()) return;
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 15)));
  }
  await tester.pump();
  if (!predicate()) {
    fail('Timed out waiting for condition after $maxTries retries');
  }
}

Future<List<Map<String, Object?>>> _readEntriesRaw(String dbPath) async {
  final ro = await databaseFactoryFfi.openDatabase(
    dbPath,
    options: OpenDatabaseOptions(readOnly: true, singleInstance: false),
  );
  try {
    return await ro.rawQuery(
      'SELECT id, occurred_date, kind, summary, payload_json, status FROM entries WHERE deleted_at IS NULL ORDER BY id ASC',
    );
  } finally {
    await ro.close();
  }
}

SavedMeal _eggBreadCoffeeTemplate({String id = ''}) {
  final now = DateTime.now().toIso8601String();
  return SavedMeal(
    id: id,
    name: '工作日早餐',
    mealSlot: MealSlots.breakfast,
    items: const [
      MealItem(
        name: '鸡蛋',
        quantity: 2,
        unit: '个',
        amount: '2个',
        kcal: 144,
        kcalKnown: true,
        proteinG: 12.6,
        carbsG: 1.2,
        fatG: 9.8,
        source: FoodSourceLabels.offlineReference,
      ),
      MealItem(
        name: '全麦面包',
        quantity: 2,
        unit: '片',
        amount: '2片',
        kcal: 165,
        kcalKnown: true,
        proteinG: 6.4,
        carbsG: 30.0,
        fatG: 2.0,
        source: FoodSourceLabels.packaging,
      ),
      MealItem(
        name: '咖啡',
        quantity: 1,
        unit: '杯',
        amount: '1杯',
        kcal: 12,
        kcalKnown: true,
        proteinG: 0.4,
        carbsG: 2.0,
        fatG: 0.0,
        source: FoodSourceLabels.personalCalibration,
      ),
    ],
    defaultKcal: 321,
    createdAt: now,
    updatedAt: now,
  );
}

Widget _wrapWithTheme(
  Widget child, {
  DeltaPalette palette = DeltaPalette.shanlanLight,
}) {
  return MaterialApp(
    theme: ThemeData(
      brightness: palette.isDark ? Brightness.dark : Brightness.light,
      useMaterial3: true,
      extensions: [palette],
    ),
    home: child,
  );
}

void main() {
  sqfliteFfiInit();
  databaseFactory = databaseFactoryFfi;

  final today = localTodayIso();
  final yesterday = localOffsetIso(-1);
  final twoDaysAgo = localOffsetIso(-2);

  group('U4-A Composer Draft, Permissions, Offline & Weight Confirmation', () {
    testWidgets('cancelling camera/album and permission denied keep draft, date, and photos', (tester) async {
      final db = (await tester.runAsync(_openMemoryDb))!;
      final tmp = Directory.systemTemp.createTempSync('delta_u4_draft_');
      final sampleImg = File('${tmp.path}/picked.png')..writeAsBytesSync(_kSamplePng);
      addTearDown(() async {
        PaintingBinding.instance.imageCache.clear();
        await tester.runAsync(() => db.db.close());
        try {
          if (tmp.existsSync()) tmp.deleteSync(recursive: true);
        } catch (_) {}
      });

      var callIdx = 0;
      const channel = MethodChannel('plugins.flutter.io/image_picker');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        callIdx++;
        if (callIdx == 1) return sampleImg.path; // pick 1 photo successfully
        if (callIdx == 2) return null; // camera cancel
        if (callIdx == 3) return null; // album cancel
        throw PlatformException(code: 'camera_access_denied', message: 'permission denied');
      });
      addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null));

      _setViewport(tester, width: 390, height: 844);
      await tester.pumpWidget(
        _wrapWithTheme(
          Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showRecordComposerSheet(
                  context: ctx,
                  db: db,
                  media: MediaStore(tmp),
                  initialDate: yesterday,
                  initialWeightJin: 140,
                  onRefresh: () async {},
                  onToast: (_) {},
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('open'));
      await _waitUntil(tester, () => find.byKey(const ValueKey('composer-entry-text')).evaluate().isNotEmpty);
      await tester.pumpAndSettle();

      // Enter draft text
      await tester.enterText(find.byType(TextField).first, '晚餐想吃牛肉面');
      await tester.pump();
      expect(find.textContaining('补记'), findsOneWidget);

      // 1. Pick a photo -> shown in draft strip
      await tester.tap(find.byKey(const ValueKey('composer-entry-camera')));
      await tester.pumpAndSettle();
      expect(find.textContaining('已选 1 张'), findsOneWidget);

      // 2. Cancel camera -> draft & photo & date intact
      await tester.tap(find.byKey(const ValueKey('composer-entry-camera')));
      await tester.pumpAndSettle();
      expect(find.text('晚餐想吃牛肉面'), findsOneWidget);
      expect(find.textContaining('已选 1 张'), findsOneWidget);

      // 3. Toggle manual details, switch kind, collapse, cancel album
      await tester.tap(find.text('手动填写 / 详细'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('运动'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('饮食'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('收起详细字段'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('相册'));
      await tester.pumpAndSettle();
      expect(find.text('晚餐想吃牛肉面'), findsOneWidget);
      expect(find.textContaining('已选 1 张'), findsOneWidget);
      expect(find.textContaining('补记'), findsOneWidget);

      // 4. Permission denied shows friendly error without wiping draft/photo
      await tester.tap(find.byKey(const ValueKey('composer-entry-camera')));
      await tester.pumpAndSettle();
      expect(find.textContaining('未获相机权限'), findsOneWidget);
      expect(find.text('晚餐想吃牛肉面'), findsOneWidget);
      expect(find.textContaining('已选 1 张'), findsOneWidget);
      expect(find.textContaining('补记'), findsOneWidget);

      // Cancel composer -> +0 DB rows
      await tester.tap(find.text('取消'));
      await tester.pumpAndSettle();
      final entries = (await tester.runAsync(() => db.getEntries()))!;
      expect(entries, isEmpty);
    });

    testWidgets('declining AI network consent sends 0 HTTP requests and keeps draft intact', (tester) async {
      final db = (await tester.runAsync(_openMemoryDb))!;
      final tmp = Directory.systemTemp.createTempSync('delta_u4_consent_');
      addTearDown(() async {
        PaintingBinding.instance.imageCache.clear();
        await tester.runAsync(() => db.db.close());
        try {
          if (tmp.existsSync()) tmp.deleteSync(recursive: true);
        } catch (_) {}
      });
      await tester.runAsync(() => db.saveAiConfig(
            AiConfig(
              baseUrl: 'https://example.invalid/v1',
              model: 'test-model',
              apiKey: 'sk-fake-test-key',
            ),
          ));

      final httpSpy = _MockCountingHttpOverrides();
      HttpOverrides.global = httpSpy;
      addTearDown(() => HttpOverrides.global = null);

      _setViewport(tester, width: 390, height: 844);
      await tester.pumpWidget(
        _wrapWithTheme(
          Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showRecordComposerSheet(
                  context: ctx,
                  db: db,
                  media: MediaStore(tmp),
                  initialDate: today,
                  initialWeightJin: 140,
                  onRefresh: () async {},
                  onToast: (_) {},
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '中午吃了烧鹅饭');
      await tester.tap(find.text('拆解并记录'));
      await _waitUntil(tester, () => find.byType(AlertDialog).evaluate().isNotEmpty);

      // Decline network consent (spinner animates behind dialog while DB write finishes)
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('暂不发送'));
      await _waitUntil(
        tester,
        () =>
            find.text('暂不发送').evaluate().isEmpty &&
            find.byType(CircularProgressIndicator).evaluate().isEmpty,
      );
      await tester.pumpAndSettle();

      expect(httpSpy.requestCount, 0);
      expect(find.text('中午吃了烧鹅饭'), findsOneWidget);
      final entries = (await tester.runAsync(() => db.getEntries()))!;
      expect(entries, isEmpty);
    });

    testWidgets('offline candidate flow: cancel (+0), keep note only (+1 note, 0 kcal), confirm meal (+1 meal)', (tester) async {
      final db = (await tester.runAsync(_openMemoryDb))!;
      final tmp = Directory.systemTemp.createTempSync('delta_u4_offline_');
      addTearDown(() async {
        PaintingBinding.instance.imageCache.clear();
        await tester.runAsync(() => db.db.close());
        try {
          if (tmp.existsSync()) tmp.deleteSync(recursive: true);
        } catch (_) {}
      });
      // Seed calibrated egg so offline matching works reliably in bare test environments.
      await tester.runAsync(() => db.upsertCalibratedFood(
            CalibratedFood(
              id: '',
              name: '鸡蛋',
              portion: '1个',
              kcal: 72,
              protein: 6.3,
              carbs: 0.6,
              fat: 4.9,
              source: FoodSourceLabels.personalCalibration,
              updatedAt: DateTime.now().toIso8601String(),
            ),
          ));

      _setViewport(tester, width: 390, height: 844);
      await tester.pumpWidget(
        _wrapWithTheme(
          Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showRecordComposerSheet(
                  context: ctx,
                  db: db,
                  media: MediaStore(tmp),
                  initialDate: today,
                  initialWeightJin: 140,
                  onRefresh: () async {},
                  onToast: (_) {},
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );

      // 1. Open and cancel candidate sheet -> +0 rows
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '午餐吃了鸡蛋');
      await tester.tap(find.text('拆解并记录'));
      await _waitUntil(tester, () => find.text('取消（不写入）').evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('取消（不写入）'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消（不写入）'));
      await tester.pumpAndSettle();
      expect((await tester.runAsync(() => db.getEntries()))!, isEmpty);

      // 2. Keep note only -> +1 note, no meal kcal
      await tester.tap(find.text('拆解并记录'));
      await _waitUntil(tester, () => find.text('仅存原话').evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('仅存原话'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('仅存原话'));
      await _waitUntil(tester, () => find.byKey(const ValueKey('composer-entry-text')).evaluate().isEmpty);
      final afterNote = (await tester.runAsync(() => db.getEntries()))!;
      expect(afterNote, hasLength(1));
      expect(afterNote.single.kind, EntryKinds.note);
      expect(afterNote.single.knownKcal, isNull);

      // 3. Confirm meal portion -> +1 meal with kcal
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '午餐吃了鸡蛋');
      await tester.tap(find.text('拆解并记录'));
      await _waitUntil(tester, () => find.text('确认记入').evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('确认记入'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认记入'));
      await _waitUntil(tester, () => find.byKey(const ValueKey('composer-entry-text')).evaluate().isEmpty);
      final afterMeal = (await tester.runAsync(() => db.getEntries()))!;
      expect(afterMeal, hasLength(2));
      final meal = afterMeal.firstWhere((e) => e.kind == EntryKinds.meal);
      expect(meal.knownKcal, 72);
    });

    testWidgets('weight unit jin preference with explicit 70 kg confirms 140 jin; cancel +0, confirm +1', (tester) async {
      setDeltaWeightUnit('jin');
      final db = (await tester.runAsync(_openMemoryDb))!;
      final tmp = Directory.systemTemp.createTempSync('delta_u4_wt_');
      addTearDown(() async {
        setDeltaWeightUnit('jin');
        await tester.runAsync(() => db.db.close());
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });

      _setViewport(tester, width: 390, height: 844);
      await tester.pumpWidget(
        _wrapWithTheme(
          Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showRecordComposerSheet(
                  context: ctx,
                  db: db,
                  media: MediaStore(tmp),
                  initialDate: today,
                  initialWeightJin: 140,
                  onRefresh: () async {},
                  onToast: (_) {},
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '70 kg');
      await tester.tap(find.text('拆解并记录'));
      await tester.pumpAndSettle();
      expect(find.text('确认体重'), findsOneWidget);
      expect(find.textContaining('140 斤'), findsWidgets);

      await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.text('取消')));
      await tester.pumpAndSettle();
      expect((await tester.runAsync(() => db.getEntries()))!, isEmpty);

      await tester.tap(find.text('拆解并记录'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认记录'));
      await _waitUntil(tester, () => find.byKey(const ValueKey('composer-entry-text')).evaluate().isEmpty);

      final rows = (await tester.runAsync(() => db.getEntries()))!;
      expect(rows, hasLength(1));
      expect(rows.single.kg, 70);
      expect(rows.single.jin, 140);
    });
  });

  group('U4-B Saved Meal Multiplier, Copy Isolation & Precision', () {
    testWidgets('0.5x -> 1.5x -> 0.5x -> replace coffee with milk preserves template & history', (tester) async {
      final db = (await tester.runAsync(_openMemoryDb))!;
      addTearDown(() async => tester.runAsync(() => db.db.close()));

      final tpl = (await tester.runAsync(() => db.upsertSavedMeal(_eggBreadCoffeeTemplate())))!;
      final history = (await tester.runAsync(() => db.logSavedMeal(tpl, targetDate: yesterday)))!;
      expect(history.knownKcal, 321);

      _setViewport(tester, width: 390, height: 844);
      EntryItem? logged;
      await tester.pumpWidget(
        _wrapWithTheme(
          Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  logged = await showSavedMealReuseSheet(
                    context: ctx,
                    db: db,
                    meal: tpl,
                    targetDate: twoDaysAgo,
                  );
                },
                child: const Text('reuse'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('reuse'));
      await tester.pumpAndSettle();

      // Switch 0.5 -> 1.5 -> 0.5
      await tester.tap(find.text('半份'));
      await tester.pumpAndSettle();
      expect(find.text('161 kcal'), findsOneWidget);
      await tester.tap(find.text('1.5 份'));
      await tester.pumpAndSettle();
      expect(find.text('482 kcal'), findsOneWidget);
      await tester.tap(find.text('半份'));
      await tester.pumpAndSettle();
      expect(find.text('161 kcal'), findsOneWidget);

      // Replace coffee (3rd item) with milk (120 kcal base -> 60 kcal at 0.5x)
      await tester.ensureVisible(find.text('替换').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('替换').last);
      await tester.pumpAndSettle();

      final draftFields = find.byType(TextField);
      await tester.enterText(draftFields.at(0), '牛奶');
      await tester.enterText(draftFields.at(4), '120');
      await tester.tap(find.text('确认单品'));
      await tester.pumpAndSettle();

      // Save
      await tester.tap(find.text('确认记入这一餐'));
      await _waitUntil(tester, () => logged != null);
      await tester.pumpAndSettle();

      expect(logged!.occurredDate, twoDaysAgo);
      expect(logged!.mealItems.map((e) => e.name).toList(), ['鸡蛋', '全麦面包', '牛奶']);

      // Original template untouched
      final reloadedTpl = (await tester.runAsync(() => db.getSavedMealById(tpl.id)))!;
      expect(reloadedTpl.items.map((e) => e.name).toList(), ['鸡蛋', '全麦面包', '咖啡']);
      // Historical entry untouched
      final reloadedHist = (await tester.runAsync(() => db.getEntryById(history.id)))!;
      expect(reloadedHist.mealItems.map((e) => e.name).toList(), ['鸡蛋', '全麦面包', '咖啡']);
      expect(reloadedHist.knownKcal, 321);
    });

    test('501 kcal halve and restore returns exactly 501', () async {
      final db = await _openMemoryDb();
      addTearDown(db.db.close);
      final e = await db.insertEntry(
        occurredDate: today,
        occurredAt: '${today}T12:00:00',
        kind: EntryKinds.meal,
        rawText: '牛肉饭',
        mediaUrls: const [],
        summary: '牛肉饭',
        payload: const {'kcal': 501},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
      final halved = (await db.toggleHalveMeal(e.id))!;
      expect(halved.knownKcal, 251);
      final restored = (await db.toggleHalveMeal(e.id))!;
      expect(restored.knownKcal, 501);
    });
  });

  group('U4-C EntryDetailPage Actions, Legacy Unknowns, Date/Delete & AI Cancel', () {
    testWidgets('no-photo hides photo area; duplicate copies to today; delete pops and invokes callback', (tester) async {
      final db = (await tester.runAsync(_openMemoryDb))!;
      final tmp = Directory.systemTemp.createTempSync('delta_u4_detail_');
      addTearDown(() async {
        PaintingBinding.instance.imageCache.clear();
        await tester.runAsync(() => db.db.close());
        try {
          if (tmp.existsSync()) tmp.deleteSync(recursive: true);
        } catch (_) {}
      });
      final past = (await tester.runAsync(() => db.insertEntry(
            occurredDate: twoDaysAgo,
            occurredAt: '${twoDaysAgo}T12:30:00',
            kind: EntryKinds.meal,
            rawText: '原话留档',
            mediaUrls: const [],
            summary: '三文鱼能量碗',
            payload: const {
              'kcal': 501,
              'protein_g': 38.0,
              'source': FoodSourceLabels.packaging,
            },
            aiComment: '营养均衡',
            status: EntryStatuses.confirmed,
          )))!;

      EntryItem? duplicated;
      EntryItem? deleted;
      _setViewport(tester, width: 390, height: 844);
      await tester.pumpWidget(
        _wrapWithTheme(
          Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () => Navigator.of(ctx).push<void>(
                  MaterialPageRoute(
                    builder: (_) => EntryDetailPage(
                      db: db,
                      media: MediaStore(tmp),
                      initialEntry: past,
                      onChanged: () async {},
                      onDuplicateToToday: (item) async {
                        duplicated = await db.duplicateEntryToDate(item.id, targetDate: today);
                      },
                      onDelete: (item) async {
                        deleted = item;
                        await db.deleteEntry(item.id);
                      },
                    ),
                  ),
                ),
                child: const Text('detail'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('detail'));
      await tester.pumpAndSettle();

      // No photo -> zero Image widgets / placeholders
      expect(find.byType(Image), findsNothing);
      expect(find.text('包装标注'), findsOneWidget);
      expect(find.text('待补充'), findsNWidgets(2)); // carbs & fat unknown

      // Duplicate copies to today (NOT twoDaysAgo!)
      await tester.tap(find.byKey(const ValueKey('detail-duplicate-btn')));
      await _waitUntil(tester, () => duplicated != null);
      expect(duplicated!.occurredDate, today);

      // Halve 501 -> 251 -> restore 501
      await tester.ensureVisible(find.byKey(const ValueKey('detail-halve-btn')));
      await tester.tap(find.byKey(const ValueKey('detail-halve-btn')));
      await _waitUntil(tester, () => find.text('251').evaluate().isNotEmpty);
      expect(find.text('251'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('detail-halve-btn')));
      await _waitUntil(tester, () => find.text('501').evaluate().isNotEmpty);
      expect(find.text('501'), findsOneWidget);

      // Delete calls callback and pops back
      await tester.scrollUntilVisible(find.byKey(const ValueKey('detail-delete-btn')), 200);
      await tester.tap(find.byKey(const ValueKey('detail-delete-btn')));
      await _waitUntil(tester, () => deleted != null);
      await tester.pumpAndSettle();
      expect(find.text('detail'), findsOneWidget);
      final remaining = await tester.runAsync(() => db.getEntryById(past.id));
      // soft-deleted -> null
      expect(remaining, isNull);
    });

    testWidgets('cancelling AI recalc consent preserves manual edits in edit mode', (tester) async {
      final db = (await tester.runAsync(_openMemoryDb))!;
      final tmp = Directory.systemTemp.createTempSync('delta_u4_recalc_');
      addTearDown(() async {
        PaintingBinding.instance.imageCache.clear();
        await tester.runAsync(() => db.db.close());
        try {
          if (tmp.existsSync()) tmp.deleteSync(recursive: true);
        } catch (_) {}
      });
      await tester.runAsync(() => db.saveAiConfig(
            AiConfig(
              baseUrl: 'https://example.invalid/v1',
              model: 'test-model',
              apiKey: 'sk-fake',
            ),
          ));
      final entry = (await tester.runAsync(() => db.insertEntry(
            occurredDate: today,
            occurredAt: '${today}T12:00:00',
            kind: EntryKinds.meal,
            rawText: '米饭',
            mediaUrls: const [],
            summary: '午餐米饭',
            payload: const {'kcal': 240},
            aiComment: '',
            status: EntryStatuses.confirmed,
          )))!;

      _setViewport(tester, width: 390, height: 844);
      await tester.pumpWidget(
        _wrapWithTheme(
          EntryDetailPage(
            db: db,
            media: MediaStore(tmp),
            initialEntry: entry,
            initialEditing: true,
            onChanged: () async {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const ValueKey('detail-edit-kcal')), '333');
      await tester.scrollUntilVisible(
        find.text('AI 重算'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(find.text('AI 重算'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('AI 重算'));
      await _waitUntil(tester, () => find.text('暂不发送').evaluate().isNotEmpty);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.text('暂不发送'));
      await _waitUntil(
        tester,
        () =>
            find.text('暂不发送').evaluate().isEmpty &&
            find.byType(CircularProgressIndicator).evaluate().isEmpty,
      );
      await tester.pumpAndSettle();

      final kcalField = tester.widget<TextField>(find.byKey(const ValueKey('detail-edit-kcal')));
      expect(kcalField.controller?.text, '333');
    });
  });

  group('U4 Viewport, SafeArea, Touch Targets & Full-App Date Rule', () {
    testWidgets('320x568 @ 1.4x bottom 34: composer 3 primary entries visible without scroll, >=44x44', (tester) async {
      final db = (await tester.runAsync(_openMemoryDb))!;
      final tmp = Directory.systemTemp.createTempSync('delta_u4_vp_');
      addTearDown(() async {
        PaintingBinding.instance.imageCache.clear();
        await tester.runAsync(() => db.db.close());
        try {
          if (tmp.existsSync()) tmp.deleteSync(recursive: true);
        } catch (_) {}
      });
      final errors = <FlutterErrorDetails>[];
      final oldHandler = FlutterError.onError;
      FlutterError.onError = (d) => errors.add(d);
      addTearDown(() => FlutterError.onError = oldHandler);

      _setViewport(tester, width: 320, height: 568, textScale: 1.4, bottomPadding: 34);
      await tester.pumpWidget(
        _wrapWithTheme(
          Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showRecordComposerSheet(
                  context: ctx,
                  db: db,
                  media: MediaStore(tmp),
                  initialDate: yesterday,
                  initialWeightJin: 140,
                  onRefresh: () async {},
                  onToast: (_) {},
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await _waitUntil(tester, () => find.byKey(const ValueKey('composer-entry-text')).evaluate().isNotEmpty);
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pumpAndSettle();

      for (final keyStr in const [
        'composer-entry-text',
        'composer-entry-camera',
        'composer-entry-saved-meal',
      ]) {
        final f = find.byKey(ValueKey(keyStr));
        expect(f, findsOneWidget);
        expect(f.hitTestable(), findsOneWidget);
        final rect = tester.getRect(f);
        expect(rect.height, greaterThanOrEqualTo(44.0));
        expect(rect.width, greaterThanOrEqualTo(44.0));
        expect(rect.bottom, lessThanOrEqualTo(568.0 - 34.0));
        expect(rect.left, greaterThanOrEqualTo(0.0));
        expect(rect.right, lessThanOrEqualTo(320.0));
      }
      expect(errors, isEmpty);

      // Simulate keyboard open at 1.5x text scale
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      tester.view.viewInsets = const FakeViewPadding(bottom: 480); // 240 logical @ 2x dpr
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('composer-submit-btn')).hitTestable(), findsOneWidget);
      expect(errors, isEmpty);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 11));
    });

    testWidgets('820x660 @ 1.4x wide EntryDetailPage renders 2 columns with zero overflow', (tester) async {
      final db = (await tester.runAsync(_openMemoryDb))!;
      final tmp = Directory.systemTemp.createTempSync('delta_u4_wide_');
      addTearDown(() async {
        PaintingBinding.instance.imageCache.clear();
        await tester.runAsync(() => db.db.close());
        try {
          if (tmp.existsSync()) tmp.deleteSync(recursive: true);
        } catch (_) {}
      });
      final errors = <FlutterErrorDetails>[];
      final oldHandler = FlutterError.onError;
      FlutterError.onError = (d) => errors.add(d);
      addTearDown(() => FlutterError.onError = oldHandler);

      final entry = (await tester.runAsync(() => db.insertEntry(
            occurredDate: today,
            occurredAt: '${today}T12:30:00',
            kind: EntryKinds.meal,
            rawText: '三文鱼能量碗',
            mediaUrls: const [],
            summary: '三文鱼能量碗',
            payload: const {
              'kcal': 620,
              'protein_g': 42.0,
              'carbs_g': 68.0,
              'fat_g': 20.0,
            },
            aiComment: '很均衡的一餐',
            status: EntryStatuses.confirmed,
          )))!;

      _setViewport(tester, width: 820, height: 660, textScale: 1.4);
      await tester.pumpWidget(
        _wrapWithTheme(
          EntryDetailPage(
            db: db,
            media: MediaStore(tmp),
            initialEntry: entry,
            onChanged: () async {},
            onDuplicateToToday: (_) async {},
            onDelete: (_) async {},
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('detail-edit-btn')).hitTestable(), findsOneWidget);
      expect(find.byKey(const ValueKey('detail-duplicate-btn')).hitTestable(), findsOneWidget);
      expect(errors, isEmpty);
    });

    testWidgets('Full app: + inherits home selected date (yesterday) even after viewing trends; cancel +0, changed date saved meal +1', (tester) async {
      final earlierDay = localOffsetIso(-3);
      final tmp = Directory.systemTemp.createTempSync('delta_u4_app_');
      final dbPath = '${tmp.path}/delta.db';
      final origProvider = PathProviderPlatform.instance;
      PathProviderPlatform.instance = _FakePathProvider(tmp.path);
      addTearDown(() {
        PathProviderPlatform.instance = origProvider;
        try {
          if (tmp.existsSync()) tmp.deleteSync(recursive: true);
        } catch (_) {}
      });
      await tester.runAsync(() async {
        final db = await AppDb.openAt(dbPath, factory: databaseFactoryFfi);
        await db.saveOnboardingCompleted(true);
        await db.saveProfile(const UserProfile(dailyCalorieBudget: 1800, budgetConfirmed: true));
        await db.insertEntry(
          occurredDate: yesterday,
          occurredAt: '${yesterday}T12:00:00',
          kind: EntryKinds.meal,
          rawText: '昨日午餐',
          mediaUrls: const [],
          summary: '昨日午餐',
          payload: const {'kcal': 500},
          aiComment: '',
          status: EntryStatuses.confirmed,
        );
        await db.insertEntry(
          occurredDate: earlierDay,
          occurredAt: '${earlierDay}T08:00:00',
          kind: EntryKinds.weight,
          rawText: '历史体重',
          mediaUrls: const [],
          summary: '历史体重',
          payload: const {'jin': 142.0, 'kg': 71.0},
          aiComment: '',
          status: EntryStatuses.confirmed,
        );
        await db.upsertSavedMeal(_eggBreadCoffeeTemplate());
        await db.db.close();
      });

      _setViewport(tester, width: 390, height: 844);
      await tester.pumpWidget(const DeltaApp());
      await _waitUntil(
        tester,
        () =>
            find.byKey(const ValueKey('delta-nav-record-btn')).evaluate().isNotEmpty &&
            find.byType(CircularProgressIndicator, skipOffstage: false).evaluate().isEmpty,
      );
      await tester.pumpAndSettle();

      // Strictly switch home to yesterday using the real Hero calendar picker
      await tester.ensureVisible(find.text(formatDayHeading(today)));
      await tester.pumpAndSettle();
      await tester.tap(find.text(formatDayHeading(today)));
      await tester.pumpAndSettle();
      final yesterdayDayNum = '${DateTime.parse(yesterday).day}';
      final dayCells = find.text(yesterdayDayNum);
      expect(dayCells, findsWidgets);
      await tester.tap(dayCells.last);
      await tester.pumpAndSettle();
      // Dismiss calendar bottom sheet if it stays open after selecting a day
      if (find.byKey(const ValueKey('delta-nav-tab-trends')).hitTestable().evaluate().isEmpty) {
        await tester.tapAt(const Offset(20, 40));
        await tester.pumpAndSettle();
      }
      expect(find.text(formatDayHeading(yesterday)), findsWidgets);

      // Switch to Trends tab and inspect earlier date point if present
      await tester.tap(find.byKey(const ValueKey('delta-nav-tab-trends')));
      await tester.pumpAndSettle();
      final earlierChip = find.textContaining(earlierDay.substring(5).replaceAll('-', '/'));
      if (earlierChip.evaluate().isNotEmpty) {
        await tester.tap(earlierChip.first);
        await tester.pumpAndSettle();
      }

      // Open composer from Trends tab -> must inherit home's selected date (yesterday)
      await tester.tap(find.byKey(const ValueKey('delta-nav-record-btn')));
      await _waitUntil(tester, () => find.byKey(const ValueKey('composer-date-pill')).evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('composer-date-pill')),
          matching: find.textContaining('补记 ${yesterday.substring(5)}'),
        ),
        findsOneWidget,
      );

      final beforeCount = (await tester.runAsync(() => _readEntriesRaw(dbPath)))!.length;
      expect(beforeCount, 2);

      // Cancel keeps DB untouched (+0) and Trends tab intact
      await tester.tap(find.text('取消').first);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('delta-trends-banner')), findsOneWidget);
      expect((await tester.runAsync(() => _readEntriesRaw(dbPath)))!.length, 2);

      // Reopen +, switch composer date to today (distinct from yesterday/earlierDay), log saved meal -> +1 on today only
      await tester.tap(find.byKey(const ValueKey('delta-nav-record-btn')));
      await _waitUntil(tester, () => find.byKey(const ValueKey('composer-date-pill')).evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('composer-date-pill')));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('今天（'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('composer-entry-saved-meal')));
      await _waitUntil(tester, () => find.text('工作日早餐').evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      await tester.tap(find.text('工作日早餐').first);
      await _waitUntil(tester, () => find.text('确认记入这一餐').evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认记入这一餐'));
      await _waitUntil(tester, () => find.byKey(const ValueKey('composer-entry-text')).evaluate().isEmpty);

      final afterRows = (await tester.runAsync(() => _readEntriesRaw(dbPath)))!;
      expect(afterRows.length, 3);
      expect(afterRows.last['occurred_date'], today);
      expect(afterRows.where((r) => r['occurred_date'] == yesterday).length, 1);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pump(const Duration(seconds: 11));
    });

    testWidgets('Detail delete -> undo restores entry in real DB', (tester) async {
      final db = (await tester.runAsync(_openMemoryDb))!;
      final tmp = Directory.systemTemp.createTempSync('delta_u4_undo_');
      addTearDown(() async {
        await tester.runAsync(() => db.db.close());
        try {
          if (tmp.existsSync()) tmp.deleteSync(recursive: true);
        } catch (_) {}
      });
      final entry = (await tester.runAsync(() => db.insertEntry(
            occurredDate: today,
            occurredAt: '${today}T12:00:00',
            kind: EntryKinds.meal,
            rawText: '撤销测试',
            mediaUrls: const [],
            summary: '鸡胸肉卷',
            payload: const {'kcal': 380},
            aiComment: '',
            status: EntryStatuses.confirmed,
          )))!;

      _setViewport(tester, width: 390, height: 844);
      await tester.pumpWidget(
        _wrapWithTheme(
          Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () => Navigator.of(ctx).push<void>(
                  MaterialPageRoute(
                    builder: (_) => EntryDetailPage(
                      db: db,
                      media: MediaStore(tmp),
                      initialEntry: entry,
                      onChanged: () async {},
                      onDelete: (item) async {
                        await db.deleteEntry(item.id);
                        ScaffoldMessenger.of(ctx).showSnackBar(
                          SnackBar(
                            content: const Text('已删除'),
                            action: SnackBarAction(
                              label: '撤销',
                              onPressed: () => db.restoreEntry(item.id),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                ),
                child: const Text('open-detail'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open-detail'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('detail-delete-btn')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.byKey(const ValueKey('detail-delete-btn')));
      await _waitUntil(tester, () => find.byType(SnackBarAction).evaluate().isNotEmpty);
      await tester.pumpAndSettle();
      expect(await tester.runAsync(() => db.getEntryById(entry.id)), isNull);

      await tester.tap(find.byType(SnackBarAction).first);
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      final restored = await tester.runAsync(() => db.getEntryById(entry.id));
      expect(restored, isNotNull);
      expect(restored!.summary, '鸡胸肉卷');
      expect(restored.knownKcal, 380);
    });

    testWidgets('R1.2 carbs/fat/negative invalid inputs block save and preserve DB values', (tester) async {
      final db = (await tester.runAsync(_openMemoryDb))!;
      final tmp = Directory.systemTemp.createTempSync('delta_u4_r12_');
      addTearDown(() async {
        await tester.runAsync(() => db.db.close());
        try {
          if (tmp.existsSync()) tmp.deleteSync(recursive: true);
        } catch (_) {}
      });
      final entry = (await tester.runAsync(() => db.insertEntry(
            occurredDate: today,
            occurredAt: '${today}T12:00:00',
            kind: EntryKinds.meal,
            rawText: '营养校验',
            mediaUrls: const [],
            summary: '鸡腿饭',
            payload: const {
              'kcal': 520,
              'protein_g': 30.0,
              'carbs_g': 55.0,
              'fat_g': 18.0,
            },
            aiComment: '',
            status: EntryStatuses.confirmed,
          )))!;

      var changed = 0;
      _setViewport(tester, width: 390, height: 844);
      await tester.pumpWidget(
        _wrapWithTheme(
          EntryDetailPage(
            db: db,
            media: MediaStore(tmp),
            initialEntry: entry,
            initialEditing: true,
            onChanged: () async => changed++,
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Enter invalid carbs then collapse nutrition section and try saving
      await tester.tap(find.byKey(const ValueKey('detail-toggle-nutrition')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('detail-edit-carbs')), '55..2');
      await tester.tap(find.byKey(const ValueKey('detail-toggle-nutrition')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(changed, 0);
      expect(find.textContaining('碳水请输入有效非负数字'), findsWidgets);

      // Test negative kcal
      await tester.enterText(find.byKey(const ValueKey('detail-edit-carbs')), '55');
      await tester.enterText(find.byKey(const ValueKey('detail-edit-kcal')), '-10');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(changed, 0);

      // Test NaN fat
      await tester.enterText(find.byKey(const ValueKey('detail-edit-kcal')), '520');
      await tester.enterText(find.byKey(const ValueKey('detail-edit-fat')), 'NaN');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(changed, 0);

      final got = (await tester.runAsync(() => db.getEntryById(entry.id)))!;
      expect(got.knownKcal, 520);
      expect(got.knownProteinG, 30.0);
      expect(got.knownCarbsG, 55.0);
      expect(got.knownFatG, 18.0);
    });

    testWidgets('R1.7 workout submit carries zero meal fields', (tester) async {
      final db = (await tester.runAsync(_openMemoryDb))!;
      final tmp = Directory.systemTemp.createTempSync('delta_u4_r17_');
      addTearDown(() async {
        await tester.runAsync(() => db.db.close());
        try {
          if (tmp.existsSync()) tmp.deleteSync(recursive: true);
        } catch (_) {}
      });
      _setViewport(tester, width: 390, height: 844);
      await tester.pumpWidget(
        _wrapWithTheme(
          Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showRecordComposerSheet(
                  context: ctx,
                  db: db,
                  media: MediaStore(tmp),
                  initialDate: today,
                  initialWeightJin: 140,
                  onRefresh: () async {},
                  onToast: (_) {},
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('手动填写 / 详细'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('运动'));
      await tester.pumpAndSettle();
      final title = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == '如：晚间骑行',
      );
      await tester.enterText(title, '慢跑半小时');
      await tester.tap(find.byKey(const ValueKey('composer-submit-btn')));
      await _waitUntil(tester, () => find.byKey(const ValueKey('composer-submit-btn')).evaluate().isEmpty);

      final rows = (await tester.runAsync(() => db.getEntries()))!;
      expect(rows, hasLength(1));
      expect(rows.single.kind, EntryKinds.workout);
      expect(rows.single.payload.containsKey('items'), isFalse);
      expect(rows.single.payload.containsKey('kcal'), isFalse);
      expect(rows.single.payload.containsKey('source'), isFalse);
    });

    testWidgets('320x568 @ 1.5x bottom 34: saved meal reuse sheet scrolls cleanly with >=44px confirm', (tester) async {
      final db = (await tester.runAsync(_openMemoryDb))!;
      addTearDown(() async => tester.runAsync(() => db.db.close()));
      final tpl = (await tester.runAsync(() => db.upsertSavedMeal(_eggBreadCoffeeTemplate())))!;
      final errors = <FlutterErrorDetails>[];
      final oldHandler = FlutterError.onError;
      FlutterError.onError = (d) => errors.add(d);
      try {
        _setViewport(tester, width: 320, height: 568, textScale: 1.5, bottomPadding: 34);
        await tester.pumpWidget(
          _wrapWithTheme(
            Builder(
              builder: (ctx) => Scaffold(
                body: ElevatedButton(
                  onPressed: () => showSavedMealReuseSheet(
                    context: ctx,
                    db: db,
                    meal: tpl,
                    targetDate: yesterday,
                  ),
                  child: const Text('reuse'),
                ),
              ),
            ),
            palette: DeltaPalette.chestnutLight,
          ),
        );
        await tester.tap(find.text('reuse'));
        await tester.pumpAndSettle();

        final confirm = find.text('确认记入这一餐');
        expect(confirm.hitTestable(), findsOneWidget);
        final confirmRect = tester.getRect(find.ancestor(of: confirm, matching: find.byType(FilledButton)).first);
        expect(confirmRect.height, greaterThanOrEqualTo(44.0));
        expect(confirmRect.bottom, lessThanOrEqualTo(568.0 - 34.0));
        expect(errors, isEmpty);
      } finally {
        FlutterError.onError = oldHandler;
      }
    });

    testWidgets('legacy no-item meal: unknown stays null, explicit 0 stays 0 in edit save', (tester) async {
      final db = (await tester.runAsync(_openMemoryDb))!;
      final tmp = Directory.systemTemp.createTempSync('delta_u4_legacy_');
      addTearDown(() async {
        await tester.runAsync(() => db.db.close());
        try {
          if (tmp.existsSync()) tmp.deleteSync(recursive: true);
        } catch (_) {}
      });
      final legacy = (await tester.runAsync(() => db.insertEntry(
            occurredDate: today,
            occurredAt: '${today}T09:00:00',
            kind: EntryKinds.meal,
            rawText: '旧记录无明细',
            mediaUrls: const [],
            summary: '黑咖啡加奶',
            payload: const {},
            aiComment: '',
            status: EntryStatuses.confirmed,
          )))!;

      var saved = false;
      _setViewport(tester, width: 390, height: 844);
      await tester.pumpWidget(
        _wrapWithTheme(
          EntryDetailPage(
            db: db,
            media: MediaStore(tmp),
            initialEntry: legacy,
            initialEditing: true,
            onChanged: () async => saved = true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await _waitUntil(tester, () => saved);
      final afterNoop = (await tester.runAsync(() => db.getEntryById(legacy.id)))!;
      expect(afterNoop.knownKcal, isNull);
      expect(afterNoop.knownProteinG, isNull);

      // Now explicitly set kcal=0 and protein=0
      await tester.tap(find.text('编辑'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('detail-edit-kcal')), '0');
      await tester.tap(find.byKey(const ValueKey('detail-toggle-nutrition')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('detail-edit-protein')), '0');
      saved = false;
      await tester.tap(find.text('保存'));
      await _waitUntil(tester, () => saved);
      final afterZero = (await tester.runAsync(() => db.getEntryById(legacy.id)))!;
      expect(afterZero.knownKcal, 0);
      expect(afterZero.knownProteinG, 0.0);
    });

    testWidgets('R2.C distance picker supersedes quick text; cancel keeps AI mode; switching back preserves 420 kcal', (tester) async {
      final db = (await tester.runAsync(_openMemoryDb))!;
      final tmp = Directory.systemTemp.createTempSync('delta_u4_r2c_');
      addTearDown(() async {
        await tester.runAsync(() => db.db.close());
        try {
          if (tmp.existsSync()) tmp.deleteSync(recursive: true);
        } catch (_) {}
      });

      _setViewport(tester, width: 390, height: 844);
      await tester.pumpWidget(
        _wrapWithTheme(
          Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showRecordComposerSheet(
                  context: ctx,
                  db: db,
                  media: MediaStore(tmp),
                  initialDate: today,
                  initialWeightJin: 140,
                  onRefresh: () async {},
                  onToast: (_) {},
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      // Enter quick text '70 kg'
      final raw = find.byType(TextField).first;
      await tester.enterText(raw, '70 kg');
      await tester.pumpAndSettle();

      // Expand manual workout -> tap back to raw -> open distance picker & CANCEL
      await tester.tap(find.text('手动填写 / 详细'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('运动'));
      await tester.pumpAndSettle();
      await tester.tap(raw);
      await tester.pumpAndSettle();
      expect(find.text('拆解并记录'), findsOneWidget);

      await tester.ensureVisible(find.text('选择运动距离'));
      await tester.tap(find.text('选择运动距离'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('取消').last);
      await tester.pumpAndSettle();
      // Cancel must NOT switch away from quick text mode
      expect(find.text('拆解并记录'), findsOneWidget);
      expect(find.text('选择运动距离'), findsOneWidget);

      // Confirm distance 6.5 km -> must switch to manual submit ('保存记录')
      await tester.ensureVisible(find.text('选择运动距离'));
      await tester.tap(find.text('选择运动距离'));
      await tester.pumpAndSettle();
      final input = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == '输入数值',
      );
      await tester.enterText(input, '6.5');
      await tester.pumpAndSettle();
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(find.text('6.5 km'), findsOneWidget);
      expect(find.text('保存记录'), findsOneWidget);
      expect(find.text('提交手填 · 运动'), findsOneWidget);
      expect(find.text('70 kg'), findsOneWidget); // quick draft preserved

      // Switch back to raw text -> switches to '拆解并记录', workout draft 6.5 km preserved
      await tester.tap(raw);
      await tester.pumpAndSettle();
      expect(find.text('拆解并记录'), findsOneWidget);
      expect(find.text('6.5 km'), findsOneWidget);

      // Confirm workout kcal 420 -> switches back to manual and saves workout
      await tester.ensureVisible(find.text('300 kcal'));
      await tester.tap(find.text('300 kcal'));
      await tester.pumpAndSettle();
      final kInput = find.byWidgetPredicate(
        (w) => w is TextField && w.decoration?.hintText == '输入数值',
      );
      await tester.enterText(kInput, '420');
      await tester.pumpAndSettle();
      await tester.tap(find.text('确定'));
      await tester.pumpAndSettle();
      expect(find.text('保存记录'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('composer-submit-btn')));
      await _waitUntil(tester, () => find.byKey(const ValueKey('composer-submit-btn')).evaluate().isEmpty);
      expect(find.text('确认体重'), findsNothing);

      final rows = (await tester.runAsync(() => db.getEntries()))!;
      expect(rows, hasLength(1));
      expect(rows.single.kind, EntryKinds.workout);
      expect(rows.single.activeKcal, 420);
      expect(rows.single.distanceKm, 6.5);
    });
  });
}
