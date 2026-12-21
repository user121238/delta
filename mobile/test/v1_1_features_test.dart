import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/data/backup_service.dart';
import 'package:delta_mobile/data/daily_poems.dart';
import 'package:delta_mobile/data/media_store.dart';
import 'package:delta_mobile/data/solar_terms.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/services/ai_client.dart';

void main() {
  sqfliteFfiInit();

  test('solar terms calculate accurately (UTC+8) and drive daily_poems priority', () {
    expect(getSolarTermForIsoDate('2026-02-04')?.name, '立春');
    expect(getSolarTermForIsoDate('2026-03-20')?.name, '春分');
    expect(getSolarTermForIsoDate('2026-06-21')?.name, '夏至');
    expect(getSolarTermForIsoDate('2026-09-23')?.name, '秋分');
    expect(getSolarTermForIsoDate('2026-12-22')?.name, '冬至');
    expect(getSolarTermForDate(DateTime(2025, 12, 21))?.name, '冬至');
    expect(getSolarTermForIsoDate('2026-12-21'), isNull);
    expect(getSolarTermForIsoDate('2026-05-15'), isNull);

    final winterSolsticePoem = pickDailyPoem('2026-12-22', weatherCondition: WeatherConditions.sunny);
    expect(winterSolsticePoem.tag, 'solar_term');
    expect(winterSolsticePoem.text, '天时人事日相催，冬至阳生春又来。');
    expect(winterSolsticePoem.author, '杜甫');

    final normalDayPoem = pickDailyPoem('2026-12-21', weatherCondition: WeatherConditions.cold);
    expect(normalDayPoem.tag, isNot('solar_term'));
  });

  group('calibrated_foods DB, backup, and AI context', () {
    late Directory tempDir;
    late AppDb db;
    late MediaStore media;

    setUp(() async {
      tempDir = Directory.systemTemp.createTempSync('delta_v1_1_test_');
      db = await AppDb.openAt(
        p.join(tempDir.path, 'delta.db'),
        factory: databaseFactoryFfi,
      );
      media = MediaStore(tempDir);
    });

    tearDown(() async {
      await db.db.close();
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });

    test('CRUD, dedupe by name+portion, backup merge/replace, and legacy ignore', () async {
      final first = await db.upsertCalibratedFood(
        const CalibratedFood(
          id: 'food_1',
          name: '天润浓缩纯牛奶',
          portion: '1盒 200g',
          kcal: 132,
          protein: 7.2,
          carbs: 9.6,
          fat: 7.2,
          note: '家里常备',
          updatedAt: '2026-12-20T10:00:00',
        ),
      );
      expect(first.updatedExisting, isFalse);
      expect(await db.countCalibratedFoods(), 1);

      // Same name+portion merges in place
      final dup = await db.upsertCalibratedFood(
        const CalibratedFood(
          id: 'food_new_id',
          name: '天润浓缩纯牛奶',
          portion: '1盒 200g',
          kcal: 135,
          protein: 7.5,
          carbs: 9.6,
          fat: 7.2,
          updatedAt: '2026-12-21T10:00:00',
        ),
      );
      expect(dup.updatedExisting, isTrue);
      expect(dup.saved.id, 'food_1');
      expect(await db.countCalibratedFoods(), 1);

      final zipBytes = await BackupService.exportZipBytes(db, media);

      // Legacy backup without calibratedFoods must not wipe existing items on merge
      final legacyJson = jsonEncode({
        'exportedAt': '2026-12-01T00:00:00',
        'profile': const UserProfile().toJson(),
        'entries': const [],
        'trashEntries': const [],
        'messages': const [],
      });
      await BackupService.importBackupBytes(
        bytes: Uint8List.fromList(utf8.encode(legacyJson)),
        fileName: 'legacy.json',
        db: db,
        media: media,
        replaceExisting: false,
      );
      expect(await db.countCalibratedFoods(), 1);

      // Newer local entry wins during merge; backup restores missing item
      await db.upsertCalibratedFood(
        const CalibratedFood(
          id: 'food_1',
          name: '天润浓缩纯牛奶',
          portion: '1盒 200g',
          kcal: 140,
          protein: 8,
          carbs: 9.6,
          fat: 7.2,
          updatedAt: '2026-12-22T10:00:00',
        ),
      );
      await BackupService.importBackupBytes(
        bytes: zipBytes,
        fileName: 'v1_1.zip',
        db: db,
        media: media,
        replaceExisting: false,
      );
      final afterMerge = await db.listCalibratedFoods();
      expect(afterMerge.first.kcal, 140);

      // Replace restores exact snapshot value
      await BackupService.importBackupBytes(
        bytes: zipBytes,
        fileName: 'v1_1.zip',
        db: db,
        media: media,
        replaceExisting: true,
      );
      final afterReplace = await db.listCalibratedFoods();
      expect(afterReplace.first.kcal, 135);

      await db.deleteCalibratedFood('food_1');
      expect(await db.countCalibratedFoods(), 0);
    });

    test('AI context injects solar term and caps calibrated foods at 30 prioritizing keyword hits', () async {
      for (var i = 0; i < 35; i++) {
        await db.upsertCalibratedFood(
          CalibratedFood(
            id: 'f_$i',
            name: i == 0 ? '公司食堂琵琶腿' : '家常菜$i',
            portion: '1份',
            kcal: 100.0 + i,
            protein: 10,
            carbs: 5,
            fat: 3,
            updatedAt: '2026-12-${(i % 20 + 1).toString().padLeft(2, '0')}T08:00:${i.toString().padLeft(2, '0')}',
          ),
          mergeByNamePortion: false,
        );
      }

      // Query hits oldest item '公司食堂琵琶腿' -> must be prioritized into the 30-item cap
      final snapshot = await db.buildDynamicContextSnapshot(
        '2026-12-22',
        queryHint: '中午吃了公司食堂琵琶腿',
      );
      expect(snapshot, contains('[今日节气] 冬至'));
      expect(snapshot, contains('【用户个人食物热量校准基准】'));
      expect(snapshot, contains('公司食堂琵琶腿'));
      final injectedLines = snapshot
          .split('\n')
          .where((l) => l.startsWith('- ') && l.contains(' kcal | 蛋白 '))
          .toList();
      expect(injectedLines.length, 30);

      final prompt = AiClient.buildNextMealPrompt(
        hour: 18,
        summary: const DailySummary(
          date: '2026-12-22',
          intakeKcal: 1200,
          proteinG: 70,
          carbsG: 130,
          fatG: 35,
          workoutKcal: 300,
          budgetKcal: 2050,
          remainingKcal: 850,
          weightJin: 140,
          movingAvg7Jin: 140.2,
          hasHighSodium: false,
          draftCount: 0,
        ),
        profile: const UserProfile(),
        todayTags: const ['高钠'],
        todayWeather: const DailyWeather(
          date: '2026-12-22',
          condition: WeatherConditions.cold,
          label: '阴',
          tempCurrent: 10,
          updatedAt: '2026-12-22T08:00:00',
        ),
        solarTermName: '冬至',
      );
      expect(prompt.startsWith(AiClient.nextMealPromptMarker), isTrue);
      expect(prompt, contains('晚餐'));
      expect(prompt, contains('850 kcal'));
      expect(prompt, contains('清淡控钠'));
      expect(prompt, contains('热汤暖食'));
      expect(prompt, contains('冬至'));
    });
  });
}
