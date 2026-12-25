import 'dart:io';
import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/data/media_store.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/services/ai_client.dart';
import 'package:delta_mobile/ui/timeline/record_composer_sheet.dart';
import 'package:delta_mobile/ui/widgets/shared_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  Future<AppDb> open() =>
      AppDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);

  test('R03 without a preference never guess units based on magnitude', () {
    for (final raw in ['99', '100', '105', '          105   ']) {
      expect(AiClient.guessSimpleEntry(raw).kind, EntryKinds.note, reason: raw);
    }
    expect(AiClient.guessSimpleEntry('体重:105 KG').payload['jin'], 210);
    expect(AiClient.guessSimpleEntry('95斤').payload['kg'], 47.5);
  });

  test('A05 selected units, explicit overrides and readback', () async {
    final db = await open();
    addTearDown(db.db.close);
    for (final (raw, unit, expected) in [
      ('99', 'kg', 99.0),
      ('100', 'kg', 100.0),
      ('105', 'kg', 105.0),
      ('105', 'jin', 52.5),
      ('105 kg', 'jin', 105.0),
      ('95斤', 'kg', 47.5),
      ('体重：72.25 公斤', 'jin', 72.25),
    ]) {
      await db.saveWeightUnitSetting(unit);
      final x = AiClient.guessSimpleEntry(
        raw,
        weightUnit: await db.getWeightUnitSetting(),
      );
      expect(x.kind, EntryKinds.weight);
      final entry = await db.insertEntry(
        occurredDate: '2026-12-22',
        occurredAt: '2026-12-22T07:00:00',
        kind: x.kind,
        rawText: raw,
        mediaUrls: const [],
        summary: x.summary,
        payload: x.payload,
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
      await db.saveWeightUnitSetting(unit == 'jin' ? 'kg' : 'jin');
      final restored = (await db.getEntries()).singleWhere(
        (e) => e.id == entry.id,
      );
      expect(restored.kg, expected);
      expect(restored.jin, expected * 2);
    }
    expect(
      AiClient.guessSimpleEntry('105', weightUnit: '?').kind,
      EntryKinds.note,
    );
    expect(
      AiClient.guessSimpleEntry('105 kcal', weightUnit: 'kg').kind,
      EntryKinds.note,
    );
  });

  testWidgets(
    'A05 composer asks before persisting bare weight; cancel keeps input',
    (tester) async {
      final db = (await tester.runAsync(open))!;
      addTearDown(db.db.close);
      var saved = false;
      setDeltaWeightUnit('kg');
      addTearDown(() => setDeltaWeightUnit('jin'));
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                onPressed: () => showRecordComposerSheet(
                  context: context,
                  db: db,
                  media: MediaStore(Directory.systemTemp),
                  initialDate: '2026-12-22',
                  initialWeightJin: 208,
                  onRefresh: () async {
                    saved = true;
                  },
                  onToast: (_) {},
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, '105');
      await tester.tap(find.text('拆解并记录'));
      await tester.pumpAndSettle();
      expect(find.text('确认体重'), findsOneWidget);
      expect(find.textContaining('105 kg'), findsWidgets);
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('取消'),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('105'), findsOneWidget);
      expect(await tester.runAsync(() => db.getEntries()), isEmpty);
      await tester.tap(find.text('拆解并记录'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('确认记录'));
      await tester.pump();
      for (var i = 0; i < 60 && !saved; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 80));
      }
      await tester.pumpAndSettle();
      expect(saved, isTrue);
      final rows = (await tester.runAsync(() => db.getEntries()))!;
      expect(rows.single.kg, 105);
      expect(rows.single.jin, 210);
      expect(rows.single.rawText, '105');
    },
  );

  group('day windows', () {
    late AppDb db;
    setUp(() async {
      db = await open();
    });
    tearDown(() => db.db.close());
    Future<void> add(
      String d,
      double jin, {
      String time = '07:00',
      String status = EntryStatuses.confirmed,
    }) async {
      await db.insertEntry(
        occurredDate: d,
        occurredAt: '${d}T$time:00',
        kind: EntryKinds.weight,
        rawText: '晨重',
        mediaUrls: const [],
        summary: '晨重',
        payload: {'jin': jin, 'kg': jin / 2},
        aiComment: '',
        status: status,
      );
    }

    test('R04 two weights must not generate MA, rate or ETA', () async {
      await add('2026-12-20', 150);
      await add('2026-12-22', 148);
      final t = await db.getTrends('2026-12-22');
      expect(t.weightPoints.map((p) => p.weightJin), [150, 148]);
      expect(t.today.movingAvg7Jin, isNull);
      expect(t.weeklySummary.maDeltaJin, isNull);
      expect(t.weeklySummary.weeklyRateJin, isNull);
      expect(t.weeklySummary.estimatedGoalDate, isNull);
      expect(
        await db.buildDynamicContextSnapshot('2026-12-22'),
        isNot(contains('7日均线')),
      );
    });
    test(
      'A06 first visible day uses 6 previous dates, newest valid value wins',
      () async {
        await add('2025-12-26', 160);
        await add('2025-12-27', 150);
        await add('2025-12-30', 147);
        await add('2026-01-02', 180, time: '06:30');
        await add('2026-01-02', 144);
        await add(
          '2026-01-02',
          195,
          time: '08:00',
          status: EntryStatuses.draft,
        );
        await add('2026-01-02', 0, time: '09:00');
        await add('2026-01-15', 140);
        for (final n in [14, 30, 90]) {
          final t = await db.getTrends('2026-01-15', days: n);
          if (n == 14) {
            expect(t.weightPoints.map((p) => p.date), [
              '2026-01-02',
              '2026-01-15',
            ]);
          }
          final pt = t.weightPoints.singleWhere((p) => p.date == '2026-01-02');
          expect(pt.weightJin, 144);
          expect(pt.movingAvg7Jin, 147);
          expect(t.today.movingAvg7Jin, isNull);
        }
      },
    );
    test(
      'W3 gates 7 and 14 days separately, two weekly means not endpoints',
      () async {
        await add('2026-01-01', 150);
        await add('2026-01-03', 153);
        await add('2026-01-06', 147);
        expect((await db.getTrends('2026-01-06')).today.movingAvg7Jin, isNull);
        expect((await db.getTrends('2026-01-07')).today.movingAvg7Jin, 150);
        await add('2026-01-08', 147);
        await add('2026-01-10', 150);
        expect(
          (await db.getTrends('2026-01-14')).weeklySummary.weeklyRateJin,
          isNull,
        );
        await add('2026-01-13', 144);
        expect(
          (await db.getTrends('2026-01-13')).weeklySummary.weeklyRateJin,
          isNull,
        );
        for (final window in [7, 14, 30, 90, 3650]) {
          final t = await db.getTrends('2026-01-14', days: window);
          expect(t.weeklySummary.weeklyRateJin, -3);
          expect(t.weeklySummary.maDeltaJin, -3);
          expect(t.weeklySummary.estimatedGoalDate, isNull);
          expect(t.today.movingAvg7Jin, 147);
        }
        expect((await db.getTrends('2026-01-21')).today.movingAvg7Jin, isNull);
      },
    );
  });
}
