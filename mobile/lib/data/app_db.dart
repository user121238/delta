import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';
import '../models/delta_models.dart';

class AppDb {
  final Database db;

  AppDb._(this.db);

  static Future<AppDb> openAt(String dbPath, {DatabaseFactory? factory}) async {
    final dbFactory = factory ?? databaseFactory;
    final db = await dbFactory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 1,
        onCreate: (database, version) async {
          await _createSchema(database);
        },
        onOpen: (database) async {
          await _ensureSchema(database);
        },
      ),
    );
    return AppDb._(db);
  }

  static Future<void> _createSchema(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS entries (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        occurred_date TEXT NOT NULL,
        occurred_at TEXT NOT NULL,
        kind TEXT NOT NULL,
        raw_text TEXT NOT NULL DEFAULT '',
        media_json TEXT NOT NULL DEFAULT '[]',
        summary TEXT NOT NULL DEFAULT '',
        payload_json TEXT NOT NULL DEFAULT '{}',
        ai_comment TEXT NOT NULL DEFAULT '',
        status TEXT NOT NULL DEFAULT 'confirmed',
        created_at TEXT NOT NULL,
        deleted_at TEXT NULL,
        sync_uuid TEXT NOT NULL DEFAULT '',
        updated_at TEXT NOT NULL DEFAULT ''
      );
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_entries_date_at
      ON entries (occurred_date DESC, occurred_at DESC, id DESC);
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_entries_kind_date
      ON entries (kind, occurred_date DESC);
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS messages (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        role TEXT NOT NULL,
        content TEXT NOT NULL,
        media_json TEXT NOT NULL DEFAULT '[]',
        linked_entry_ids_json TEXT NOT NULL DEFAULT '[]',
        created_at TEXT NOT NULL,
        sync_uuid TEXT NOT NULL DEFAULT ''
      );
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS settings (
        key TEXT PRIMARY KEY,
        value TEXT NOT NULL
      );
    ''');
  }

  static Future<void> _ensureSchema(Database db) async {
    await _createSchema(db);
    final cols = await db.rawQuery('PRAGMA table_info(entries);');
    final names = cols.map((r) => (r['name'] ?? '').toString()).toSet();
    if (!names.contains('deleted_at')) {
      await db.execute('ALTER TABLE entries ADD COLUMN deleted_at TEXT NULL;');
    }
    if (!names.contains('sync_uuid')) {
      await db.execute("ALTER TABLE entries ADD COLUMN sync_uuid TEXT NOT NULL DEFAULT '';");
    }
    if (!names.contains('updated_at')) {
      await db.execute("ALTER TABLE entries ADD COLUMN updated_at TEXT NOT NULL DEFAULT '';");
    }
  }

  static final Random _rng = Random.secure();

  static String _newUuid() {
    final bytes = List<int>.generate(16, (_) => _rng.nextInt(256));
    return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  }

  static String nowSqlStamp() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')} '
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';
  }

  static String todayIso() {
    final now = DateTime.now();
    return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
  }

  Future<List<EntryItem>> getEntries({
    String? kind,
    String? fromDate,
    String? toDate,
    int limit = 500,
  }) async {
    final clauses = <String>['deleted_at IS NULL'];
    final args = <Object?>[];

    if (kind != null && EntryKinds.all.contains(kind)) {
      clauses.add('kind = ?');
      args.add(kind);
    }
    if (fromDate != null && fromDate.isNotEmpty) {
      clauses.add('occurred_date >= ?');
      args.add(fromDate);
    }
    if (toDate != null && toDate.isNotEmpty) {
      clauses.add('occurred_date <= ?');
      args.add(toDate);
    }

    args.add(limit.clamp(1, 100000));
    final rows = await db.rawQuery('''
      SELECT id, occurred_date, occurred_at, kind, raw_text, media_json, summary,
             payload_json, ai_comment, status, created_at, sync_uuid, updated_at
      FROM entries
      WHERE ${clauses.join(' AND ')}
      ORDER BY occurred_date DESC, occurred_at DESC, id DESC
      LIMIT ?
    ''', args);

    return rows.map(_readEntry).toList();
  }

  Future<EntryItem?> getEntryById(int id, {bool includeDeleted = false}) async {
    final filter = includeDeleted ? '' : ' AND deleted_at IS NULL';
    final rows = await db.rawQuery('''
      SELECT id, occurred_date, occurred_at, kind, raw_text, media_json, summary,
             payload_json, ai_comment, status, created_at, sync_uuid, updated_at
      FROM entries
      WHERE id = ?$filter
    ''', [id]);
    if (rows.isEmpty) return null;
    return _readEntry(rows.first);
  }

  Future<EntryItem> insertEntry({
    required String occurredDate,
    required String occurredAt,
    required String kind,
    required String rawText,
    required List<String> mediaUrls,
    required String summary,
    required Map<String, dynamic> payload,
    required String aiComment,
    required String status,
  }) async {
    final cleanKind = EntryKinds.all.contains(kind) ? kind : EntryKinds.note;
    final cleanStatus = (status == EntryStatuses.draft || status == EntryStatuses.pendingAi)
        ? status
        : EntryStatuses.confirmed;
    final now = nowSqlStamp();
    final id = await db.insert('entries', {
      'occurred_date': occurredDate,
      'occurred_at': occurredAt,
      'kind': cleanKind,
      'raw_text': rawText,
      'media_json': jsonEncode(mediaUrls),
      'summary': summary,
      'payload_json': normalizePayloadJson(cleanKind, payload),
      'ai_comment': aiComment,
      'status': cleanStatus,
      'created_at': now,
      'sync_uuid': _newUuid(),
      'updated_at': now,
    });
    return (await getEntryById(id))!;
  }

  Future<EntryItem?> updateEntry(
    int id, {
    String? occurredDate,
    String? occurredAt,
    String? kind,
    String? rawText,
    String? summary,
    Map<String, dynamic>? payload,
    String? aiComment,
    String? status,
    List<String>? mediaUrls,
  }) async {
    final existing = await getEntryById(id);
    if (existing == null) return null;

    final nextKind = (kind != null && EntryKinds.all.contains(kind)) ? kind : existing.kind;
    final nextStatus = (status == EntryStatuses.draft ||
            status == EntryStatuses.confirmed ||
            status == EntryStatuses.pendingAi)
        ? status!
        : existing.status;
    final nextPayloadJson =
        payload != null ? normalizePayloadJson(nextKind, payload) : jsonEncode(existing.payload);
    final nextMediaJson = jsonEncode(mediaUrls ?? existing.mediaUrls);

    await db.update(
      'entries',
      {
        'occurred_date': (occurredDate != null && occurredDate.isNotEmpty)
            ? occurredDate
            : existing.occurredDate,
        'occurred_at':
            (occurredAt != null && occurredAt.isNotEmpty) ? occurredAt : existing.occurredAt,
        'kind': nextKind,
        'raw_text': rawText ?? existing.rawText,
        'media_json': nextMediaJson,
        'summary': summary ?? existing.summary,
        'payload_json': nextPayloadJson,
        'ai_comment': aiComment ?? existing.aiComment,
        'status': nextStatus,
        'updated_at': nowSqlStamp(),
      },
      where: 'id = ?',
      whereArgs: [id],
    );
    return getEntryById(id);
  }

  Future<EntryItem?> toggleHalveMeal(int id) async {
    final existing = await getEntryById(id);
    if (existing == null || existing.kind != EntryKinds.meal) return null;

    final next = Map<String, dynamic>.from(existing.payload);
    final isHalved = existing.isHalved;
    final factor = isHalved ? 2.0 : 0.5;

    for (final key in ['kcal']) {
      if (next[key] is num) {
        next[key] = ((next[key] as num) * factor).round();
      }
    }
    for (final key in ['protein_g', 'carbs_g', 'fat_g']) {
      if (next[key] is num) {
        next[key] = double.parse(((next[key] as num) * factor).toStringAsFixed(1));
      }
    }
    if (next['items'] is List) {
      next['items'] = (next['items'] as List).map((raw) {
        if (raw is! Map) return raw;
        final m = Map<String, dynamic>.from(raw);
        if (m['kcal'] is num) {
          m['kcal'] = ((m['kcal'] as num) * factor).round();
        }
        return m;
      }).toList();
    }
    next['is_halved'] = !isHalved;

    return updateEntry(id, payload: next);
  }

  Future<int> confirmDrafts({List<int>? ids}) async {
    final valid = ids?.where((id) => id > 0).toSet().toList() ?? const <int>[];
    final now = nowSqlStamp();
    if (valid.isNotEmpty) {
      final placeholders = List.filled(valid.length, '?').join(', ');
      return db.rawUpdate(
        '''
        UPDATE entries
        SET status = ?, updated_at = ?
        WHERE deleted_at IS NULL AND status = ? AND id IN ($placeholders)
        ''',
        [EntryStatuses.confirmed, now, EntryStatuses.draft, ...valid],
      );
    }
    return db.rawUpdate(
      '''
      UPDATE entries
      SET status = ?, updated_at = ?
      WHERE deleted_at IS NULL AND status = ?
      ''',
      [EntryStatuses.confirmed, now, EntryStatuses.draft],
    );
  }

  Future<bool> deleteEntry(int id) async {
    final rows = await db.rawUpdate(
      'UPDATE entries SET deleted_at = ?, updated_at = ? WHERE id = ? AND deleted_at IS NULL',
      [nowSqlStamp(), nowSqlStamp(), id],
    );
    return rows > 0;
  }

  Future<List<EntryItem>> getDeletedEntries({int limit = 50}) async {
    final rows = await db.rawQuery('''
      SELECT id, occurred_date, occurred_at, kind, raw_text, media_json, summary,
             payload_json, ai_comment, status, created_at, sync_uuid, updated_at
      FROM entries
      WHERE deleted_at IS NOT NULL
      ORDER BY deleted_at DESC, id DESC
      LIMIT ?
    ''', [limit.clamp(1, 100000)]);
    return rows.map(_readEntry).toList();
  }

  Future<EntryItem?> restoreEntry(int id) async {
    final rows = await db.rawUpdate(
      'UPDATE entries SET deleted_at = NULL, updated_at = ? WHERE id = ? AND deleted_at IS NOT NULL',
      [nowSqlStamp(), id],
    );
    return rows > 0 ? getEntryById(id) : null;
  }

  Future<bool> purgeEntry(int id) async {
    final rows = await db.delete('entries', where: 'id = ? AND deleted_at IS NOT NULL', whereArgs: [id]);
    return rows > 0;
  }

  Future<List<ChatMessageItem>> getMessages({int limit = 500}) async {
    final rows = await db.rawQuery('''
      SELECT id, role, content, media_json, linked_entry_ids_json, created_at, sync_uuid
      FROM (
        SELECT id, role, content, media_json, linked_entry_ids_json, created_at, sync_uuid
        FROM messages
        ORDER BY id DESC
        LIMIT ?
      )
      ORDER BY id ASC
    ''', [limit.clamp(1, 100000)]);
    return rows.map(_readMessage).toList();
  }

  Future<ChatMessageItem> insertMessage({
    required String role,
    required String content,
    List<String> mediaUrls = const [],
    List<int> linkedEntryIds = const [],
  }) async {
    final cleanRole = role == 'assistant' ? 'assistant' : 'user';
    final created = nowSqlStamp();
    final syncUuid = _newUuid();
    final id = await db.insert('messages', {
      'role': cleanRole,
      'content': content,
      'media_json': jsonEncode(mediaUrls),
      'linked_entry_ids_json': jsonEncode(linkedEntryIds),
      'created_at': created,
      'sync_uuid': syncUuid,
    });
    return ChatMessageItem(
      id: id,
      role: cleanRole,
      content: content,
      mediaUrls: mediaUrls,
      linkedEntryIds: linkedEntryIds,
      createdAt: created,
      syncUuid: syncUuid,
    );
  }

  Future<void> clearMessages() async {
    await db.delete('messages');
  }

  Future<Set<String>> getAllReferencedMediaUrls() async {
    final out = <String>{};
    for (final table in const ['entries', 'messages']) {
      final rows = await db.rawQuery('SELECT media_json FROM $table');
      for (final row in rows) {
        final raw = (row['media_json'] ?? '[]').toString();
        for (final url in _decodeStringList(raw)) {
          if (url.trim().isNotEmpty) out.add(url.trim());
        }
      }
    }
    return out;
  }

  Future<UserProfile> getProfile() async {
    final raw = await _getSetting('profile');
    if (raw != null && raw.trim().isNotEmpty) {
      return UserProfile.fromJson(Map<String, dynamic>.from(jsonDecode(raw) as Map));
    }
    return const UserProfile();
  }

  Future<void> saveProfile(UserProfile profile) =>
      _setSetting('profile', jsonEncode(profile.toJson()));

  Future<AiConfig> getAiConfig() async {
    final raw = await _getSetting('ai');
    if (raw != null && raw.trim().isNotEmpty) {
      return AiConfig.fromJson(Map<String, dynamic>.from(jsonDecode(raw) as Map));
    }
    return const AiConfig();
  }

  Future<void> saveAiConfig(AiConfig config) => _setSetting('ai', jsonEncode(config.toJson()));

  Future<SyncConfig> getSyncConfig() async {
    final raw = await _getSetting('sync');
    if (raw != null && raw.trim().isNotEmpty) {
      return SyncConfig.fromJson(Map<String, dynamic>.from(jsonDecode(raw) as Map));
    }
    return const SyncConfig();
  }

  Future<void> saveSyncConfig(SyncConfig config) =>
      _setSetting('sync', jsonEncode(config.toJson()));

  Future<String?> getLocalPinHash() => _getSetting('pin_hash');

  Future<void> saveLocalPin(String? pin) async {
    final clean = (pin ?? '').trim();
    if (clean.isEmpty) {
      await db.delete('settings', where: 'key = ?', whereArgs: ['pin_hash']);
    } else {
      final hash = sha256.convert(utf8.encode('delta-mobile-pin:$clean')).toString();
      await _setSetting('pin_hash', hash);
    }
  }

  bool verifyPin(String candidate, String storedHash) {
    final hash = sha256.convert(utf8.encode('delta-mobile-pin:${candidate.trim()}')).toString();
    return hash == storedHash;
  }

  Future<TrendsSnapshot> getTrends(String todayDate, {int days = 30}) async {
    final profile = await getProfile();
    final todayParsed = DateTime.parse(todayDate);
    final fromParsed = todayParsed.subtract(Duration(days: days.clamp(7, 120)));
    final fromStr = _fmtDate(fromParsed);

    final entries = await getEntries(fromDate: fromStr, toDate: todayDate, limit: 1000);

    final seenWeightDates = <String>{};
    final weightRaw = <({String date, double jin, String note})>[];
    for (final e in entries) {
      if (e.kind == EntryKinds.weight &&
          e.status == EntryStatuses.confirmed &&
          e.jin != null &&
          e.jin! > 0 &&
          seenWeightDates.add(e.occurredDate)) {
        weightRaw.add((
          date: e.occurredDate,
          jin: e.jin!,
          note: e.summary.trim().isNotEmpty ? e.summary : e.rawText,
        ));
      }
    }
    weightRaw.sort((a, b) => a.date.compareTo(b.date));

    final weightPoints = <WeightPoint>[];
    for (var i = 0; i < weightRaw.length; i++) {
      final curDate = DateTime.parse(weightRaw[i].date);
      final minWin = curDate.subtract(const Duration(days: 6));
      final winVals = weightRaw
          .where((w) {
            final d = DateTime.parse(w.date);
            return !d.isAfter(curDate) && !d.isBefore(minWin);
          })
          .map((w) => w.jin)
          .toList();
      final avg7 = winVals.isEmpty
          ? null
          : double.parse((winVals.reduce((a, b) => a + b) / winVals.length).toStringAsFixed(2));
      weightPoints.add(WeightPoint(
        date: weightRaw[i].date,
        weightJin: double.parse(weightRaw[i].jin.toStringAsFixed(2)),
        movingAvg7Jin: avg7,
        note: weightRaw[i].note,
      ));
    }

    final calorieDays = <CalorieDay>[];
    for (var offset = 13; offset >= 0; offset--) {
      final d = _fmtDate(todayParsed.subtract(Duration(days: offset)));
      final dayConfirmed =
          entries.where((e) => e.occurredDate == d && e.status == EntryStatuses.confirmed);
      final intake = dayConfirmed
          .where((e) => e.kind == EntryKinds.meal)
          .fold<int>(0, (acc, e) => acc + e.kcal);
      final burn = dayConfirmed
          .where((e) => e.kind == EntryKinds.workout)
          .fold<int>(0, (acc, e) => acc + e.activeKcal);
      calorieDays.add(CalorieDay(
        date: d,
        intakeKcal: intake,
        workoutKcal: burn,
        budgetKcal: profile.dailyCalorieBudget,
      ));
    }

    final todayAll = entries.where((e) => e.occurredDate == todayDate).toList();
    final todayConfirmed = todayAll.where((e) => e.status == EntryStatuses.confirmed).toList();
    final todayIntake = todayConfirmed
        .where((e) => e.kind == EntryKinds.meal)
        .fold<int>(0, (acc, e) => acc + e.kcal);
    final todayProtein = double.parse(todayConfirmed
        .where((e) => e.kind == EntryKinds.meal)
        .fold<double>(0, (acc, e) => acc + e.proteinG)
        .toStringAsFixed(1));
    final todayCarbs = double.parse(todayConfirmed
        .where((e) => e.kind == EntryKinds.meal)
        .fold<double>(0, (acc, e) => acc + e.carbsG)
        .toStringAsFixed(1));
    final todayFat = double.parse(todayConfirmed
        .where((e) => e.kind == EntryKinds.meal)
        .fold<double>(0, (acc, e) => acc + e.fatG)
        .toStringAsFixed(1));
    final todayBurn = todayConfirmed
        .where((e) => e.kind == EntryKinds.workout)
        .fold<int>(0, (acc, e) => acc + e.activeKcal);
    final hasHighSodium =
        todayConfirmed.any((e) => e.kind == EntryKinds.meal && e.isHighSodium);
    final draftCount = todayAll.where((e) => e.status == EntryStatuses.draft).length;
    final pendingAiCount = entries.where((e) => e.status == EntryStatuses.pendingAi).length;

    final effectiveBudget = profile.dailyCalorieBudget + (todayBurn * 0.5).round();
    final todayWeight =
        weightRaw.where((w) => w.date == todayDate).map((w) => w.jin).firstOrNull;
    final latestWeight = weightPoints.isEmpty ? null : weightPoints.last;

    return TrendsSnapshot(
      today: DailySummary(
        date: todayDate,
        intakeKcal: todayIntake,
        proteinG: todayProtein,
        carbsG: todayCarbs,
        fatG: todayFat,
        workoutKcal: todayBurn,
        budgetKcal: effectiveBudget,
        remainingKcal: effectiveBudget - todayIntake,
        weightJin: todayWeight ?? latestWeight?.weightJin,
        movingAvg7Jin: latestWeight?.movingAvg7Jin,
        hasHighSodium: hasHighSodium,
        draftCount: draftCount,
        pendingAiCount: pendingAiCount,
      ),
      weightPoints: weightPoints,
      calorieDays: calorieDays,
    );
  }

  Future<String> buildDynamicContextSnapshot(String todayDate) async {
    final profile = await getProfile();
    final trends = await getTrends(todayDate, days: 14);
    final recentEntries = await getEntries(limit: 12);
    final yesterday = _fmtDate(DateTime.parse(todayDate).subtract(const Duration(days: 1)));

    final yesterdayConfirmed = recentEntries
        .where((e) => e.occurredDate == yesterday && e.status == EntryStatuses.confirmed)
        .toList();
    final yesterdayHighSodium =
        yesterdayConfirmed.any((e) => e.kind == EntryKinds.meal && e.isHighSodium);
    final yesterdayWorkout = yesterdayConfirmed
        .where((e) => e.kind == EntryKinds.workout)
        .map((e) => e.summary)
        .toList();

    final sb = StringBuffer();
    sb.writeln(
      '[用户画像] ${profile.gender}, ${profile.age}岁, ${profile.heightCm}cm, '
      'BMR ${profile.bmrKcal} kcal, 久坐TDEE ~${profile.sedentaryTdeeKcal} kcal, '
      '目标体重 ${profile.targetWeightJin} 斤, 基础日摄入预算 ${profile.dailyCalorieBudget} kcal。'
      '偏好: ${profile.preferences}',
    );
    sb.writeln(
      '[今日进度 $todayDate] 已确认摄入 ${trends.today.intakeKcal} kcal '
      '(蛋白 ${trends.today.proteinG}g), 运动消耗 ${trends.today.workoutKcal} kcal, '
      '今日推荐上限 ${trends.today.budgetKcal} kcal, 剩余额度 ${trends.today.remainingKcal} kcal, '
      '待确认草稿 ${trends.today.draftCount} 条。',
    );
    final recentWeights = trends.weightPoints
        .skip(max(0, trends.weightPoints.length - 5))
        .map((w) => '${w.date.substring(5)}:${w.weightJin}斤')
        .join(' -> ');
    sb.writeln(
      '[近期体重] $recentWeights'
      '${trends.today.movingAvg7Jin != null ? ' (7日均线 ${trends.today.movingAvg7Jin} 斤)' : ''}',
    );

    if (yesterdayHighSodium || yesterdayWorkout.isNotEmpty) {
      sb.writeln(
        '[昨日恢复提醒] 高钠餐饮=${yesterdayHighSodium ? '是' : '否'}; '
        '昨日运动=${yesterdayWorkout.isNotEmpty ? yesterdayWorkout.join('、') : '无'}'
        '（若今早体重微涨可能为正常储水）。',
      );
    }

    if (recentEntries.isNotEmpty) {
      sb.writeln('[最近日志]');
      for (final e in recentEntries.take(10)) {
        sb.writeln(
          '- #${e.id} ${e.occurredDate} [${e.kind}/${e.status}] '
          '[图:${e.mediaUrls.length}] ${e.summary} | ${_truncate(e.rawText, 60)}',
        );
      }
    }

    final deleted = await getDeletedEntries(limit: 8);
    if (deleted.isNotEmpty) {
      sb.writeln('[回收站（近期误删可恢复）]');
      for (final d in deleted) {
        sb.writeln(
          '- #${d.id} ${d.occurredDate} [${d.kind}] ${d.summary} | ${_truncate(d.rawText, 50)}',
        );
      }
    }
    return sb.toString();
  }

  Future<ExportSnapshot> exportSnapshot() async {
    final profile = await getProfile();
    final entries = await getEntries(limit: 100000);
    final trash = await getDeletedEntries(limit: 100000);
    final messages = await getMessages(limit: 100000);
    final now = DateTime.now();
    final exportedAt = '${_fmtDate(now)}T${now.hour.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';

    return ExportSnapshot(
      exportedAt: exportedAt,
      profile: profile,
      entries: entries,
      trashEntries: trash,
      messages: messages,
    );
  }

  Future<ImportResult> importSnapshot(
    ExportSnapshot snapshot, {
    bool replaceExisting = false,
    int importedMediaFiles = 0,
  }) async {
    var importedEntries = 0;
    var importedTrash = 0;
    var importedMessages = 0;
    var skipped = 0;
    var profileRestored = false;

    final currentProfile = await _getSetting('profile');
    if (replaceExisting || currentProfile == null || currentProfile.trim().isEmpty) {
      await saveProfile(snapshot.profile);
      profileRestored = true;
    }

    await db.transaction((txn) async {
      if (replaceExisting) {
        await txn.delete('entries');
        await txn.delete('messages');
      }

      final existingEntryKeys = <String, int>{};
      if (!replaceExisting) {
        final existingRows =
            await txn.rawQuery('SELECT id, occurred_at, kind, summary FROM entries');
        for (final row in existingRows) {
          final key =
              '${row['occurred_at']}|${row['kind']}|${row['summary']}';
          existingEntryKeys.putIfAbsent(key, () => (row['id'] as num).toInt());
        }
      }

      final idMap = <int, int>{};

      Future<bool> upsertEntry(EntryItem e, bool isDeleted) async {
        final kind = EntryKinds.all.contains(e.kind) ? e.kind : EntryKinds.note;
        final status = e.status == EntryStatuses.draft
            ? EntryStatuses.draft
            : e.status == EntryStatuses.pendingAi
                ? EntryStatuses.pendingAi
                : EntryStatuses.confirmed;
        final key = '${e.occurredAt}|$kind|${e.summary}';
        if (!replaceExisting && existingEntryKeys.containsKey(key)) {
          if (e.id > 0) idMap[e.id] = existingEntryKeys[key]!;
          return false;
        }

        final createdAt = e.createdAt.isNotEmpty ? e.createdAt : nowSqlStamp();
        final data = <String, Object?>{
          if (replaceExisting && e.id > 0) 'id': e.id,
          'occurred_date': e.occurredDate,
          'occurred_at': e.occurredAt,
          'kind': kind,
          'raw_text': e.rawText,
          'media_json': jsonEncode(e.mediaUrls),
          'summary': e.summary,
          'payload_json': normalizePayloadJson(kind, e.payload),
          'ai_comment': e.aiComment,
          'status': status,
          'created_at': createdAt,
          'deleted_at': isDeleted ? createdAt : null,
          'sync_uuid': e.syncUuid.isNotEmpty ? e.syncUuid : _newUuid(),
          'updated_at': createdAt,
        };
        final newId = await txn.insert('entries', data);
        existingEntryKeys[key] = newId;
        if (e.id > 0) idMap[e.id] = newId;
        return true;
      }

      for (final e in snapshot.entries) {
        if (await upsertEntry(e, false)) {
          importedEntries++;
        } else {
          skipped++;
        }
      }
      for (final t in snapshot.trashEntries) {
        if (await upsertEntry(t, true)) {
          importedTrash++;
        } else {
          skipped++;
        }
      }

      final existingMsgKeys = <String>{};
      if (!replaceExisting) {
        final existingMsgs =
            await txn.rawQuery('SELECT created_at, role, content FROM messages');
        for (final row in existingMsgs) {
          existingMsgKeys.add('${row['created_at']}|${row['role']}|${row['content']}');
        }
      }

      for (final m in snapshot.messages) {
        final role = m.role == 'assistant' ? 'assistant' : 'user';
        final createdAt = m.createdAt.isNotEmpty ? m.createdAt : nowSqlStamp();
        final key = '$createdAt|$role|${m.content}';
        if (!replaceExisting && existingMsgKeys.contains(key)) {
          skipped++;
          continue;
        }
        final mappedLinked = m.linkedEntryIds
            .map((oldId) => idMap[oldId] ?? oldId)
            .toSet()
            .toList();
        await txn.insert('messages', {
          'role': role,
          'content': m.content,
          'media_json': jsonEncode(m.mediaUrls),
          'linked_entry_ids_json': jsonEncode(mappedLinked),
          'created_at': createdAt,
          'sync_uuid': m.syncUuid.isNotEmpty ? m.syncUuid : _newUuid(),
        });
        existingMsgKeys.add(key);
        importedMessages++;
      }
    });

    return ImportResult(
      mode: replaceExisting ? 'replace' : 'merge',
      importedEntries: importedEntries,
      importedTrash: importedTrash,
      importedMessages: importedMessages,
      importedMediaFiles: importedMediaFiles,
      skippedDuplicates: skipped,
      profileRestored: profileRestored,
    );
  }

  Future<String?> _getSetting(String key) async {
    final rows = await db.query('settings', columns: ['value'], where: 'key = ?', whereArgs: [key]);
    if (rows.isEmpty) return null;
    return rows.first['value']?.toString();
  }

  Future<void> _setSetting(String key, String value) async {
    await db.insert(
      'settings',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  EntryItem _readEntry(Map<String, Object?> row) {
    final payloadRaw = (row['payload_json'] ?? '{}').toString();
    Map<String, dynamic> payload = {};
    try {
      final decoded = jsonDecode(payloadRaw);
      if (decoded is Map) payload = Map<String, dynamic>.from(decoded);
    } catch (_) {}

    return EntryItem(
      id: (row['id'] as num).toInt(),
      occurredDate: (row['occurred_date'] ?? '').toString(),
      occurredAt: (row['occurred_at'] ?? '').toString(),
      kind: (row['kind'] ?? EntryKinds.note).toString(),
      rawText: (row['raw_text'] ?? '').toString(),
      mediaUrls: _decodeStringList((row['media_json'] ?? '[]').toString()),
      summary: (row['summary'] ?? '').toString(),
      payload: payload,
      aiComment: (row['ai_comment'] ?? '').toString(),
      status: (row['status'] ?? EntryStatuses.confirmed).toString(),
      createdAt: (row['created_at'] ?? '').toString(),
      syncUuid: (row['sync_uuid'] ?? '').toString(),
      updatedAt: (row['updated_at'] ?? '').toString(),
    );
  }

  ChatMessageItem _readMessage(Map<String, Object?> row) {
    final rawIds = (row['linked_entry_ids_json'] ?? '[]').toString();
    final ids = <int>[];
    try {
      final decoded = jsonDecode(rawIds);
      if (decoded is List) {
        for (final item in decoded) {
          if (item is num) ids.add(item.toInt());
        }
      }
    } catch (_) {}

    return ChatMessageItem(
      id: (row['id'] as num).toInt(),
      role: (row['role'] ?? 'user').toString(),
      content: (row['content'] ?? '').toString(),
      mediaUrls: _decodeStringList((row['media_json'] ?? '[]').toString()),
      linkedEntryIds: ids,
      createdAt: (row['created_at'] ?? '').toString(),
      syncUuid: (row['sync_uuid'] ?? '').toString(),
    );
  }

  static List<String> _decodeStringList(String jsonStr) {
    try {
      final decoded = jsonDecode(jsonStr);
      if (decoded is List) return decoded.map((e) => e.toString()).toList();
    } catch (_) {}
    return const [];
  }

  static String _fmtDate(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String _truncate(String s, int maxLen) {
    final clean = s.replaceAll('\r', ' ').replaceAll('\n', ' ').trim();
    return clean.length <= maxLen ? clean : '${clean.substring(0, maxLen)}…';
  }
}
