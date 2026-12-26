import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/data/backup_service.dart';
import 'package:delta_mobile/data/media_store.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/ui/entry_detail_page.dart';
import 'package:delta_mobile/ui/widgets/shared_widgets.dart';

void main() {
  sqfliteFfiInit();

  test('AppDb PIN hashing uses salted PBKDF2-HMAC-SHA256 and preserves legacy compatibility',
      () async {
    final tmpDir = Directory.systemTemp.createTempSync('delta_pin_test_');
    final db = await AppDb.openAt(
      p.join(tmpDir.path, 'delta.db'),
      factory: databaseFactoryFfi,
    );
    try {
      final h1 = AppDb.hashPin('2468');
      final h2 = AppDb.hashPin('2468');
      expect(h1, startsWith('pbkdf2-sha256\$'));
      expect(h2, startsWith('pbkdf2-sha256\$'));
      expect(h1, isNot(h2)); // Unique random salt per hash.
      expect(AppDb.isLegacyPinHash(h1), isFalse);
      expect(db.verifyPin('2468', h1), isTrue);
      expect(db.verifyPin('1357', h1), isFalse);

      await db.saveLocalPin('9021');
      final stored = await db.getLocalPinHash();
      expect(stored, isNotNull);
      expect(AppDb.isLegacyPinHash(stored!), isFalse);
      expect(db.verifyPin('9021', stored), isTrue);

      expect(await db.verifyPinAsync('9021', stored), isTrue);
      expect(await db.verifyPinAsync('0000', stored), isFalse);

      // Legacy single-round SHA-256 hash remains verifiable for auto-upgrade on unlock.
      final legacy = sha256.convert(utf8.encode('delta-mobile-pin:1234')).toString();
      expect(AppDb.isLegacyPinHash(legacy), isTrue);
      expect(db.verifyPin('1234', legacy), isTrue);
      expect(await db.verifyPinAsync('1234', legacy), isTrue);
      expect(db.verifyPin('9999', legacy), isFalse);
    } finally {
      await db.db.close();
      if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
    }
  });

  test('AiConfig isolates providerKeys by provider id while supporting legacy URL keys', () {
    const relayUrl = 'https://relay.example.com/v1';
    final p1 = const AiPreset(
      id: 'custom_a',
      title: 'Relay A',
      baseUrl: relayUrl,
      model: 'model-a',
      visionBaseUrl: '',
      visionModel: '',
      note: '',
    );
    final p2 = const AiPreset(
      id: 'custom_b',
      title: 'Relay B',
      baseUrl: relayUrl,
      model: 'model-b',
      visionBaseUrl: '',
      visionModel: '',
      note: '',
    );

    final cfg = AiConfig.fromJson({
      'baseUrl': relayUrl,
      'model': 'model-a',
      'apiKey': '',
      'customProviders': [p1.toJson(), p2.toJson()],
      'providerKeys': {
        AiConfig.keySlotForProviderId('custom_a'): 'sk-key-a',
        AiConfig.keySlotForProviderId('custom_b'): 'sk-key-b',
      },
    });

    expect(cfg.keyForPreset(p1), 'sk-key-a');
    expect(cfg.keyForPreset(p2), 'sk-key-b');
    expect(cfg.resolveRoute(false).apiKey, 'sk-key-a');

    final switched = AiConfig.fromJson({
      ...cfg.toJson(),
      'model': 'model-b',
      'apiKey': '',
    });
    expect(switched.resolveRoute(false).apiKey, 'sk-key-b');

    // Legacy normalized-URL map still resolves when no id slot exists.
    final legacyCfg = AiConfig.fromJson({
      'baseUrl': 'https://api.deepseek.com/v1',
      'model': 'deepseek-chat',
      'apiKey': '',
      'providerKeys': {
        'https://api.deepseek.com/v1/': 'sk-legacy-deepseek',
      },
    });
    expect(legacyCfg.resolveRoute(false).apiKey, 'sk-legacy-deepseek');
  });

  test('BackupService streams ZIP export/import directly on disk including media', () async {
    final srcDir = Directory.systemTemp.createTempSync('delta_stream_src_');
    final dstDir = Directory.systemTemp.createTempSync('delta_stream_dst_');
    final srcDb = await AppDb.openAt(
      p.join(srcDir.path, 'delta.db'),
      factory: databaseFactoryFfi,
    );
    final dstDb = await AppDb.openAt(
      p.join(dstDir.path, 'delta.db'),
      factory: databaseFactoryFfi,
    );
    final srcMedia = MediaStore(srcDir);
    final dstMedia = MediaStore(dstDir);

    try {
      final relPath = '2026-12/sample.jpg';
      final sampleFile = File(p.join(srcMedia.uploadsRoot.path, relPath));
      sampleFile.parent.createSync(recursive: true);
      final payloadBytes = List<int>.generate(2048, (i) => i % 256);
      sampleFile.writeAsBytesSync(payloadBytes);

      await srcDb.insertEntry(
        occurredDate: '2026-12-22',
        occurredAt: '2026-12-22T12:00:00',
        kind: EntryKinds.meal,
        rawText: '午餐测试',
        mediaUrls: ['/uploads/$relPath'],
        summary: '流式备份餐食',
        payload: const {'kcal': 520},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );

      final zipFile = File(p.join(srcDir.path, 'backup.zip'));
      final zipSize = await BackupService.exportZipToFile(
        srcDb,
        srcMedia,
        outputPath: zipFile.path,
      );
      expect(zipSize, greaterThan(2048));
      expect(zipFile.existsSync(), isTrue);

      final res = await BackupService.importBackupFile(
        file: zipFile,
        fileName: 'backup.zip',
        db: dstDb,
        media: dstMedia,
      );
      expect(res.importedEntries, 1);
      expect(res.importedMediaFiles, 1);

      final restoredFile = File(p.join(dstMedia.uploadsRoot.path, relPath));
      expect(restoredFile.existsSync(), isTrue);
      expect(restoredFile.readAsBytesSync(), payloadBytes);
    } finally {
      await srcDb.db.close();
      await dstDb.db.close();
      if (srcDir.existsSync()) srcDir.deleteSync(recursive: true);
      if (dstDir.existsSync()) dstDir.deleteSync(recursive: true);
    }
  });

  testWidgets('DeltaPalette ThemeExtension lerps and showDeltaBottomSheet renders cleanly',
      (tester) async {
    final mid = DeltaPalette.light.lerp(DeltaPalette.dark, 0.5);
    expect(mid.canvas, isNot(DeltaPalette.light.canvas));
    expect(mid.canvas, isNot(DeltaPalette.dark.canvas));

    String? picked;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [DeltaPalette.light]),
        darkTheme: ThemeData(extensions: const [DeltaPalette.dark]),
        themeMode: ThemeMode.dark,
        home: Scaffold(
          body: Builder(
            builder: (ctx) => ElevatedButton(
              onPressed: () async {
                picked = await showDeltaBottomSheet<String>(
                  context: ctx,
                  builder: (sheetCtx) => TextButton(
                    onPressed: () => Navigator.pop(sheetCtx, 'ok'),
                    child: Text(
                      '确认选择',
                      style: TextStyle(color: DeltaPalette.of(sheetCtx).ink),
                    ),
                  ),
                );
              },
              child: const Text('打开弹窗'),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('打开弹窗'));
    await tester.pumpAndSettle();
    expect(find.text('确认选择'), findsOneWidget);
    await tester.tap(find.text('确认选择'));
    await tester.pumpAndSettle();
    expect(picked, 'ok');
  });

  testWidgets('EntryDetailPage toggles read-only to edit mode and saves updated summary to DB',
      (tester) async {
    final tmpDir = Directory.systemTemp.createTempSync('delta_detail_test_');
    final db = await tester.runAsync(() => AppDb.openAt(
          p.join(tmpDir.path, 'delta.db'),
          factory: databaseFactoryFfi,
        ));
    if (db == null) fail('failed to open test db');
    final media = MediaStore(tmpDir);

    final entry = (await tester.runAsync(() => db.insertEntry(
          occurredDate: '2026-12-22',
          occurredAt: '2026-12-22T12:30:00',
          kind: EntryKinds.meal,
          rawText: '鸡胸肉沙拉',
          mediaUrls: const [],
          summary: '午餐 · 鸡胸肉沙拉',
          payload: const {'kcal': 420, 'protein_g': 38, 'carbs_g': 20, 'fat_g': 16},
          aiComment: '营养均衡',
          status: EntryStatuses.confirmed,
        )))!;

    var changed = 0;
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData(extensions: const [DeltaPalette.light]),
        home: EntryDetailPage(
          db: db,
          media: media,
          initialEntry: entry,
          onChanged: () async => changed++,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('午餐 · 鸡胸肉沙拉'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);

    await tester.tap(find.text('编辑'));
    await tester.pumpAndSettle();
    expect(find.text('保存'), findsOneWidget);

    await tester.scrollUntilVisible(
      find.text('标题摘要'),
      250,
      scrollable: find.byType(Scrollable).first,
    );
    final summaryField = find.byWidgetPredicate(
      (w) => w is TextField && w.controller?.text == '午餐 · 鸡胸肉沙拉',
    );
    await tester.enterText(summaryField, '午餐 · 减脂鸡胸沙拉');
    await tester.tap(find.text('保存'));
    for (var i = 0; i < 60 && changed == 0; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 20));
    }
    await tester.pumpAndSettle();

    expect(find.text('午餐 · 减脂鸡胸沙拉'), findsOneWidget);
    expect(changed, 1);
    final reloaded = await tester.runAsync(() => db.getEntries(limit: 10));
    expect(reloaded?.first.summary, '午餐 · 减脂鸡胸沙拉');

    await tester.runAsync(() => db.db.close());
    if (tmpDir.existsSync()) tmpDir.deleteSync(recursive: true);
  });
}
