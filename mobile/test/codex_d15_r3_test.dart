import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  const date = '2026-01-15';
  for (final direct in [false, true]) {
    test('restore original odd kcal with directHalf=$direct', () async {
      final db = await AppDb.openAt(
        inMemoryDatabasePath,
        factory: databaseFactoryFfi,
      );
      addTearDown(db.db.close);
      final meal = await db.upsertSavedMeal(
        const SavedMeal(
          id: 't',
          name: 'Breakfast',
          items: [MealItem(name: 'Bread', kcal: 301, proteinG: 12.5)],
          createdAt: date,
          updatedAt: date,
        ),
      );
      final e = await db.logSavedMeal(
        meal,
        targetDate: date,
        multiplier: direct ? 0.5 : 1.0,
      );
      final h = direct ? e : (await db.toggleHalveMeal(e.id))!;
      expect(h.isHalved, isTrue);
      expect(h.knownKcal, 151);
      final w = (await db.toggleHalveMeal(e.id))!;
      final values = [
        w.knownKcal,
        w.mealItems.single.knownKcal,
        w.knownProteinG,
      ];
      print(
        'directHalf=$direct half=${h.knownKcal}/${h.knownProteinG} restored=$values',
      );
      expect(values, [301, 301, 12.5]);
    });
  }
}
