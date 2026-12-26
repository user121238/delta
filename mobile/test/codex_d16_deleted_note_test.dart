import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/services/ai_client.dart';
import 'package:delta_mobile/services/local_review_service.dart';

void main() {
  sqfliteFfiInit();
  const config = AiConfig(
    baseUrl: 'https://mock-ai.example/v1',
    apiKey: 'mock-key',
    model: 'mock-model',
  );
  const date = '2026-02-26';
  for (final addMeal in [true, false]) {
    test(
      'notes off after deleting a note; other meal present: $addMeal',
      () async {
        final db = await AppDb.openAt(
          inMemoryDatabasePath,
          factory: databaseFactoryFfi,
        );
        addTearDown(db.db.close);
        const marker = 'D16_DELETED_NOTE_731';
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
        await db.insertMessage(
          role: 'user',
          content: marker,
          mediaUrls: [],
          linkedEntryIds: [note.id],
        );
        await db.insertMessage(
          role: 'assistant',
          content: 'saved',
          linkedEntryIds: [note.id],
        );
        if (addMeal)
          await db.insertEntry(
            occurredDate: date,
            occurredAt: date + 'T13:00:00',
            kind: EntryKinds.meal,
            rawText: 'lunch',
            mediaUrls: [],
            summary: 'lunch',
            payload: {'kcal': 100},
            aiComment: '',
            status: EntryStatuses.confirmed,
          );
        Future<bool> sent(bool enabled) async {
          final scope = AiSendScope(
            includeHistory: true,
            includeNotes: enabled,
          );
          final entries = await db.getEntries(limit: 5000);
          final history = await db.getMessages(limit: 2000);
          final snapshot = await db.buildScopedContextSnapshot(
            date,
            scope: scope,
          );
          final payload = buildFilteredAiPayload(
            config: config,
            scope: scope,
            snapshotText: snapshot,
            history: history,
            noteEntryIds: entries
                .where((e) => e.kind == EntryKinds.note)
                .map((e) => e.id)
                .toSet(),
            knownNonNoteEntryIds: entries
                .where((e) => e.kind != EntryKinds.note)
                .map((e) => e.id)
                .toSet(),
            highSodiumEntryIds: entries
                .where((e) => e.kind == EntryKinds.meal && e.isHighSodium)
                .map((e) => e.id)
                .toSet(),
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
          expect(raw, isNotNull);
          if (!enabled) expect(snapshot.contains(marker), isFalse);
          return raw!.contains(marker);
        }

        final on = await sent(true), before = await sent(false);
        expect(await db.deleteEntry(note.id), isTrue);
        final after = await sent(false);
        print('meal=$addMeal marker: on=$on offBefore=$before offAfter=$after');
        expect(on, isTrue);
        expect(before, isFalse);
        expect(after, isFalse);
      },
    );
  }
}
