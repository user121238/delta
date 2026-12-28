import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:sqflite/sqflite.dart';
import '../models/delta_models.dart';
import '../services/local_review_service.dart';
import 'daily_poems.dart';
import 'food_catalog.dart';
import 'solar_terms.dart';

class AppDb {
  final Database db;

  AppDb._(this.db);

  static Future<AppDb> openAt(String dbPath, {DatabaseFactory? factory}) async {
    final dbFactory = factory ?? databaseFactory;
    final db = await dbFactory.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 3,
        onCreate: (database, version) async {
          await _createSchema(database);
        },
        onUpgrade: (database, oldVersion, newVersion) async {
          await _ensureSchema(database);
        },
        onOpen: (database) async {
          await _ensureSchema(database);
        },
      ),
    );
    try {
      await db.rawQuery('PRAGMA journal_mode = WAL;');
    } catch (_) {
      // Ignore on platforms or in-memory databases that do not support WAL.
    }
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
    await db.execute('''
      CREATE TABLE IF NOT EXISTS daily_weather (
        date TEXT PRIMARY KEY,
        wmo_code INTEGER NULL,
        condition TEXT NOT NULL,
        label TEXT NOT NULL,
        temp_min REAL NULL,
        temp_max REAL NULL,
        temp_current REAL NULL,
        is_manual INTEGER NOT NULL DEFAULT 0,
        updated_at TEXT NOT NULL
      );
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS calibrated_foods (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        brand_or_spec TEXT NOT NULL DEFAULT '',
        portion TEXT NOT NULL,
        kcal REAL NOT NULL,
        protein REAL NOT NULL DEFAULT 0,
        carbs REAL NOT NULL DEFAULT 0,
        fat REAL NOT NULL DEFAULT 0,
        protein_known INTEGER NOT NULL DEFAULT 1,
        carbs_known INTEGER NOT NULL DEFAULT 1,
        fat_known INTEGER NOT NULL DEFAULT 1,
        source TEXT NOT NULL DEFAULT '个人校准',
        note TEXT NOT NULL DEFAULT '',
        updated_at TEXT NOT NULL
      );
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS saved_meals (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        meal_slot TEXT NOT NULL DEFAULT 'any',
        items_json TEXT NOT NULL DEFAULT '[]',
        default_kcal INTEGER NULL,
        note TEXT NOT NULL DEFAULT '',
        use_count INTEGER NOT NULL DEFAULT 0,
        last_used_at TEXT NULL,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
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
    final calCols = await db.rawQuery('PRAGMA table_info(calibrated_foods);');
    final calNames = calCols.map((r) => (r['name'] ?? '').toString()).toSet();
    if (!calNames.contains('brand_or_spec')) {
      await db.execute("ALTER TABLE calibrated_foods ADD COLUMN brand_or_spec TEXT NOT NULL DEFAULT '';");
    }
    if (!calNames.contains('source')) {
      await db.execute("ALTER TABLE calibrated_foods ADD COLUMN source TEXT NOT NULL DEFAULT '个人校准';");
    }
    if (!calNames.contains('protein_known')) {
      await db.execute('ALTER TABLE calibrated_foods ADD COLUMN protein_known INTEGER NOT NULL DEFAULT 1;');
    }
    if (!calNames.contains('carbs_known')) {
      await db.execute('ALTER TABLE calibrated_foods ADD COLUMN carbs_known INTEGER NOT NULL DEFAULT 1;');
    }
    if (!calNames.contains('fat_known')) {
      await db.execute('ALTER TABLE calibrated_foods ADD COLUMN fat_known INTEGER NOT NULL DEFAULT 1;');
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
    int limit = 5000,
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

  /// Full-text keyword search across summary, raw_text, ai_comment, and payload_json (food items).
  Future<List<EntryItem>> searchEntries(
    String query, {
    String? kind,
    int limit = 100,
  }) async {
    final clean = query.trim();
    if (clean.isEmpty) {
      return getEntries(kind: kind, limit: limit);
    }
    final clauses = <String>['deleted_at IS NULL'];
    final args = <Object?>[];

    if (kind != null && EntryKinds.all.contains(kind)) {
      clauses.add('kind = ?');
      args.add(kind);
    }

    final tokens = clean
        .split(RegExp(r'\s+'))
        .map((t) => t.trim())
        .where((t) => t.isNotEmpty)
        .take(5)
        .toList();

    for (final token in tokens) {
      final escaped = token.replaceAll('\\', '\\\\').replaceAll('%', '\\%').replaceAll('_', '\\_');
      final pattern = '%$escaped%';
      clauses.add(
        "(summary LIKE ? ESCAPE '\\' OR raw_text LIKE ? ESCAPE '\\' "
        "OR ai_comment LIKE ? ESCAPE '\\' OR payload_json LIKE ? ESCAPE '\\' "
        "OR occurred_date LIKE ? ESCAPE '\\')",
      );
      args.addAll([pattern, pattern, pattern, pattern, pattern]);
    }

    args.add(limit.clamp(1, 500));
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

  static const List<String> _entryFingerprintCols = [
    'id',
    'occurred_date',
    'occurred_at',
    'kind',
    'raw_text',
    'media_json',
    'summary',
    'payload_json',
    'ai_comment',
    'status',
    'created_at',
    'sync_uuid',
    'updated_at',
    'deleted_at',
  ];

  /// Computes a collision-resistant SHA-256 fingerprint over every column of an
  /// `entries` row so same-second edits are always detected before committing.
  static String entryRowFingerprint(Map<String, Object?> row) {
    final canonical = <String, Object?>{
      for (final col in _entryFingerprintCols) col: row[col],
    };
    return sha256.convert(utf8.encode(jsonEncode(canonical))).toString();
  }

  Future<({EntryItem entry, String fingerprint})?> getEntryWithFingerprint(
    int id, {
    bool includeDeleted = false,
  }) async {
    final filter = includeDeleted ? '' : ' AND deleted_at IS NULL';
    final rows = await db.rawQuery('''
      SELECT id, occurred_date, occurred_at, kind, raw_text, media_json, summary,
             payload_json, ai_comment, status, created_at, sync_uuid, updated_at, deleted_at
      FROM entries
      WHERE id = ?$filter
    ''', [id]);
    if (rows.isEmpty) return null;
    final row = rows.first;
    return (entry: _readEntry(row), fingerprint: entryRowFingerprint(row));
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

  static const String _closedDietDaysKey = 'closed_diet_days';
  static const String _reopenedDietDaysKey = 'reopened_diet_days';
  static const String _onboardingDoneKey = 'onboarding_done';
  static const String _networkConsentsKey = 'network_consents';
  static const String _calibrationCorrectionsKey = 'calibration_corrections';

  static Future<String?> _getSettingTxn(DatabaseExecutor exec, String key) async {
    final rows = await exec.query(
      'settings',
      columns: ['value'],
      where: 'key = ?',
      whereArgs: [key],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return rows.first['value']?.toString();
  }

  static Future<void> _setSettingTxn(DatabaseExecutor exec, String key, String value) async {
    await exec.insert(
      'settings',
      {'key': key, 'value': value},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  static Future<Set<String>> _readDateSetTxn(DatabaseExecutor exec, String key) async {
    final raw = await _getSettingTxn(exec, key);
    if (raw == null || raw.trim().isEmpty) return <String>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <String>{};
      return decoded
          .map((e) => e.toString().trim())
          .where(isValidIsoDateKey)
          .toSet();
    } catch (_) {
      return <String>{};
    }
  }

  static Future<void> _writeDateSetTxn(
    DatabaseExecutor exec,
    String key,
    Set<String> dates,
  ) async {
    final sorted = dates.where(isValidIsoDateKey).toList()..sort();
    await _setSettingTxn(exec, key, jsonEncode(sorted));
  }

  /// Atomically removes [dates] from `closed_diet_days` and records any
  /// previously closed date into `reopened_diet_days` so UI can prompt review.
  static Future<void> reopenDietDatesInTxn(
    DatabaseExecutor exec,
    Iterable<String> dates,
  ) async {
    final targets = dates.map((d) => d.trim()).where(isValidIsoDateKey).toSet();
    if (targets.isEmpty) return;
    final closed = await _readDateSetTxn(exec, _closedDietDaysKey);
    final reopenedNow = targets.intersection(closed);
    if (reopenedNow.isEmpty) return;
    closed.removeAll(reopenedNow);
    await _writeDateSetTxn(exec, _closedDietDaysKey, closed);
    final reopened = await _readDateSetTxn(exec, _reopenedDietDaysKey);
    reopened.addAll(reopenedNow);
    await _writeDateSetTxn(exec, _reopenedDietDaysKey, reopened);
  }

  Future<Set<String>> getClosedDietDays() => _readDateSetTxn(db, _closedDietDaysKey);

  Future<Set<String>> getReopenedDietDays() => _readDateSetTxn(db, _reopenedDietDaysKey);

  /// Marks [date] as voluntarily closed only when it has confirmed diet data
  /// and no blocking pending/unknown items. Returns false if rejected.
  Future<bool> closeDietDay(String date) => _runSettingsWrite(() async {
        final clean = date.trim();
        if (!isValidIsoDateKey(clean)) return false;
        return db.transaction((txn) async {
          final rows = await txn.rawQuery(
            '''
            SELECT id, occurred_date, occurred_at, kind, raw_text, media_json, summary,
                   payload_json, ai_comment, status, created_at, sync_uuid, updated_at
            FROM entries
            WHERE deleted_at IS NULL AND occurred_date = ?
            ''',
            [clean],
          );
          final entries = rows.map(_readEntry).toList();
          final energy = DailyEnergySummary.fromEntries(
            date: clean,
            entries: entries,
            baseBudgetKcal: null,
            exerciseBonusRatio: 0.5,
          );
          if (!energy.hasConfirmedMeal ||
              energy.hasPendingMeal ||
              energy.hasUnknownMealEnergy) {
            return false;
          }
          final closed = await _readDateSetTxn(txn, _closedDietDaysKey);
          closed.add(clean);
          await _writeDateSetTxn(txn, _closedDietDaysKey, closed);
          final reopened = await _readDateSetTxn(txn, _reopenedDietDaysKey);
          if (reopened.remove(clean)) {
            await _writeDateSetTxn(txn, _reopenedDietDaysKey, reopened);
          }
          return true;
        });
      });

  Future<void> reopenDietDay(String date) => _runSettingsWrite(() async {
        final clean = date.trim();
        if (!isValidIsoDateKey(clean)) return;
        await db.transaction((txn) async {
          final closed = await _readDateSetTxn(txn, _closedDietDaysKey);
          if (closed.remove(clean)) {
            await _writeDateSetTxn(txn, _closedDietDaysKey, closed);
          }
          final reopened = await _readDateSetTxn(txn, _reopenedDietDaysKey);
          if (reopened.remove(clean)) {
            await _writeDateSetTxn(txn, _reopenedDietDaysKey, reopened);
          }
        });
      });

  Future<bool> getOnboardingCompleted() async {
    final raw = await _getSetting(_onboardingDoneKey);
    return raw != null && raw.trim().toLowerCase() == 'true';
  }

  Future<void> saveOnboardingCompleted(bool completed) =>
      _setSetting(_onboardingDoneKey, completed ? 'true' : 'false');

  Future<Map<String, bool>> getAllNetworkConsents() async {
    final raw = await _getSetting(_networkConsentsKey);
    if (raw == null || raw.trim().isEmpty) return <String, bool>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return <String, bool>{};
      final out = <String, bool>{};
      for (final entry in decoded.entries) {
        final k = entry.key.toString().trim();
        if (k.isNotEmpty && entry.value is bool) {
          out[k] = entry.value as bool;
        }
      }
      return out;
    } catch (_) {
      return <String, bool>{};
    }
  }

  Future<bool?> getNetworkConsent(String scope) async {
    final all = await getAllNetworkConsents();
    return all[scope.trim()];
  }

  Future<void> setNetworkConsent(String scope, bool allowed) => _runSettingsWrite(() async {
        final clean = scope.trim();
        if (clean.isEmpty) return;
        final all = await getAllNetworkConsents();
        all[clean] = allowed;
        await _setSetting(_networkConsentsKey, jsonEncode(all));
      });

  Future<void> clearNetworkConsents() => _runSettingsWrite(() async {
        await db.delete('settings', where: 'key = ?', whereArgs: [_networkConsentsKey]);
      });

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
    final affectsDiet = entryAffectsDiet(cleanKind, cleanStatus);
    final id = await _runSettingsWrite(() => db.transaction((txn) async {
          final insertedId = await txn.insert('entries', {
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
          if (affectsDiet) {
            await reopenDietDatesInTxn(txn, [occurredDate]);
          }
          return insertedId;
        }));
    return (await getEntryById(id))!;
  }

  /// Clone an existing entry onto [targetDate] as a confirmed entry at the current wall-clock time.
  Future<EntryItem?> duplicateEntryToDate(
    int id, {
    required String targetDate,
  }) async {
    final source = await getEntryById(id);
    if (source == null) return null;
    final now = DateTime.now();
    final occurredAt =
        '${targetDate}T${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';
    return insertEntry(
      occurredDate: targetDate,
      occurredAt: occurredAt,
      kind: source.kind,
      rawText: source.rawText,
      mediaUrls: const [],
      summary: source.summary,
      payload: Map<String, dynamic>.from(source.payload),
      aiComment: source.aiComment,
      status: EntryStatuses.confirmed,
    );
  }

  /// Return frequently logged confirmed meal/workout entries as 1-tap quick templates.
  Future<List<FrequentEntryTemplate>> getFrequentEntryTemplates({int limit = 6}) async {
    final recent = await getEntries(limit: 300);
    final counts = <String, int>{};
    final samples = <String, EntryItem>{};

    for (final e in recent) {
      if (e.status != EntryStatuses.confirmed) continue;
      if (e.kind != EntryKinds.meal && e.kind != EntryKinds.workout) continue;
      final title = e.summary.trim();
      if (title.isEmpty) continue;
      final hasMetric = (e.kind == EntryKinds.meal && e.kcal > 0) ||
          (e.kind == EntryKinds.workout && e.activeKcal > 0);
      if (!hasMetric) continue;

      final key = '${e.kind}|${title.toLowerCase()}';
      counts[key] = (counts[key] ?? 0) + 1;
      samples.putIfAbsent(key, () => e);
    }

    final list = counts.entries
        .map((kv) => FrequentEntryTemplate(sample: samples[kv.key]!, count: kv.value))
        .toList();
    list.sort((a, b) {
      final cmp = b.count.compareTo(a.count);
      if (cmp != 0) return cmp;
      return b.sample.occurredAt.compareTo(a.sample.occurredAt);
    });
    return list.take(limit).toList();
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
  }) =>
      _updateEntryInternal(
        id,
        occurredDate: occurredDate,
        occurredAt: occurredAt,
        kind: kind,
        rawText: rawText,
        summary: summary,
        payload: payload,
        aiComment: aiComment,
        status: status,
        mediaUrls: mediaUrls,
        invalidateStaleHalveBase: true,
      );

  static bool _mealNutritionChanged(
    Map<String, dynamic> oldPayload,
    Map<String, dynamic> newPayload,
  ) {
    for (final key in const ['kcal', 'protein_g', 'carbs_g', 'fat_g', 'items']) {
      if (jsonEncode(oldPayload[key]) != jsonEncode(newPayload[key])) {
        return true;
      }
    }
    return false;
  }

  static const String _halveSnapshotKey = 'halve_snapshot';
  static const List<String> _mealMacroKeys = ['protein_g', 'carbs_g', 'fat_g'];

  static void _clearHalveBase(Map<String, dynamic> payload) {
    payload.remove(_halveSnapshotKey);
    payload.remove('base_items');
    payload.remove('base_kcal');
    for (final key in _mealMacroKeys) {
      payload.remove('base_$key');
    }
    payload['is_halved'] = false;
    payload['portion_multiplier'] = 1.0;
  }

  static Map<String, dynamic> _captureHalveSnapshot(Map<String, dynamic> payload) {
    final snap = <String, dynamic>{};
    if (payload['kcal'] is num) snap['kcal'] = payload['kcal'];
    for (final key in _mealMacroKeys) {
      if (payload[key] is num) snap[key] = payload[key];
    }
    if (payload['items'] is List) {
      snap['items'] = jsonDecode(jsonEncode(payload['items']));
    }
    if (payload['portion_multiplier'] is num) {
      snap['portion_multiplier'] = payload['portion_multiplier'];
    }
    return snap;
  }

  static void _applyUniformMealFactor(Map<String, dynamic> target, double factor) {
    if (target['kcal'] is num) {
      target['kcal'] = ((target['kcal'] as num).toDouble() * factor).round();
    } else {
      target.remove('kcal');
    }
    for (final key in _mealMacroKeys) {
      if (target[key] is num) {
        target[key] = roundMacro1((target[key] as num).toDouble() * factor);
      } else {
        target.remove(key);
      }
    }
    if (target['items'] is List) {
      final items = (target['items'] as List)
          .whereType<Map>()
          .map((e) => MealItem.fromJson(Map<String, dynamic>.from(e)))
          .toList(growable: false);
      target['items'] = items.map((e) => e.scaleFromBase(factor).toJson()).toList();
    }
    final rawMult = target['portion_multiplier'];
    final baseMult = rawMult is num && rawMult.isFinite && rawMult > 0
        ? rawMult.toDouble()
        : 1.0;
    target['portion_multiplier'] = double.parse((baseMult * factor).toStringAsFixed(2));
  }

  Future<EntryItem?> _updateEntryInternal(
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
    required bool invalidateStaleHalveBase,
  }) async {
    final updated = await _runSettingsWrite(() => db.transaction((txn) async {
          final rows = await txn.rawQuery(
            '''
            SELECT id, occurred_date, occurred_at, kind, raw_text, media_json, summary,
                   payload_json, ai_comment, status, created_at, sync_uuid, updated_at
            FROM entries
            WHERE id = ? AND deleted_at IS NULL
            ''',
            [id],
          );
          if (rows.isEmpty) return false;
          final existing = _readEntry(rows.first);

          final nextDate = (occurredDate != null && occurredDate.isNotEmpty)
              ? occurredDate
              : existing.occurredDate;
          final nextKind = (kind != null && EntryKinds.all.contains(kind)) ? kind : existing.kind;
          final nextStatus = (status == EntryStatuses.draft ||
                  status == EntryStatuses.confirmed ||
                  status == EntryStatuses.pendingAi)
              ? status!
              : existing.status;

          Map<String, dynamic>? effectivePayload =
              payload != null ? Map<String, dynamic>.from(payload) : null;
          if (invalidateStaleHalveBase &&
              nextKind == EntryKinds.meal &&
              effectivePayload != null &&
              _mealNutritionChanged(existing.payload, effectivePayload)) {
            _clearHalveBase(effectivePayload);
          }

          final nextPayloadJson = effectivePayload != null
              ? normalizePayloadJson(nextKind, effectivePayload)
              : jsonEncode(existing.payload);
          final nextMediaJson = jsonEncode(mediaUrls ?? existing.mediaUrls);

          await txn.update(
            'entries',
            {
              'occurred_date': nextDate,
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
          final oldAffects = entryAffectsDiet(existing.kind, existing.status);
          final newAffects = entryAffectsDiet(nextKind, nextStatus);
          if (oldAffects || newAffects) {
            await reopenDietDatesInTxn(txn, {existing.occurredDate, nextDate});
          }
          return true;
        }));
    return updated ? getEntryById(id) : null;
  }

  /// Toggles half/whole portion using a dedicated per-entry `halve_snapshot`
  /// captured from the actual entry immediately before halving (independent of
  /// any saved-meal template `base_items`). Restoring copies that snapshot back
  /// verbatim; only legacy already-halved rows without a snapshot scale by 2.0.
  Future<EntryItem?> toggleHalveMeal(int id) async {
    final existing = await getEntryById(id);
    if (existing == null || existing.kind != EntryKinds.meal) return null;

    final next = Map<String, dynamic>.from(existing.payload);
    final isHalved = existing.isHalved;

    if (!isHalved) {
      final snapshot = _captureHalveSnapshot(existing.payload);
      next[_halveSnapshotKey] = snapshot;
      _applyUniformMealFactor(next, 0.5);
      next['is_halved'] = true;
    } else if (next[_halveSnapshotKey] is Map) {
      final snapshot = Map<String, dynamic>.from(next[_halveSnapshotKey] as Map);
      for (final key in const ['kcal', ..._mealMacroKeys]) {
        if (snapshot[key] is num) {
          next[key] = snapshot[key];
        } else {
          next.remove(key);
        }
      }
      if (snapshot['items'] is List) {
        next['items'] = jsonDecode(jsonEncode(snapshot['items']));
      } else {
        next.remove('items');
      }
      next['portion_multiplier'] =
          snapshot['portion_multiplier'] is num ? snapshot['portion_multiplier'] : 1.0;
      next.remove(_halveSnapshotKey);
      next['is_halved'] = false;
    } else {
      // Legacy already-halved record with no snapshot: scale totals and items together.
      _applyUniformMealFactor(next, 2.0);
      if (existing.payload['portion_multiplier'] is! num) {
        next['portion_multiplier'] = 1.0;
      }
      next['is_halved'] = false;
    }

    return _updateEntryInternal(
      id,
      payload: next,
      invalidateStaleHalveBase: false,
    );
  }

  Future<int> confirmDrafts({List<int>? ids}) => _runSettingsWrite(
        () => db.transaction((txn) async {
          final valid = ids?.where((id) => id > 0).toSet().toList() ?? const <int>[];
          final now = nowSqlStamp();
          final List<Map<String, Object?>> targetRows;
          if (valid.isNotEmpty) {
            final placeholders = List.filled(valid.length, '?').join(', ');
            targetRows = await txn.rawQuery(
              'SELECT id, occurred_date, kind, status FROM entries WHERE deleted_at IS NULL AND status = ? AND id IN ($placeholders)',
              [EntryStatuses.draft, ...valid],
            );
          } else {
            targetRows = await txn.rawQuery(
              'SELECT id, occurred_date, kind, status FROM entries WHERE deleted_at IS NULL AND status = ?',
              [EntryStatuses.draft],
            );
          }
          if (targetRows.isEmpty) return 0;

          final affectedDietDates = <String>{};
          final updateIds = <int>[];
          for (final row in targetRows) {
            updateIds.add((row['id'] as num).toInt());
            final kind = (row['kind'] ?? '').toString();
            final status = (row['status'] ?? '').toString();
            if (entryAffectsDiet(kind, status)) {
              affectedDietDates.add((row['occurred_date'] ?? '').toString());
            }
          }
          final placeholders = List.filled(updateIds.length, '?').join(', ');
          final count = await txn.rawUpdate(
            '''
            UPDATE entries
            SET status = ?, updated_at = ?
            WHERE deleted_at IS NULL AND status = ? AND id IN ($placeholders)
            ''',
            [EntryStatuses.confirmed, now, EntryStatuses.draft, ...updateIds],
          );
          if (count > 0 && affectedDietDates.isNotEmpty) {
            await reopenDietDatesInTxn(txn, affectedDietDates);
          }
          return count;
        }),
      );

  Future<bool> deleteEntry(int id) => _runSettingsWrite(() => db.transaction((txn) async {
        final rows = await txn.rawQuery(
          'SELECT occurred_date, kind, status FROM entries WHERE id = ? AND deleted_at IS NULL',
          [id],
        );
        if (rows.isEmpty) return false;
        final now = nowSqlStamp();
        final count = await txn.rawUpdate(
          'UPDATE entries SET deleted_at = ?, updated_at = ? WHERE id = ? AND deleted_at IS NULL',
          [now, now, id],
        );
        if (count > 0) {
          final kind = (rows.first['kind'] ?? '').toString();
          final status = (rows.first['status'] ?? '').toString();
          if (entryAffectsDiet(kind, status)) {
            await reopenDietDatesInTxn(
              txn,
              [(rows.first['occurred_date'] ?? '').toString()],
            );
          }
        }
        return count > 0;
      }));

  Future<List<EntryItem>> getDeletedEntries({int limit = 100}) async {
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
    final restored = await _runSettingsWrite(() => db.transaction((txn) async {
          final rows = await txn.rawQuery(
            'SELECT occurred_date, kind, status FROM entries WHERE id = ? AND deleted_at IS NOT NULL',
            [id],
          );
          if (rows.isEmpty) return false;
          final count = await txn.rawUpdate(
            'UPDATE entries SET deleted_at = NULL, updated_at = ? WHERE id = ? AND deleted_at IS NOT NULL',
            [nowSqlStamp(), id],
          );
          if (count > 0) {
            final kind = (rows.first['kind'] ?? '').toString();
            final status = (rows.first['status'] ?? '').toString();
            if (entryAffectsDiet(kind, status)) {
              await reopenDietDatesInTxn(
                txn,
                [(rows.first['occurred_date'] ?? '').toString()],
              );
            }
          }
          return count > 0;
        }));
    return restored ? getEntryById(id) : null;
  }

  Future<void> _settingsWriteChain = Future<void>.value();

  Future<T> _runSettingsWrite<T>(Future<T> Function() action) {
    final prev = _settingsWriteChain;
    final completer = Completer<void>();
    _settingsWriteChain = completer.future;
    return prev.then((_) => action()).whenComplete(() {
      if (!completer.isCompleted) completer.complete();
    });
  }

  Future<bool> purgeEntry(int id) async {
    final rows = await db.delete('entries', where: 'id = ? AND deleted_at IS NOT NULL', whereArgs: [id]);
    return rows > 0;
  }

  Future<int> countActiveEntries() async {
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM entries WHERE deleted_at IS NULL',
    );
    if (rows.isEmpty) return 0;
    return (rows.first['cnt'] as num?)?.toInt() ?? 0;
  }

  Future<int> countDeletedEntries() async {
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM entries WHERE deleted_at IS NOT NULL',
    );
    if (rows.isEmpty) return 0;
    return (rows.first['cnt'] as num?)?.toInt() ?? 0;
  }

  Future<int> purgeAllDeletedEntries() async {
    return db.delete('entries', where: 'deleted_at IS NOT NULL');
  }

  Future<List<ChatMessageItem>> getMessages({int limit = 2000}) async {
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
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          return UserProfile.fromJson(Map<String, dynamic>.from(decoded));
        }
      } catch (_) {}
    }
    return const UserProfile.unconfigured();
  }

  Future<void> saveProfile(UserProfile profile) =>
      _setSetting('profile', jsonEncode(profile.toJson()));

  Future<AiConfig> getAiConfig() async {
    final raw = await _getSetting('ai');
    if (raw != null && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          return AiConfig.fromJson(Map<String, dynamic>.from(decoded));
        }
      } catch (_) {}
    }
    return const AiConfig();
  }

  Future<void> saveAiConfig(AiConfig config) => _setSetting('ai', jsonEncode(config.toJson()));

  Future<String> getLastBackupAt() async =>
      ((await _getSetting('last_backup_at')) ?? '').trim();

  Future<void> saveLastBackupAt(String stamp) =>
      _setSetting('last_backup_at', stamp.trim());

  Future<String> getThemeModeSetting() async {
    final raw = ((await _getSetting('theme_mode')) ?? '').trim().toLowerCase();
    if (raw == 'light' || raw == 'dark' || raw == 'system') return raw;
    return 'system';
  }

  Future<void> saveThemeModeSetting(String mode) {
    final clean = (mode == 'light' || mode == 'dark') ? mode : 'system';
    return _setSetting('theme_mode', clean);
  }

  /// Visual theme style (`shanlan` | `chestnut`). Stored independently from
  /// `theme_mode` (light/dark/system) and `ui_mode` (full/lite) with zero
  /// database schema migration. Missing or unknown values fall back to `shanlan`.
  Future<String> getThemeStyleSetting() async {
    final raw = ((await _getSetting('theme_style')) ?? '').trim().toLowerCase();
    return switch (raw) {
      'chestnut' || 'lite_warm' => 'chestnut',
      _ => 'shanlan',
    };
  }

  Future<void> saveThemeStyleSetting(String style) {
    final clean = style.trim().toLowerCase() == 'chestnut' ? 'chestnut' : 'shanlan';
    return _setSetting('theme_style', clean);
  }

  Future<double> getFontScaleSetting() async {
    final raw = ((await _getSetting('font_scale')) ?? '').trim();
    final parsed = double.tryParse(raw);
    if (parsed == null || parsed.isNaN || parsed.isInfinite) return 1.0;
    return parsed.clamp(0.85, 1.40);
  }

  Future<void> saveFontScaleSetting(double scale) {
    final clean = scale.clamp(0.85, 1.40);
    return _setSetting('font_scale', clean.toStringAsFixed(2));
  }

  Future<String> getWeightUnitSetting() async {
    final raw = ((await _getSetting('weight_unit')) ?? '').trim().toLowerCase();
    return raw == 'kg' ? 'kg' : 'jin';
  }

  Future<void> saveWeightUnitSetting(String unit) {
    final clean = unit.trim().toLowerCase() == 'kg' ? 'kg' : 'jin';
    return _setSetting('weight_unit', clean);
  }

  Future<String> getUiModeSetting() async {
    final raw = ((await _getSetting('ui_mode')) ?? '').trim().toLowerCase();
    return raw == 'lite' ? 'lite' : 'full';
  }

  Future<void> saveUiModeSetting(String mode) {
    final clean = mode.trim().toLowerCase() == 'lite' ? 'lite' : 'full';
    return _setSetting('ui_mode', clean);
  }

  Future<String> getVoiceStyleSetting() async {
    final raw = ((await _getSetting('voice_style')) ?? '').trim().toLowerCase();
    return switch (raw) {
      'warm' || 'coach' || 'plain' || 'buddy' => raw,
      _ => 'buddy',
    };
  }

  Future<void> saveVoiceStyleSetting(String style) {
    final clean = switch (style.trim().toLowerCase()) {
      'warm' || 'coach' || 'plain' => style.trim().toLowerCase(),
      _ => 'buddy',
    };
    return _setSetting('voice_style', clean);
  }

  Future<WeatherSettings> getWeatherSettings() async {
    final raw = await _getSetting('weather_settings');
    if (raw == null || raw.trim().isEmpty) return const WeatherSettings();
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        return WeatherSettings.fromJson(Map<String, dynamic>.from(decoded));
      }
    } catch (_) {}
    return const WeatherSettings();
  }

  Future<void> saveWeatherSettings(WeatherSettings settings) =>
      _setSetting('weather_settings', jsonEncode(settings.toJson()));

  Future<bool> getDailyPoemEnabled() async {
    final raw = await _getSetting('daily_poem_enabled');
    if (raw == null || raw.trim().isEmpty) return true;
    return raw.trim().toLowerCase() != 'false' && raw.trim() != '0';
  }

  Future<void> saveDailyPoemEnabled(bool enabled) =>
      _setSetting('daily_poem_enabled', enabled ? 'true' : 'false');

  Future<DailyPoem?> getCachedDailyPoem(String date) async {
    final raw = await _getSetting('daily_poem_cache');
    if (raw == null || raw.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return null;
      if ((decoded['date'] ?? '').toString() != date) return null;
      final poemJson = decoded['poem'];
      if (poemJson is! Map) return null;
      final poem = DailyPoem.fromJson(Map<String, dynamic>.from(poemJson));
      return (poem.text.isEmpty || poem.author.isEmpty) ? null : poem;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveCachedDailyPoem(String date, DailyPoem poem) => _setSetting(
        'daily_poem_cache',
        jsonEncode({'date': date, 'poem': poem.toJson()}),
      );

  Future<Map<String, DailyWeather>> getAllDailyWeather() async {
    final rows = await db.rawQuery('''
      SELECT date, wmo_code, condition, label, temp_min, temp_max,
             temp_current, is_manual, updated_at
      FROM daily_weather
      ORDER BY date DESC
    ''');
    final out = <String, DailyWeather>{};
    for (final row in rows) {
      final w = DailyWeather.fromJson(row);
      if (w.date.isNotEmpty) out[w.date] = w;
    }
    return out;
  }

  Future<DailyWeather?> getDailyWeather(String date) async {
    final clean = date.trim();
    if (clean.isEmpty) return null;
    final rows = await db.rawQuery('''
      SELECT date, wmo_code, condition, label, temp_min, temp_max,
             temp_current, is_manual, updated_at
      FROM daily_weather
      WHERE date = ?
      LIMIT 1
    ''', [clean]);
    if (rows.isEmpty) return null;
    return DailyWeather.fromJson(rows.first);
  }

  Future<List<DailyWeather>> getRecentDailyWeather(String endDate, {int days = 7}) async {
    final end = DateTime.tryParse(endDate) ?? DateTime.now();
    final start = _fmtDate(end.subtract(Duration(days: max(0, days - 1))));
    final rows = await db.rawQuery('''
      SELECT date, wmo_code, condition, label, temp_min, temp_max,
             temp_current, is_manual, updated_at
      FROM daily_weather
      WHERE date >= ? AND date <= ?
      ORDER BY date DESC
    ''', [start, endDate]);
    return rows.map((row) => DailyWeather.fromJson(row)).toList();
  }

  Future<void> upsertDailyWeather(
    DailyWeather weather, {
    bool respectManual = false,
  }) async {
    final cleanDate = weather.date.trim();
    if (cleanDate.isEmpty) return;
    if (respectManual) {
      final existing = await getDailyWeather(cleanDate);
      if (existing != null && existing.isManual) return;
    }
    await db.insert(
      'daily_weather',
      {
        'date': cleanDate,
        'wmo_code': weather.wmoCode,
        'condition': weather.condition,
        'label': weather.label,
        'temp_min': weather.tempMin,
        'temp_max': weather.tempMax,
        'temp_current': weather.tempCurrent,
        'is_manual': weather.isManual ? 1 : 0,
        'updated_at': weather.updatedAt.isNotEmpty
            ? weather.updatedAt
            : DateTime.now().toIso8601String(),
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<void> deleteDailyWeather(String date) async {
    final clean = date.trim();
    if (clean.isEmpty) return;
    await db.delete('daily_weather', where: 'date = ?', whereArgs: [clean]);
  }

  Future<List<CalibratedFood>> listCalibratedFoods() async {
    final rows = await db.rawQuery('''
      SELECT id, name, brand_or_spec, portion, kcal, protein, carbs, fat,
             protein_known, carbs_known, fat_known, source, note, updated_at
      FROM calibrated_foods
      ORDER BY updated_at DESC
    ''');
    return rows.map((r) => CalibratedFood.fromJson(r)).toList();
  }

  Future<int> countCalibratedFoods() async {
    final rows = await db.rawQuery('SELECT COUNT(*) AS cnt FROM calibrated_foods');
    if (rows.isEmpty) return 0;
    return (rows.first['cnt'] as num?)?.toInt() ?? 0;
  }

  Future<({CalibratedFood saved, bool updatedExisting})> upsertCalibratedFood(
    CalibratedFood food, {
    bool mergeByNamePortion = true,
  }) async {
    final cleanName = food.name.trim();
    final cleanBrand = food.brandOrSpec.trim();
    final cleanPortion = food.portion.trim().isEmpty ? '1份' : food.portion.trim();
    final nowIso = food.updatedAt.isNotEmpty
        ? food.updatedAt
        : DateTime.now().toIso8601String();
    var targetId = food.id.trim().isNotEmpty ? food.id.trim() : _newUuid();
    var updatedExisting = false;

    if (mergeByNamePortion) {
      final all = await listCalibratedFoods();
      final normKey = buildFoodSpecKey(
        name: cleanName,
        brandOrSpec: cleanBrand,
        portion: cleanPortion,
      );
      for (final existing in all) {
        if (existing.id == targetId || existing.normalizedKey == normKey) {
          targetId = existing.id;
          updatedExisting = true;
          break;
        }
      }
    }

    final saved = CalibratedFood(
      id: targetId,
      name: cleanName,
      brandOrSpec: cleanBrand,
      portion: cleanPortion,
      kcal: food.kcal,
      protein: food.proteinKnown ? food.protein : 0,
      carbs: food.carbsKnown ? food.carbs : 0,
      fat: food.fatKnown ? food.fat : 0,
      proteinKnown: food.proteinKnown,
      carbsKnown: food.carbsKnown,
      fatKnown: food.fatKnown,
      source: FoodSourceLabels.normalize(
        food.source,
        fallback: FoodSourceLabels.personalCalibration,
      ),
      note: food.note.trim(),
      updatedAt: nowIso,
    );

    await db.insert(
      'calibrated_foods',
      {
        'id': saved.id,
        'name': saved.name,
        'brand_or_spec': saved.brandOrSpec,
        'portion': saved.portion,
        'kcal': saved.kcal,
        'protein': saved.protein,
        'carbs': saved.carbs,
        'fat': saved.fat,
        'protein_known': saved.proteinKnown ? 1 : 0,
        'carbs_known': saved.carbsKnown ? 1 : 0,
        'fat_known': saved.fatKnown ? 1 : 0,
        'source': saved.source,
        'note': saved.note,
        'updated_at': saved.updatedAt,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return (saved: saved, updatedExisting: updatedExisting);
  }

  Future<void> deleteCalibratedFood(String id) async {
    final clean = id.trim();
    if (clean.isEmpty) return;
    await db.delete('calibrated_foods', where: 'id = ?', whereArgs: [clean]);
  }

  // ==================== D15-03 Calibration Correction Tracker ====================

  static String _correctionValueKey({
    required int kcal,
    double? proteinG,
    double? carbsG,
    double? fatG,
  }) {
    String fmt(double? v) => v == null ? '?' : roundMacro1(v).toStringAsFixed(1);
    return '$kcal|${fmt(proteinG)}|${fmt(carbsG)}|${fmt(fatG)}';
  }

  Future<Map<String, dynamic>> _readCalibrationCorrections() async {
    final raw = await _getSetting(_calibrationCorrectionsKey);
    if (raw == null || raw.trim().isEmpty) return <String, dynamic>{};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) return Map<String, dynamic>.from(decoded);
    } catch (_) {}
    return <String, dynamic>{};
  }

  /// Records a manual food value correction and returns `shouldPrompt = true`
  /// only when the exact same food + brand/spec + portion is corrected to the
  /// exact same value 3 times in a row without being declined or already calibrated.
  Future<({bool shouldPrompt, String specKey, String valueKey, int count})>
      recordFoodCorrection({
    required String name,
    String brandOrSpec = '',
    String portion = '1份',
    required int kcal,
    double? proteinG,
    double? carbsG,
    double? fatG,
  }) =>
          _runSettingsWrite(() async {
            final cleanName = name.trim();
            final cleanBrand = brandOrSpec.trim();
            final cleanPortion = portion.trim().isEmpty ? '1份' : portion.trim();
            final specKey = buildFoodSpecKey(
              name: cleanName,
              brandOrSpec: cleanBrand,
              portion: cleanPortion,
            );
            final valueKey = _correctionValueKey(
              kcal: kcal,
              proteinG: proteinG,
              carbsG: carbsG,
              fatG: fatG,
            );
            if (cleanName.isEmpty) {
              return (
                shouldPrompt: false,
                specKey: specKey,
                valueKey: valueKey,
                count: 0,
              );
            }

            final map = await _readCalibrationCorrections();
            final prev = map[specKey] is Map
                ? Map<String, dynamic>.from(map[specKey] as Map)
                : <String, dynamic>{};
            final declined = (prev['declinedValueKey'] ?? '').toString();
            if (declined == valueKey) {
              return (
                shouldPrompt: false,
                specKey: specKey,
                valueKey: valueKey,
                count: 0,
              );
            }

            final existingCal = await listCalibratedFoods();
            for (final cal in existingCal) {
              if (cal.normalizedKey == specKey) {
                final calValueKey = _correctionValueKey(
                  kcal: cal.kcal.round(),
                  proteinG: cal.knownProteinG,
                  carbsG: cal.knownCarbsG,
                  fatG: cal.knownFatG,
                );
                if (calValueKey == valueKey) {
                  return (
                    shouldPrompt: false,
                    specKey: specKey,
                    valueKey: valueKey,
                    count: 0,
                  );
                }
              }
            }

            final prevVal = (prev['valueKey'] ?? '').toString();
            final prevCount = (prev['count'] as num?)?.toInt() ?? 0;
            final nextCount = prevVal == valueKey ? prevCount + 1 : 1;
            map[specKey] = {
              'valueKey': valueKey,
              'count': nextCount,
              if (declined.isNotEmpty) 'declinedValueKey': declined,
              'updatedAt': DateTime.now().toIso8601String(),
            };
            await _setSetting(_calibrationCorrectionsKey, jsonEncode(map));
            return (
              shouldPrompt: nextCount == 3,
              specKey: specKey,
              valueKey: valueKey,
              count: nextCount,
            );
          });

  Future<void> declineFoodCorrectionPrompt({
    required String specKey,
    required String valueKey,
  }) =>
      _runSettingsWrite(() async {
        final map = await _readCalibrationCorrections();
        map[specKey] = {
          'valueKey': valueKey,
          'count': 0,
          'declinedValueKey': valueKey,
          'updatedAt': DateTime.now().toIso8601String(),
        };
        await _setSetting(_calibrationCorrectionsKey, jsonEncode(map));
      });

  Future<void> clearFoodCorrectionState(String specKey) =>
      _runSettingsWrite(() async {
        final map = await _readCalibrationCorrections();
        if (map.remove(specKey) != null) {
          await _setSetting(_calibrationCorrectionsKey, jsonEncode(map));
        }
      });

  // ==================== D15-01 Saved Meals ====================

  Future<List<SavedMeal>> listSavedMeals({
    String? mealSlot,
    bool sortByRecent = false,
  }) async {
    final rows = await db.rawQuery('''
      SELECT id, name, meal_slot, items_json, default_kcal, note,
             use_count, last_used_at, created_at, updated_at
      FROM saved_meals
      ORDER BY updated_at DESC
    ''');
    var list = rows.map((r) => SavedMeal.fromJson(r)).toList();
    if (mealSlot != null && mealSlot.trim().isNotEmpty && mealSlot != 'all') {
      final norm = MealSlots.normalize(mealSlot);
      list = list.where((m) => m.mealSlot == norm).toList();
    }
    if (sortByRecent) {
      list.sort((a, b) {
        final la = a.lastUsedAt ?? '';
        final lb = b.lastUsedAt ?? '';
        final cmpLast = lb.compareTo(la);
        if (cmpLast != 0) return cmpLast;
        final cmpCount = b.useCount.compareTo(a.useCount);
        if (cmpCount != 0) return cmpCount;
        return b.updatedAt.compareTo(a.updatedAt);
      });
    }
    return list;
  }

  Future<List<SavedMeal>> getRecommendedSavedMeals({
    DateTime? now,
    int limit = 8,
  }) async {
    final all = await listSavedMeals();
    if (all.isEmpty) return const [];
    final currentSlot = MealSlots.recommendFor(now ?? DateTime.now());
    all.sort((a, b) {
      final aSlotMatch = a.mealSlot == currentSlot ? 0 : (a.mealSlot == MealSlots.any ? 1 : 2);
      final bSlotMatch = b.mealSlot == currentSlot ? 0 : (b.mealSlot == MealSlots.any ? 1 : 2);
      if (aSlotMatch != bSlotMatch) return aSlotMatch.compareTo(bSlotMatch);
      final la = a.lastUsedAt ?? '';
      final lb = b.lastUsedAt ?? '';
      final cmpLast = lb.compareTo(la);
      if (cmpLast != 0) return cmpLast;
      final cmpCount = b.useCount.compareTo(a.useCount);
      if (cmpCount != 0) return cmpCount;
      return b.updatedAt.compareTo(a.updatedAt);
    });
    return all.take(limit).toList(growable: false);
  }

  Future<int> countSavedMeals() async {
    final rows = await db.rawQuery('SELECT COUNT(*) AS cnt FROM saved_meals');
    if (rows.isEmpty) return 0;
    return (rows.first['cnt'] as num?)?.toInt() ?? 0;
  }

  Future<SavedMeal?> getSavedMealById(String id) async {
    final clean = id.trim();
    if (clean.isEmpty) return null;
    final rows = await db.rawQuery('''
      SELECT id, name, meal_slot, items_json, default_kcal, note,
             use_count, last_used_at, created_at, updated_at
      FROM saved_meals
      WHERE id = ?
      LIMIT 1
    ''', [clean]);
    if (rows.isEmpty) return null;
    return SavedMeal.fromJson(rows.first);
  }

  Future<SavedMeal> upsertSavedMeal(SavedMeal meal) async {
    final nowIso = DateTime.now().toIso8601String();
    final targetId = meal.id.trim().isNotEmpty ? meal.id.trim() : _newUuid();
    final cleanName = meal.name.trim().isEmpty ? '未命名常用餐' : meal.name.trim();
    final saved = meal.copyWith(
      id: targetId,
      name: cleanName,
      mealSlot: MealSlots.normalize(meal.mealSlot),
      createdAt: meal.createdAt.isNotEmpty ? meal.createdAt : nowIso,
      updatedAt: meal.updatedAt.isNotEmpty ? meal.updatedAt : nowIso,
    );
    await db.insert(
      'saved_meals',
      {
        'id': saved.id,
        'name': saved.name,
        'meal_slot': saved.mealSlot,
        'items_json': jsonEncode(saved.items.map((e) => e.toJson()).toList()),
        'default_kcal': saved.defaultKcal,
        'note': saved.note.trim(),
        'use_count': saved.useCount,
        'last_used_at': saved.lastUsedAt,
        'created_at': saved.createdAt,
        'updated_at': saved.updatedAt,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    return saved;
  }

  Future<SavedMeal?> renameSavedMeal(String id, String newName) async {
    final existing = await getSavedMealById(id);
    if (existing == null) return null;
    final clean = newName.trim();
    if (clean.isEmpty) return existing;
    return upsertSavedMeal(
      existing.copyWith(name: clean, updatedAt: DateTime.now().toIso8601String()),
    );
  }

  Future<void> deleteSavedMeal(String id) async {
    final clean = id.trim();
    if (clean.isEmpty) return;
    await db.delete('saved_meals', where: 'id = ?', whereArgs: [clean]);
  }

  Future<SavedMeal> saveEntryAsSavedMeal(
    EntryItem entry, {
    required String name,
    String? mealSlot,
    String? note,
  }) {
    final meal = SavedMeal.fromEntry(
      entry,
      id: _newUuid(),
      name: name,
      mealSlot: mealSlot,
      note: note,
    );
    return upsertSavedMeal(meal);
  }

  /// Logs an independent snapshot entry from [meal] onto [targetDate] and updates
  /// template usage counters without ever linking historical entries back to the template.
  Future<EntryItem> logSavedMeal(
    SavedMeal meal, {
    required String targetDate,
    double multiplier = 1.0,
    List<MealItem>? overrideBaseItems,
    String? summaryOverride,
    String? noteOverride,
  }) async {
    final now = DateTime.now();
    final occurredAt =
        '${targetDate}T${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';
    final safeMult = (!multiplier.isFinite || multiplier <= 0) ? 1.0 : multiplier;
    final payload = meal.buildEntryPayload(
      multiplier: safeMult,
      overrideBaseItems: overrideBaseItems,
    );
    final baseList = overrideBaseItems ?? meal.items;
    final multSuffix = (safeMult - 1.0).abs() < 0.01
        ? ''
        : '（${formatQtyNumber(safeMult)}份）';
    final summary = (summaryOverride != null && summaryOverride.trim().isNotEmpty)
        ? summaryOverride.trim()
        : '${meal.name}$multSuffix';
    final rawText = (noteOverride != null && noteOverride.trim().isNotEmpty)
        ? noteOverride.trim()
        : baseList
            .map((e) {
              final amt = e.displayAmount;
              return amt != null ? '${e.name} $amt' : e.name;
            })
            .join(' + ');
    final nowSql = nowSqlStamp();
    final nowIso = now.toIso8601String();
    final id = await _runSettingsWrite(() => db.transaction((txn) async {
          final insertedId = await txn.insert('entries', {
            'occurred_date': targetDate,
            'occurred_at': occurredAt,
            'kind': EntryKinds.meal,
            'raw_text': rawText.isNotEmpty ? rawText : summary,
            'media_json': '[]',
            'summary': summary,
            'payload_json': normalizePayloadJson(EntryKinds.meal, payload),
            'ai_comment': '',
            'status': EntryStatuses.confirmed,
            'created_at': nowSql,
            'sync_uuid': _newUuid(),
            'updated_at': nowSql,
          });
          await reopenDietDatesInTxn(txn, [targetDate]);
          await txn.rawUpdate(
            '''
            UPDATE saved_meals
            SET use_count = use_count + 1, last_used_at = ?
            WHERE id = ?
            ''',
            [nowIso, meal.id],
          );
          return insertedId;
        }));
    return (await getEntryById(id))!;
  }

  Future<Map<String, List<String>>> getAllBodyTags() async {
    final raw = await _getSetting('body_tags');
    if (raw == null || raw.trim().isEmpty) return {};
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map) return {};
      final out = <String, List<String>>{};
      for (final entry in decoded.entries) {
        final date = entry.key.toString().trim();
        if (date.isEmpty || entry.value is! List) continue;
        final tags = (entry.value as List)
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toSet()
            .toList();
        if (tags.isNotEmpty) out[date] = tags;
      }
      return out;
    } catch (_) {
      return {};
    }
  }

  Future<void> saveAllBodyTags(Map<String, List<String>> tags) => _runSettingsWrite(() async {
        final clean = <String, List<String>>{};
        for (final entry in tags.entries) {
          final date = entry.key.trim();
          final list = entry.value.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet().toList();
          if (date.isNotEmpty && list.isNotEmpty) {
            clean[date] = list;
          }
        }
        await _setSetting('body_tags', jsonEncode(clean));
      });

  Future<List<String>> toggleBodyTag(String date, String tag) => _runSettingsWrite(() async {
        final all = await getAllBodyTags();
        final cur = List<String>.from(all[date] ?? const <String>[]);
        if (cur.contains(tag)) {
          cur.remove(tag);
        } else {
          cur.add(tag);
        }
        if (cur.isEmpty) {
          all.remove(date);
        } else {
          all[date] = cur;
        }
        final clean = <String, List<String>>{};
        for (final entry in all.entries) {
          final d = entry.key.trim();
          final list = entry.value.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet().toList();
          if (d.isNotEmpty && list.isNotEmpty) {
            clean[d] = list;
          }
        }
        await _setSetting('body_tags', jsonEncode(clean));
        return cur;
      });

  Future<List<String>> getBodyTagOptions() async {
    final raw = await _getSetting('body_tag_options');
    if (raw == null || raw.trim().isEmpty) {
      return List<String>.from(kBodyStateTags);
    }
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return List<String>.from(kBodyStateTags);
      final out = <String>[];
      final seen = <String>{};
      for (final item in decoded) {
        final tag = item.toString().trim();
        if (tag.isNotEmpty && seen.add(tag)) out.add(tag);
      }
      return out.isEmpty ? List<String>.from(kBodyStateTags) : out;
    } catch (_) {
      return List<String>.from(kBodyStateTags);
    }
  }

  Future<List<String>> saveBodyTagOptions(List<String> options) => _runSettingsWrite(() async {
        final clean = <String>[];
        final seen = <String>{};
        for (final item in options) {
          final tag = item.trim();
          if (tag.isNotEmpty && seen.add(tag)) clean.add(tag);
        }
        await _setSetting('body_tag_options', jsonEncode(clean));
        return clean;
      });

  Future<List<String>> renameBodyTagOption(String oldTag, String newTag) =>
      _runSettingsWrite(() async {
        final from = oldTag.trim();
        final to = newTag.trim();
        if (from.isEmpty || to.isEmpty || from == to) {
          return getBodyTagOptions();
        }
        final updatedOptions = <String>[];
        await db.transaction((txn) async {
          Future<String?> txnGetSetting(String key) async {
            final rows = await txn.query(
              'settings',
              columns: ['value'],
              where: 'key = ?',
              whereArgs: [key],
              limit: 1,
            );
            if (rows.isEmpty) return null;
            return rows.first['value']?.toString();
          }

          Future<void> txnSetSetting(String key, String value) async {
            await txn.insert(
              'settings',
              {'key': key, 'value': value},
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
          }

          final rawOpts = await txnGetSetting('body_tag_options');
          final baseOpts = <String>[];
          if (rawOpts != null && rawOpts.trim().isNotEmpty) {
            try {
              final decoded = jsonDecode(rawOpts);
              if (decoded is List) {
                for (final item in decoded) {
                  final t = item.toString().trim();
                  if (t.isNotEmpty) baseOpts.add(t);
                }
              }
            } catch (_) {}
          }
          final sourceOpts = baseOpts.isEmpty ? kBodyStateTags : baseOpts;
          final seenOpts = <String>{};
          for (final t in sourceOpts) {
            final mapped = t == from ? to : t;
            if (seenOpts.add(mapped)) updatedOptions.add(mapped);
          }
          await txnSetSetting('body_tag_options', jsonEncode(updatedOptions));

          final rawTags = await txnGetSetting('body_tags');
          if (rawTags != null && rawTags.trim().isNotEmpty) {
            try {
              final decoded = jsonDecode(rawTags);
              if (decoded is Map) {
                final nextTags = <String, List<String>>{};
                var changed = false;
                for (final entry in decoded.entries) {
                  final date = entry.key.toString().trim();
                  if (date.isEmpty || entry.value is! List) continue;
                  final mappedList = <String>[];
                  final seen = <String>{};
                  for (final v in entry.value as List) {
                    final t = v.toString().trim();
                    if (t.isEmpty) continue;
                    final m = t == from ? to : t;
                    if (m != t) changed = true;
                    if (seen.add(m)) mappedList.add(m);
                  }
                  if (mappedList.isNotEmpty) nextTags[date] = mappedList;
                }
                if (changed) {
                  await txnSetSetting('body_tags', jsonEncode(nextTags));
                }
              }
            } catch (_) {}
          }
        });
        return updatedOptions;
      });

  static const String _pinHashPrefix = 'pbkdf2-sha256';
  static const int _pinPbkdf2Iterations = 60000;
  static const int _pinSaltBytes = 16;
  static const int _pinKeyBytes = 32;

  static bool isLegacyPinHash(String storedHash) =>
      !storedHash.startsWith('$_pinHashPrefix\$');

  static Uint8List _pbkdf2HmacSha256({
    required Uint8List password,
    required Uint8List salt,
    required int iterations,
    required int keyLength,
  }) {
    final hmac = Hmac(sha256, password);
    final hashLen = 32;
    final numBlocks = (keyLength + hashLen - 1) ~/ hashLen;
    final out = Uint8List(numBlocks * hashLen);
    final blockInput = Uint8List(salt.length + 4)..setRange(0, salt.length, salt);

    for (var block = 1; block <= numBlocks; block++) {
      blockInput[salt.length] = (block >> 24) & 0xff;
      blockInput[salt.length + 1] = (block >> 16) & 0xff;
      blockInput[salt.length + 2] = (block >> 8) & 0xff;
      blockInput[salt.length + 3] = block & 0xff;

      var u = hmac.convert(blockInput).bytes;
      final t = Uint8List.fromList(u);
      for (var i = 1; i < iterations; i++) {
        u = hmac.convert(u).bytes;
        for (var j = 0; j < hashLen; j++) {
          t[j] ^= u[j];
        }
      }
      out.setRange((block - 1) * hashLen, block * hashLen, t);
    }
    return Uint8List.sublistView(out, 0, keyLength);
  }

  static bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }

  static String hashPin(String pin, {int iterations = _pinPbkdf2Iterations}) {
    final clean = pin.trim();
    final rng = Random.secure();
    final salt = Uint8List.fromList(
      List<int>.generate(_pinSaltBytes, (_) => rng.nextInt(256)),
    );
    final dk = _pbkdf2HmacSha256(
      password: Uint8List.fromList(utf8.encode(clean)),
      salt: salt,
      iterations: iterations,
      keyLength: _pinKeyBytes,
    );
    return '$_pinHashPrefix\$$iterations\$${base64Url.encode(salt)}\$${base64Url.encode(dk)}';
  }

  static Future<String> hashPinAsync(
    String pin, {
    int iterations = _pinPbkdf2Iterations,
  }) {
    return Isolate.run(() => hashPin(pin, iterations: iterations));
  }

  Future<String?> getLocalPinHash() => _getSetting('pin_hash');

  Future<void> saveLocalPin(String? pin) async {
    final clean = (pin ?? '').trim();
    if (clean.isEmpty) {
      await db.delete('settings', where: 'key = ?', whereArgs: ['pin_hash']);
    } else {
      final hashed = await hashPinAsync(clean);
      await _setSetting('pin_hash', hashed);
    }
  }

  Future<bool> getAutoLockOnBackground() async {
    final raw = await _getSetting('pin_auto_lock');
    if (raw == null || raw.trim().isEmpty) return true;
    return raw.trim().toLowerCase() != 'false';
  }

  Future<void> saveAutoLockOnBackground(bool enabled) =>
      _setSetting('pin_auto_lock', enabled ? 'true' : 'false');

  static bool verifyPinHash(String candidate, String storedHash) {
    final clean = candidate.trim();
    if (storedHash.startsWith('$_pinHashPrefix\$')) {
      final parts = storedHash.split('\$');
      if (parts.length != 4) return false;
      final iterations = int.tryParse(parts[1]);
      if (iterations == null || iterations < 1000) return false;
      try {
        final salt = base64Url.decode(parts[2]);
        final expected = base64Url.decode(parts[3]);
        final actual = _pbkdf2HmacSha256(
          password: Uint8List.fromList(utf8.encode(clean)),
          salt: salt,
          iterations: iterations,
          keyLength: expected.length,
        );
        return _constantTimeEquals(actual, expected);
      } catch (_) {
        return false;
      }
    }
    // Legacy single-round SHA-256 fallback (auto-upgraded to PBKDF2 on unlock).
    final legacyHash = sha256.convert(utf8.encode('delta-mobile-pin:$clean')).toString();
    return _constantTimeEquals(utf8.encode(legacyHash), utf8.encode(storedHash));
  }

  bool verifyPin(String candidate, String storedHash) =>
      verifyPinHash(candidate, storedHash);

  Future<bool> verifyPinAsync(String candidate, String storedHash) {
    if (isLegacyPinHash(storedHash)) {
      return Future.value(verifyPinHash(candidate, storedHash));
    }
    return Isolate.run(() => verifyPinHash(candidate, storedHash));
  }

  Future<int> countPendingAiEntries() async {
    final rows = await db.rawQuery(
      'SELECT COUNT(*) AS cnt FROM entries WHERE deleted_at IS NULL AND status = ?',
      [EntryStatuses.pendingAi],
    );
    if (rows.isEmpty) return 0;
    return (rows.first['cnt'] as num?)?.toInt() ?? 0;
  }

  Future<TrendsSnapshot> getTrends(String todayDate, {int days = 30}) async {
    final profile = await getProfile();
    final allBodyTags = await getAllBodyTags();
    final closedDietDays = await getClosedDietDays();
    final reopenedDietDays = await getReopenedDietDays();
    // Compare local date keys as calendar days, not elapsed local hours across DST.
    final todayParsed = DateTime.parse('${todayDate}T00:00:00Z');
    String daysAgo(int count) => _fmtDate(todayParsed.subtract(Duration(days: count)));
    final firstVisible = daysAgo(days.clamp(7, 3650) - 1);
    final entries = await getEntries(fromDate: daysAgo(13), toDate: todayDate, limit: 10000);
    final pendingAiCount = await countPendingAiEntries();

    // Only weights need the long history. A separate read prevents meals from
    // displacing early weights at the entry limit. Rows are newest first.
    final weights = await getEntries(kind: EntryKinds.weight, toDate: todayDate, limit: 100000);
    final weightSeries = LocalReviewService.computeWeightSeries(
      weightEntries: weights,
      endDate: todayDate,
      firstVisibleDate: firstVisible,
      bodyTags: allBodyTags,
    );
    final weightPoints = weightSeries.points;
    final currentWeekCount = weightSeries.currentWindowDays;
    final previousWeekCount = weightSeries.previousWindowDays;
    final change = weightSeries.windowDeltaJin;
    final todayMovingAvg7 = weightSeries.currentWindowMeanJin;

    final energyByDate = <String, DailyEnergySummary>{};
    DailyEnergySummary energyForDate(String date) {
      return energyByDate.putIfAbsent(
        date,
        () => DailyEnergySummary.fromEntries(
          date: date,
          entries: entries,
          baseBudgetKcal: profile.confirmedBaseBudgetKcal,
          exerciseBonusRatio: profile.exerciseBonusRatio,
          isClosedByUser: closedDietDays.contains(date),
          isReopened: reopenedDietDays.contains(date),
        ),
      );
    }

    final calorieDays = <CalorieDay>[];
    for (var offset = 13; offset >= 0; offset--) {
      final d = _fmtDate(todayParsed.subtract(Duration(days: offset)));
      final energy = energyForDate(d);
      calorieDays.add(CalorieDay(
        date: d,
        intakeKcal: energy.intakeKcal,
        workoutKcal: energy.workoutKcal,
        budgetKcal: energy.effectiveBudgetKcal ?? 0,
        energy: energy,
      ));
    }

    final last7Energies = calorieDays
        .skip(max(0, calorieDays.length - 7))
        .map((c) => c.energy!)
        .toList(growable: false);
    final weeklyDiet = WeeklyDietSummary.fromEnergies(last7Energies);

    final todayAll = entries.where((e) => e.occurredDate == todayDate).toList();
    final todayConfirmed = todayAll.where((e) => e.status == EntryStatuses.confirmed).toList();
    final todayConfirmedMeals = todayConfirmed.where((e) => e.kind == EntryKinds.meal).toList();
    final todayEnergy = energyForDate(todayDate);
    final todayIntake = todayEnergy.intakeKcal;
    var pSum = 0.0;
    var cSum = 0.0;
    var fSum = 0.0;
    var hasKnownP = false;
    var hasKnownC = false;
    var hasKnownF = false;
    var hasUnknownP = false;
    var hasUnknownC = false;
    var hasUnknownF = false;
    for (final m in todayConfirmedMeals) {
      final kp = m.knownProteinG;
      if (kp == null) {
        hasUnknownP = true;
      } else {
        hasKnownP = true;
        pSum += kp;
      }
      final kc = m.knownCarbsG;
      if (kc == null) {
        hasUnknownC = true;
      } else {
        hasKnownC = true;
        cSum += kc;
      }
      final kf = m.knownFatG;
      if (kf == null) {
        hasUnknownF = true;
      } else {
        hasKnownF = true;
        fSum += kf;
      }
    }
    final todayProtein = double.parse(pSum.toStringAsFixed(1));
    final todayCarbs = double.parse(cSum.toStringAsFixed(1));
    final todayFat = double.parse(fSum.toStringAsFixed(1));
    final todayBurn = todayEnergy.workoutKcal;
    final hasHighSodium =
        todayConfirmedMeals.any((e) => e.isHighSodium);
    final draftCount = todayAll.where((e) => e.status == EntryStatuses.draft).length;

    final effectiveBudget = todayEnergy.effectiveBudgetKcal ?? 0;
    final latestWeight = weightPoints.lastOrNull;

    // 7-day summary (rolling last 7 calendar days ending todayDate)
    final weekStartStr = _fmtDate(todayParsed.subtract(const Duration(days: 6)));
    var weekDistanceKm = 0.0;
    var hrSum = 0;
    var hrCount = 0;
    for (final e in entries) {
      if (e.kind == EntryKinds.workout &&
          e.status == EntryStatuses.confirmed &&
          e.occurredDate.compareTo(weekStartStr) >= 0 &&
          e.occurredDate.compareTo(todayDate) <= 0) {
        if (e.distanceKm != null && e.distanceKm! > 0) {
          weekDistanceKm += e.distanceKm!;
        }
        if (e.avgHr != null && e.avgHr! > 0) {
          hrSum += e.avgHr!;
          hrCount++;
        }
      }
    }

    return TrendsSnapshot(
      today: DailySummary(
        date: todayDate,
        intakeKcal: todayIntake,
        proteinG: todayProtein,
        carbsG: todayCarbs,
        fatG: todayFat,
        workoutKcal: todayBurn,
        budgetKcal: effectiveBudget,
        remainingKcal: todayEnergy.remainingKcal ?? 0,
        weightJin: latestWeight?.weightJin,
        movingAvg7Jin: todayMovingAvg7,
        hasHighSodium: hasHighSodium,
        draftCount: draftCount,
        pendingAiCount: pendingAiCount,
        energy: todayEnergy,
        hasAnyKnownProtein: hasKnownP,
        hasAnyKnownCarbs: hasKnownC,
        hasAnyKnownFat: hasKnownF,
        hasUnknownProtein: hasUnknownP,
        hasUnknownCarbs: hasUnknownC,
        hasUnknownFat: hasUnknownF,
      ),
      weightPoints: weightPoints,
      calorieDays: calorieDays,
      weeklySummary: WeeklySummary(
        distanceKm: double.parse(weekDistanceKm.toStringAsFixed(1)),
        avgHr: hrCount > 0 ? (hrSum / hrCount).round() : null,
        maDeltaJin: change,
        weeklyRateJin: change,
        currentWeightDays: currentWeekCount,
        previousWeightDays: previousWeekCount,
        dietSummary: weeklyDiet,
      ),
    );
  }

  /// Deterministic local review report built from SQLite without any network/AI dependency.
  Future<LocalReviewReport> buildLocalReview(
    String todayDate, {
    required ReviewPeriodKind kind,
    String? referenceDate,
    ReviewPeriodRange? customRange,
    Map<String, int?>? budgetOverrideByDate,
  }) async {
    final period = customRange ??
        ReviewPeriodRange.resolveDefault(
          kind,
          todayDate,
          referenceDate: referenceDate,
        );
    final profile = await getProfile();
    final closedDietDays = await getClosedDietDays();
    final reopenedDietDays = await getReopenedDietDays();
    final bodyTags = await getAllBodyTags();
    final dailyWeather = await getAllDailyWeather();
    final startUtc = DateTime.tryParse('${period.startDate}T00:00:00Z');
    final readFrom = startUtc == null
        ? period.startDate
        : _fmtDate(startUtc.subtract(const Duration(days: 14)));
    final entries = await getEntries(
      fromDate: readFrom,
      toDate: period.endDate,
      limit: 50000,
    );
    final allWeights = await getEntries(
      kind: EntryKinds.weight,
      toDate: period.endDate,
      limit: 100000,
    );
    final mergedById = <int, EntryItem>{
      for (final e in entries) e.id: e,
      for (final w in allWeights) w.id: w,
    };
    return LocalReviewService.buildReport(
      period: period,
      entries: mergedById.values,
      profile: profile,
      closedDietDays: closedDietDays,
      reopenedDietDays: reopenedDietDays,
      bodyTags: bodyTags,
      dailyWeather: dailyWeather,
      budgetOverrideByDate: budgetOverrideByDate,
    );
  }

  Future<String> buildDynamicContextSnapshot(
    String todayDate, {
    String queryHint = '',
    FoodCatalogData? foodCatalog,
  }) =>
      buildScopedContextSnapshot(
        todayDate,
        scope: AiSendScope.all,
        queryHint: queryHint,
        foodCatalog: foodCatalog,
      );

  /// Builds an AI context snapshot containing ONLY categories enabled in [scope].
  /// Disabled categories are never interpolated into the returned string.
  Future<String> buildScopedContextSnapshot(
    String todayDate, {
    required AiSendScope scope,
    String queryHint = '',
    FoodCatalogData? foodCatalog,
  }) async {
    final sb = StringBuffer();
    final profile = scope.includeProfile ? await getProfile() : null;
    final trends = (scope.includeProfile || scope.includeHistory)
        ? await getTrends(todayDate, days: 14)
        : null;

    if (scope.includeProfile && profile != null) {
      final budgetProfileText = profile.budgetConfirmed
          ? '基础日摄入预算 ${profile.dailyCalorieBudget} kcal'
          : '基础日摄入预算待确认';
      final targetWeightText = profile.targetWeightConfirmed
          ? '目标体重 ${profile.targetWeightJin} 斤'
          : '目标体重未确认';
      sb.writeln(
        '[用户画像] ${profile.gender}, ${profile.age}岁, ${profile.heightCm}cm, '
        '$targetWeightText, $budgetProfileText, '
        '运动折算系数 ${(profile.exerciseBonusRatio * 100).round()}%。'
        '偏好: ${profile.preferences}',
      );
    }

    if (trends != null && scope.includeProfile && profile != null) {
      final todayEnergy = trends.today.resolveEnergy(profile);
      final proteinGoal = profile.confirmedProteinGoalG;
      final proteinSummary = trends.today.hasAnyKnownProtein
          ? '蛋白 ${trends.today.proteinText}${proteinGoal != null ? '/${proteinGoal}g' : ''}'
          : '蛋白待补充';
      final budgetText = todayEnergy.effectiveBudgetKcal != null
          ? '有效预算 ${todayEnergy.effectiveBudgetKcal} kcal'
              '${todayEnergy.baseBudgetKcal != null && todayEnergy.exerciseBonusKcal != null ? '（基础 ${todayEnergy.baseBudgetKcal} + 运动加成 ${todayEnergy.exerciseBonusKcal}）' : ''}'
          : '有效预算待确认';
      final statusLabel = todayEnergy.dietStatus.label;
      if (!todayEnergy.hasConfirmedMeal) {
        sb.writeln(
          '[今日进度 $todayDate · $statusLabel] 尚未记录已确认饮食，已记小计 0 kcal；'
          '运动消耗 ${todayEnergy.workoutKcal} kcal；$budgetText；'
          '不计算剩余额度（按当前设置回算）；待确认草稿 ${trends.today.draftCount} 条。',
        );
      } else if (todayEnergy.hasUnknownMealEnergy) {
        sb.writeln(
          '[今日进度 $todayDate · $statusLabel] 已记小计 ${todayEnergy.intakeKcal} kcal，另有热量待补充；'
          '运动消耗 ${todayEnergy.workoutKcal} kcal；$budgetText；'
          '不计算确定剩余额度；按已记内容估算；按当前设置回算；'
          '待确认草稿 ${trends.today.draftCount} 条。',
        );
      } else if (todayEnergy.remainingKcal == null) {
        sb.writeln(
          '[今日进度 $todayDate · $statusLabel] 已确认饮食小计 ${todayEnergy.intakeKcal} kcal'
          '（$proteinSummary）；'
          '运动消耗 ${todayEnergy.workoutKcal} kcal；$budgetText；'
          '不计算确定剩余额度；按已记内容估算；按当前设置回算；'
          '待确认草稿 ${trends.today.draftCount} 条。',
        );
      } else {
        final remaining = todayEnergy.remainingKcal!;
        final remainingText = remaining < 0
            ? '超出预算 ${remaining.abs()} kcal'
            : '剩余额度 $remaining kcal';
        sb.writeln(
          '[今日进度 $todayDate · $statusLabel] 已确认饮食小计 ${todayEnergy.intakeKcal} kcal'
          '（$proteinSummary；按已记内容估算）；'
          '运动消耗 ${todayEnergy.workoutKcal} kcal；$budgetText；'
          '$remainingText；按当前设置回算；待确认草稿 ${trends.today.draftCount} 条。',
        );
      }
    }

    final todayParsedUtc = DateTime.tryParse('${todayDate}T00:00:00Z');
    String daysAgoUtc(int count) => todayParsedUtc == null
        ? todayDate
        : _fmtDate(todayParsedUtc.subtract(Duration(days: count)));
    final weekStart7 = daysAgoUtc(6);
    final windowStart14 = daysAgoUtc(13);
    final weightUnit = (scope.includeProfile || scope.includeHistory)
        ? await getWeightUnitSetting()
        : 'jin';
    String fmtWeightFromJin(double jin) {
      if (weightUnit == 'kg') {
        return '${(jin / 2.0).toStringAsFixed(1)}kg';
      }
      return '${jin.toStringAsFixed(1)}斤';
    }

    final historyEntries = scope.includeHistory
        ? await getEntries(
            fromDate: windowStart14,
            toDate: todayDate,
            limit: 500,
          )
        : const <EntryItem>[];
    if (scope.includeHistory && trends != null) {
      final recentWeights = trends.weightPoints
          .skip(max(0, trends.weightPoints.length - 5))
          .map((w) => '${w.date.substring(5)}:${fmtWeightFromJin(w.weightJin)}')
          .join(' -> ');
      sb.writeln(
        '[近期体重] $recentWeights'
        '${trends.today.movingAvg7Jin != null ? ' (7日均线 ${fmtWeightFromJin(trends.today.movingAvg7Jin!)}，${trends.weeklySummary.currentWeightDays}/7 天)' : ''}',
      );

      final weekEntries = historyEntries
          .where((e) =>
              e.occurredDate.compareTo(weekStart7) >= 0 &&
              e.occurredDate.compareTo(todayDate) <= 0)
          .toList();
      final weekConfirmedWorkouts = weekEntries
          .where((e) =>
              e.kind == EntryKinds.workout &&
              e.status == EntryStatuses.confirmed)
          .toList();
      final weekWorkoutKcal = weekConfirmedWorkouts.fold<int>(
        0,
        (sum, e) => sum + e.activeKcal,
      );
      final weekDiet = trends.weeklySummary.dietSummary;
      final weekDietRecorded =
          weekDiet.completedDays + weekDiet.partialDays + weekDiet.pendingDays;
      final workoutSummaryParts = <String>[
        '运动 ${weekConfirmedWorkouts.length} 条',
        if (weekWorkoutKcal > 0) '消耗 $weekWorkoutKcal kcal',
        if (trends.weeklySummary.distanceKm > 0)
          '里程 ${trends.weeklySummary.distanceKm} km',
        if (trends.weeklySummary.avgHr != null)
          '均心率 ${trends.weeklySummary.avgHr} bpm',
      ];
      final dietAvgPart = weekDiet.avgCompletedIntakeKcal != null
          ? '，完整日均摄入 ${weekDiet.avgCompletedIntakeKcal} kcal'
          : '';
      sb.writeln(
        '[近7天统计摘要 $weekStart7 ~ $todayDate] '
        '饮食有记录 $weekDietRecorded/7 天（完整 ${weekDiet.completedDays} / 部分 ${weekDiet.partialDays} / 待补充 ${weekDiet.pendingDays} / 无记录 ${weekDiet.emptyDays}$dietAvgPart）；'
        '${workoutSummaryParts.join('，')}。',
      );

      // Compact 14-day daily ledger so AI never confuses missing entries with truncated history.
      final entriesByDate = <String, List<EntryItem>>{};
      for (final e in historyEntries) {
        entriesByDate.putIfAbsent(e.occurredDate, () => []).add(e);
      }
      final weightByDate = <String, double>{
        for (final w in trends.weightPoints) w.date: w.weightJin,
      };
      final ledgerLines = <String>[];
      for (final day in trends.calorieDays) {
        final energy = day.energy;
        final dayItems = entriesByDate[day.date] ?? const <EntryItem>[];
        final dayWorkouts = dayItems
            .where((e) =>
                e.kind == EntryKinds.workout &&
                e.status == EntryStatuses.confirmed)
            .toList();
        final dayWeightJin = weightByDate[day.date];
        final dayHighSodium = scope.includeBodyState &&
            dayItems.any((e) =>
                e.kind == EntryKinds.meal &&
                e.status == EntryStatuses.confirmed &&
                e.isHighSodium);
        final parts = <String>[];
        if (energy != null && energy.hasConfirmedMeal) {
          final mealSub = energy.hasUnknownMealEnergy
              ? '饮食 ${energy.confirmedMealCount}餐 已记小计 ${energy.intakeKcal} kcal（另有热量待补充）'
              : '饮食 ${energy.confirmedMealCount}餐 ${energy.intakeKcal} kcal';
          parts.add(mealSub);
        } else if (energy != null && energy.hasPendingMeal) {
          parts.add('饮食待确认');
        }
        if (dayWorkouts.isNotEmpty) {
          final km = dayWorkouts.fold<double>(
            0,
            (sum, e) => sum + (e.distanceKm ?? 0),
          );
          final kcal = dayWorkouts.fold<int>(0, (sum, e) => sum + e.activeKcal);
          parts.add(
            '运动 ${dayWorkouts.length}条 $kcal kcal'
            '${km > 0 ? ' (${km.toStringAsFixed(2)}km)' : ''}',
          );
        }
        if (dayWeightJin != null) {
          parts.add('体重 ${fmtWeightFromJin(dayWeightJin)}');
        }
        if (scope.includeProfile && energy != null && energy.effectiveBudgetKcal != null) {
          final remPart = energy.remainingKcal == null
              ? ''
              : energy.remainingKcal! < 0
                  ? '，超 ${energy.remainingKcal!.abs()}'
                  : '，剩 ${energy.remainingKcal}';
          parts.add('有效预算 ${energy.effectiveBudgetKcal} kcal$remPart');
        }
        if (dayHighSodium) {
          parts.add('高钠');
        }
        final shortDate =
            day.date.length >= 10 ? day.date.substring(5) : day.date;
        final statusLabel = switch (energy?.dietStatus) {
          DailyDietStatus.completed => '饮食已完成',
          DailyDietStatus.partial => '饮食部分记录',
          DailyDietStatus.pending => '饮食待整理',
          _ => '饮食未记录',
        };
        if (parts.isEmpty) {
          ledgerLines.add('- $shortDate [$statusLabel] 无记录');
        } else {
          ledgerLines.add('- $shortDate [$statusLabel] ${parts.join(' | ')}');
        }
      }
      if (ledgerLines.isNotEmpty) {
        sb.writeln('[近14天每日账本]');
        for (final line in ledgerLines) {
          sb.writeln(line);
        }
      }
    }

    if (scope.includeBodyState) {
      final recentBodyTags = (await getAllBodyTags())
          .entries
          .where((e) => e.value.isNotEmpty)
          .toList()
        ..sort((a, b) => b.key.compareTo(a.key));
      if (recentBodyTags.isNotEmpty) {
        final tagSummary = recentBodyTags
            .take(7)
            .map((e) => '${e.key.length >= 10 ? e.key.substring(5) : e.key}:${e.value.join('/')}')
            .join('; ');
        sb.writeln('[近期身体状态标签] $tagSummary');
      }
    }

    if (scope.includeWeather) {
      final recentWeather = await getRecentDailyWeather(todayDate, days: 7);
      if (recentWeather.isNotEmpty) {
        final weatherSummary = recentWeather
            .map((w) => '${w.date}: ${w.displayText}')
            .join('; ');
        sb.writeln('[近期天气] $weatherSummary');
      }
      final todayTerm = getSolarTermForIsoDate(todayDate);
      if (todayTerm != null) {
        sb.writeln('[今日节气] ${todayTerm.name}');
      }
    }

    final allFoods = scope.includeProfile ? await listCalibratedFoods() : const <CalibratedFood>[];
    final matchedPersonalNames = <String>{};
    if (allFoods.isNotEmpty) {
      final selected = selectCalibratedFoodsForPrompt(
        allFoods,
        queryHint: queryHint,
        limit: 30,
      );
      for (final f in selected) {
        matchedPersonalNames.add(f.name.trim().toLowerCase());
      }
      sb.writeln('【用户个人食物热量校准基准】');
      for (final f in selected) {
        final line = f.formatForPrompt();
        if (!scope.includeNotes && f.note.trim().isNotEmpty) {
          sb.writeln(line.replaceAll(f.note.trim(), ''));
        } else {
          sb.writeln(line);
        }
      }
      sb.writeln(
        '规则：当用户输入或图片中出现与上述相同或高度相近的食物时，必须优先以该基准按份量比例换算（例如半盒按 0.5 倍算），不要自行大幅偏离。',
      );
    }

    if (queryHint.trim().length >= 2) {
      try {
        final catalog = foodCatalog ?? await FoodCatalog.load();
        final refMatches = FoodCatalog.matchFromText(catalog, queryHint, limit: 8)
            .where((item) => !matchedPersonalNames.contains(item.name.trim().toLowerCase()))
            .toList();
        if (refMatches.isNotEmpty) {
          sb.writeln('【中国食物成分表参考基准（每100g可食部，优先级低于个人校准）】');
          for (final item in refMatches) {
            sb.writeln(FoodCatalog.formatForPrompt(item));
          }
          sb.writeln(
            '规则：若个人校准基准已有同食物，必须优先用个人校准；未命中时可按上述每100g数据结合实际份量/生熟折算估算。',
          );
        }
      } catch (_) {
        // Ignore asset load failures in headless/non-bundled test environments.
      }
    }

    if (scope.includeHistory && scope.includeBodyState) {
      final yesterday = daysAgoUtc(1);
      final yesterdayConfirmed = historyEntries
          .where((e) => e.occurredDate == yesterday && e.status == EntryStatuses.confirmed)
          .toList();
      final yesterdayHighSodium =
          yesterdayConfirmed.any((e) => e.kind == EntryKinds.meal && e.isHighSodium);
      final yesterdayWorkout = yesterdayConfirmed
          .where((e) => e.kind == EntryKinds.workout)
          .map((e) => e.summary)
          .toList();
      if (yesterdayHighSodium || yesterdayWorkout.isNotEmpty) {
        sb.writeln(
          '[昨日恢复提醒] 高钠餐饮=${yesterdayHighSodium ? '是' : '否'}; '
          '昨日运动=${yesterdayWorkout.isNotEmpty ? yesterdayWorkout.join('、') : '无'}'
          '（若今早体重微涨可能为正常储水）。',
        );
      }
    }

    if (scope.includeHistory && historyEntries.isNotEmpty) {
      final weekVisible = historyEntries
          .where((e) =>
              e.occurredDate.compareTo(weekStart7) >= 0 &&
              e.occurredDate.compareTo(todayDate) <= 0 &&
              (scope.includeNotes || e.kind != EntryKinds.note))
          .toList();
      if (weekVisible.isNotEmpty) {
        sb.writeln('[近7天记录明细]');
        String fmtEntryMetrics(EntryItem e) {
          final metrics = <String>[];
          if (e.kind == EntryKinds.meal) {
            metrics.add(e.knownKcal != null ? '${e.knownKcal}kcal' : '热量待补充');
            final macros = <String>[
              if (e.knownProteinG != null) 'P${e.knownProteinG!.toStringAsFixed(e.knownProteinG! == e.knownProteinG!.roundToDouble() ? 0 : 1)}g',
              if (e.knownCarbsG != null) 'C${e.knownCarbsG!.toStringAsFixed(e.knownCarbsG! == e.knownCarbsG!.roundToDouble() ? 0 : 1)}g',
              if (e.knownFatG != null) 'F${e.knownFatG!.toStringAsFixed(e.knownFatG! == e.knownFatG!.roundToDouble() ? 0 : 1)}g',
            ];
            if (macros.isNotEmpty) metrics.add(macros.join('/'));
            if (e.isHalved) metrics.add('半份');
            if (scope.includeBodyState && e.isHighSodium) metrics.add('高钠');
          } else if (e.kind == EntryKinds.workout) {
            metrics.add('${e.activeKcal}kcal');
            if (e.distanceKm != null && e.distanceKm! > 0) {
              metrics.add('${e.distanceKm!.toStringAsFixed(2)}km');
            }
            if (e.durationMin != null && e.durationMin! > 0) {
              metrics.add('${e.durationMin}min');
            }
            if (e.avgHr != null && e.avgHr! > 0) {
              metrics.add('心率${e.avgHr}');
            }
          } else if (e.kind == EntryKinds.weight) {
            if (e.jin != null) {
              metrics.add(fmtWeightFromJin(e.jin!));
            } else if (e.kg != null) {
              metrics.add(fmtWeightFromJin(e.kg! * 2.0));
            }
          } else if (e.kind == EntryKinds.note && e.sleepHours != null) {
            metrics.add('睡眠${e.sleepHours!.toStringAsFixed(1)}h');
          }
          return metrics.isEmpty ? '' : ' (${metrics.join(' · ')})';
        }

        const maxDetailRows = 60;
        for (final e in weekVisible.take(maxDetailRows)) {
          final imgTag = scope.includeImages && e.mediaUrls.isNotEmpty
              ? ' [图:${e.mediaUrls.length}]'
              : '';
          final rawPart =
              scope.includeNotes && e.rawText.trim().isNotEmpty
                  ? ' | ${_truncate(e.rawText, 60)}'
                  : '';
          sb.writeln(
            '- #${e.id} ${e.occurredDate} [${e.kind}/${e.status}]$imgTag ${e.summary}${fmtEntryMetrics(e)}$rawPart',
          );
        }
        if (weekVisible.length > maxDetailRows) {
          sb.writeln('（其余 ${weekVisible.length - maxDetailRows} 条已汇总至上方每日账本）');
        }
      }
    }

    if (scope.includeHistory) {
      final deleted = await getDeletedEntries(limit: 8);
      final visibleDeleted = scope.includeNotes
          ? deleted
          : deleted.where((d) => d.kind != EntryKinds.note).toList();
      if (visibleDeleted.isNotEmpty) {
        sb.writeln('[回收站（近期误删可恢复）]');
        for (final d in visibleDeleted) {
          final rawPart =
              scope.includeNotes ? ' | ${_truncate(d.rawText, 50)}' : '';
          sb.writeln(
            '- #${d.id} ${d.occurredDate} [${d.kind}] ${d.summary}$rawPart',
          );
        }
      }
    }
    return sb.toString().trim();
  }

  // ==================== D16-04 Atomic AI Change Confirmation ====================

  static const String _committedProposalsKey = 'committed_ai_proposals';
  final Set<String> _inFlightProposalIds = <String>{};

  /// Commits a user-confirmed [proposal] atomically inside a single SQLite
  /// transaction.
  /// - Idempotent: repeated calls / double-taps with the same `proposalId`
  ///   return `alreadyCommitted: true` and execute zero writes.
  /// - Stale-safe: re-verifies every affected row (`deleted_at`, `status`,
  ///   `updated_at`) and profile snapshot inside the transaction; throws
  ///   [AiChangeStaleException] and rolls back everything if anything drifted.
  /// - Atomic: any error (including [beforeItemWrite] fault injection) rolls
  ///   back all writes and diet-day reopen flags together.
  Future<AiChangeApplyResult> applyAiChangeProposal(
    AiChangeProposal proposal, {
    Future<void> Function(int index, AiChangeItem item)? beforeItemWrite,
  }) async {
    final proposalId = proposal.proposalId.trim();
    if (proposalId.isEmpty || proposal.items.isEmpty) {
      return const AiChangeApplyResult(applied: false);
    }
    if (_inFlightProposalIds.contains(proposalId)) {
      return const AiChangeApplyResult(applied: false, alreadyCommitted: true);
    }
    _inFlightProposalIds.add(proposalId);
    try {
      return await _runSettingsWrite(() => db.transaction((txn) async {
            final rawCommitted = await _getSettingTxn(txn, _committedProposalsKey);
            final committed = <String>[];
            if (rawCommitted != null && rawCommitted.trim().isNotEmpty) {
              try {
                final decoded = jsonDecode(rawCommitted);
                if (decoded is List) {
                  for (final v in decoded) {
                    final s = v.toString().trim();
                    if (s.isNotEmpty) committed.add(s);
                  }
                }
              } catch (_) {}
            }
            if (committed.contains(proposalId)) {
              return const AiChangeApplyResult(
                applied: false,
                alreadyCommitted: true,
              );
            }

            final stamp = nowSqlStamp();
            final affectedIds = <int>{};
            final dietDatesToReopen = <String>{};
            var profileUpdated = false;

            for (var i = 0; i < proposal.items.length; i++) {
              final item = proposal.items[i];
              if (beforeItemWrite != null) {
                await beforeItemWrite(i, item);
              }

              switch (item.kind) {
                case AiChangeKind.editEntry:
                  final eid = item.entryId;
                  if (eid == null || eid <= 0) {
                    throw const AiChangeStaleException('目标记录无效，请重新生成预览');
                  }
                  final rows = await txn.rawQuery(
                    '''
                    SELECT id, occurred_date, occurred_at, kind, raw_text, media_json, summary,
                           payload_json, ai_comment, status, created_at, sync_uuid, updated_at, deleted_at
                    FROM entries
                    WHERE id = ?
                    LIMIT 1
                    ''',
                    [eid],
                  );
                  if (rows.isEmpty || rows.first['deleted_at'] != null) {
                    throw AiChangeStaleException('记录 #$eid 已不存在或已删除，请重新预览');
                  }
                  final row = rows.first;
                  final currentUpdatedAt = (row['updated_at'] ?? '').toString();
                  final currentStatus = (row['status'] ?? '').toString();
                  final currentFingerprint = entryRowFingerprint(row);
                  if (item.expectedRowFingerprint != null &&
                      item.expectedRowFingerprint != currentFingerprint) {
                    throw AiChangeStaleException('记录 #$eid 在预览后已变化，请重新预览');
                  }
                  if (item.expectedUpdatedAt != null &&
                      item.expectedUpdatedAt != currentUpdatedAt) {
                    throw AiChangeStaleException('记录 #$eid 在预览后已变化，请重新预览');
                  }
                  if (item.expectedStatus != null &&
                      item.expectedStatus != currentStatus) {
                    throw AiChangeStaleException('记录 #$eid 状态已变化，请重新预览');
                  }

                  final existing = _readEntry(row);
                  final m = item.mutationData;
                  final nextDate = (m['occurredDate'] ?? existing.occurredDate).toString();
                  final nextAt = (m['occurredAt'] ?? existing.occurredAt).toString();
                  final rawKind = (m['kind'] ?? existing.kind).toString();
                  final nextKind = EntryKinds.all.contains(rawKind) ? rawKind : existing.kind;
                  final nextRaw = (m['rawText'] ?? existing.rawText).toString();
                  final nextSummary = (m['summary'] ?? existing.summary).toString();
                  final nextComment = (m['aiComment'] ?? existing.aiComment).toString();
                  final rawStatus = (m['status'] ?? existing.status).toString();
                  final nextStatus = (rawStatus == EntryStatuses.draft ||
                          rawStatus == EntryStatuses.confirmed ||
                          rawStatus == EntryStatuses.pendingAi)
                      ? rawStatus
                      : existing.status;
                  final nextPayload = m['payload'] is Map
                      ? Map<String, dynamic>.from(m['payload'] as Map)
                      : Map<String, dynamic>.from(existing.payload);
                  if (nextKind == EntryKinds.meal &&
                      _mealNutritionChanged(existing.payload, nextPayload)) {
                    _clearHalveBase(nextPayload);
                  }
                  final nextMedia = m['mediaUrls'] is List
                      ? (m['mediaUrls'] as List).map((e) => e.toString()).toList()
                      : existing.mediaUrls;

                  await txn.update(
                    'entries',
                    {
                      'occurred_date': nextDate,
                      'occurred_at': nextAt,
                      'kind': nextKind,
                      'raw_text': nextRaw,
                      'summary': nextSummary,
                      'payload_json': normalizePayloadJson(nextKind, nextPayload),
                      'ai_comment': nextComment,
                      'status': nextStatus,
                      'media_json': jsonEncode(nextMedia),
                      'updated_at': stamp,
                    },
                    where: 'id = ? AND deleted_at IS NULL',
                    whereArgs: [eid],
                  );
                  affectedIds.add(eid);
                  if (entryAffectsDiet(existing.kind, existing.status) ||
                      entryAffectsDiet(nextKind, nextStatus)) {
                    dietDatesToReopen.add(existing.occurredDate);
                    dietDatesToReopen.add(nextDate);
                  }

                case AiChangeKind.deleteEntry:
                  final eid = item.entryId;
                  if (eid == null || eid <= 0) {
                    throw const AiChangeStaleException('待删除记录无效，请重新生成预览');
                  }
                  final rows = await txn.rawQuery(
                    '''
                    SELECT id, occurred_date, occurred_at, kind, raw_text, media_json, summary,
                           payload_json, ai_comment, status, created_at, sync_uuid, updated_at, deleted_at
                    FROM entries
                    WHERE id = ?
                    LIMIT 1
                    ''',
                    [eid],
                  );
                  if (rows.isEmpty || rows.first['deleted_at'] != null) {
                    throw AiChangeStaleException('记录 #$eid 已不存在或已删除，请重新预览');
                  }
                  final row = rows.first;
                  final currentFingerprint = entryRowFingerprint(row);
                  if (item.expectedRowFingerprint != null &&
                      item.expectedRowFingerprint != currentFingerprint) {
                    throw AiChangeStaleException('记录 #$eid 在预览后已变化，请重新预览');
                  }
                  if (item.expectedUpdatedAt != null &&
                      item.expectedUpdatedAt != (row['updated_at'] ?? '').toString()) {
                    throw AiChangeStaleException('记录 #$eid 在预览后已变化，请重新预览');
                  }
                  await txn.rawUpdate(
                    'UPDATE entries SET deleted_at = ?, updated_at = ? WHERE id = ? AND deleted_at IS NULL',
                    [stamp, stamp, eid],
                  );
                  affectedIds.add(eid);
                  final kind = (row['kind'] ?? '').toString();
                  final status = (row['status'] ?? '').toString();
                  if (entryAffectsDiet(kind, status)) {
                    dietDatesToReopen.add((row['occurred_date'] ?? '').toString());
                  }

                case AiChangeKind.restoreEntry:
                  final eid = item.entryId;
                  if (eid == null || eid <= 0) {
                    throw const AiChangeStaleException('待恢复记录无效，请重新生成预览');
                  }
                  final rows = await txn.rawQuery(
                    '''
                    SELECT id, occurred_date, occurred_at, kind, raw_text, media_json, summary,
                           payload_json, ai_comment, status, created_at, sync_uuid, updated_at, deleted_at
                    FROM entries
                    WHERE id = ?
                    LIMIT 1
                    ''',
                    [eid],
                  );
                  if (rows.isEmpty || rows.first['deleted_at'] == null) {
                    throw AiChangeStaleException('记录 #$eid 不在回收站中，请重新预览');
                  }
                  final row = rows.first;
                  final currentFingerprint = entryRowFingerprint(row);
                  if (item.expectedRowFingerprint != null &&
                      item.expectedRowFingerprint != currentFingerprint) {
                    throw AiChangeStaleException('记录 #$eid 在预览后已变化，请重新预览');
                  }
                  if (item.expectedUpdatedAt != null &&
                      item.expectedUpdatedAt != (row['updated_at'] ?? '').toString()) {
                    throw AiChangeStaleException('记录 #$eid 在预览后已变化，请重新预览');
                  }
                  await txn.rawUpdate(
                    'UPDATE entries SET deleted_at = NULL, updated_at = ? WHERE id = ? AND deleted_at IS NOT NULL',
                    [stamp, eid],
                  );
                  affectedIds.add(eid);
                  final kind = (row['kind'] ?? '').toString();
                  final status = (row['status'] ?? '').toString();
                  if (entryAffectsDiet(kind, status)) {
                    dietDatesToReopen.add((row['occurred_date'] ?? '').toString());
                  }

                case AiChangeKind.createEntry:
                  final m = item.mutationData;
                  final rawKind = (m['kind'] ?? EntryKinds.note).toString();
                  final cleanKind = EntryKinds.all.contains(rawKind) ? rawKind : EntryKinds.note;
                  final rawStatus = (m['status'] ?? EntryStatuses.draft).toString();
                  final cleanStatus = (rawStatus == EntryStatuses.confirmed ||
                          rawStatus == EntryStatuses.pendingAi)
                      ? rawStatus
                      : EntryStatuses.draft;
                  final d = (m['occurredDate'] ?? item.targetDate).toString();
                  final at = (m['occurredAt'] ?? '${d}T12:00:00').toString();
                  final payload = m['payload'] is Map
                      ? Map<String, dynamic>.from(m['payload'] as Map)
                      : <String, dynamic>{};
                  final media = m['mediaUrls'] is List
                      ? (m['mediaUrls'] as List).map((e) => e.toString()).toList()
                      : const <String>[];
                  final newId = await txn.insert('entries', {
                    'occurred_date': d,
                    'occurred_at': at,
                    'kind': cleanKind,
                    'raw_text': (m['rawText'] ?? '').toString(),
                    'media_json': jsonEncode(media),
                    'summary': (m['summary'] ?? '').toString(),
                    'payload_json': normalizePayloadJson(cleanKind, payload),
                    'ai_comment': (m['aiComment'] ?? '').toString(),
                    'status': cleanStatus,
                    'created_at': stamp,
                    'sync_uuid': _newUuid(),
                    'updated_at': stamp,
                  });
                  affectedIds.add(newId);
                  if (entryAffectsDiet(cleanKind, cleanStatus)) {
                    dietDatesToReopen.add(d);
                  }

                case AiChangeKind.updateGoal:
                  final currentRaw = await _getSettingTxn(txn, 'profile');
                  final currentNormalized = currentRaw ?? jsonEncode(const UserProfile.unconfigured().toJson());
                  if (item.expectedProfileJson != null &&
                      item.expectedProfileJson != currentNormalized) {
                    throw const AiChangeStaleException('个人目标在预览后已变化，请重新预览');
                  }
                  final nextProfileMap = item.mutationData['profile'];
                  if (nextProfileMap is! Map) {
                    throw const AiChangeStaleException('目标变更内容无效，请重新预览');
                  }
                  await _setSettingTxn(txn, 'profile', jsonEncode(nextProfileMap));
                  profileUpdated = true;
              }
            }

            if (dietDatesToReopen.isNotEmpty) {
              await reopenDietDatesInTxn(txn, dietDatesToReopen);
            }

            committed.add(proposalId);
            final trimmed = committed.length > 200
                ? committed.sublist(committed.length - 200)
                : committed;
            await _setSettingTxn(txn, _committedProposalsKey, jsonEncode(trimmed));

            return AiChangeApplyResult(
              applied: true,
              affectedCount: proposal.items.length,
              affectedEntryIds: affectedIds.toList(),
              affectedDates: dietDatesToReopen.toList()..sort(),
              profileUpdated: profileUpdated,
            );
          }));
    } finally {
      _inFlightProposalIds.remove(proposalId);
    }
  }

  String get databasePath => db.path;

  /// Returns on-disk SQLite size including WAL/SHM sidecars when present.
  int databaseFileBytes() {
    final path = db.path;
    if (path.isEmpty || path == ':memory:') return 0;
    var total = 0;
    for (final candidate in [path, '$path-wal', '$path-shm']) {
      try {
        final f = File(candidate);
        if (f.existsSync()) total += f.lengthSync();
      } catch (_) {
        // Ignore unreadable or transient sidecar files.
      }
    }
    return total;
  }

  /// Read-only preview comparing [snapshot] against current DB state using the
  /// exact deduplication and ID-conflict rules of [importSnapshot].
  Future<BackupDbStats> inspectImportPreview(ExportSnapshot snapshot) async {
    final existingEntryRows = await db.rawQuery(
      'SELECT id, occurred_at, kind, summary, deleted_at FROM entries',
    );
    final existingEntryKeys = <String>{};
    var existingActiveEntries = 0;
    var existingTrash = 0;
    for (final row in existingEntryRows) {
      final key = '${row['occurred_at']}|${row['kind']}|${row['summary']}';
      existingEntryKeys.add(key);
      if (row['deleted_at'] == null) {
        existingActiveEntries++;
      } else {
        existingTrash++;
      }
    }

    var dupEntries = 0;
    var dupTrash = 0;
    for (final e in snapshot.entries) {
      final kind = EntryKinds.all.contains(e.kind) ? e.kind : EntryKinds.note;
      final key = '${e.occurredAt}|$kind|${e.summary}';
      if (!existingEntryKeys.add(key)) {
        dupEntries++;
      }
    }
    for (final t in snapshot.trashEntries) {
      final kind = EntryKinds.all.contains(t.kind) ? t.kind : EntryKinds.note;
      final key = '${t.occurredAt}|$kind|${t.summary}';
      if (!existingEntryKeys.add(key)) {
        dupTrash++;
      }
    }

    final existingMsgRows =
        await db.rawQuery('SELECT created_at, role, content FROM messages');
    final existingMsgKeys = <String>{
      for (final row in existingMsgRows)
        '${row['created_at']}|${row['role']}|${row['content']}',
    };
    var dupMessages = 0;
    for (final m in snapshot.messages) {
      final role = m.role == 'assistant' ? 'assistant' : 'user';
      final createdAt = m.createdAt.trim();
      final key = '$createdAt|$role|${m.content}';
      if (createdAt.isNotEmpty && !existingMsgKeys.add(key)) {
        dupMessages++;
      }
    }

    final existingFoodRows = await db.rawQuery(
      'SELECT id, name, brand_or_spec, portion, kcal, protein, carbs, fat, '
      'protein_known, carbs_known, fat_known, source, note, updated_at FROM calibrated_foods',
    );
    final existingFoodsById = <String, CalibratedFood>{};
    final existingFoodsByKey = <String, CalibratedFood>{};
    for (final r in existingFoodRows) {
      final f = CalibratedFood.fromJson(r);
      if (f.id.isNotEmpty) existingFoodsById[f.id] = f;
      if (f.name.isNotEmpty) existingFoodsByKey[f.normalizedKey] = f;
    }
    var dupFoods = 0;
    var foodIdConflicts = 0;
    for (final incoming in snapshot.calibratedFoods) {
      if (incoming.name.trim().isEmpty) continue;
      final rawId = incoming.id.trim();
      final sameKeyMatch = existingFoodsByKey[incoming.normalizedKey];
      final sameIdMatch = rawId.isNotEmpty ? existingFoodsById[rawId] : null;
      if (sameKeyMatch != null) {
        if (sameKeyMatch.updatedAt.compareTo(incoming.updatedAt) >= 0) {
          dupFoods++;
        }
        continue;
      }
      if (sameIdMatch != null) {
        foodIdConflicts++;
      }
      if (rawId.isNotEmpty) existingFoodsById[rawId] = incoming;
      existingFoodsByKey[incoming.normalizedKey] = incoming;
    }

    final existingMealRows = await db.rawQuery(
      'SELECT id, name, meal_slot, items_json, default_kcal, note, '
      'use_count, last_used_at, created_at, updated_at FROM saved_meals',
    );
    final existingMealIds = <String>{};
    final existingMealSigs = <String>{};
    for (final r in existingMealRows) {
      final m = SavedMeal.fromJson(r);
      if (m.id.isNotEmpty) existingMealIds.add(m.id);
      existingMealSigs.add(m.contentSignature);
    }
    var dupMeals = 0;
    var mealIdConflicts = 0;
    for (final incoming in snapshot.savedMeals) {
      if (incoming.name.trim().isEmpty) continue;
      final sig = incoming.contentSignature;
      final rawId = incoming.id.trim();
      if (!existingMealSigs.add(sig)) {
        dupMeals++;
        continue;
      }
      if (rawId.isNotEmpty && existingMealIds.contains(rawId)) {
        mealIdConflicts++;
      }
      if (rawId.isNotEmpty) existingMealIds.add(rawId);
    }

    return BackupDbStats(
      duplicateEntryCount: dupEntries,
      duplicateTrashCount: dupTrash,
      duplicateMessageCount: dupMessages,
      duplicateSavedMealCount: dupMeals,
      savedMealIdConflictCount: mealIdConflicts,
      duplicateCalibratedFoodCount: dupFoods,
      calibratedFoodIdConflictCount: foodIdConflicts,
      existingActiveEntryCount: existingActiveEntries,
      existingTrashCount: existingTrash,
      existingMessageCount: existingMsgRows.length,
      existingSavedMealCount: existingMealRows.length,
      existingCalibratedFoodCount: existingFoodRows.length,
    );
  }

  Future<ExportSnapshot> exportSnapshot({bool includeAiConfig = false}) async {
    final profile = await getProfile();
    final entries = await getEntries(limit: 100000);
    final trash = await getDeletedEntries(limit: 100000);
    final messages = await getMessages(limit: 100000);
    final bodyTags = await getAllBodyTags();
    final bodyTagOptions = await getBodyTagOptions();
    final dailyWeather = await getAllDailyWeather();
    final calibratedFoods = await listCalibratedFoods();
    final savedMeals = await listSavedMeals();
    final closedDietDays = await getClosedDietDays();
    final aiConfig = includeAiConfig ? await getAiConfig() : null;
    final now = DateTime.now();
    final exportedAt = '${_fmtDate(now)}T${now.hour.toString().padLeft(2, '0')}:'
        '${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';

    return ExportSnapshot(
      exportedAt: exportedAt,
      profile: profile,
      entries: entries,
      trashEntries: trash,
      messages: messages,
      bodyTags: bodyTags,
      bodyTagOptions: bodyTagOptions,
      dailyWeather: dailyWeather,
      calibratedFoods: calibratedFoods,
      savedMeals: savedMeals,
      closedDietDays: closedDietDays,
      aiConfig: aiConfig,
    );
  }

  Future<ImportResult> importSnapshot(
    ExportSnapshot snapshot, {
    bool replaceExisting = false,
    int importedMediaFiles = 0,
    Future<int> Function()? beforeCommit,
  }) async {
    var importedEntries = 0;
    var importedTrash = 0;
    var importedMessages = 0;
    var skipped = 0;
    var profileRestored = false;
    var aiConfigImported = false;
    var importedAiProviders = 0;
    var resolvedMediaFiles = importedMediaFiles;

    await _runSettingsWrite(() async {
      await db.transaction((txn) async {
        Future<String?> txnGetSetting(String key) async {
          final rows = await txn.query(
            'settings',
            columns: ['value'],
            where: 'key = ?',
            whereArgs: [key],
            limit: 1,
          );
          if (rows.isEmpty) return null;
          return rows.first['value']?.toString();
        }

        Future<void> txnSetSetting(String key, String value) async {
          await txn.insert(
            'settings',
            {'key': key, 'value': value},
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }

        final currentProfile = await txnGetSetting('profile');
        if (replaceExisting || currentProfile == null || currentProfile.trim().isEmpty) {
          await txnSetSetting('profile', jsonEncode(snapshot.profile.toJson()));
          profileRestored = true;
        }

        if (replaceExisting) {
          final cleanTags = <String, List<String>>{};
          for (final entry in snapshot.bodyTags.entries) {
            final date = entry.key.trim();
            final list = entry.value.map((e) => e.trim()).where((e) => e.isNotEmpty).toSet().toList();
            if (date.isNotEmpty && list.isNotEmpty) cleanTags[date] = list;
          }
          await txnSetSetting('body_tags', jsonEncode(cleanTags));
        } else if (snapshot.bodyTags.isNotEmpty) {
          final rawTags = await txnGetSetting('body_tags');
          final merged = <String, List<String>>{};
          if (rawTags != null && rawTags.trim().isNotEmpty) {
            try {
              final decoded = jsonDecode(rawTags);
              if (decoded is Map) {
                for (final entry in decoded.entries) {
                  if (entry.value is List) {
                    merged[entry.key.toString().trim()] =
                        (entry.value as List).map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList();
                  }
                }
              }
            } catch (_) {}
          }
          for (final entry in snapshot.bodyTags.entries) {
            final combined = {...(merged[entry.key] ?? const <String>[]), ...entry.value}.toList();
            if (combined.isNotEmpty) merged[entry.key] = combined;
          }
          await txnSetSetting('body_tags', jsonEncode(merged));
        }

        if (replaceExisting) {
          if (snapshot.bodyTagOptions.isNotEmpty) {
            final cleanOpts = <String>[];
            final seen = <String>{};
            for (final item in snapshot.bodyTagOptions) {
              final t = item.trim();
              if (t.isNotEmpty && seen.add(t)) cleanOpts.add(t);
            }
            await txnSetSetting('body_tag_options', jsonEncode(cleanOpts));
          } else {
            await txn.delete('settings', where: 'key = ?', whereArgs: ['body_tag_options']);
          }
        } else if (snapshot.bodyTagOptions.isNotEmpty) {
          final rawOpts = await txnGetSetting('body_tag_options');
          final mergedOpts = <String>[];
          final seen = <String>{};
          if (rawOpts != null && rawOpts.trim().isNotEmpty) {
            try {
              final decoded = jsonDecode(rawOpts);
              if (decoded is List) {
                for (final item in decoded) {
                  final t = item.toString().trim();
                  if (t.isNotEmpty && seen.add(t)) mergedOpts.add(t);
                }
              }
            } catch (_) {}
          } else {
            for (final t in kBodyStateTags) {
              if (seen.add(t)) mergedOpts.add(t);
            }
          }
          for (final item in snapshot.bodyTagOptions) {
            final t = item.trim();
            if (t.isNotEmpty && seen.add(t)) mergedOpts.add(t);
          }
          await txnSetSetting('body_tag_options', jsonEncode(mergedOpts));
        }

        if (replaceExisting) {
          await txn.delete('entries');
          await txn.delete('messages');
          await txn.delete('daily_weather');
          await txn.delete('calibrated_foods');
          await txn.delete('saved_meals');
        }

        if (snapshot.calibratedFoods.isNotEmpty) {
          final existingFoodsById = <String, CalibratedFood>{};
          final existingFoodsByKey = <String, CalibratedFood>{};
          if (!replaceExisting) {
            final rows = await txn.rawQuery(
              'SELECT id, name, brand_or_spec, portion, kcal, protein, carbs, fat, '
              'protein_known, carbs_known, fat_known, source, note, updated_at FROM calibrated_foods',
            );
            for (final r in rows) {
              final f = CalibratedFood.fromJson(r);
              if (f.id.isNotEmpty) existingFoodsById[f.id] = f;
              if (f.name.isNotEmpty) existingFoodsByKey[f.normalizedKey] = f;
            }
          }
          for (final incoming in snapshot.calibratedFoods) {
            if (incoming.name.trim().isEmpty) continue;
            final rawId = incoming.id.trim();
            final targetId = rawId.isNotEmpty ? rawId : _newUuid();
            final sameKeyMatch = existingFoodsByKey[incoming.normalizedKey];
            final sameIdMatch = existingFoodsById[targetId];
            if (!replaceExisting) {
              if (sameKeyMatch != null) {
                if (sameKeyMatch.updatedAt.compareTo(incoming.updatedAt) >= 0) {
                  skipped++;
                  continue;
                }
              } else if (sameIdMatch != null) {
                // ID collision with a different food/brand/spec: keep both by allocating a new ID.
                final resolvedId = _newUuid();
                final newRow = {
                  'id': resolvedId,
                  'name': incoming.name.trim(),
                  'brand_or_spec': incoming.brandOrSpec.trim(),
                  'portion': incoming.portion.trim().isEmpty ? '1份' : incoming.portion.trim(),
                  'kcal': incoming.kcal,
                  'protein': incoming.proteinKnown ? incoming.protein : 0,
                  'carbs': incoming.carbsKnown ? incoming.carbs : 0,
                  'fat': incoming.fatKnown ? incoming.fat : 0,
                  'protein_known': incoming.proteinKnown ? 1 : 0,
                  'carbs_known': incoming.carbsKnown ? 1 : 0,
                  'fat_known': incoming.fatKnown ? 1 : 0,
                  'source': FoodSourceLabels.normalize(
                    incoming.source,
                    fallback: FoodSourceLabels.personalCalibration,
                  ),
                  'note': incoming.note.trim(),
                  'updated_at': incoming.updatedAt.isNotEmpty
                      ? incoming.updatedAt
                      : DateTime.now().toIso8601String(),
                };
                await txn.insert('calibrated_foods', newRow);
                final stored = CalibratedFood.fromJson(newRow);
                existingFoodsById[resolvedId] = stored;
                existingFoodsByKey[stored.normalizedKey] = stored;
                continue;
              }
            }
            final finalId = sameKeyMatch?.id ?? targetId;
            final row = {
              'id': finalId,
              'name': incoming.name.trim(),
              'brand_or_spec': incoming.brandOrSpec.trim(),
              'portion': incoming.portion.trim().isEmpty ? '1份' : incoming.portion.trim(),
              'kcal': incoming.kcal,
              'protein': incoming.proteinKnown ? incoming.protein : 0,
              'carbs': incoming.carbsKnown ? incoming.carbs : 0,
              'fat': incoming.fatKnown ? incoming.fat : 0,
              'protein_known': incoming.proteinKnown ? 1 : 0,
              'carbs_known': incoming.carbsKnown ? 1 : 0,
              'fat_known': incoming.fatKnown ? 1 : 0,
              'source': FoodSourceLabels.normalize(
                incoming.source,
                fallback: FoodSourceLabels.personalCalibration,
              ),
              'note': incoming.note.trim(),
              'updated_at': incoming.updatedAt.isNotEmpty
                  ? incoming.updatedAt
                  : DateTime.now().toIso8601String(),
            };
            await txn.insert(
              'calibrated_foods',
              row,
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
            final stored = CalibratedFood.fromJson(row);
            existingFoodsById[finalId] = stored;
            existingFoodsByKey[stored.normalizedKey] = stored;
          }
        }

        if (snapshot.savedMeals.isNotEmpty) {
          final existingMealsById = <String, SavedMeal>{};
          final existingMealSigs = <String>{};
          if (!replaceExisting) {
            final rows = await txn.rawQuery(
              'SELECT id, name, meal_slot, items_json, default_kcal, note, '
              'use_count, last_used_at, created_at, updated_at FROM saved_meals',
            );
            for (final r in rows) {
              final m = SavedMeal.fromJson(r);
              if (m.id.isNotEmpty) existingMealsById[m.id] = m;
              existingMealSigs.add(m.contentSignature);
            }
          }
          for (final incoming in snapshot.savedMeals) {
            if (incoming.name.trim().isEmpty) continue;
            final sig = incoming.contentSignature;
            final rawId = incoming.id.trim();
            var finalId = rawId.isNotEmpty ? rawId : _newUuid();
            if (!replaceExisting) {
              if (existingMealSigs.contains(sig)) {
                skipped++;
                continue;
              }
              if (existingMealsById.containsKey(finalId)) {
                // ID conflict with different template content: preserve both with a new ID.
                finalId = _newUuid();
              }
            }
            final nowIso = DateTime.now().toIso8601String();
            final row = {
              'id': finalId,
              'name': incoming.name.trim(),
              'meal_slot': MealSlots.normalize(incoming.mealSlot),
              'items_json': jsonEncode(incoming.items.map((e) => e.toJson()).toList()),
              'default_kcal': incoming.defaultKcal,
              'note': incoming.note.trim(),
              'use_count': incoming.useCount,
              'last_used_at': incoming.lastUsedAt,
              'created_at': incoming.createdAt.isNotEmpty ? incoming.createdAt : nowIso,
              'updated_at': incoming.updatedAt.isNotEmpty ? incoming.updatedAt : nowIso,
            };
            await txn.insert(
              'saved_meals',
              row,
              conflictAlgorithm: ConflictAlgorithm.replace,
            );
            existingMealsById[finalId] = SavedMeal.fromJson(row);
            existingMealSigs.add(sig);
          }
        }

        if (snapshot.dailyWeather.isNotEmpty) {
          for (final w in snapshot.dailyWeather.values) {
            final cleanDate = w.date.trim();
            if (cleanDate.isEmpty) continue;
            await txn.insert(
              'daily_weather',
              {
                'date': cleanDate,
                'wmo_code': w.wmoCode,
                'condition': w.condition,
                'label': w.label,
                'temp_min': w.tempMin,
                'temp_max': w.tempMax,
                'temp_current': w.tempCurrent,
                'is_manual': w.isManual ? 1 : 0,
                'updated_at': w.updatedAt.isNotEmpty
                    ? w.updatedAt
                    : DateTime.now().toIso8601String(),
              },
              conflictAlgorithm: replaceExisting
                  ? ConflictAlgorithm.replace
                  : ConflictAlgorithm.ignore,
            );
          }
        }

      final existingLocalClosed = await _readDateSetTxn(txn, _closedDietDaysKey);
      final existingLocalReopened = await _readDateSetTxn(txn, _reopenedDietDaysKey);
      final existingLocalDietDates = <String>{};
      final existingEntryKeys = <String, int>{};
      if (!replaceExisting) {
        final existingRows = await txn.rawQuery(
          'SELECT id, occurred_date, occurred_at, kind, status, summary, deleted_at FROM entries',
        );
        for (final row in existingRows) {
          final key = '${row['occurred_at']}|${row['kind']}|${row['summary']}';
          existingEntryKeys.putIfAbsent(key, () => (row['id'] as num).toInt());
          if (row['deleted_at'] == null) {
            final rKind = (row['kind'] ?? '').toString();
            final rStatus = (row['status'] ?? '').toString();
            if (entryAffectsDiet(rKind, rStatus)) {
              existingLocalDietDates.add((row['occurred_date'] ?? '').toString());
            }
          }
        }
      }

      final idMap = <int, int>{};
      final changedDietDates = <String>{};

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
        if (!isDeleted && entryAffectsDiet(kind, status)) {
          changedDietDates.add(e.occurredDate);
        }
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

      if (replaceExisting) {
        await _writeDateSetTxn(txn, _closedDietDaysKey, snapshot.closedDietDays);
        await _writeDateSetTxn(txn, _reopenedDietDaysKey, const <String>{});
      } else {
        final nextClosed = Set<String>.from(existingLocalClosed);
        final nextReopened = Set<String>.from(existingLocalReopened);
        // Any date whose existing local diet changed must be reopened.
        for (final date in changedDietDates) {
          if (existingLocalDietDates.contains(date)) {
            if (nextClosed.remove(date)) {
              nextReopened.add(date);
            }
          }
        }
        // Preserve closed status only for dates brought in without prior local diet.
        for (final date in snapshot.closedDietDays) {
          if (!existingLocalDietDates.contains(date)) {
            nextClosed.add(date);
          }
        }
        await _writeDateSetTxn(txn, _closedDietDaysKey, nextClosed);
        await _writeDateSetTxn(txn, _reopenedDietDaysKey, nextReopened);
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
            .map((oldId) => idMap[oldId])
            .whereType<int>()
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
      if (snapshot.aiConfig != null) {
        final aiRes = await _importAiConfigWithIo(
          snapshot.aiConfig!,
          replaceExisting: replaceExisting,
          readSetting: txnGetSetting,
          writeSetting: txnSetSetting,
        );
        aiConfigImported = aiRes.imported;
        importedAiProviders = aiRes.addedProviders;
      }
      if (beforeCommit != null) {
        resolvedMediaFiles = await beforeCommit();
      }
      });
    });

    return ImportResult(
      mode: replaceExisting ? 'replace' : 'merge',
      importedEntries: importedEntries,
      importedTrash: importedTrash,
      importedMessages: importedMessages,
      importedMediaFiles: resolvedMediaFiles,
      skippedDuplicates: skipped,
      profileRestored: profileRestored,
      aiConfigImported: aiConfigImported,
      importedAiProviders: importedAiProviders,
    );
  }

  Future<({bool imported, int addedProviders})> _importAiConfigWithIo(
    AiConfig incoming, {
    required bool replaceExisting,
    required Future<String?> Function(String key) readSetting,
    required Future<void> Function(String key, String value) writeSetting,
  }) async {
    AiConfig local = const AiConfig();
    final rawLocal = await readSetting('ai');
    if (rawLocal != null && rawLocal.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawLocal);
        if (decoded is Map) {
          local = AiConfig.fromJson(Map<String, dynamic>.from(decoded));
        }
      } catch (_) {}
    }
    final localEmpty = local.apiKey.trim().isEmpty &&
        local.providerKeys.isEmpty &&
        local.customProviders.isEmpty;

    if (replaceExisting || localEmpty) {
      await writeSetting('ai', jsonEncode(incoming.toJson()));
      final count = incoming.customProviders.length +
          (incoming.resolveRoute(false).apiKey.trim().isNotEmpty ? 1 : 0);
      return (imported: true, addedProviders: count);
    }

    final mergedKeys = Map<String, String>.from(local.providerKeys);
    final mergedCustom = List<AiPreset>.from(local.customProviders);

    final usedTitles = <String>{
      for (final p in kAiPresets)
        if (!local.hiddenPresetIds.contains(p.id)) p.title.trim(),
      for (final p in local.customProviders) p.title.trim(),
    };

    final localSignatures = <String>{
      for (final p in local.customProviders)
        '${AiConfig.normalizeEndpoint(p.baseUrl)}|${p.model.trim()}',
      if (local.resolveRoute(false).apiKey.trim().isNotEmpty)
        '${AiConfig.normalizeEndpoint(local.baseUrl)}|${local.model.trim()}',
      for (final p in kAiPresets)
        if (!local.hiddenPresetIds.contains(p.id) &&
            local.keyForPreset(p).isNotEmpty)
          '${AiConfig.normalizeEndpoint(p.baseUrl)}|${p.model.trim()}',
    };

    String allocateTitle(String rawTitle, {required String signature}) {
      final base = rawTitle.trim().isEmpty ? '导入配置' : rawTitle.trim();
      final conflict = usedTitles.contains(base) || localSignatures.contains(signature);
      if (!conflict) {
        usedTitles.add(base);
        return base;
      }
      var suffix = 2;
      while (usedTitles.contains('$base $suffix')) {
        suffix++;
      }
      final next = '$base $suffix';
      usedTitles.add(next);
      return next;
    }

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    var seq = 0;
    var addedProviders = 0;

    for (final p in incoming.customProviders) {
      final norm = AiConfig.normalizeEndpoint(p.baseUrl);
      final key = incoming.keyForPreset(p);
      final sig = '$norm|${p.model.trim()}';
      final title = allocateTitle(p.title, signature: sig);
      final newId = 'custom_import_${nowMs}_${seq++}';
      mergedCustom.add(
        AiPreset(
          id: newId,
          title: title,
          baseUrl: p.baseUrl,
          model: p.model,
          visionBaseUrl: p.visionBaseUrl,
          visionModel: p.visionModel,
          note: p.note.trim().isNotEmpty ? p.note : '导入配置',
          apiKey: key,
        ),
      );
      if (key.isNotEmpty) {
        mergedKeys[AiConfig.keySlotForProviderId(newId)] = key;
      }
      localSignatures.add(sig);
      addedProviders++;
    }

    final activeNorm = AiConfig.normalizeEndpoint(incoming.baseUrl);
    final activeKey = incoming.resolveRoute(false).apiKey.trim();
    final activeModel = incoming.model.trim();
    final activeSig = '$activeNorm|$activeModel';
    final alreadyInIncomingCustom = incoming.customProviders.any((p) {
      final pNorm = AiConfig.normalizeEndpoint(p.baseUrl);
      final pKey = incoming.keyForPreset(p);
      return pNorm == activeNorm && p.model.trim() == activeModel && pKey == activeKey;
    });

    if (!alreadyInIncomingCustom && activeNorm.isNotEmpty && activeModel.isNotEmpty && activeKey.isNotEmpty) {
      final matchingDefault = kAiPresets
          .where((p) =>
              AiConfig.normalizeEndpoint(p.baseUrl) == activeNorm && p.model.trim() == activeModel)
          .firstOrNull;
      final existingKeyEmpty = matchingDefault != null
          ? local.keyForPreset(matchingDefault).isEmpty &&
              (mergedKeys[AiConfig.keySlotForProviderId(matchingDefault.id)] ?? '').trim().isEmpty
          : (mergedKeys[activeNorm] ?? '').trim().isEmpty;

      if (matchingDefault != null &&
          !local.hiddenPresetIds.contains(matchingDefault.id) &&
          existingKeyEmpty &&
          !localSignatures.contains(activeSig)) {
        mergedKeys[AiConfig.keySlotForProviderId(matchingDefault.id)] = activeKey;
        localSignatures.add(activeSig);
        addedProviders++;
      } else {
        final baseTitle = matchingDefault?.title ??
            '${Uri.tryParse(incoming.baseUrl)?.host.isNotEmpty == true ? Uri.parse(incoming.baseUrl).host : '导入端点'} · $activeModel';
        final title = allocateTitle(baseTitle, signature: activeSig);
        final newId = 'custom_import_${nowMs}_${seq++}';
        mergedCustom.add(
          AiPreset(
            id: newId,
            title: title,
            baseUrl: incoming.baseUrl.trim(),
            model: activeModel,
            visionBaseUrl: incoming.visionBaseUrl.trim(),
            visionModel: incoming.visionModel.trim(),
            note: '导入配置',
            apiKey: activeKey,
          ),
        );
        mergedKeys[AiConfig.keySlotForProviderId(newId)] = activeKey;
        localSignatures.add(activeSig);
        addedProviders++;
      }
    }

    for (final kv in incoming.providerKeys.entries) {
      final rawKey = kv.key.trim();
      final key = kv.value.trim();
      if (rawKey.isEmpty || key.isEmpty) continue;
      if (AiConfig.isProviderIdKey(rawKey)) {
        // Already imported custom provider keys above; only copy default preset id slots
        // when empty locally so two providers sharing a URL stay isolated.
        final presetId = rawKey.substring(AiConfig.providerIdKeyPrefix.length);
        final isDefaultPreset = kAiPresets.any((p) => p.id == presetId);
        if (isDefaultPreset && (mergedKeys[rawKey] ?? '').trim().isEmpty) {
          mergedKeys[rawKey] = key;
          addedProviders++;
        }
        continue;
      }
      final norm = AiConfig.normalizeEndpoint(rawKey);
      if (norm.isEmpty) continue;
      if ((mergedKeys[norm] ?? '').trim().isEmpty) {
        mergedKeys[norm] = key;
        addedProviders++;
        continue;
      }
      final alreadyCaptured = mergedCustom.any(
            (p) => AiConfig.normalizeEndpoint(p.baseUrl) == norm && p.apiKey.trim() == key,
          ) ||
          mergedKeys[norm] == key;
      if (alreadyCaptured) continue;

      final matchingDefault =
          kAiPresets.where((p) => AiConfig.normalizeEndpoint(p.baseUrl) == norm).firstOrNull;
      if (matchingDefault != null) {
        final sig = '$norm|${matchingDefault.model}';
        final title = allocateTitle(matchingDefault.title, signature: sig);
        mergedCustom.add(
          AiPreset(
            id: 'custom_import_${nowMs}_${seq++}',
            title: title,
            baseUrl: matchingDefault.baseUrl,
            model: matchingDefault.model,
            visionBaseUrl: matchingDefault.visionBaseUrl,
            visionModel: matchingDefault.visionModel,
            note: '导入配置',
            apiKey: key,
          ),
        );
        localSignatures.add(sig);
        addedProviders++;
      }
    }

    await writeSetting(
      'ai',
      jsonEncode(
        AiConfig(
          baseUrl: local.baseUrl,
          apiKey: local.apiKey,
          model: local.model,
          visionBaseUrl: local.visionBaseUrl,
          visionApiKey: local.visionApiKey,
          visionModel: local.visionModel,
          providerKeys: mergedKeys,
          customProviders: mergedCustom,
          hiddenPresetIds: local.hiddenPresetIds,
        ).toJson(),
      ),
    );
    return (imported: true, addedProviders: addedProviders);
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
