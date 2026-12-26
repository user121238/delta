import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/data/media_store.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/services/ai_client.dart';
import 'package:delta_mobile/services/local_review_service.dart';
import 'package:delta_mobile/ui/chat_page.dart';
import 'package:delta_mobile/ui/trends_page.dart';
import 'package:delta_mobile/ui/widgets/local_review_panel.dart';

const UserProfile _confirmedProfile = UserProfile(
  gender: '男',
  age: 30,
  heightCm: 172,
  bmrKcal: 1620,
  sedentaryTdeeKcal: 1940,
  targetWeightJin: 132.0,
  dailyCalorieBudget: 1750,
  exerciseBonusRatio: 0.5,
  proteinGoalG: 100,
  carbsGoalG: 180,
  fatGoalG: 55,
  preferences: 'PROFILE_SECRET_MARKER_001',
  budgetConfirmed: true,
  targetWeightConfirmed: true,
);

Future<AppDb> _openMemoryDb() =>
    AppDb.openAt(inMemoryDatabasePath, factory: databaseFactoryFfi);

void main() {
  sqfliteFfiInit();
  const config = AiConfig(
    baseUrl: 'https://mock-ai.example/v1',
    apiKey: 'mock-key',
    model: 'mock-model',
  );
  const date = '2026-02-26';
  testWidgets('chat batch with two creates must wait for confirmation', (
    t,
  ) async {
    final dir = Directory.systemTemp.createTempSync('d16_codex_');
    final db = (await t.runAsync(_openMemoryDb))!;
    addTearDown(() async {
      await t.runAsync(() => db.db.close());
      dir.deleteSync(recursive: true);
    });
    await t.runAsync(() async {
      await db.saveAiConfig(config);
      await db.saveProfile(_confirmedProfile);
      await db.insertEntry(
        occurredDate: date,
        occurredAt: date + 'T12:00:00',
        kind: EntryKinds.note,
        rawText: 'D16_PRIVATE_NOTE',
        mediaUrls: [],
        summary: 'D16_PRIVATE_NOTE',
        payload: {},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
    });
    final entries = (await t.runAsync(() => db.getEntries(limit: 10)))!;
    final trends = (await t.runAsync(
      () => db.getTrends('2026-03-02', days: 14),
    ))!;
    final bodies = <String>[];
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChatPage(
            db: db,
            media: MediaStore(dir),
            entries: entries,
            messages: const [],
            profile: _confirmedProfile,
            todaySummary: trends.today,
            onRefresh: () async {},
            httpClientFactory: () => MockClient((req) async {
              bodies.add(req.body);
              return http.Response(
                jsonEncode({
                  'choices': [
                    {
                      'message': {
                        'content': jsonEncode({
                          'reply': 'ok',
                          'entries': [
                            for (final n in [1, 2])
                              {
                                'kind': 'meal',
                                'summary': 'new $n',
                                'occurred_date': date,
                                'payload': {'kcal': 100 + n},
                              },
                          ],
                          'delete_ids': [],
                          'restore_ids': [],
                        }),
                      },
                    },
                  ],
                }),
                200,
                headers: {'content-type': 'application/json; charset=utf-8'},
              );
            }),
          ),
        ),
      ),
    );
    Future<void> tick() async {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 35)),
      );
      await t.pump(const Duration(milliseconds: 100));
    }

    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField).last, 'log two meals');
    await t.pump();
    await t.tap(find.byIcon(Icons.send_rounded));
    for (int i = 0; i < 18; i++) {
      await tick();
      if (find.text('同意并发送').evaluate().isNotEmpty) {
        await t.pumpAndSettle();
        await t.tap(find.text('同意并发送'));
        break;
      }
    }
    for (int i = 0; i < 20; i++) {
      await tick();
    }
    final rows = (await t.runAsync(() => db.getEntries(limit: 10)))!;
    print(
      'mock chat batch: requests=${bodies.length}, new rows=${rows.length - entries.length}, confirmation=${find.text("确认执行").evaluate().length}',
    );
    expect(bodies, hasLength(1));
    expect(rows.length, entries.length);
    expect(find.text('确认执行'), findsOneWidget);
  });
}
