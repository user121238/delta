import 'package:delta_mobile/data/app_db.dart';
import 'package:delta_mobile/models/delta_models.dart';
import 'package:delta_mobile/models/voice_persona.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('ui_mode & voice_style persistence', () {
    test('defaults to full mode and buddy voice, persists cleanly', () async {
      final db = await AppDb.openAt(
        inMemoryDatabasePath,
        factory: databaseFactoryFfi,
      );
      addTearDown(db.db.close);

      expect(await db.getUiModeSetting(), UiModes.full);
      expect(await db.getVoiceStyleSetting(), VoiceStyle.buddy.code);

      await db.saveUiModeSetting('lite');
      await db.saveVoiceStyleSetting('warm');
      expect(await db.getUiModeSetting(), UiModes.lite);
      expect(await db.getVoiceStyleSetting(), 'warm');

      // Invalid values safely fall back to defaults.
      await db.saveUiModeSetting('weird');
      await db.saveVoiceStyleSetting('invalid');
      expect(await db.getUiModeSetting(), UiModes.full);
      expect(await db.getVoiceStyleSetting(), VoiceStyle.buddy.code);
    });

    test('local prefs survive overwrite backup restore', () async {
      final db = await AppDb.openAt(
        inMemoryDatabasePath,
        factory: databaseFactoryFfi,
      );
      addTearDown(db.db.close);

      await db.saveUiModeSetting(UiModes.lite);
      await db.saveVoiceStyleSetting(VoiceStyle.coach.code);

      const snap = ExportSnapshot(
        exportedAt: '2026-12-24T00:00:00Z',
        profile: UserProfile(),
        entries: [],
        trashEntries: [],
        messages: [],
        bodyTags: {},
      );
      await db.importSnapshot(snap, replaceExisting: true);

      expect(await db.getUiModeSetting(), UiModes.lite);
      expect(await db.getVoiceStyleSetting(), VoiceStyle.coach.code);
    });
  });

  group('VoicePersona', () {
    test('classifies casual text and adapts tone across all 4 styles', () {
      expect(VoicePersona.classifyTextKind('点了一杯全糖奶茶'), 'milktea');
      expect(VoicePersona.classifyTextKind('偷吃了一块炸鸡腿'), 'fried');
      expect(VoicePersona.classifyTextKind('昨晚熬到 1 点才睡'), 'late');
      expect(VoicePersona.classifyTextKind('下楼慢跑 5 公里'), 'run');
      expect(VoicePersona.classifyTextKind('喝了一杯无糖冰美式'), 'coffee');
      expect(VoicePersona.classifyTextKind('晨重 141.8 斤'), 'weight');

      for (final style in VoiceStyle.values) {
        final persona = VoicePersona(style);
        expect(style.aiToneInstruction, isNotEmpty);
        expect(persona.captureReaction('milktea', remainingKcal: 600), isNotEmpty);
        expect(persona.toastModeSwitched(UiModes.lite), isNotEmpty);
        expect(persona.toastModeSwitched(UiModes.full), isNotEmpty);
        expect(
          persona.weeklyLetter(workoutKm7: 16.4, workoutCount7: 2, highSodiumDays7: 1),
          isNotEmpty,
        );
      }

      final buddy = const VoicePersona(VoiceStyle.buddy);
      final warm = const VoicePersona(VoiceStyle.warm);
      expect(
        buddy.captureReaction('milktea', remainingKcal: 500),
        isNot(equals(warm.captureReaction('milktea', remainingKcal: 500))),
      );
    });

    test('entryRemark respects high sodium, halved meals, and pending status', () {
      const base = EntryItem(
        id: 1,
        occurredDate: '2026-12-24',
        occurredAt: '2026-12-24 12:30:00',
        kind: EntryKinds.meal,
        rawText: '酱牛腱饭',
        mediaUrls: [],
        summary: '酱牛腱饭',
        payload: {'kcal': 720, 'is_high_sodium': true},
        aiComment: '原生点评',
        status: EntryStatuses.confirmed,
        createdAt: '2026-12-24 12:30:00',
      );

      final buddy = const VoicePersona(VoiceStyle.buddy);
      final plain = const VoicePersona(VoiceStyle.plain);
      expect(buddy.entryRemark(base, exerciseBonusRatio: 0.5), contains('盐'));
      expect(plain.entryRemark(base, exerciseBonusRatio: 0.5), '原生点评');

      const pending = EntryItem(
        id: 2,
        occurredDate: '2026-12-24',
        occurredAt: '2026-12-24 12:30:00',
        kind: EntryKinds.note,
        rawText: '中午吃了牛肉面',
        mediaUrls: [],
        summary: '中午吃了牛肉面',
        payload: {},
        aiComment: '',
        status: EntryStatuses.pendingAi,
        createdAt: '2026-12-24 12:30:00',
      );
      for (final style in VoiceStyle.values) {
        final persona = VoicePersona(style);
        final remark = persona.entryRemark(pending, exerciseBonusRatio: 0.5);
        expect(remark, isNotEmpty);
        expect(remark.contains('网'), isFalse);
        expect(persona.toastQuickPending().contains('网'), isFalse);
        expect(persona.toastQuickNoAi().contains('网'), isFalse);
      }
    });
  });
}
