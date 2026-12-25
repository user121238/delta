import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/data/backup_service.dart';
import 'package:delta_mobile/data/media_store.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/ui/entry_detail_page.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();
  const d = '2026-01-15';
  Future<AppDb> open() =>
      AppDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);
  SavedMeal tpl({bool known = true}) => SavedMeal(
    id: '1',
    name: 'Breakfast',
    items: [MealItem(name: 'Egg', kcal: known ? 100 : 0, kcalKnown: known)],
    createdAt: d,
    updatedAt: d,
  );
  test('invalid savedMeals must not silently erase the local template', () async {
    final db = await open();
    addTearDown(db.db.close);
    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() => dir.deleteSync(recursive: true));
    await db.upsertSavedMeal(tpl());
    final snapshot = (await db.exportSnapshot()).toJson();
    snapshot['savedMeals'] = [<String, dynamic>{}];
    Object? error;
    try {
      await BackupService.importBackupBytes(
        bytes: Uint8List.fromList(utf8.encode(jsonEncode(snapshot))),
        fileName: 'x.json',
        db: db,
        media: MediaStore(dir),
        replaceExisting: true,
      );
    } catch (e) {
      error = e;
    }
    print(
      'invalid template: error=$error count 1 -> ${await db.countSavedMeals()}',
    );
    expect(await db.countSavedMeals(), 1);
    expect(error, isNotNull);
  });
  test('halving a corrected saved meal must not undo the correction', () async {
    final db = await open();
    addTearDown(db.db.close);
    final e = await db.logSavedMeal(
      await db.upsertSavedMeal(tpl()),
      targetDate: d,
    );
    final edit = await db.updateEntry(
      e.id,
      payload: {
        ...e.payload,
        'kcal': 240,
        'items': [const MealItem(name: 'Milk', kcal: 240).toJson()],
      },
    );
    expect(edit!.knownKcal, 240);
    expect(edit.mealItems.single.name, 'Milk');
    final half = await db.toggleHalveMeal(e.id);
    print(
      'corrected Milk 240 -> half ${half!.mealItems.single.name} ${half.knownKcal}',
    );
    expect([half.mealItems.single.name, half.knownKcal], ['Milk', 120]);
  });
  test('legacy record without item details round trips', () async {
    final db = await open();
    addTearDown(db.db.close);
    final e = await db.insertEntry(
      occurredDate: d,
      occurredAt: d + 'T08:00:00',
      kind: EntryKinds.meal,
      rawText: 'food',
      mediaUrls: const [],
      summary: 'food',
      payload: {'kcal': 301, 'items': []},
      aiComment: '',
      status: EntryStatuses.confirmed,
    );
    final half = await db.toggleHalveMeal(e.id);
    final whole = await db.toggleHalveMeal(e.id);
    print('empty items: 301 -> ${half!.knownKcal} -> ${whole!.knownKcal}');
    expect(whole.knownKcal, 301);
  });
  testWidgets('no-op detail save keeps unknown values unknown', (t) async {
    final db = (await t.runAsync(open))!;
    final dir = Directory.systemTemp.createTempSync();
    addTearDown(() async {
      await t.runAsync(() => db.db.close());
      dir.deleteSync(recursive: true);
    });
    final e = (await t.runAsync(
      () async => db.logSavedMeal(
        await db.upsertSavedMeal(tpl(known: false)),
        targetDate: d,
      ),
    ))!;
    expect(e.knownKcal, isNull);
    bool saved = false;
    await t.pumpWidget(
      MaterialApp(
        home: EntryDetailPage(
          db: db,
          media: MediaStore(dir),
          initialEntry: e,
          initialEditing: true,
          onChanged: () async {
            saved = true;
          },
        ),
      ),
    );
    await t.pumpAndSettle();
    await t.tap(find.text('保存'));
    await t.pump();
    for (int n = 0; n < 40 && !saved; n++) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await t.pump();
    }
    expect(saved, isTrue);
    final got = (await t.runAsync(() => db.getEntryById(e.id)))!;
    print(
      'no edits: unknown -> ${got.knownKcal}, protein=${got.knownProteinG}',
    );
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 5));
    expect(got.knownKcal, isNull);
    expect(got.knownProteinG, isNull);
  });
}
