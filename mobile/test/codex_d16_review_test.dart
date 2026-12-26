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

Future<EntryItem> _insertMeal(
  AppDb db, {
  required String date,
  int? kcal,
  double? proteinG,
  double? carbsG,
  double? fatG,
  bool isHighSodium = false,
  String summary = '测试餐食',
  String rawText = '测试原始文字',
  String status = EntryStatuses.confirmed,
  List<Map<String, dynamic>>? items,
  List<String> mediaUrls = const [],
}) {
  return db.insertEntry(
    occurredDate: date,
    occurredAt: '${date}T12:00:00',
    kind: EntryKinds.meal,
    rawText: rawText,
    mediaUrls: mediaUrls,
    summary: summary,
    payload: {
      'kcal': ?kcal,
      'protein_g': ?proteinG,
      'carbs_g': ?carbsG,
      'fat_g': ?fatG,
      if (isHighSodium) 'is_high_sodium': true,
      'items': ?items,
    },
    aiComment: '',
    status: status,
  );
}

void main() {
  sqfliteFfiInit();
  const config = AiConfig(
    baseUrl: 'https://mock-ai.example/v1',
    apiKey: 'mock-key',
    model: 'mock-model',
  );
  const date = '2026-02-26';
  ExtractedEntry food({int? id}) => ExtractedEntry(
    occurredDate: date,
    kind: EntryKinds.meal,
    summary: 'AI update',
    aiComment: '',
    payload: const {'kcal': 420},
    mediaIndexes: const [],
    replaceEntryId: id,
  );
  test('an intervening same-second edit must not be overwritten', () async {
    final db = await _openMemoryDb();
    addTearDown(db.db.close);
    for (int i = 0; i < 4; i++) {
      final m = await _insertMeal(db, date: date, kcal: 500);
      final p = await AiClient.buildChangeProposal(
        db: db,
        parsed: AiParseResult(
          reply: 'review',
          entries: [food(id: m.id)],
          deleteIds: [],
          restoreIds: [],
        ),
        rawText: 'edit',
      );
      final user = (await db.updateEntry(
        m.id,
        summary: 'manual',
        payload: {'kcal': 777},
      ))!;
      if (user.updatedAt != m.updatedAt) continue;
      Object? error;
      try {
        await db.applyAiChangeProposal(p);
      } catch (e) {
        error = e;
      }
      final after = await db.getEntryById(m.id);
      print(
        'same stamp: ${m.updatedAt} 500 -> 777 -> ${after?.kcal}; error=$error',
      );
      expect(after?.kcal, 777);
      expect(error, isA<AiChangeStaleException>());
      return;
    }
    fail('test setup: need matching timestamps');
  });
  test('batch of new entries must enter confirmation route', () {
    final result = AiParseResult(
      reply: 'two',
      entries: [food(), food()],
      deleteIds: [],
      restoreIds: [],
    );
    print(
      'batch of two inserts: hasMutatingActions=${result.hasMutatingActions}',
    );
    expect(result.hasMutatingActions, isTrue);
  });
  test(
    'history on, notes off must not re-send unlinked original of a note',
    () async {
      final db = await _openMemoryDb();
      addTearDown(db.db.close);
      const marker = 'D16_SYNTHETIC_NOTE';
      final note = await db.insertEntry(
        occurredDate: date,
        occurredAt: date + 'T12:00:00',
        kind: EntryKinds.note,
        rawText: marker,
        mediaUrls: [],
        summary: marker,
        payload: {},
        aiComment: '',
        status: EntryStatuses.confirmed,
      );
      await db.insertMessage(role: 'user', content: marker, mediaUrls: []);
      await db.insertMessage(
        role: 'assistant',
        content: 'noted',
        linkedEntryIds: [note.id],
      );
      final history = await db.getMessages(limit: 10);
      Future<bool> included(bool enabled) async {
        final scope = AiSendScope.minimal.copyWith(
          includeHistory: true,
          includeNotes: enabled,
        );
        final payload = buildFilteredAiPayload(
          config: config,
          scope: scope,
          snapshotText: await db.buildScopedContextSnapshot(date, scope: scope),
          history: history,
          noteEntryIds: {note.id},
        );
        String? raw;
        await AiClient.explainLocalReview(
          config: config,
          payload: payload,
          client: MockClient((req) async {
            raw = req.body;
            return http.Response(
              jsonEncode({
                'choices': [
                  {
                    'message': {'content': 'ok'},
                  },
                ],
              }),
              200,
            );
          }),
        );
        return raw!.contains(marker);
      }

      final on = await included(true), off = await included(false);
      print('note marker in mock HTTP: on=$on off=$off');
      expect(on, isTrue);
      expect(off, isFalse);
    },
  );
  testWidgets(
    'limited review approval must not preauthorize a wider weekly review',
    (t) async {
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
                            'entries': [],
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
      final btn = find.byKey(const ValueKey('btn-ai-explain'));
      await t.ensureVisible(btn);
      await t.pumpAndSettle();
      await t.tap(btn);
      for (int i = 0; i < 20; i++) {
        await tick();
        if (find.text('同意并发送').evaluate().isNotEmpty && i > 8) break;
      }
      expect(find.text('同意并发送'), findsOneWidget);
      await t.tap(find.text('同意并发送'));
      for (int i = 0; i < 14; i++) {
        await tick();
      }
      expect(bodies, hasLength(1));
      expect(bodies.first.contains('D16_PRIVATE_NOTE'), isFalse);
      await t.tap(find.text('周复盘').first);
      for (int i = 0; i < 18; i++) {
        await tick();
      }
      print(
        'mock request count=${bodies.length}, note by request=${bodies.map((b) => b.contains('D16_PRIVATE_NOTE')).toList()}',
      );
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 6));
      expect(bodies.any((b) => b.contains('D16_PRIVATE_NOTE')), isFalse);
    },
  );
}
