import 'dart:convert';
import 'dart:io';
import 'package:archive/archive.dart';
import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/data/food_catalog.dart';
import 'package:delta_mobile/data/media_store.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/data/backup_service.dart';
import 'package:delta_mobile/ui/entry_detail_page.dart';
import 'package:delta_mobile/ui/saved_meals_page.dart';
import 'package:delta_mobile/ui/settings/food_calibration_page.dart';
import 'package:delta_mobile/ui/timeline/record_composer_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Future<AppDb> _openMemoryDb() =>
    AppDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);

void _setViewport(WidgetTester tester, {double width = 412, double height = 915}) {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  const today = '2026-12-26';
  const pastDay = '2026-12-20';

  SavedMeal buildBreakfastTemplate() {
    final now = '2026-12-26T08:00:00';
    return SavedMeal(
      id: 'tpl-breakfast-1',
      name: '工作日早餐',
      mealSlot: MealSlots.breakfast,
      items: const [
        MealItem(
          name: '鸡蛋',
          brandOrSpec: '普通大蛋',
          quantity: 2,
          unit: '个',
          amount: '2个',
          kcal: 145,
          proteinG: 12.5,
          carbsG: 1.5,
          fatG: 9.7,
          source: FoodSourceLabels.offlineReference,
        ),
        MealItem(
          name: '全麦面包',
          quantity: 2,
          unit: '片',
          amount: '2片',
          kcal: 161,
          proteinG: 6.3,
          carbsG: 28.5,
          fatG: 2.1,
          source: FoodSourceLabels.packaging,
        ),
        MealItem(
          name: '咖啡',
          brandOrSpec: '冰美式 350ml',
          quantity: 1,
          unit: '杯',
          amount: '1杯',
          kcal: 15,
          proteinG: 0.3,
          carbsG: 2.5,
          fatG: 0.0,
          source: FoodSourceLabels.manual,
        ),
      ],
      defaultKcal: 321,
      createdAt: now,
      updatedAt: now,
    );
  }

  group('D15-01 & D15-04 Saved meals, snapshot independence, precision', () {
    test('A01 save egg+bread+coffee, reuse at 0.5x replacing coffee with milk leaves template & history unchanged', () async {
      final db = await _openMemoryDb();
      addTearDown(db.db.close);

      // Original historical entry
      final hist = await db.insertEntry(
        occurredDate: pastDay,
        occurredAt: '${pastDay}T08:00:00',
        kind: EntryKinds.meal,
        rawText: '鸡蛋+面包+咖啡',
        mediaUrls: const [],
        summary: '鸡蛋+面包+咖啡',
        payload: {
          'kcal': 321,
          'items': buildBreakfastTemplate().items.map((e) => e.toJson()).toList(),
        },
        aiComment: '',
        status: EntryStatuses.confirmed,
      );

      final tpl = await db.saveEntryAsSavedMeal(
        hist,
        name: '早餐套餐',
        mealSlot: MealSlots.breakfast,
      );

      // Temporary reuse: 0.5x and swap coffee -> milk
      final overrideItems = [
        tpl.items[0],
        tpl.items[1],
        const MealItem(
          name: '纯牛奶',
          brandOrSpec: '250ml',
          quantity: 1,
          unit: '盒',
          amount: '1盒',
          kcal: 150,
          proteinG: 8.0,
          carbsG: 12.0,
          fatG: 8.0,
          source: FoodSourceLabels.packaging,
        ),
      ];
      final logged = await db.logSavedMeal(
        tpl,
        targetDate: today,
        multiplier: 0.5,
        overrideBaseItems: overrideItems,
      );

      expect(logged.occurredDate, today);
      // 0.5 * (145 -> 73) + (161 -> 81) + (150 -> 75) = 229
      expect(logged.knownKcal, 229);
      expect(logged.mealItems.map((e) => e.name).toList(), ['鸡蛋', '全麦面包', '纯牛奶']);
      expect(logged.mealItems[2].source, FoodSourceLabels.packaging);

      // Template remains untouched
      final reloadedTpl = await db.getSavedMealById(tpl.id);
      expect(reloadedTpl!.items.map((e) => e.name).toList(), ['鸡蛋', '全麦面包', '咖啡']);
      expect(reloadedTpl.totalKnownKcal, 321);
      expect(reloadedTpl.useCount, 1);

      // History entry remains untouched
      final reloadedHist = await db.getEntryById(hist.id);
      expect(reloadedHist!.knownKcal, 321);
      expect(reloadedHist.mealItems.map((e) => e.name).toList(), ['鸡蛋', '全麦面包', '咖啡']);
    });

    test('A02 repeated scaling 1 -> 0.5 -> 1.5 -> 0.5 -> 1 and toggleHalveMeal restore exact original values', () async {
      final tpl = buildBreakfastTemplate();
      final originalKcal = tpl.totalKnownKcal;
      final originalP = tpl.totalKnownProteinG;
      final originalC = tpl.totalKnownCarbsG;
      final originalF = tpl.totalKnownFatG;

      Map<String, dynamic> payloadAt(double m) => tpl.buildEntryPayload(multiplier: m);
      for (final m in [1.0, 0.5, 1.5, 0.5, 1.0]) {
        final p = payloadAt(m);
        if (m == 1.0) {
          expect(p['kcal'], originalKcal);
          expect(p['protein_g'], originalP);
          expect(p['carbs_g'], originalC);
          expect(p['fat_g'], originalF);
          final items = (p['items'] as List)
              .map((e) => MealItem.fromJson(Map<String, dynamic>.from(e as Map)))
              .toList();
          expect(items[0].kcal, 145);
          expect(items[1].kcal, 161);
        }
      }

      // Database toggleHalveMeal uses immutable base snapshot without rounding drift
      final db = await _openMemoryDb();
      addTearDown(db.db.close);
      var entry = await db.insertEntry(
        occurredDate: today,
        occurredAt: '${today}T09:00:00',
        kind: EntryKinds.meal,
        rawText: '奇数热量餐',
        mediaUrls: const [],
        summary: '奇数热量餐',
        payload: const {
          'kcal': 301,
          'protein_g': 12.5,
          'items': [
            {'name': '主菜', 'kcal': 301, 'protein_g': 12.5, 'kcal_known': true},
          ],
        },
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
      entry = (await db.toggleHalveMeal(entry.id))!;
      expect(entry.knownKcal, 151); // round(301 * 0.5)
      entry = (await db.toggleHalveMeal(entry.id))!;
      expect(entry.knownKcal, 301); // exact original, NOT 302!
      expect(entry.knownProteinG, 12.5);
      entry = (await db.toggleHalveMeal(entry.id))!;
      expect(entry.knownKcal, 151);
      entry = (await db.toggleHalveMeal(entry.id))!;
      expect(entry.knownKcal, 301);
      expect(entry.knownProteinG, 12.5);
    });

    test('A03 rename, edit, delete saved meal leaves historical records untouched', () async {
      final db = await _openMemoryDb();
      addTearDown(db.db.close);
      final tpl = await db.upsertSavedMeal(buildBreakfastTemplate());
      final logged = await db.logSavedMeal(tpl, targetDate: today);

      await db.renameSavedMeal(tpl.id, '周末早午餐');
      await db.upsertSavedMeal(
        (await db.getSavedMealById(tpl.id))!.copyWith(
          items: const [
            MealItem(
              name: '燕麦',
              kcal: 999,
              source: FoodSourceLabels.manual,
            ),
          ],
          defaultKcal: 999,
        ),
      );
      await db.deleteSavedMeal(tpl.id);

      expect(await db.getSavedMealById(tpl.id), isNull);
      final hist = await db.getEntryById(logged.id);
      expect(hist, isNotNull);
      expect(hist!.summary, '工作日早餐');
      expect(hist.knownKcal, 321);
      expect(hist.mealItems.map((e) => e.name).toList(), ['鸡蛋', '全麦面包', '咖啡']);
    });

    test('A07 offline CRUD works with no API key and no network', () async {
      final db = await _openMemoryDb();
      addTearDown(db.db.close);
      final ai = await db.getAiConfig();
      expect(ai.resolveRoute(false).apiKey, isEmpty);

      final created = await db.upsertSavedMeal(buildBreakfastTemplate());
      expect(await db.countSavedMeals(), 1);
      final renamed = await db.renameSavedMeal(created.id, '离线早餐');
      expect(renamed!.name, '离线早餐');
      final logged = await db.logSavedMeal(renamed, targetDate: today);
      expect(logged.knownKcal, 321);
      await db.deleteSavedMeal(created.id);
      expect(await db.countSavedMeals(), 0);
    });

    test('A11 backfilling past date writes to target date and reopens closed diet day without touching today', () async {
      final db = await _openMemoryDb();
      addTearDown(db.db.close);
      await db.saveProfile(const UserProfile(dailyCalorieBudget: 1900, budgetConfirmed: true));

      await db.insertEntry(
        occurredDate: today,
        occurredAt: '${today}T08:00:00',
        kind: EntryKinds.meal,
        rawText: '今日早餐',
        mediaUrls: const [],
        summary: '今日早餐',
        payload: const {'kcal': 400},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
      await db.insertEntry(
        occurredDate: pastDay,
        occurredAt: '${pastDay}T12:00:00',
        kind: EntryKinds.meal,
        rawText: '往日午餐',
        mediaUrls: const [],
        summary: '往日午餐',
        payload: const {'kcal': 600},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
      expect(await db.closeDietDay(today), isTrue);
      expect(await db.closeDietDay(pastDay), isTrue);

      final tpl = await db.upsertSavedMeal(buildBreakfastTemplate());
      final backfilled = await db.logSavedMeal(tpl, targetDate: pastDay);
      expect(backfilled.occurredDate, pastDay);

      final closed = await db.getClosedDietDays();
      final reopened = await db.getReopenedDietDays();
      expect(closed, contains(today));
      expect(closed, isNot(contains(pastDay)));
      expect(reopened, contains(pastDay));
    });

    test('A12 unknown kcal and unknown macros remain null and are never coerced to zero', () async {
      final db = await _openMemoryDb();
      addTearDown(db.db.close);
      final now = '2026-12-26T09:00:00';
      final tpl = await db.upsertSavedMeal(
        SavedMeal(
          id: 'tpl-unknown',
          name: '外食汤粉',
          mealSlot: MealSlots.lunch,
          items: const [
            MealItem(
              name: '汤粉',
              amount: '1碗',
              kcal: 0,
              kcalKnown: false,
              proteinG: null,
              carbsG: null,
              fatG: null,
              source: FoodSourceLabels.pending,
            ),
          ],
          createdAt: now,
          updatedAt: now,
        ),
      );
      expect(tpl.totalKnownKcal, isNull);
      expect(tpl.totalKnownProteinG, isNull);

      final logged = await db.logSavedMeal(tpl, targetDate: today);
      expect(logged.knownKcal, isNull);
      expect(logged.knownProteinG, isNull);
      expect(logged.knownCarbsG, isNull);
      expect(logged.knownFatG, isNull);
      expect(logged.mealItems.single.kcalKnown, isFalse);
      expect(logged.mealItems.single.displaySource, FoodSourceLabels.pending);

      final trends = await db.getTrends(today, days: 7);
      expect(trends.today.hasUnknownMealEnergy, isTrue);
      expect(trends.today.proteinText, '待补充');
    });
  });

  group('D15-03 Personal food memory, calibration rules, and spec isolation', () {
    test('A04 three consecutive identical corrections prompt once; decline prevents repeat prompts', () async {
      final db = await _openMemoryDb();
      addTearDown(db.db.close);

      final r1 = await db.recordFoodCorrection(
        name: '鸡腿饭',
        brandOrSpec: '公司食堂',
        portion: '1份',
        kcal: 620,
        proteinG: 32,
      );
      expect(r1.shouldPrompt, isFalse);
      final r2 = await db.recordFoodCorrection(
        name: '鸡腿饭',
        brandOrSpec: '公司食堂',
        portion: '1份',
        kcal: 620,
        proteinG: 32,
      );
      expect(r2.shouldPrompt, isFalse);
      final r3 = await db.recordFoodCorrection(
        name: '鸡腿饭',
        brandOrSpec: '公司食堂',
        portion: '1份',
        kcal: 620,
        proteinG: 32,
      );
      expect(r3.shouldPrompt, isTrue);

      await db.declineFoodCorrectionPrompt(specKey: r3.specKey, valueKey: r3.valueKey);
      // Declined value must not nag again even after 3 more identical edits.
      for (var i = 0; i < 4; i++) {
        final next = await db.recordFoodCorrection(
          name: '鸡腿饭',
          brandOrSpec: '公司食堂',
          portion: '1份',
          kcal: 620,
          proteinG: 32,
        );
        expect(next.shouldPrompt, isFalse);
      }
      expect(await db.countCalibratedFoods(), 0);
    });

    test('A05 different brand or spec never merge or pollute calibrations or offline candidates', () async {
      final db = await _openMemoryDb();
      addTearDown(db.db.close);

      await db.upsertCalibratedFood(
        CalibratedFood(
          id: '',
          name: '纯牛奶',
          brandOrSpec: '全脂 250ml',
          portion: '1盒',
          kcal: 165,
          protein: 8.2,
          carbsKnown: false,
          fatKnown: false,
          source: FoodSourceLabels.packaging,
          updatedAt: '2026-12-26T08:00:00',
        ),
      );
      await db.upsertCalibratedFood(
        CalibratedFood(
          id: '',
          name: '纯牛奶',
          brandOrSpec: '脱脂 200ml',
          portion: '1盒',
          kcal: 68,
          protein: 6.4,
          source: FoodSourceLabels.packaging,
          updatedAt: '2026-12-26T08:01:00',
        ),
      );

      final list = await db.listCalibratedFoods();
      expect(list, hasLength(2));

      final candidates = FoodCatalog.matchOfflineCandidates(
        rawText: '早餐喝了纯牛奶',
        calibratedFoods: list,
      );
      expect(candidates, hasLength(2));
      expect(candidates.map((c) => c.detailHint).join(' '), contains('全脂 250ml'));
      expect(candidates.map((c) => c.detailHint).join(' '), contains('脱脂 200ml'));

      // Unknown macros from calibrated food remain null (never coerced to 0)
      final fullFat = candidates.firstWhere((c) => c.detailHint.contains('全脂'));
      final est = fullFat.estimate(count: 1);
      expect(est.protein, 8.2);
      expect(est.carbs, isNull);
      expect(est.fat, isNull);
    });

    test('A08 legacy backup import, v2->v3 migration, JSON/ZIP round-trip, merge dedupe & ID conflict resolution', () async {
      final tmp = Directory.systemTemp.createTempSync('delta_d15_bak_');
      addTearDown(() {
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });
      final media = MediaStore(tmp);

      // 1. Simulate legacy v2 SQLite database upgrade to v3
      final v2Path = p.join(tmp.path, 'legacy_v2.db');
      final rawDb = await databaseFactoryFfi.openDatabase(
        v2Path,
        options: OpenDatabaseOptions(
          version: 2,
          onCreate: (db, _) async {
            await db.execute('''
              CREATE TABLE entries (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                occurred_date TEXT NOT NULL,
                occurred_at TEXT NOT NULL,
                kind TEXT NOT NULL,
                raw_text TEXT NOT NULL DEFAULT '',
                media_json TEXT NOT NULL DEFAULT '[]',
                summary TEXT NOT NULL DEFAULT '',
                payload_json TEXT NOT NULL DEFAULT '{}',
                ai_comment TEXT NOT NULL DEFAULT '',
                status TEXT NOT NULL DEFAULT 'confirmed',
                created_at TEXT NOT NULL,
                deleted_at TEXT NULL,
                sync_uuid TEXT NOT NULL DEFAULT '',
                updated_at TEXT NOT NULL DEFAULT ''
              );
            ''');
            await db.execute('''
              CREATE TABLE messages (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                role TEXT NOT NULL,
                content TEXT NOT NULL,
                media_json TEXT NOT NULL DEFAULT '[]',
                linked_entry_ids_json TEXT NOT NULL DEFAULT '[]',
                created_at TEXT NOT NULL,
                sync_uuid TEXT NOT NULL DEFAULT ''
              );
            ''');
            await db.execute('CREATE TABLE settings (key TEXT PRIMARY KEY, value TEXT NOT NULL);');
            await db.execute('''
              CREATE TABLE daily_weather (
                date TEXT PRIMARY KEY, wmo_code INTEGER NULL, condition TEXT NOT NULL,
                label TEXT NOT NULL, temp_min REAL NULL, temp_max REAL NULL,
                temp_current REAL NULL, is_manual INTEGER NOT NULL DEFAULT 0, updated_at TEXT NOT NULL
              );
            ''');
            await db.execute('''
              CREATE TABLE calibrated_foods (
                id TEXT PRIMARY KEY, name TEXT NOT NULL, portion TEXT NOT NULL,
                kcal REAL NOT NULL, protein REAL NOT NULL DEFAULT 0, carbs REAL NOT NULL DEFAULT 0,
                fat REAL NOT NULL DEFAULT 0, note TEXT NOT NULL DEFAULT '', updated_at TEXT NOT NULL
              );
            ''');
            await db.insert('calibrated_foods', {
              'id': 'legacy-cal-1',
              'name': '旧版牛奶',
              'portion': '1盒',
              'kcal': 150,
              'protein': 7.5,
              'carbs': 10.0,
              'fat': 8.0,
              'note': '',
              'updated_at': '2026-01-01T00:00:00',
            });
          },
        ),
      );
      await rawDb.close();

      final db = await AppDb.openAt(v2Path, factory: databaseFactoryFfi);
      addTearDown(db.db.close);
      final migratedCal = await db.listCalibratedFoods();
      expect(migratedCal, hasLength(1));
      expect(migratedCal.single.name, '旧版牛奶');
      expect(migratedCal.single.proteinKnown, isTrue);

      // 2. Legacy JSON backup without savedMeals imports cleanly
      final legacyJson = jsonEncode({
        'exportedAt': '2026-01-01T10:00:00',
        'profile': {'dailyCalorieBudget': 1850, 'budgetConfirmed': true},
        'entries': [],
        'trashEntries': [],
        'messages': [],
      });
      final legacyRes = await BackupService.importBackupBytes(
        bytes: Uint8List.fromList(utf8.encode(legacyJson)),
        fileName: 'legacy.json',
        db: db,
        media: media,
        replaceExisting: false,
      );
      expect(legacyRes.importedEntries, 0);

      // 3. New ZIP export/import round-trip with savedMeals & v3 calibratedFoods
      final tpl = await db.upsertSavedMeal(buildBreakfastTemplate());
      final zipBytes = await BackupService.exportZipBytes(db, media);
      final restoreDb = await AppDb.openAt(
        p.join(tmp.path, 'restore.db'),
        factory: databaseFactoryFfi,
      );
      addTearDown(restoreDb.db.close);

      await BackupService.importBackupBytes(
        bytes: zipBytes,
        fileName: 'd15.zip',
        db: restoreDb,
        media: media,
        replaceExisting: true,
      );
      expect(await restoreDb.countSavedMeals(), 1);
      expect(await restoreDb.countCalibratedFoods(), 1);

      // 4. Duplicate merge skips exact duplicate
      final dupRes = await BackupService.importBackupBytes(
        bytes: zipBytes,
        fileName: 'd15.zip',
        db: restoreDb,
        media: media,
        replaceExisting: false,
      );
      expect(await restoreDb.countSavedMeals(), 1);
      expect(dupRes.skippedDuplicates, greaterThanOrEqualTo(2));

      // 5. ID conflict with DIFFERENT content keeps BOTH templates & calibrations
      final conflictSnap = ExportSnapshot(
        exportedAt: '2026-12-26T12:00:00',
        profile: const UserProfile(),
        entries: const [],
        trashEntries: const [],
        messages: const [],
        calibratedFoods: [
          CalibratedFood(
            id: 'legacy-cal-1',
            name: '不同品牌牛奶',
            brandOrSpec: '有机 250ml',
            portion: '1盒',
            kcal: 180,
            updatedAt: '2026-12-26T12:00:00',
          ),
        ],
        savedMeals: [
          tpl.copyWith(name: '冲突ID的晚餐', mealSlot: MealSlots.dinner),
        ],
      );
      await restoreDb.importSnapshot(conflictSnap, replaceExisting: false);
      expect(await restoreDb.countSavedMeals(), 2);
      expect(await restoreDb.countCalibratedFoods(), 2);
    });
  });

  group('D15-02 Simplified record composer & anti-double-tap widget tests', () {
    testWidgets('A10 small screen shows 3 primary entries without scrolling or overflow, even with keyboard', (tester) async {
      final db = (await tester.runAsync(_openMemoryDb))!;
      final tmp = Directory.systemTemp.createTempSync('delta_d15_ui_');
      addTearDown(() async {
        await tester.runAsync(() => db.db.close());
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });
      _setViewport(tester, width: 320, height: 568);

      final errors = <FlutterErrorDetails>[];
      final prevOnError = FlutterError.onError;
      FlutterError.onError = (details) => errors.add(details);
      addTearDown(() => FlutterError.onError = prevOnError);

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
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
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pumpAndSettle();

      expect(find.byKey(const ValueKey('composer-entry-text')), findsOneWidget);
      expect(find.byKey(const ValueKey('composer-entry-camera')), findsOneWidget);
      expect(find.byKey(const ValueKey('composer-entry-saved-meal')), findsOneWidget);
      expect(find.text('文字输入'), findsOneWidget);
      expect(find.text('拍照记录'), findsOneWidget);
      expect(find.text('常用餐'), findsOneWidget);

      // Detailed fields are collapsed by default
      expect(find.text('简短备注（可选）'), findsNothing);
      expect(errors, isEmpty);

      // Simulate soft keyboard open
      tester.view.viewInsets = const FakeViewPadding(bottom: 240);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(find.text('拆解并记录'), findsOneWidget);
      expect(errors, isEmpty);
    });

    testWidgets('A06 cancel camera, toggle details, keep draft text and backfill date intact', (tester) async {
      final db = (await tester.runAsync(_openMemoryDb))!;
      final tmp = Directory.systemTemp.createTempSync('delta_d15_draft_');
      addTearDown(() async {
        await tester.runAsync(() => db.db.close());
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });
      // Mock ImagePicker channel to simulate user cancelling camera (returns null).
      const channel = MethodChannel('plugins.flutter.io/image_picker');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async => null);
      addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null));

      _setViewport(tester, width: 390, height: 844);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showRecordComposerSheet(
                  context: ctx,
                  db: db,
                  media: MediaStore(tmp),
                  initialDate: pastDay,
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
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
      await tester.pumpAndSettle();

      // Target backfill date is clearly displayed
      expect(find.textContaining('补记'), findsOneWidget);

      // Enter draft text
      await tester.enterText(find.byType(TextField).first, '午餐吃了鸡蛋和全麦面包');
      await tester.pump();

      // Tap camera and cancel (mock returns null)
      await tester.tap(find.byKey(const ValueKey('composer-entry-camera')));
      await tester.pumpAndSettle();
      expect(find.text('午餐吃了鸡蛋和全麦面包'), findsOneWidget);

      // Expand details then collapse details
      await tester.tap(find.text('手动填写 / 详细'));
      await tester.pumpAndSettle();
      expect(find.text('简短备注（可选）'), findsOneWidget);
      await tester.tap(find.text('收起详细字段'));
      await tester.pumpAndSettle();

      // Draft text and backfill date remain untouched
      expect(find.text('午餐吃了鸡蛋和全麦面包'), findsOneWidget);
      expect(find.textContaining('补记'), findsOneWidget);
    });

    testWidgets('A09 rapid double-tap on saved meal confirm creates only one entry', (tester) async {
      final db = (await tester.runAsync(_openMemoryDb))!;
      addTearDown(() async => tester.runAsync(() => db.db.close()));
      final tpl = (await tester.runAsync(() => db.upsertSavedMeal(buildBreakfastTemplate())))!;

      _setViewport(tester, width: 390, height: 844);
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () => showSavedMealReuseSheet(
                  context: ctx,
                  db: db,
                  meal: tpl,
                  targetDate: today,
                ),
                child: const Text('reuse'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('reuse'));
      await tester.pumpAndSettle();

      final confirmBtn = find.text('确认记入这一餐');
      expect(confirmBtn, findsOneWidget);
      await tester.tap(confirmBtn);
      await tester.tap(confirmBtn, warnIfMissed: false);
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 120)));
      await tester.pumpAndSettle();

      final entries = (await tester.runAsync(() => db.getEntries()))!;
      expect(entries, hasLength(1));
      expect(entries.single.knownKcal, 321);
    });

    testWidgets('calibration suggestion dialog shows required question text', (tester) async {
      bool? answer;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (ctx) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  answer = await showCalibrationSuggestionDialog(
                    context: ctx,
                    name: '纯牛奶',
                    brandOrSpec: '低脂 250ml',
                    portion: '1盒',
                    kcal: 112,
                    proteinG: 8.5,
                  );
                },
                child: const Text('ask'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('ask'));
      await tester.pumpAndSettle();
      expect(find.text('以后都按这个数值记录吗？'), findsOneWidget);
      await tester.tap(find.text('暂不记住'));
      await tester.pumpAndSettle();
      expect(answer, isFalse);
    });
  });

  group('Codex D15 R1 edge-case regressions', () {
    test('P0-01 ZIP and JSON reject malformed savedMeals while allowing legacy missing and empty list', () async {
      final db = await _openMemoryDb();
      addTearDown(db.db.close);
      final tmp = Directory.systemTemp.createTempSync('delta_d15_r1_p0_');
      addTearDown(() {
        if (tmp.existsSync()) tmp.deleteSync(recursive: true);
      });
      final media = MediaStore(tmp);
      await db.upsertSavedMeal(buildBreakfastTemplate());

      // Malformed savedMeals inside ZIP must reject and keep existing template
      final badMap = (await db.exportSnapshot()).toJson();
      badMap['savedMeals'] = [
        {
          'id': 'bad-1',
          'name': 'Bad',
          'items': [{}],
        },
      ];
      final badZip = Uint8List.fromList(
        ZipEncoder().encodeBytes(
          Archive()..addFile(ArchiveFile.string('export.json', jsonEncode(badMap))),
        ),
      );
      final badZipFile = File(p.join(tmp.path, 'bad.zip'))..writeAsBytesSync(badZip);
      await expectLater(
        () => BackupService.importBackupFile(
          file: badZipFile,
          fileName: 'bad.zip',
          db: db,
          media: media,
          replaceExisting: true,
        ),
        throwsA(isA<FormatException>()),
      );
      expect(await db.countSavedMeals(), 1);

      // Valid empty list is still accepted
      final emptyMap = (await db.exportSnapshot()).toJson();
      emptyMap['savedMeals'] = <Map<String, dynamic>>[];
      await BackupService.importBackupBytes(
        bytes: Uint8List.fromList(utf8.encode(jsonEncode(emptyMap))),
        fileName: 'empty.json',
        db: db,
        media: media,
        replaceExisting: true,
      );
      expect(await db.countSavedMeals(), 0);

      // Legacy backup omitting savedMeals field is accepted
      final legacyMap = (await db.exportSnapshot()).toJson()..remove('savedMeals');
      await BackupService.importBackupBytes(
        bytes: Uint8List.fromList(utf8.encode(jsonEncode(legacyMap))),
        fileName: 'legacy.json',
        db: db,
        media: media,
        replaceExisting: false,
      );
      expect(await db.countSavedMeals(), 0);
    });

    test('P1-02 editing already-halved meal or removing item resets halve base without touching template', () async {
      final db = await _openMemoryDb();
      addTearDown(db.db.close);
      final tpl = await db.upsertSavedMeal(buildBreakfastTemplate());
      final logged = await db.logSavedMeal(tpl, targetDate: today);

      // Halve first, then edit to Milk 240, then halve & restore
      final halved1 = (await db.toggleHalveMeal(logged.id))!;
      expect(halved1.isHalved, isTrue);
      final edited = (await db.updateEntry(
        logged.id,
        payload: {
          ...halved1.payload,
          'kcal': 240,
          'items': [const MealItem(name: '牛奶', kcal: 240).toJson()],
        },
      ))!;
      expect(edited.isHalved, isFalse);
      final halved2 = (await db.toggleHalveMeal(edited.id))!;
      expect(halved2.knownKcal, 120);
      expect(halved2.mealItems.single.name, '牛奶');
      final restored = (await db.toggleHalveMeal(edited.id))!;
      expect(restored.knownKcal, 240);

      // Original template remains intact
      final reloadedTpl = await db.getSavedMealById(tpl.id);
      expect(reloadedTpl!.totalKnownKcal, 321);
      expect(reloadedTpl.items, hasLength(3));
    });

    test('P1-03 halve and restore preserve explicit total when it differs from item sum', () async {
      final db = await _openMemoryDb();
      addTearDown(db.db.close);
      final e = await db.insertEntry(
        occurredDate: today,
        occurredAt: '${today}T12:00:00',
        kind: EntryKinds.meal,
        rawText: '显式总量餐',
        mediaUrls: const [],
        summary: '显式总量餐',
        payload: const {
          'kcal': 500,
          'protein_g': 20.0,
          'items': [
            {'name': '米饭', 'kcal': 400, 'protein_g': 10.0},
          ],
        },
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
      final half = (await db.toggleHalveMeal(e.id))!;
      expect(half.knownKcal, 250);
      expect(half.knownProteinG, 10.0);
      expect(half.mealItems.single.kcal, 200);
      final whole = (await db.toggleHalveMeal(e.id))!;
      expect(whole.knownKcal, 500);
      expect(whole.knownProteinG, 20.0);
      expect(whole.mealItems.single.kcal, 400);
    });

    testWidgets('P1-04 explicit zero kcal and protein remain zero on detail edit save', (tester) async {
      final db = (await tester.runAsync(_openMemoryDb))!;
      final dir = Directory.systemTemp.createTempSync('delta_d15_r1_zero_');
      addTearDown(() async {
        await tester.runAsync(() => db.db.close());
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });
      final entry = (await tester.runAsync(() => db.insertEntry(
            occurredDate: today,
            occurredAt: '${today}T10:00:00',
            kind: EntryKinds.meal,
            rawText: '无糖黑咖',
            mediaUrls: const [],
            summary: '无糖黑咖',
            payload: const {
              'kcal': 0,
              'protein_g': 0.0,
              'items': [
                {'name': '水', 'kcal': 0, 'kcal_known': true, 'protein_g': 0.0},
              ],
            },
            aiComment: '',
            status: EntryStatuses.confirmed,
          )))!;

      var saved = false;
      await tester.pumpWidget(
        MaterialApp(
          home: EntryDetailPage(
            db: db,
            media: MediaStore(dir),
            initialEntry: entry,
            initialEditing: true,
            onChanged: () async => saved = true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pump();
      for (var i = 0; i < 40 && !saved; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      expect(saved, isTrue);
      final got = (await tester.runAsync(() => db.getEntryById(entry.id)))!;
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 5));
      expect(got.knownKcal, 0);
      expect(got.knownProteinG, 0.0);
    });
  });
}
