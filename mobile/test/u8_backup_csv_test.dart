import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/data/backup_service.dart';
import 'package:delta_mobile/data/media_store.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/ui/settings/data_backup_page.dart';
import 'package:delta_mobile/ui/widgets/shared_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Widget _wrapTheme({
  required DeltaThemeStyle style,
  required bool isDark,
  required Widget child,
  double textScale = 1.0,
}) {
  setDeltaPalette(style: style, isDark: isDark);
  final palette = DeltaPalette.resolve(style: style, isDark: isDark);
  return MaterialApp(
    theme: ThemeData(
      brightness: isDark ? Brightness.dark : Brightness.light,
      useMaterial3: true,
      extensions: [palette],
    ),
    home: MediaQuery(
      data: MediaQueryData(
        size: const Size(390, 844),
        textScaler: TextScaler.linear(textScale),
      ),
      child: DeltaPrefsScope(
        themeStyle: style,
        isDark: isDark,
        weightUnit: 'jin',
        fontScale: textScale,
        child: child,
      ),
    ),
  );
}

Uint8List _makeZip(Map<String, List<int>> entries) {
  final archive = Archive();
  for (final kv in entries.entries) {
    archive.addFile(ArchiveFile.bytes(kv.key, kv.value));
  }
  return Uint8List.fromList(ZipEncoder().encodeBytes(archive));
}

Future<T> _waitFor<T>(
  WidgetTester tester,
  Future<T> Function() action,
) async {
  return (await tester.runAsync(action)) as T;
}

void main() {
  sqfliteFfiInit();

  late Directory srcDir;
  late Directory dstDir;
  late AppDb srcDb;
  late AppDb dstDb;
  late MediaStore srcMedia;
  late MediaStore dstMedia;

  setUp(() async {
    srcDir = Directory.systemTemp.createTempSync('delta_u8_src_');
    dstDir = Directory.systemTemp.createTempSync('delta_u8_dst_');
    srcDb = await AppDb.openAt(
      p.join(srcDir.path, 'delta.db'),
      factory: databaseFactoryFfi,
    );
    dstDb = await AppDb.openAt(
      p.join(dstDir.path, 'delta.db'),
      factory: databaseFactoryFfi,
    );
    srcMedia = MediaStore(srcDir);
    dstMedia = MediaStore(dstDir);
  });

  tearDown(() async {
    await srcDb.db.close();
    await dstDb.db.close();
    if (srcDir.existsSync()) srcDir.deleteSync(recursive: true);
    if (dstDir.existsSync()) dstDir.deleteSync(recursive: true);
  });

  group('D20-03 Restore preview & safety', () {
    test('default export excludes AI config and preview reports accurate counts without mutating DB', () async {
      await srcDb.saveAiConfig(const AiConfig(
        baseUrl: 'https://example.invalid/v1',
        apiKey: 'secret-test-key-1234',
        model: 'demo-model',
      ));
      final imgUrl = await srcMedia.saveImageBytes(
        Uint8List.fromList(List.filled(64, 7)),
        ext: '.jpg',
      );
      await srcDb.insertEntry(
        occurredDate: '2026-12-01',
        occurredAt: '2026-12-01T08:00:00',
        kind: EntryKinds.meal,
        rawText: '鸡蛋早餐',
        summary: '鸡蛋 2 个',
        mediaUrls: [imgUrl],
        payload: {'kcal': 140, 'protein_g': 12.0},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
      await srcDb.insertEntry(
        occurredDate: '2026-12-05',
        occurredAt: '2026-12-05T19:00:00',
        kind: EntryKinds.meal,
        rawText: '晚餐',
        summary: '清蒸鱼',
        mediaUrls: const [],
        payload: {'kcal': 320},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
      final deleted = await srcDb.insertEntry(
        occurredDate: '2026-12-03',
        occurredAt: '2026-12-03T12:00:00',
        kind: EntryKinds.note,
        rawText: '待删随记',
        summary: '待删随记',
        mediaUrls: const [],
        payload: const {},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
      await srcDb.deleteEntry(deleted.id);
      await srcDb.insertMessage(role: 'user', content: '你好');
      await srcDb.closeDietDay('2026-12-01');
      await srcDb.upsertSavedMeal(const SavedMeal(
        id: 'meal-shared-id',
        name: '工作日早餐',
        mealSlot: 'breakfast',
        items: [MealItem(name: '鸡蛋', kcal: 140)],
        createdAt: '2026-12-01T08:00:00',
        updatedAt: '2026-12-01T08:00:00',
      ));
      await srcDb.upsertCalibratedFood(const CalibratedFood(
        id: 'food-shared-id',
        name: '脱脂牛奶',
        brandOrSpec: '250ml',
        portion: '1盒',
        kcal: 90,
        protein: 8.5,
        carbs: 12,
        fat: 0.5,
        updatedAt: '2026-12-01T08:00:00',
      ));

      // Seed destination DB with 1 duplicate entry, 1 conflicting savedMeal ID, 1 conflicting calibratedFood ID.
      await dstDb.insertEntry(
        occurredDate: '2026-12-01',
        occurredAt: '2026-12-01T08:00:00',
        kind: EntryKinds.meal,
        rawText: '鸡蛋早餐',
        summary: '鸡蛋 2 个',
        mediaUrls: const [],
        payload: {'kcal': 140},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
      await dstDb.upsertSavedMeal(const SavedMeal(
        id: 'meal-shared-id',
        name: '完全不同的模板',
        mealSlot: 'dinner',
        items: [MealItem(name: '牛肉面', kcal: 560)],
        createdAt: '2026-12-02T18:00:00',
        updatedAt: '2026-12-02T18:00:00',
      ));
      await dstDb.upsertCalibratedFood(const CalibratedFood(
        id: 'food-shared-id',
        name: '全脂酸奶',
        brandOrSpec: '200g',
        portion: '1杯',
        kcal: 180,
        protein: 6,
        carbs: 14,
        fat: 10,
        updatedAt: '2026-12-02T18:00:00',
      ));

      // Default export excludes AI config.
      final safeZip = await BackupService.exportZipBytes(srcDb, srcMedia);
      final safePreview = await BackupService.previewBackupBytes(
        bytes: safeZip,
        fileName: 'safe.zip',
        db: dstDb,
        media: dstMedia,
      );
      expect(safePreview.isZip, isTrue);
      expect(safePreview.hasAiConfig, isFalse);
      expect(safePreview.aiProviderCount, 0);
      expect(safePreview.minDate, '2026-12-01');
      expect(safePreview.maxDate, '2026-12-05');
      expect(safePreview.entryCount, 2);
      expect(safePreview.trashCount, 1);
      expect(safePreview.messageCount, 1);
      expect(safePreview.mediaFileCount, 1);
      expect(safePreview.missingMediaCount, 0);
      expect(safePreview.savedMealCount, 1);
      expect(safePreview.calibratedFoodCount, 1);
      expect(safePreview.closedDietDayCount, 1);
      expect(safePreview.dbStats.duplicateEntryCount, 1);
      expect(safePreview.dbStats.savedMealIdConflictCount, 1);
      expect(safePreview.dbStats.calibratedFoodIdConflictCount, 1);
      expect(safePreview.totalIdConflicts, 2);
      expect(safePreview.warnings, isEmpty);

      // Explicit AI config export warns user.
      final aiZipPath = p.join(srcDir.path, 'with_ai.zip');
      await BackupService.exportZipToFile(
        srcDb,
        srcMedia,
        outputPath: aiZipPath,
        includeAiConfig: true,
      );
      final aiPreview = await BackupService.previewBackupFile(
        file: File(aiZipPath),
        fileName: 'with_ai.zip',
        db: dstDb,
        media: dstMedia,
      );
      expect(aiPreview.hasAiConfig, isTrue);
      expect(aiPreview.aiProviderCount, greaterThanOrEqualTo(1));
      expect(aiPreview.warnings.any((w) => w.contains('AI 配置')), isTrue);

      // Preview must never mutate destination DB or media.
      expect(await dstDb.countActiveEntries(), 1);
      expect(await dstDb.countDeletedEntries(), 0);
      expect((await dstDb.getMessages(limit: 100)).length, 0);
      expect(dstMedia.storageStats().fileCount, 0);
    });

    test('preview detects missing media in ZIP and warns for pure JSON with image references', () async {
      final snapshotJson = jsonEncode({
        'exportedAt': '2026-12-10T10:00:00',
        'profile': const UserProfile().toJson(),
        'entries': [
          {
            'id': 1,
            'occurredDate': '2026-12-10',
            'occurredAt': '2026-12-10T09:00:00',
            'kind': 'meal',
            'rawText': '拍了早饭',
            'mediaUrls': ['/uploads/202612/missing.jpg'],
            'summary': '豆浆油条',
            'payload': {'kcal': 380},
            'aiComment': '',
            'status': 'confirmed',
            'createdAt': '2026-12-10T09:00:00',
          },
        ],
        'trashEntries': <Object>[],
        'messages': <Object>[],
      });

      final zipBytes = _makeZip({'export.json': utf8.encode(snapshotJson)});
      final zipPreview = await BackupService.previewBackupBytes(
        bytes: zipBytes,
        fileName: 'missing_media.zip',
        db: dstDb,
        media: dstMedia,
      );
      expect(zipPreview.missingMediaCount, 1);
      expect(zipPreview.warnings.any((w) => w.contains('缺少 1 张')), isTrue);

      final jsonPreview = await BackupService.previewBackupBytes(
        bytes: Uint8List.fromList(utf8.encode(snapshotJson)),
        fileName: 'backup.json',
        db: dstDb,
        media: dstMedia,
      );
      expect(jsonPreview.isZip, isFalse);
      expect(jsonPreview.missingMediaCount, 1);
      expect(jsonPreview.warnings.any((w) => w.contains('纯 JSON')), isTrue);
    });

    test('preview rejects corrupt ZIP, missing export.json, invalid JSON, and malformed savedMeals', () async {
      await expectLater(
        () => BackupService.previewBackupBytes(
          bytes: Uint8List.fromList([0x50, 0x4B, 1, 2, 3, 4]),
          fileName: 'broken.zip',
          db: dstDb,
          media: dstMedia,
        ),
        throwsA(isA<FormatException>()),
      );

      final noExportZip = _makeZip({'README.txt': utf8.encode('hello')});
      await expectLater(
        () => BackupService.previewBackupBytes(
          bytes: noExportZip,
          fileName: 'no_export.zip',
          db: dstDb,
          media: dstMedia,
        ),
        throwsA(isA<FormatException>()),
      );

      final badSavedMealZip = _makeZip({
        'export.json': utf8.encode(jsonEncode({
          'exportedAt': '2026-12-10T10:00:00',
          'profile': const UserProfile().toJson(),
          'entries': <Object>[],
          'trashEntries': <Object>[],
          'messages': <Object>[],
          'savedMeals': [<String, Object?>{}],
        })),
      });
      await expectLater(
        () => BackupService.previewBackupBytes(
          bytes: badSavedMealZip,
          fileName: 'bad_meals.zip',
          db: dstDb,
          media: dstMedia,
        ),
        throwsA(isA<FormatException>()),
      );

      final badJsonFile = File(p.join(srcDir.path, 'broken.json'))
        ..writeAsStringSync('{not valid json');
      await expectLater(
        () => BackupService.previewBackupFile(
          file: badJsonFile,
          fileName: 'broken.json',
          db: dstDb,
          media: dstMedia,
        ),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('D20-04 CSV readable export & storage usage', () {
    test('escapeCsvField and buildCsvFromEntries preserve Chinese, quotes, commas, newlines, explicit zero, and blank unknowns', () {
      expect(escapeCsvField('普通中文'), '普通中文');
      expect(escapeCsvField('A,B'), '"A,B"');
      expect(escapeCsvField('她说了"好吃"'), '"她说了""好吃"""');
      expect(escapeCsvField('第一行\n第二行'), '"第一行\n第二行"');

      final entries = [
        EntryItem(
          id: 1,
          occurredDate: '2026-12-10',
          occurredAt: '2026-12-10T08:15:00',
          kind: EntryKinds.meal,
          rawText: '喝水, "黑咖啡"\n未加糖',
          mediaUrls: const ['/uploads/202612/a.jpg'],
          summary: '黑咖啡, 无糖',
          payload: {
            'kcal': 0,
            'source': FoodSourceLabels.packaging,
            'items': [
              {
                'name': '美式咖啡',
                'amount': '350ml',
                'kcal': 0,
                'kcal_known': true,
                'source': FoodSourceLabels.packaging,
              },
            ],
          },
          aiComment: '零热量，状态不错',
          status: EntryStatuses.confirmed,
          createdAt: '2026-12-10T08:15:00',
        ),
        EntryItem(
          id: 2,
          occurredDate: '2026-12-12',
          occurredAt: '2026-12-12T12:30:00',
          kind: EntryKinds.meal,
          rawText: '食堂一份套餐',
          mediaUrls: const [],
          summary: '未知营养套餐',
          // kcal/protein_g/carbs_g/fat_g intentionally omitted => must stay blank, NOT 0.
          payload: {
            'is_high_sodium': true,
            'items': [
              {'name': '套餐', 'kcal_known': false, 'kcal': 0},
            ],
          },
          aiComment: '',
          status: EntryStatuses.confirmed,
          createdAt: '2026-12-12T12:30:00',
        ),
        EntryItem(
          id: 3,
          occurredDate: '2026-12-15',
          occurredAt: '2026-12-15T18:00:00',
          kind: EntryKinds.note,
          rawText: '回收站随记',
          mediaUrls: const [],
          summary: '已删除项',
          payload: const {},
          aiComment: '',
          status: EntryStatuses.confirmed,
          createdAt: '2026-12-15T18:00:00',
        ),
      ];

      final res = BackupService.buildCsvFromEntries(
        entries,
        includeTrash: true,
        trashIds: const {3},
      );
      expect(res.csvText.startsWith('\uFEFF'), isTrue);
      expect(res.rowCount, 3);
      expect(res.csvText, contains('热量(kcal),蛋白质(g),碳水(g),脂肪(g)'));
      expect(res.csvText, contains('"黑咖啡, 无糖"'));
      expect(res.csvText, contains('"喝水, ""黑咖啡""\n未加糖"'));
      expect(res.csvText, contains('回收站'));

      // Explicit zero stays "0", missing macros stay blank.
      final line1Prefix = '2026-12-10,08:15,饮食,已确认,"黑咖啡, 无糖","喝水, ""黑咖啡""\n未加糖",0,,,,';
      expect(res.csvText, contains(line1Prefix));
      // Unknown kcal + unknown macros must be ALL blank (",,,,,"), never "0".
      expect(res.csvText, contains('2026-12-12,12:30,饮食,已确认,未知营养套餐,食堂一份套餐,,,,,是,'));
      expect(res.csvText, isNot(contains('套餐 (0kcal')));

      // Date range filter.
      final ranged = BackupService.buildCsvFromEntries(
        entries,
        startDate: '2026-12-11',
        endDate: '2026-12-13',
      );
      expect(ranged.rowCount, 1);
      expect(ranged.csvText, contains('未知营养套餐'));
      expect(ranged.csvText, isNot(contains('美式咖啡')));
    });

    test('exportCsvToFile writes UTF-8 BOM file and measureStorageUsage sums DB + media bytes', () async {
      await srcDb.insertEntry(
        occurredDate: '2026-12-14',
        occurredAt: '2026-12-14T07:30:00',
        kind: EntryKinds.weight,
        rawText: '晨重 70kg',
        summary: '晨重 70kg',
        mediaUrls: const [],
        payload: {'kg': 70.0, 'jin': 140.0},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
      await srcMedia.saveImageBytes(Uint8List.fromList(List.filled(1500, 1)), ext: '.jpg');
      await srcMedia.saveImageBytes(Uint8List.fromList(List.filled(2500, 2)), ext: '.png');

      final csvFile = File(p.join(srcDir.path, 'export.csv'));
      final csvRes = await BackupService.exportCsvToFile(srcDb, outputPath: csvFile.path);
      final rawBytes = csvFile.readAsBytesSync();
      // UTF-8 BOM = 0xEF, 0xBB, 0xBF
      expect(rawBytes.take(3).toList(), [0xEF, 0xBB, 0xBF]);
      expect(csvRes.rowCount, 1);
      expect(utf8.decode(rawBytes.sublist(3)), contains('晨重 70kg'));

      final usage = await BackupService.measureStorageUsage(srcDb, srcMedia);
      expect(usage.databaseBytes, greaterThan(0));
      expect(usage.mediaBytes, 4000);
      expect(usage.mediaFileCount, 2);
      expect(usage.totalBytes, usage.databaseBytes + 4000);

      expect(formatBytes(0), '0 B');
      expect(formatBytes(512), '512 B');
      expect(formatBytes(2048), '2.0 KB');
      expect(formatBytes(1024 * 1024 * 3), '3.0 MB');
    });
  });

  group('DataBackupSubPage UI, dual themes, preview sheet & overwrite double confirm', () {
    testWidgets('renders storage usage and export options cleanly across 320px/1.5x in both themes and brightnesses', (tester) async {
      await _waitFor(tester, () async {
        await srcDb.insertEntry(
          occurredDate: '2026-12-20',
          occurredAt: '2026-12-20T08:00:00',
          kind: EntryKinds.meal,
          rawText: '燕麦牛奶',
          summary: '燕麦牛奶',
          mediaUrls: const [],
          payload: {'kcal': 280},
          aiComment: '',
          status: EntryStatuses.confirmed,
        );
        await srcMedia.saveImageBytes(Uint8List.fromList(List.filled(2048, 3)), ext: '.jpg');
      });

      for (final style in DeltaThemeStyle.values) {
        for (final isDark in const [false, true]) {
          tester.view.physicalSize = const Size(320, 640);
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);

          await tester.pumpWidget(_wrapTheme(
            style: style,
            isDark: isDark,
            textScale: 1.5,
            child: DataBackupSubPage(
              db: srcDb,
              media: srcMedia,
              initialLastBackupAt: '',
              activeEntryCount: 1,
              onDataChanged: () {},
            ),
          ));
          await tester.pump();
          await _waitFor(tester, () => BackupService.measureStorageUsage(srcDb, srcMedia));
          await tester.pump(const Duration(milliseconds: 50));

          expect(tester.takeException(), isNull, reason: 'overflow for $style dark=$isDark');
          expect(find.byKey(const ValueKey('storage-usage-card')), findsOneWidget);
          expect(find.textContaining('1 张'), findsOneWidget);

          final refreshBox = tester.renderObject<RenderBox>(
            find.byKey(const ValueKey('storage-usage-refresh-btn')),
          );
          expect(refreshBox.size.width, greaterThanOrEqualTo(44));
          expect(refreshBox.size.height, greaterThanOrEqualTo(44));

          await tester.scrollUntilVisible(
            find.textContaining('CSV 仅为可读副本'),
            120,
            scrollable: find.byType(Scrollable).first,
          );
          expect(find.textContaining('CSV 仅为可读副本'), findsOneWidget);
          expect(tester.takeException(), isNull, reason: 'scroll overflow for $style dark=$isDark');
        }
      }
    });

    testWidgets('backup preview sheet & overwrite double confirmation cancel leaves DB untouched', (tester) async {
      await _waitFor(tester, () async {
        await dstDb.insertEntry(
          occurredDate: '2026-12-01',
          occurredAt: '2026-12-01T08:00:00',
          kind: EntryKinds.meal,
          rawText: '保留记录',
          summary: '保留记录',
          mediaUrls: const [],
          payload: {'kcal': 200},
          aiComment: '',
          status: EntryStatuses.confirmed,
        );
      });

      final preview = BackupPreview(
        fileName: 'delta-test.zip',
        isZip: true,
        exportedAt: '2026-12-10T10:00:00',
        minDate: '2026-12-01',
        maxDate: '2026-12-09',
        entryCount: 12,
        trashCount: 2,
        messageCount: 5,
        mediaFileCount: 3,
        missingMediaCount: 1,
        savedMealCount: 2,
        calibratedFoodCount: 4,
        closedDietDayCount: 3,
        hasAiConfig: true,
        aiProviderCount: 2,
        dbStats: const BackupDbStats(
          duplicateEntryCount: 1,
          duplicateTrashCount: 0,
          duplicateMessageCount: 0,
          duplicateSavedMealCount: 0,
          savedMealIdConflictCount: 1,
          duplicateCalibratedFoodCount: 0,
          calibratedFoodIdConflictCount: 0,
          existingActiveEntryCount: 1,
          existingTrashCount: 0,
          existingMessageCount: 0,
          existingSavedMealCount: 0,
          existingCalibratedFoodCount: 0,
        ),
        existingMediaFileCount: 0,
        warnings: const ['此备份包含 AI 配置与密钥，导入前请确认备份来源可信'],
      );

      BackupImportChoice? chosen;
      bool? overwriteConfirmed;
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(_wrapTheme(
        style: DeltaThemeStyle.shanlan,
        isDark: false,
        textScale: 1.4,
        child: Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: FilledButton(
                onPressed: () async {
                  chosen = await showBackupPreviewSheet(ctx, preview);
                  if (chosen == BackupImportChoice.replace && ctx.mounted) {
                    overwriteConfirmed = await confirmOverwriteBackupDialog(ctx, preview);
                  }
                },
                child: const Text('打开预览'),
              ),
            ),
          ),
        ),
      ));

      await tester.tap(find.text('打开预览'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('2026-12-01 ～ 2026-12-09'), findsOneWidget);
      expect(find.text('12 条 / 2 条'), findsOneWidget);
      expect(find.byKey(const ValueKey('backup-preview-warnings')), findsOneWidget);
      expect(find.textContaining('ID 冲突'), findsOneWidget);

      await tester.ensureVisible(find.byKey(const ValueKey('backup-preview-replace-btn')));
      await tester.tap(find.byKey(const ValueKey('backup-preview-replace-btn')));
      await tester.pumpAndSettle();

      // Second confirmation dialog must appear and clearly mention existing counts & AI config.
      expect(find.text('确认覆盖全部数据？'), findsOneWidget);
      expect(find.textContaining('含 AI 配置与密钥'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('backup-overwrite-cancel-btn')));
      await tester.pumpAndSettle();

      expect(chosen, BackupImportChoice.replace);
      expect(overwriteConfirmed, isFalse);
      expect(await _waitFor(tester, () => dstDb.countActiveEntries()), 1);
    });

    testWidgets('CSV export sheet clearly warns it cannot restore full data and returns selected scope', (tester) async {
      CsvExportSelection? selected;
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(_wrapTheme(
        style: DeltaThemeStyle.chestnut,
        isDark: true,
        textScale: 1.4,
        child: Scaffold(
          body: Builder(
            builder: (ctx) => Center(
              child: FilledButton(
                onPressed: () async {
                  selected = await showCsvExportSheet(
                    ctx,
                    now: DateTime(2026, 12, 20),
                  );
                },
                child: const Text('导出CSV'),
              ),
            ),
          ),
        ),
      ));

      await tester.tap(find.text('导出CSV'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.textContaining('不能用于完整恢复'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('csv-include-trash-switch')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const ValueKey('csv-scope-1')));
      await tester.tap(find.byKey(const ValueKey('csv-scope-1')));
      await tester.pumpAndSettle();

      expect(selected, isNotNull);
      expect(selected!.label, '近 7 天');
      expect(selected!.startDate, '2026-12-14');
      expect(selected!.endDate, '2026-12-20');
      expect(selected!.includeTrash, isTrue);
    });
  });
}
