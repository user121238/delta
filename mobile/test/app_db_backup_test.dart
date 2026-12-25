import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/data/backup_service.dart';
import 'package:delta_mobile/data/media_store.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/services/ai_client.dart';

void main() {
  sqfliteFfiInit();

  late Directory tempDir;
  late AppDb db;
  late MediaStore media;

  setUp(() async {
    tempDir = Directory.systemTemp.createTempSync('delta_mobile_test_');
    db = await AppDb.openAt(
      p.join(tempDir.path, 'delta.db'),
      factory: databaseFactoryFfi,
    );
    media = MediaStore(tempDir);
  });

  tearDown(() async {
    await db.db.close();
    if (tempDir.existsSync()) {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('trends math, meal halving, draft batch confirm, and orphan media cleanup', () async {
    await db.saveProfile(const UserProfile(dailyCalorieBudget: 1900, exerciseBonusRatio: 0.5));
    final imgUrl = await media.saveImageBytes(Uint8List.fromList([1, 2, 3, 4]), ext: '.jpg');
    expect(imgUrl.startsWith('/uploads/'), isTrue);

    final meal = await db.insertEntry(
      occurredDate: '2026-12-18',
      occurredAt: '2026-12-18T08:00:00',
      kind: EntryKinds.meal,
      rawText: '双人份早餐',
      mediaUrls: [imgUrl],
      summary: '早餐',
      payload: {
        'kcal': 800,
        'protein_g': 40.0,
        'carbs_g': 90.0,
        'fat_g': 24.0,
        'is_high_sodium': true,
        'items': [
          {'name': '鸡蛋', 'kcal': 280},
          {'name': '玉米', 'kcal': 520},
        ],
      },
      aiComment: '注意减半',
      status: EntryStatuses.draft,
    );

    final halved = await db.toggleHalveMeal(meal.id);
    expect(halved, isNotNull);
    expect(halved!.isHalved, isTrue);
    expect(halved.kcal, 400);
    expect(halved.proteinG, 20.0);
    expect(halved.mealItems[0].kcal, 140);

    await db.insertEntry(
      occurredDate: '2026-12-18',
      occurredAt: '2026-12-18T18:00:00',
      kind: EntryKinds.workout,
      rawText: '通勤骑行',
      mediaUrls: const [],
      summary: '骑行',
      payload: {'active_kcal': 400},
      aiComment: '',
      status: EntryStatuses.confirmed,
    );

    final beforeConfirm = await db.getTrends('2026-12-18');
    expect(beforeConfirm.today.draftCount, 1);
    expect(beforeConfirm.today.intakeKcal, 0);
    expect(beforeConfirm.today.workoutKcal, 400);

    final confirmedCount = await db.confirmDrafts(ids: [meal.id]);
    expect(confirmedCount, 1);

    final afterConfirm = await db.getTrends('2026-12-18');
    expect(afterConfirm.today.draftCount, 0);
    expect(afterConfirm.today.intakeKcal, 400);
    expect(afterConfirm.today.budgetKcal, 1900 + 200);
    expect(afterConfirm.today.remainingKcal, 1700);
    expect(afterConfirm.today.hasHighSodium, isTrue);

    expect(await db.deleteEntry(meal.id), isTrue);
    expect(media.cleanupOrphanFiles(await db.getAllReferencedMediaUrls()), 0);
    expect(await db.purgeEntry(meal.id), isTrue);
    expect(media.cleanupOrphanFiles(await db.getAllReferencedMediaUrls()), 1);
  });

  test('zip export (isolate) and idempotent merge/replace roundtrip with body tag options', () async {
    final imgUrl = await media.saveImageBytes(Uint8List.fromList([9, 8, 7]), ext: '.png');
    final entry = await db.insertEntry(
      occurredDate: '2026-12-18',
      occurredAt: '2026-12-18T07:30:00',
      kind: EntryKinds.weight,
      rawText: '140.4斤',
      mediaUrls: [imgUrl],
      summary: '空腹体重 140.4 斤',
      payload: {'jin': 140.4},
      aiComment: '',
      status: EntryStatuses.confirmed,
    );
    await db.saveBodyTagOptions([...kBodyStateTags, '饮酒']);
    await db.insertMessage(
      role: 'assistant',
      content: '已记录今日晨重。',
      linkedEntryIds: [entry.id],
    );

    final zipBytes = await BackupService.exportZipBytes(db, media);
    expect(zipBytes.isNotEmpty, isTrue);
    final exportedStamp = await db.getLastBackupAt();
    expect(exportedStamp, isNotEmpty);

    final targetDir = Directory.systemTemp.createTempSync('delta_mobile_target_');
    try {
      final db2 = await AppDb.openAt(
        p.join(targetDir.path, 'delta.db'),
        factory: databaseFactoryFfi,
      );
      final media2 = MediaStore(targetDir);
      await db2.saveLastBackupAt('2026-12-01T08:00:00');

      final res1 = await BackupService.importBackupBytes(
        bytes: zipBytes,
        fileName: 'backup.zip',
        db: db2,
        media: media2,
        replaceExisting: false,
      );
      expect(res1.importedEntries, 1);
      expect(res1.importedMessages, 1);
      expect(res1.importedMediaFiles, 1);
      expect(media2.resolveFile(imgUrl)?.existsSync(), isTrue);
      expect(await db2.getBodyTagOptions(), contains('饮酒'));
      // Importing a backup must never overwrite local lastBackupAt.
      expect(await db2.getLastBackupAt(), '2026-12-01T08:00:00');

      final res2 = await BackupService.importBackupBytes(
        bytes: zipBytes,
        fileName: 'backup.zip',
        db: db2,
        media: media2,
        replaceExisting: false,
      );
      expect(res2.importedEntries, 0);
      expect(res2.skippedDuplicates, 2);

      await db2.db.close();
    } finally {
      if (targetDir.existsSync()) targetDir.deleteSync(recursive: true);
    }
  });

  test('searchEntries, duplicateEntryToDate, and frequent templates work accurately', () async {
    final m1 = await db.insertEntry(
      occurredDate: '2026-12-16',
      occurredAt: '2026-12-16T08:00:00',
      kind: EntryKinds.meal,
      rawText: '早餐 2水煮蛋 + 甜玉米',
      mediaUrls: const [],
      summary: '早餐 · 鸡蛋玉米',
      payload: {
        'kcal': 380,
        'protein_g': 18.0,
        'items': [
          {'name': '水煮蛋', 'kcal': 140},
          {'name': '甜玉米', 'kcal': 240},
        ],
      },
      aiComment: '优质碳水和蛋白',
      status: EntryStatuses.confirmed,
    );
    await db.insertEntry(
      occurredDate: '2026-12-17',
      occurredAt: '2026-12-17T08:05:00',
      kind: EntryKinds.meal,
      rawText: '早餐 2水煮蛋 + 甜玉米',
      mediaUrls: const [],
      summary: '早餐 · 鸡蛋玉米',
      payload: {'kcal': 380, 'protein_g': 18.0},
      aiComment: '',
      status: EntryStatuses.confirmed,
    );
    await db.insertEntry(
      occurredDate: '2026-12-17',
      occurredAt: '2026-12-17T18:30:00',
      kind: EntryKinds.workout,
      rawText: '晚高峰骑行 12km',
      mediaUrls: const [],
      summary: '通勤骑行',
      payload: {'active_kcal': 360, 'distance_km': 12.0, 'duration_min': 42, 'avg_hr': 145},
      aiComment: '',
      status: EntryStatuses.confirmed,
    );

    final byFoodItem = await db.searchEntries('水煮蛋');
    expect(byFoodItem.length, 2);

    final byWorkoutKind = await db.searchEntries('骑行', kind: EntryKinds.workout);
    expect(byWorkoutKind.length, 1);
    expect(byWorkoutKind.first.avgHr, 145);

    final dup = await db.duplicateEntryToDate(m1.id, targetDate: '2026-12-18');
    expect(dup, isNotNull);
    expect(dup!.occurredDate, '2026-12-18');
    expect(dup.kcal, 380);
    expect(dup.status, EntryStatuses.confirmed);

    final templates = await db.getFrequentEntryTemplates(limit: 5);
    expect(templates.first.sample.summary, '早餐 · 鸡蛋玉米');
    expect(templates.first.count, 3);
  });

  test('AiClient applyPendingAiRetry routes multi-image media_indexes cleanly', () async {
    final pending = await db.insertEntry(
      occurredDate: '2026-12-18',
      occurredAt: '2026-12-18T12:00:00',
      kind: EntryKinds.note,
      rawText: '午饭和骑行图',
      mediaUrls: const ['/uploads/202612/meal.jpg', '/uploads/202612/ride.jpg'],
      summary: '待解析',
      payload: const {},
      aiComment: '',
      status: EntryStatuses.pendingAi,
    );

    final affected = await AiClient.applyPendingAiRetry(
      db: db,
      pendingItem: pending,
      items: const [
        ExtractedEntry(
          occurredDate: '2026-12-18',
          occurredTime: '12:15',
          kind: EntryKinds.meal,
          summary: '食堂午餐',
          aiComment: '蛋白不错',
          payload: {'kcal': 560},
          mediaIndexes: [0],
        ),
        ExtractedEntry(
          occurredDate: '2026-12-18',
          occurredTime: '18:00',
          kind: EntryKinds.workout,
          summary: '晚间骑行',
          aiComment: '燃脂高效',
          payload: {'active_kcal': 420},
          mediaIndexes: [1],
        ),
      ],
    );

    expect(affected.length, 2);
    expect(affected[0].id, pending.id);
    expect(affected[0].mediaUrls, const ['/uploads/202612/meal.jpg']);
    expect(affected[1].mediaUrls, const ['/uploads/202612/ride.jpg']);
    expect(affected[0].status, EntryStatuses.draft);
    expect(affected[1].status, EntryStatuses.draft);
  });

  test('AiClient applyParsedEntries handles replace_entry_id and occurred_time', () async {
    final original = await db.insertEntry(
      occurredDate: '2026-12-17',
      occurredAt: '2026-12-17T09:00:00',
      kind: EntryKinds.workout,
      rawText: '骑行',
      mediaUrls: const [],
      summary: '旧记录',
      payload: {'active_kcal': 300},
      aiComment: '',
      status: EntryStatuses.confirmed,
    );

    final affected = await AiClient.applyParsedEntries(
      db: db,
      items: [
        ExtractedEntry(
          occurredDate: '2026-12-17',
          occurredTime: '17:50',
          kind: EntryKinds.workout,
          summary: '骑行 · 23.1 km',
          aiComment: '已补全图',
          payload: {'active_kcal': 450},
          mediaIndexes: const [],
          replaceEntryId: original.id,
          mediaUrls: const ['/uploads/202612/watch.jpg'],
        ),
      ],
      rawText: '补传运动图',
      mediaUrls: const [],
      allowedHistoryMedia: const ['/uploads/202612/watch.jpg'],
    );

    expect(affected.length, 1);
    expect(affected.first.id, original.id);
    expect(affected.first.occurredAt, '2026-12-17T17:50:00');
    expect(affected.first.mediaUrls, const ['/uploads/202612/watch.jpg']);
    expect(affected.first.status, EntryStatuses.draft);
  });

  test('zip export/import optionally bundles AI config and adds numeric suffix on conflict', () async {
    await db.saveAiConfig(
      const AiConfig(
        baseUrl: 'https://api.siliconflow.cn/v1',
        apiKey: 'sk-backup-active',
        model: 'Qwen/Qwen2.5-72B',
        customProviders: [
          AiPreset(
            id: 'custom_1',
            title: '硅基流动',
            baseUrl: 'https://api.siliconflow.cn/v1',
            model: 'Qwen/Qwen2.5-72B',
            visionBaseUrl: '',
            visionModel: '',
            note: '自定义',
            apiKey: 'sk-backup-silicon',
          ),
        ],
      ),
    );

    final snapWithoutAi = await db.exportSnapshot(includeAiConfig: false);
    expect(snapWithoutAi.aiConfig, isNull);

    final zipWithAi = await BackupService.exportZipBytes(db, media, includeAiConfig: true);

    final targetDir = Directory.systemTemp.createTempSync('delta_ai_import_');
    try {
      final db2 = await AppDb.openAt(
        p.join(targetDir.path, 'delta.db'),
        factory: databaseFactoryFfi,
      );
      final media2 = MediaStore(targetDir);

      await db2.saveAiConfig(
        const AiConfig(
          baseUrl: 'https://api.siliconflow.cn/v1',
          apiKey: 'sk-local-keep',
          model: 'Qwen/Qwen2.5-72B',
          customProviders: [
            AiPreset(
              id: 'local_1',
              title: '硅基流动',
              baseUrl: 'https://api.siliconflow.cn/v1',
              model: 'Qwen/Qwen2.5-72B',
              visionBaseUrl: '',
              visionModel: '',
              note: '本地已有',
              apiKey: 'sk-local-keep',
            ),
          ],
        ),
      );

      final res1 = await BackupService.importBackupBytes(
        bytes: zipWithAi,
        fileName: 'backup-with-ai.zip',
        db: db2,
        media: media2,
        replaceExisting: false,
      );
      expect(res1.aiConfigImported, isTrue);
      expect(res1.importedAiProviders, greaterThanOrEqualTo(1));

      final merged1 = await db2.getAiConfig();
      expect(merged1.apiKey, 'sk-local-keep');
      expect(merged1.customProviders.map((e) => e.title), containsAll(['硅基流动', '硅基流动 2']));
      final second = merged1.customProviders.firstWhere((e) => e.title == '硅基流动 2');
      expect(second.apiKey, 'sk-backup-silicon');

      await BackupService.importBackupBytes(
        bytes: zipWithAi,
        fileName: 'backup-with-ai.zip',
        db: db2,
        media: media2,
        replaceExisting: false,
      );
      final merged2 = await db2.getAiConfig();
      expect(merged2.customProviders.map((e) => e.title), contains('硅基流动 3'));

      await db2.db.close();
    } finally {
      if (targetDir.existsSync()) targetDir.deleteSync(recursive: true);
    }
  });

  test('concurrent toggleBodyTag serializes and renameBodyTagOption updates history', () async {
    await Future.wait([
      db.toggleBodyTag('2026-12-20', '晚睡'),
      db.toggleBodyTag('2026-12-20', '酸痛'),
    ]);
    final tags = await db.getAllBodyTags();
    expect(tags['2026-12-20'], containsAll(['晚睡', '酸痛']));

    final renamedOpts = await db.renameBodyTagOption('酸痛', '肌肉酸痛');
    expect(renamedOpts, contains('肌肉酸痛'));
    expect(renamedOpts, isNot(contains('酸痛')));
    final afterRename = await db.getAllBodyTags();
    expect(afterRename['2026-12-20'], containsAll(['晚睡', '肌肉酸痛']));
    expect(afterRename['2026-12-20'], isNot(contains('酸痛')));
  });

  test('countDeletedEntries and purgeAllDeletedEntries handle full trash cleanup', () async {
    for (var i = 0; i < 3; i++) {
      final e = await db.insertEntry(
        occurredDate: '2026-12-18',
        occurredAt: '2026-12-18T10:0$i:00',
        kind: EntryKinds.note,
        rawText: 'note $i',
        mediaUrls: const [],
        summary: 'note $i',
        payload: const {},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
      await db.deleteEntry(e.id);
    }
    expect(await db.countDeletedEntries(), 3);
    expect(await db.purgeAllDeletedEntries(), 3);
    expect(await db.countDeletedEntries(), 0);
  });

  test('applyPendingAiRetry preserves unclaimed images on first entry', () async {
    final pending = await db.insertEntry(
      occurredDate: '2026-12-18',
      occurredAt: '2026-12-18T12:00:00',
      kind: EntryKinds.note,
      rawText: '两张图但 AI 只标了一张',
      mediaUrls: const ['/uploads/202612/a.jpg', '/uploads/202612/b.jpg'],
      summary: '待解析',
      payload: const {},
      aiComment: '',
      status: EntryStatuses.pendingAi,
    );

    final affected = await AiClient.applyPendingAiRetry(
      db: db,
      pendingItem: pending,
      items: [
        ExtractedEntry(
          occurredDate: '2026-12-18',
          occurredTime: '12:05',
          kind: EntryKinds.meal,
          summary: '午餐',
          aiComment: '',
          payload: {'kcal': 500},
          mediaIndexes: const [],
        ),
        ExtractedEntry(
          occurredDate: '2026-12-18',
          occurredTime: '18:00',
          kind: EntryKinds.workout,
          summary: '骑行',
          aiComment: '',
          payload: {'active_kcal': 300},
          mediaIndexes: const [1],
        ),
      ],
    );

    expect(affected.length, 2);
    expect(affected[0].mediaUrls, const ['/uploads/202612/a.jpg']);
    expect(affected[1].mediaUrls, const ['/uploads/202612/b.jpg']);
  });

  test('importing legacy JSON with sync and water fields ignores obsolete keys', () async {
    final legacyJson = jsonEncode({
      'exportedAt': '2026-12-01T09:00:00',
      'profile': {'heightCm': 170, 'targetWeightJin': 130.0, 'dailyCalorieBudget': 1850},
      'syncConfig': {'serverUrl': 'http://10.126.126.1', 'pin': '1234', 'lastSyncAt': '2026-12-01T08:50:00'},
      'waterIntakeMl': {'2026-12-01': 1250},
      'entries': [
        {
          'id': 1,
          'occurredDate': '2026-12-01',
          'occurredAt': '2026-12-01T12:00:00',
          'kind': 'meal',
          'rawText': '牛肉面',
          'mediaUrls': [],
          'summary': '午餐牛肉面',
          'payload': {'kcal': 520},
          'aiComment': '',
          'status': 'confirmed',
        }
      ],
      'trashEntries': [],
      'messages': [],
    });

    final res = await BackupService.importBackupBytes(
      bytes: Uint8List.fromList(utf8.encode(legacyJson)),
      fileName: 'legacy.json',
      db: db,
      media: media,
      replaceExisting: false,
    );
    expect(res.importedEntries, 1);
    expect(await db.countActiveEntries(), 1);
    expect(await db.getLastBackupAt(), isEmpty);
    expect(await db.getAllDailyWeather(), isEmpty);
  });

  test('daily_weather respects manual override, injects AI context, and roundtrips via backup', () async {
    await db.upsertDailyWeather(
      const DailyWeather(
        date: '2026-12-21',
        wmoCode: 3,
        condition: WeatherConditions.cold,
        label: '阴',
        tempMin: 11,
        tempMax: 18,
        tempCurrent: 12,
        isManual: true,
        updatedAt: '2026-12-21T08:00:00',
      ),
    );
    // Attempt auto overwrite respecting manual flag -> must keep manual record
    await db.upsertDailyWeather(
      const DailyWeather(
        date: '2026-12-21',
        wmoCode: 0,
        condition: WeatherConditions.sunny,
        label: '晴',
        tempCurrent: 22,
        isManual: false,
        updatedAt: '2026-12-21T12:00:00',
      ),
      respectManual: true,
    );
    final kept = await db.getDailyWeather('2026-12-21');
    expect(kept, isNotNull);
    expect(kept!.label, '阴');
    expect(kept.isManual, isTrue);

    // AI dynamic context includes recent weather
    final snapshot = await db.buildDynamicContextSnapshot('2026-12-21');
    expect(snapshot, contains('[近期天气] 2026-12-21: 12° 阴'));

    // Local-only weather settings & daily poem switch persist independently
    await db.saveWeatherSettings(const WeatherSettings(
      enabled: true,
      cityName: '深圳',
      latitude: 22.5431,
      longitude: 114.0579,
    ));
    await db.saveDailyPoemEnabled(false);

    // Export ZIP and import into a clean DB (merge preserves existing, replace overwrites)
    final zipBytes = await BackupService.exportZipBytes(db, media);
    await db.deleteDailyWeather('2026-12-21');
    await db.upsertDailyWeather(
      const DailyWeather(
        date: '2026-12-20',
        wmoCode: 61,
        condition: WeatherConditions.rain,
        label: '小雨',
        tempCurrent: 15,
        isManual: false,
        updatedAt: '2026-12-20T09:00:00',
      ),
    );
    final mergeRes = await BackupService.importBackupBytes(
      bytes: zipBytes,
      fileName: 'weather_backup.zip',
      db: db,
      media: media,
      replaceExisting: false,
    );
    expect(mergeRes.mode, 'merge');
    final afterMerge = await db.getAllDailyWeather();
    expect(afterMerge.containsKey('2026-12-20'), isTrue);
    expect(afterMerge['2026-12-21']?.displayText, '12° 阴');
    expect(afterMerge['2026-12-21']?.isManual, isTrue);

    // Replace restores exact backup weather rows while keeping local settings
    final replaceRes = await BackupService.importBackupBytes(
      bytes: zipBytes,
      fileName: 'weather_backup.zip',
      db: db,
      media: media,
      replaceExisting: true,
    );
    expect(replaceRes.mode, 'replace');
    final afterReplace = await db.getAllDailyWeather();
    expect(afterReplace.keys, ['2026-12-21']);
    expect((await db.getWeatherSettings()).cityName, '深圳');
    expect(await db.getDailyPoemEnabled(), isFalse);
  });
}
