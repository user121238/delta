import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  const date = '2026-01-15';
  late AppDb db;
  setUp(() async {
    db = await AppDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);
  });
  tearDown(() async {
    await db.db.close();
  });
  Future<EntryItem> add(Map<String, dynamic> p) => db.insertEntry(
    occurredDate: date,
    occurredAt: date + 'T08:00:00',
    kind: EntryKinds.meal,
    rawText: 'milk',
    mediaUrls: const [],
    summary: 'milk',
    payload: p,
    aiComment: '',
    status: EntryStatuses.confirmed,
  );
  Future<List<double?>> protein(Map<String, dynamic> p) async {
    final e = await add(p);
    final h = (await db.toggleHalveMeal(e.id))!;
    final w = (await db.toggleHalveMeal(e.id))!;
    final values = [e.knownProteinG, h.knownProteinG, w.knownProteinG];
    print('protein: $values');
    return values;
  }

  test('protein total only, no calories', () async {
    expect(await protein({'protein_g': 12.0}), [12, 6, 12]);
  });
  test('protein total entered on a meal with item calories only', () async {
    expect(
      await protein({
        'kcal': 100,
        'protein_g': 12.0,
        'items': [
          {'name': 'Milk', 'kcal': 100},
        ],
      }),
      [12, 6, 12],
    );
  });
  test('explicit protein differs from item, identical calories', () async {
    expect(
      await protein({
        'kcal': 100,
        'protein_g': 12.0,
        'items': [
          {'name': 'Milk', 'kcal': 100, 'protein_g': 8.0},
        ],
      }),
      [12, 6, 12],
    );
  });
  test(
    '1.5x meal stays consistent with single item after halve and restore',
    () async {
      final m = await db.upsertSavedMeal(
        const SavedMeal(
          id: 't',
          name: 'Milk',
          items: [MealItem(name: 'Milk', kcal: 100, proteinG: 10)],
          createdAt: date,
          updatedAt: date,
        ),
      );
      final e = await db.logSavedMeal(m, targetDate: date, multiplier: 1.5);
      final h = (await db.toggleHalveMeal(e.id))!;
      final w = (await db.toggleHalveMeal(e.id))!;
      final data = [
        for (final entry in [e, h, w])
          [entry.knownKcal, entry.mealItems.single.knownKcal],
      ];
      print('kcal [total,item]: $data');
      expect(data.every((pair) => pair.first == pair.last), isTrue);
      expect(w.knownKcal, e.knownKcal);
    },
  );
  test('legacy already halved item returns to a full serving', () async {
    final e = await add({
      'is_halved': true,
      'kcal': 50,
      'items': [
        {'name': 'Milk', 'kcal': 50},
      ],
    });
    expect(e.isHalved, isTrue);
    final w = (await db.toggleHalveMeal(e.id))!;
    print(
      'legacy [total,item]: ${w.knownKcal},${w.mealItems.single.knownKcal}',
    );
    expect([w.knownKcal, w.mealItems.single.knownKcal], [100, 100]);
  });
}
