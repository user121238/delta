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

    // Deleting keeps file while in trash; purging removes orphan upload.
    expect(await db.deleteEntry(meal.id), isTrue);
    expect(media.cleanupOrphanFiles(await db.getAllReferencedMediaUrls()), 0);
    expect(await db.purgeEntry(meal.id), isTrue);
    expect(media.cleanupOrphanFiles(await db.getAllReferencedMediaUrls()), 1);
  });

  test('zip export and idempotent merge/replace roundtrip', () async {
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
    await db.insertMessage(
      role: 'assistant',
      content: '已记录今日晨重。',
      linkedEntryIds: [entry.id],
    );

    final zipBytes = await BackupService.exportZipBytes(db, media);
    expect(zipBytes.isNotEmpty, isTrue);

    // Merge into fresh db + fresh media dir
    final targetDir = Directory.systemTemp.createTempSync('delta_mobile_target_');
    try {
      final db2 = await AppDb.openAt(
        p.join(targetDir.path, 'delta.db'),
        factory: databaseFactoryFfi,
      );
      final media2 = MediaStore(targetDir);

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

      // Re-merge must skip duplicates cleanly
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

    // Default export excludes AI config
    final snapWithoutAi = await db.exportSnapshot(includeAiConfig: false);
    expect(snapWithoutAi.aiConfig, isNull);

    // Optional export includes AI config
    final zipWithAi = await BackupService.exportZipBytes(db, media, includeAiConfig: true);

    final targetDir = Directory.systemTemp.createTempSync('delta_ai_import_');
    try {
      final db2 = await AppDb.openAt(
        p.join(targetDir.path, 'delta.db'),
        factory: databaseFactoryFfi,
      );
      final media2 = MediaStore(targetDir);

      // Local already has '硅基流动' configured with its own key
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

      // Importing again allocates numeric suffix '3'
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
}
