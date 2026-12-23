import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/data/food_catalog.dart';
import 'package:delta_mobile/models/delta_models.dart';

void main() {
  sqfliteFfiInit();

  test('bundled food_calories.json loads cleanly with valid nutrition data', () {
    final raw = File('assets/data/food_calories.json').readAsStringSync();
    final data = FoodCatalog.parseJson(raw);

    expect(data.categories.length, 15);
    expect(data.items.length, greaterThanOrEqualTo(1600));

    // Confirm common Chinese foods exist with realistic macros.
    final chicken = FoodCatalog.search(data, '鸡胸脯肉');
    expect(chicken, isNotEmpty);
    expect(chicken.first.name, '鸡胸脯肉');
    expect(chicken.first.kcal, inInclusiveRange(100, 150));
    expect(chicken.first.proteinG, greaterThan(20));

    final rice = FoodCatalog.search(data, '米饭');
    expect(rice, isNotEmpty);
    expect(rice.first.name, contains('米饭'));
    expect(rice.first.carbsG, greaterThan(20));

    // Scale to 150g accurately.
    final scaled = chicken.first.scaleToGrams(150);
    expect(scaled.kcal, closeTo(chicken.first.kcal * 1.5, 1.0));
    expect(scaled.protein, closeTo(chicken.first.proteinG * 1.5, 0.2));

    // Category filter returns only matching category items.
    final eggs = FoodCatalog.search(data, '', category: '蛋类及其制品');
    expect(eggs, isNotEmpty);
    expect(eggs.every((e) => e.category == '蛋类及其制品'), isTrue);

    // Zero bogus negative values across entire dataset.
    for (final item in data.items) {
      expect(item.kcal, greaterThanOrEqualTo(0));
      expect(item.proteinG, greaterThanOrEqualTo(0));
      expect(item.carbsG, greaterThanOrEqualTo(0));
      expect(item.fatG, greaterThanOrEqualTo(0));
      expect(item.fiberG, greaterThanOrEqualTo(0));
      expect(item.sodiumMg, greaterThanOrEqualTo(0));
    }
  });

  test('matchFromText extracts foods and snapshot keeps personal calibration higher priority',
      () async {
    final raw = File('assets/data/food_calories.json').readAsStringSync();
    final data = FoodCatalog.parseJson(raw);

    final hits = FoodCatalog.matchFromText(data, '午餐吃了150g鸡胸肉和一碗米饭，还有两个鸡蛋');
    final names = hits.map((e) => e.name).toList();
    expect(names.any((n) => n.contains('鸡胸')), isTrue);
    expect(names.any((n) => n.contains('米饭')), isTrue);
    expect(names.any((n) => n.contains('鸡蛋')), isTrue);

    final tmpDir = Directory.systemTemp.createTempSync('delta_catalog_ctx_');
    final db = await AppDb.openAt(
      p.join(tmpDir.path, 'delta.db'),
      factory: databaseFactoryFfi,
    );
    try {
      await db.upsertCalibratedFood(
        const CalibratedFood(
          id: 'custom_chicken',
          name: '鸡胸脯肉',
          portion: '100g',
          kcal: 165,
          protein: 31,
          carbs: 0,
          fat: 3.6,
          note: '自家煎',
          updatedAt: '2026-12-23T08:00:00',
        ),
      );
      final snap = await db.buildDynamicContextSnapshot(
        '2026-12-23',
        queryHint: '晚餐 鸡胸脯肉 150g 配米饭',
        foodCatalog: data,
      );
      expect(snap, contains('【用户个人食物热量校准基准】'));
      expect(snap, contains('【中国食物成分表参考基准（每100g可食部，优先级低于个人校准）】'));
      expect(snap, contains('米饭'));
      // Duplicate exact name should be omitted from reference table when already in personal calibration.
      final refSection = snap.split('【中国食物成分表参考基准')[1];
      expect(refSection, isNot(contains('- 鸡胸脯肉:')));
    } finally {
      await db.db.close();
      if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
    }
  });

  test('natural unit mapping resolves common household portions without false positives', () {
    final raw = File('assets/data/food_calories.json').readAsStringSync();
    final data = FoodCatalog.parseJson(raw);

    FoodCatalogItem firstMatch(String query) => FoodCatalog.search(data, query).first;

    final rice = firstMatch('米饭（蒸，代表值）');
    final riceUnit = FoodCatalog.defaultUnit(rice);
    expect(riceUnit, isNotNull);
    expect(riceUnit!.label, '碗');
    expect(riceUnit.grams, 180);
    expect(FoodCatalog.formatPickAmount(180, unit: riceUnit, count: 1), '1碗 (180g)');
    expect(FoodCatalog.formatPickAmount(270, unit: riceUnit, count: 1.5), '1.5碗 (270g)');
    expect(FoodCatalog.formatPickAmount(150), '150g');

    final egg = firstMatch('鸡蛋（煮）');
    expect(FoodCatalog.defaultUnit(egg)?.label, '个(中)');
    expect(FoodCatalog.defaultUnit(egg)?.grams, 50);

    // Separated egg white / powder must not receive whole-egg units.
    final eggWhite = firstMatch('鸡蛋白');
    expect(FoodCatalog.unitsFor(eggWhite), isEmpty);

    // Milk & oil.
    final milk = firstMatch('纯牛奶（代表值，全脂）');
    expect(FoodCatalog.defaultUnit(milk)?.label, '盒');
    expect(FoodCatalog.defaultUnit(milk)?.grams, 250);

    final oil = firstMatch('花生油');
    expect(FoodCatalog.unitsFor(oil).map((u) => u.label), containsAll(['茶匙', '汤匙', '瓷勺']));

    // Banana vs red-banana-apple false positive check.
    final banana = firstMatch('香蕉［甘蕉］');
    expect(FoodCatalog.defaultUnit(banana)?.label, '根(中)');
    final bananaApple = firstMatch('红香蕉苹果');
    expect(FoodCatalog.defaultUnit(bananaApple)?.label, '个(中)');

    // Bread-fish must not match bread.
    final breadFish = firstMatch('绿鳍马面鲀［面包鱼、橡皮鱼］');
    expect(FoodCatalog.unitsFor(breadFish), isEmpty);

    // Fuzzy search strips weights/parenthetical text and falls back to 2-gram overlap.
    final fuzzyChicken = FoodCatalog.search(data, '煎鸡胸肉 150g', fuzzy: true);
    expect(fuzzyChicken.any((e) => e.name == '鸡胸脯肉'), isTrue);

    final fuzzyMilkPowder = FoodCatalog.search(data, '雪花中老年营养奶粉', fuzzy: true);
    expect(fuzzyMilkPowder.any((e) => e.name.contains('奶粉')), isTrue);
  });

  test('MealItem preserves optional macros and stays backward compatible with legacy JSON', () {
    final legacy = MealItem.fromJson({'name': '米饭', 'amount': '1碗', 'kcal': 209});
    expect(legacy.hasMacros, isFalse);
    expect(legacy.toJson().containsKey('protein_g'), isFalse);

    const rich = MealItem(
      name: '鸡胸脯肉',
      amount: '整块 (150g)',
      kcal: 199,
      proteinG: 36.9,
      carbsG: 0,
      fatG: 5.7,
    );
    expect(rich.hasMacros, isTrue);
    final roundtrip = MealItem.fromJson(rich.toJson());
    expect(roundtrip.proteinG, 36.9);
    expect(roundtrip.carbsG, 0);
    expect(roundtrip.fatG, 5.7);
  });

  test('empty browse sorts everyday Chinese foods and categories before obscure items', () {
    final raw = File('assets/data/food_calories.json').readAsStringSync();
    final data = FoodCatalog.parseJson(raw);

    final orderedCats = FoodCatalog.sortedCategories(data.categories);
    expect(orderedCats.first, '谷类及其制品');
    expect(orderedCats.last, '其他类');

    final topAll = FoodCatalog.search(data, '', limit: 10).map((e) => e.name).toList();
    expect(topAll.first, '米饭（蒸，代表值）');
    expect(topAll, containsAll(['鸡蛋（煮）', '纯牛奶（代表值，全脂）', '鸡胸脯肉']));

    final topDairy = FoodCatalog.search(data, '', category: '乳类及其制品', limit: 5)
        .map((e) => e.name)
        .toList();
    expect(topDairy.first, contains('纯牛奶'));
    expect(topDairy.any((n) => n.contains('中老年营养奶粉')), isFalse);

    final topFruit = FoodCatalog.search(data, '', category: '水果类及其制品', limit: 5)
        .map((e) => e.name)
        .toList();
    expect(topFruit.first, contains('香蕉'));
    expect(topFruit.any((n) => n.contains('苹果')), isTrue);
  });

  test('matchFromText blocks derivative oil/powder false positives and catches milk/aliases', () {
    final raw = File('assets/data/food_calories.json').readAsStringSync();
    final data = FoodCatalog.parseJson(raw);

    final eggHits = FoodCatalog.matchFromText(data, '早餐吃了2个鸡蛋').map((e) => e.name).toList();
    expect(eggHits.any((n) => n.contains('鸡蛋')), isTrue);
    expect(eggHits.any((n) => n.contains('鸡蛋粉')), isFalse);

    final cornHits = FoodCatalog.matchFromText(data, '中午吃一根玉米和花生').map((e) => e.name).toList();
    expect(cornHits.any((n) => n.contains('玉米油') || n.contains('花生油') || n.contains('淀粉')), isFalse);

    final milkHits = FoodCatalog.matchFromText(data, '喝了250ml牛奶和西红柿土豆').map((e) => e.name).toList();
    expect(milkHits.any((n) => n.contains('牛奶')), isTrue);
    expect(milkHits.any((n) => n.contains('番茄')), isTrue);
    expect(milkHits.any((n) => n.contains('马铃薯')), isTrue);
  });

  test('finite guards sanitize NaN/Infinity and toggleHalveMeal scales item macros', () async {
    final raw = File('assets/data/food_calories.json').readAsStringSync();
    final data = FoodCatalog.parseJson(raw);
    final rice = FoodCatalog.search(data, '米饭（蒸，代表值）').first;
    final safeScaled = rice.scaleToGrams(double.nan);
    expect(safeScaled.kcal.isFinite, isTrue);

    final sanitized = MealItem.fromJson({'name': '测试', 'kcal': 'NaN', 'protein_g': 'Infinity'});
    expect(sanitized.kcal, 0);
    expect(sanitized.proteinG, isNull);

    final tmpDir = Directory.systemTemp.createTempSync('delta_halve_macro_');
    final db = await AppDb.openAt(
      p.join(tmpDir.path, 'delta.db'),
      factory: databaseFactoryFfi,
    );
    try {
      final entry = await db.insertEntry(
        occurredDate: '2026-12-23',
        occurredAt: '2026-12-23T12:00:00',
        kind: EntryKinds.meal,
        rawText: '鸡胸米饭',
        mediaUrls: const [],
        summary: '鸡胸米饭',
        payload: {
          'kcal': 400,
          'protein_g': 40.0,
          'carbs_g': 44.0,
          'fat_g': 6.0,
          'items': [
            {'name': '鸡胸脯肉', 'amount': '150g', 'kcal': 200, 'protein_g': 36.0, 'carbs_g': 0.0, 'fat_g': 5.0},
            {'name': '米饭', 'amount': '1碗', 'kcal': 200, 'protein_g': 4.0, 'carbs_g': 44.0, 'fat_g': 1.0},
          ],
        },
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
      final halved = await db.toggleHalveMeal(entry.id);
      expect(halved, isNotNull);
      expect(halved!.kcal, 200);
      expect(halved.proteinG, 20.0);
      expect(halved.mealItems.first.kcal, 100);
      expect(halved.mealItems.first.proteinG, 18.0);
      expect(halved.mealItems.last.carbsG, 22.0);
      expect(halved.mealItems.first.fatG, 2.5);

      // Backup merge drops unmapped linkedEntryIds instead of colliding with local ID=1.
      await db.importSnapshot(
        ExportSnapshot(
          exportedAt: '2026-12-23T12:00:00',
          profile: const UserProfile(),
          entries: const [],
          trashEntries: const [],
          messages: [
            ChatMessageItem(
              id: 99,
              role: 'assistant',
              content: '引用已删除条目',
              mediaUrls: const [],
              linkedEntryIds: [entry.id],
              createdAt: '2026-12-23T12:05:00',
              syncUuid: 'msg-unmapped-1',
            ),
          ],
        ),
        replaceExisting: false,
      );
      final msgs = await db.getMessages();
      expect(msgs.single.linkedEntryIds, isEmpty);

      // Replace import with empty bodyTagOptions resets stale local custom options.
      await db.saveBodyTagOptions(['自定义标签']);
      await db.importSnapshot(
        const ExportSnapshot(
          exportedAt: '2026-12-23T12:06:00',
          profile: UserProfile(),
          entries: [],
          trashEntries: [],
          messages: [],
        ),
        replaceExisting: true,
      );
      expect(await db.getBodyTagOptions(), isNot(contains('自定义标签')));
    } finally {
      await db.db.close();
      if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
    }
  });
}
