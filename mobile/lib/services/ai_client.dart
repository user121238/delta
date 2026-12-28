import 'dart:convert';
import 'package:http/http.dart' as http;
import '../models/delta_models.dart';
import '../data/app_db.dart';
import 'local_review_service.dart';

class ExtractedEntry {
  final String occurredDate;
  final String kind;
  final String summary;
  final String aiComment;
  final Map<String, dynamic> payload;
  final List<int> mediaIndexes;
  final String? occurredTime;
  final int? replaceEntryId;
  final List<String> mediaUrls;

  const ExtractedEntry({
    required this.occurredDate,
    required this.kind,
    required this.summary,
    required this.aiComment,
    required this.payload,
    required this.mediaIndexes,
    this.occurredTime,
    this.replaceEntryId,
    this.mediaUrls = const [],
  });
}

class AiParseResult {
  final String reply;
  final List<ExtractedEntry> entries;
  final List<int> restoreIds;
  final List<int> deleteIds;
  final Map<String, dynamic>? goalUpdates;

  const AiParseResult({
    required this.reply,
    required this.entries,
    required this.restoreIds,
    required this.deleteIds,
    this.goalUpdates,
  });

  bool get hasMutatingActions =>
      entries.length >= 2 ||
      restoreIds.isNotEmpty ||
      deleteIds.isNotEmpty ||
      (goalUpdates != null && goalUpdates!.isNotEmpty) ||
      entries.any((e) => e.replaceEntryId != null && e.replaceEntryId! > 0);
}

class AiClient {
  AiClient._();

  static const String nextMealPromptMarker = '[NEXT_MEAL_RECOMMEND]';
  static const String nutritionGapPromptMarker = '[NUTRITION_GAP_CHECK]';

  static String mealSlotForHour(int hour) {
    if (hour >= 5 && hour < 11) return '早餐';
    if (hour >= 11 && hour < 14) return '午餐';
    if (hour >= 14 && hour < 17) return '下午加餐';
    if (hour >= 17 && hour < 21) return '晚餐';
    return '宵夜';
  }

  static String buildNextMealPrompt({
    required int hour,
    required DailySummary? summary,
    required UserProfile profile,
    required List<String> todayTags,
    required DailyWeather? todayWeather,
    String? solarTermName,
  }) {
    final slot = mealSlotForHour(hour);
    final energy = summary?.resolveEnergy(profile);
    final remainingText = energy == null || !energy.hasConfirmedMeal
        ? '未确定（尚无已确认饮食；已记小计 0 kcal）'
        : energy.hasUnknownMealEnergy
            ? '未确定（已记小计 ${_formatCommaInt(energy.intakeKcal)} kcal，热量待补充）'
            : energy.remainingKcal == null
                ? '未确定（已记小计 ${_formatCommaInt(energy.intakeKcal)} kcal，预算待确认）'
                : energy.remainingKcal! < 0
                    ? '超出 ${_formatCommaInt(energy.remainingKcal!.abs())} kcal（按已记内容估算）'
                    : '${energy.remainingKcal} kcal（按已记内容估算）';
    final budgetText = energy?.effectiveBudgetKcal == null
        ? '待确认'
        : '${_formatCommaInt(energy!.effectiveBudgetKcal!)} kcal'
            '${energy.baseBudgetKcal != null && energy.exerciseBonusKcal != null ? '（基础 ${energy.baseBudgetKcal} + 运动加成 ${energy.exerciseBonusKcal}；按当前设置回算）' : ''}';
    final pGoal = profile.confirmedProteinGoalG;
    final cGoal = profile.confirmedCarbsGoalG;
    final fGoal = profile.confirmedFatGoalG;
    final hasMacroGap = pGoal != null && cGoal != null && fGoal != null;
    String gapText(int goal, double value, bool hasKnown, bool hasUnknown) {
      if (!hasKnown || hasUnknown) return '待补充';
      return '${(goal - value).round()}g';
    }
    final macroGapLine = hasMacroGap
        ? '- 营养缺口：蛋白 ${gapText(pGoal, summary?.proteinG ?? 0, summary?.hasAnyKnownProtein ?? false, summary?.hasUnknownProtein ?? false)} / '
            '碳水 ${gapText(cGoal, summary?.carbsG ?? 0, summary?.hasAnyKnownCarbs ?? false, summary?.hasUnknownCarbs ?? false)} / '
            '脂肪 ${gapText(fGoal, summary?.fatG ?? 0, summary?.hasAnyKnownFat ?? false, summary?.hasUnknownFat ?? false)}'
        : '- 营养目标待确认，暂不计算营养缺口';
    final parts = <String>[
      '$nextMealPromptMarker 请根据我当前的实时状态推荐「$slot」方案：',
      '- 今日剩余热量额度：$remainingText（运动折算 ${(profile.exerciseBonusRatio * 100).round()}%）',
      if (energy != null && energy.hasConfirmedMeal)
        '- 已记小计 ${_formatCommaInt(energy.intakeKcal)} kcal（按已记内容估算）',
      '- 今日有效预算 $budgetText',
      macroGapLine,
      if (profile.preferences.trim().isNotEmpty) '- 个人偏好：${profile.preferences.trim()}',
      if (todayTags.isNotEmpty) '- 今日身体状态：${todayTags.join('、')}${todayTags.contains('高钠') ? '（注意清淡控钠）' : ''}',
      if (todayWeather != null)
        '- 今日天气：${todayWeather.displayText}${todayWeather.condition == WeatherConditions.cold ? '（降温偏冷，优先推荐热汤暖食）' : ''}',
      if (solarTermName != null && solarTermName.isNotEmpty) '- 今日节气：$solarTermName',
      '请给出 2~3 个具体、好买好做的方案，每项标明估算热量和蛋白质克数，直接给结论、零废话。不要新建 entries 记录。',
    ];
    return parts.join('\n');
  }

  static String buildNutritionGapPrompt({
    required DailySummary? summary,
    required UserProfile profile,
  }) {
    final energy = summary?.resolveEnergy(profile);
    final remainingText = energy == null || !energy.hasConfirmedMeal
        ? '未确定（尚无已确认饮食）'
        : energy.hasUnknownMealEnergy
            ? '未确定（已记小计 ${_formatCommaInt(energy.intakeKcal)} kcal，热量待补充）'
            : energy.remainingKcal == null
                ? '未确定（预算待确认）'
                : energy.remainingKcal! < 0
                    ? '超出 ${_formatCommaInt(energy.remainingKcal!.abs())} kcal（按已记内容估算）'
                    : '${energy.remainingKcal} kcal（按已记内容估算）';
    final pDone = summary?.proteinText ?? '未记录';
    final cDone = summary?.carbsText ?? '未记录';
    final fDone = summary?.fatText ?? '未记录';
    final pGoal = profile.confirmedProteinGoalG;
    final cGoal = profile.confirmedCarbsGoalG;
    final fGoal = profile.confirmedFatGoalG;
    final macroText = (pGoal != null && cGoal != null && fGoal != null)
        ? '蛋白 $pDone/${pGoal}g，碳水 $cDone/${cGoal}g，脂肪 $fDone/${fGoal}g'
        : '已记蛋白 $pDone，碳水 $cDone，脂肪 $fDone（目标待确认）';
    return '$nutritionGapPromptMarker 请结合我今日已记小计与目标：剩余额度：$remainingText，'
        '$macroText，简炼指出今天最该补/该控什么，不要新建 entries 记录。';
  }

  static final http.Client _httpClient = http.Client();

  static Future<({int latencyMs, String detail})> testConnection({
    required String baseUrl,
    required String apiKey,
    required String model,
    http.Client? client,
  }) async {
    final cleanUrl = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    final cleanKey = apiKey.trim();
    final cleanModel = model.trim();
    if (cleanUrl.isEmpty || (!cleanUrl.startsWith('http://') && !cleanUrl.startsWith('https://'))) {
      throw const FormatException('请填写以 http:// 或 https:// 开头的 BaseURL');
    }
    if (cleanKey.isEmpty) {
      throw const FormatException('请先填写 API Key');
    }
    if (cleanModel.isEmpty) {
      throw const FormatException('请先填写模型 ID');
    }

    final endpoint = cleanUrl.toLowerCase().endsWith('/chat/completions')
        ? cleanUrl
        : '$cleanUrl/chat/completions';
    final uri = Uri.tryParse(endpoint);
    if (uri == null || uri.host.isEmpty) {
      throw const FormatException('BaseURL 格式无效');
    }

    final sw = Stopwatch()..start();
    final resp = await (client ?? _httpClient)
        .post(
          uri,
          headers: {
            'Authorization': 'Bearer $cleanKey',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'model': cleanModel,
            'messages': const [
              {'role': 'user', 'content': 'ping'},
            ],
            'max_tokens': 1,
            'temperature': 0,
          }),
        )
        .timeout(const Duration(seconds: 15));
    sw.stop();

    if (resp.statusCode == 401 || resp.statusCode == 403) {
      throw Exception('鉴权失败 (${resp.statusCode})，请检查 API Key');
    }
    if (resp.statusCode == 404) {
      throw Exception('端点或模型不存在 (404)');
    }
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('请求失败 (${resp.statusCode})');
    }

    return (
      latencyMs: sw.elapsedMilliseconds,
      detail: '连接正常 · ${sw.elapsedMilliseconds} ms',
    );
  }

  static const String _sharedDomainRules = '''
【营养与单位校准铁律（必须严格遵守）】
1. 体重单位统一为“斤”（1 公斤 = 2 斤）。绝不能把“0.3 斤”写成“0.3 公斤”；做减法（如 140.5 - 132 = 8.5 斤）必须算准。
2. 常见食物热量参考锚点（禁止严重低估）：
   - 1 个水煮蛋 ≈ 70 kcal（蛋白 6g）
   - 200ml 纯牛奶 ≈ 120 kcal（蛋白 6.5g）
   - 1 根甜玉米 ≈ 140–160 kcal
   - 100g 熟米饭 ≈ 116 kcal；150g 熟米饭 ≈ 175 kcal
   - 1 个油炸鸡腿（琵琶腿）≈ 220–260 kcal
   - 食堂炒青菜/土豆丝（含明油）≈ 100–200 kcal
   - 1 杯纯黑咖啡 ≈ 2 kcal
3. 回复风格：直接、务实、零废话。严禁出现“祝你有美好的一天”、“遵守交通规则”、“减脂是一个渐进的过程”等套话；结合用户当前摄入、运动和体重数据给具体结论与微调建议。
''';

  static const String _sharedEntrySchema = '''
【entries 数组元素结构（每条独立事件拆成一个对象；多张图对应多餐/多次运动时必须拆分，不能全塞进同一条）】
{
  "replace_entry_id": null,
  "occurred_date": "YYYY-MM-DD",
  "occurred_time": "HH:mm",
  "kind": "meal | workout | weight | note",
  "summary": "简短标题，如：早餐 · 2鸡蛋+玉米+牛奶 / 早高峰通勤骑行 / 晨重 140.5 斤",
  "ai_comment": "针对这一条的简短点评（1句话）",
  "media_indexes": [0],
  "media_urls": [],
  "payload": { }
}
说明：
- `replace_entry_id`（可选整数）：仅当用户明确要更正、替换或给 `[最近日志]` 中已有某条 `#id` 补绑图片时填写该 `#id`（将直接更新原记录而非制造重复条目！）。新增记录时省略或填 `null`。
- `occurred_time` 为 24 小时制 `HH:mm`（可选）：仅当用户或图片明确提到具体发生时间点或早/中/晚时段（如“昨晚不到12点睡”填 `23:45`、“中午12点吃面”填 `12:00`、“早上7点半称重”填 `07:30`）时填写；未提及具体时间时省略或留空。
- `media_indexes` 为本轮新上传图片编号数组（0 基，对应【图0】【图1】…）；不涉及新图填 `[]`。
- `media_urls`（可选字符串数组）：仅当用户要求将之前对话里发过的图片（见历史消息 `[附带历史图片 ...: /uploads/...]`）补充绑定到记录时，填入对应的 `/uploads/...` 路径；平时留空 `[]`。

【各 kind 的 payload 约定】
- meal: { "meal_type": "breakfast|lunch|dinner|snack", "kcal": 410, "protein_g": 20, "carbs_g": 45, "fat_g": 12, "is_high_sodium": false, "items": [{"name":"食物名","amount":"分量","kcal":140,"protein_g":6,"carbs_g":18,"fat_g":4}] }
  注意：若用户说明“两人份/双人份”，请在 items 和 kcal 中按单人份（÷2）估算并在 summary 注明。
- workout: { "workout_type": "cycling|strength|running|other", "title": "运动标题", "duration_min": 61, "distance_km": 13.2, "avg_hr": 155, "elevation_m": 47.2, "active_kcal": 405, "sets": [{"move":"深蹲","sets":5,"reps":20}] }
- weight: { "jin": 140.5, "kg": 70.25 }
- note: { "tags": ["sleep"|"soreness"|"route"|"mood"], "sleep_hours": 6.5, "bedtime": "00:30" }
''';

  static Future<AiParseResult> parseTimelineLog({
    required AiConfig config,
    required String snapshot,
    required String defaultDate,
    String? rawText,
    List<String> imageDataUrls = const [],
    String? voiceToneInstruction,
    void Function(String status)? onProgress,
    Duration timeout = const Duration(seconds: 90),
    http.Client? client,
  }) async {
    final prepared = await _prepareMultimodalInput(
      config,
      rawText,
      imageDataUrls,
      onProgress: onProgress,
      timeout: timeout,
      client: client,
    );
    final route = config.resolveRoute(prepared.remainingImages.isNotEmpty);
    if (route.apiKey.isEmpty) {
      throw StateError('未配置 AI API Key，请先在设置中填写（或改用“快捷手记”）。');
    }

    onProgress?.call('正在拆解记录与热量明细…');
    final toneBlock = (voiceToneInstruction != null && voiceToneInstruction.trim().isNotEmpty)
        ? '\n${voiceToneInstruction.trim()}\n'
        : '';
    final systemPrompt = '''
你是 Delta（个人减脂与生活时间线副驾驶）。
当前本地日期：$defaultDate。
$snapshot

$_sharedDomainRules$toneBlock

【任务】
把用户的输入（及图片内容）拆解为 1~N 条时间线日志，并给出简练的一句话总评。
如果用户提到“昨晚”“昨天”“今早”，请正确推算 occurred_date（YYYY-MM-DD）。

【输出格式：必须严格输出合法 JSON 对象，禁止包裹多余解释】
{
  "reply": "简练务实的一句话总评",
  "entries": [ ... ]
}

$_sharedEntrySchema
''';

    final userText = prepared.effectiveText.trim().isEmpty
        ? '请识别图片内容并拆解为时间线日志。'
        : prepared.effectiveText;

    final messages = [
      {'role': 'system', 'content': systemPrompt},
      _buildUserMessage(userText, prepared.remainingImages),
    ];

    final raw = await _callChatCompletions(
      baseUrl: route.baseUrl,
      apiKey: route.apiKey,
      model: route.model,
      messages: messages,
      wantJsonObject: prepared.remainingImages.isEmpty,
      timeout: timeout,
      client: client,
    );
    return _parseJsonResponse(raw, defaultDate, rawText, allowEmptyEntries: false);
  }

  /// Explains a deterministic local review report using strictly the filtered
  /// [payload] shown to the user in the preview sheet.
  static Future<String> explainLocalReview({
    required AiConfig config,
    required FilteredAiPayload payload,
    Duration timeout = const Duration(seconds: 60),
    http.Client? client,
  }) async {
    final route = config.resolveRoute(payload.imageDataUrls.isNotEmpty);
    if (route.apiKey.trim().isEmpty) {
      throw StateError('未配置 AI API Key，请先在设置中填写。');
    }
    return _callChatCompletions(
      baseUrl: route.baseUrl,
      apiKey: route.apiKey,
      model: route.model,
      messages: payload.buildRequestMessages(),
      wantJsonObject: false,
      timeout: timeout,
      client: client,
    );
  }

  /// Builds a previewable, idempotent [AiChangeProposal] from parsed AI output
  /// against fresh SQLite records. Never mutates the database.
  static Future<AiChangeProposal> buildChangeProposal({
    required AppDb db,
    required AiParseResult parsed,
    required String rawText,
    List<String> mediaUrls = const [],
    List<String>? allowedHistoryMedia,
    String? proposalId,
  }) async {
    final items = <AiChangeItem>[];
    final now = DateTime.now();
    final hasExplicitMapping = mediaUrls.isNotEmpty &&
        parsed.entries.any((item) =>
            item.mediaIndexes.any((idx) => idx >= 0 && idx < mediaUrls.length));

    for (var i = 0; i < parsed.entries.length; i++) {
      final entry = parsed.entries[i];
      List<String> entryMedia;
      if (mediaUrls.isNotEmpty) {
        entryMedia = hasExplicitMapping
            ? entry.mediaIndexes
                .where((idx) => idx >= 0 && idx < mediaUrls.length)
                .toSet()
                .map((idx) => mediaUrls[idx])
                .toList()
            : (i == 0 ? mediaUrls : const []);
      } else if (allowedHistoryMedia != null &&
          allowedHistoryMedia.isNotEmpty &&
          entry.mediaUrls.isNotEmpty) {
        final matched = <String>[];
        for (final cand in entry.mediaUrls) {
          for (final h in allowedHistoryMedia) {
            if (h.toLowerCase() == cand.toLowerCase() ||
                h.toLowerCase().endsWith(
                    '/${cand.replaceFirst(RegExp(r'^/+'), '').toLowerCase()}')) {
              if (!matched.contains(h)) matched.add(h);
              break;
            }
          }
        }
        entryMedia = matched;
      } else {
        entryMedia = const [];
      }

      final parsedTime = _tryParseTime(entry.occurredTime);
      final replaceId = entry.replaceEntryId;
      if (replaceId != null && replaceId > 0) {
        final found = await db.getEntryWithFingerprint(replaceId);
        if (found != null) {
          final existing = found.entry;
          final updatedMedia =
              entryMedia.isNotEmpty ? entryMedia : existing.mediaUrls;
          final updatedAt = parsedTime != null
              ? '${entry.occurredDate}T${_formatTimeWithSecOffset(parsedTime, i)}'
              : (entry.occurredDate == existing.occurredDate
                  ? existing.occurredAt
                  : '${entry.occurredDate}T${_formatTimeWithSecOffset(now, i)}');
          final updatedRaw =
              (mediaUrls.isNotEmpty || existing.rawText.trim().isEmpty)
                  ? rawText
                  : existing.rawText;
          final beforeDesc = _describeEntry(existing.kind, existing.summary, existing.payload);
          final afterDesc = _describeEntry(entry.kind, entry.summary, entry.payload);
          final diffDesc = _diffEntry(existing.kind, existing.payload, entry.kind, entry.payload,
              oldDate: existing.occurredDate, newDate: entry.occurredDate);
          items.add(AiChangeItem(
            key: 'edit:$replaceId:$i',
            kind: AiChangeKind.editEntry,
            targetDate: existing.occurredDate,
            targetLabel: '#$replaceId ${existing.summary}',
            entryId: replaceId,
            beforeSummary: beforeDesc,
            afterSummary: afterDesc,
            diffText: diffDesc,
            expectedUpdatedAt: existing.updatedAt,
            expectedRowFingerprint: found.fingerprint,
            expectedDeleted: false,
            expectedStatus: existing.status,
            mutationData: {
              'occurredDate': entry.occurredDate,
              'occurredAt': updatedAt,
              'kind': entry.kind,
              'rawText': updatedRaw,
              'summary': entry.summary,
              'payload': entry.payload,
              'aiComment': entry.aiComment,
              'status': EntryStatuses.draft,
              'mediaUrls': updatedMedia,
            },
          ));
          continue;
        }
      }

      final baseClock = parsedTime ?? now;
      final occurredAt =
          '${entry.occurredDate}T${_formatTimeWithSecOffset(baseClock, i)}';
      items.add(AiChangeItem(
        key: 'create:${entry.occurredDate}:$i',
        kind: AiChangeKind.createEntry,
        targetDate: entry.occurredDate,
        targetLabel: entry.summary,
        beforeSummary: '（无）',
        afterSummary: _describeEntry(entry.kind, entry.summary, entry.payload),
        diffText: '新增待确认草稿',
        mutationData: {
          'occurredDate': entry.occurredDate,
          'occurredAt': occurredAt,
          'kind': entry.kind,
          'rawText': rawText,
          'mediaUrls': entryMedia,
          'summary': entry.summary,
          'payload': entry.payload,
          'aiComment': entry.aiComment,
          'status': EntryStatuses.draft,
        },
      ));
    }

    for (final rid in parsed.restoreIds.toSet()) {
      final found = await db.getEntryWithFingerprint(rid, includeDeleted: true);
      if (found == null) continue;
      final d = found.entry;
      final stillActive = await db.getEntryById(rid);
      if (stillActive != null) continue;
      items.add(AiChangeItem(
        key: 'restore:$rid',
        kind: AiChangeKind.restoreEntry,
        targetDate: d.occurredDate,
        targetLabel: '#$rid ${d.summary}',
        entryId: rid,
        beforeSummary: '回收站（已删除）',
        afterSummary: _describeEntry(d.kind, d.summary, d.payload),
        diffText: '从回收站恢复记录',
        expectedUpdatedAt: d.updatedAt,
        expectedRowFingerprint: found.fingerprint,
        expectedDeleted: true,
        expectedStatus: d.status,
      ));
    }

    for (final did in parsed.deleteIds.toSet()) {
      final found = await db.getEntryWithFingerprint(did);
      if (found == null) continue;
      final existing = found.entry;
      items.add(AiChangeItem(
        key: 'delete:$did',
        kind: AiChangeKind.deleteEntry,
        targetDate: existing.occurredDate,
        targetLabel: '#$did ${existing.summary}',
        entryId: did,
        beforeSummary: _describeEntry(existing.kind, existing.summary, existing.payload),
        afterSummary: '移入回收站',
        diffText: '软删除 1 条记录',
        expectedUpdatedAt: existing.updatedAt,
        expectedRowFingerprint: found.fingerprint,
        expectedDeleted: false,
        expectedStatus: existing.status,
      ));
    }

    final goalUpdates = parsed.goalUpdates;
    if (goalUpdates != null && goalUpdates.isNotEmpty) {
      final currentProfileRaw = await db.db.query(
        'settings',
        columns: ['value'],
        where: 'key = ?',
        whereArgs: ['profile'],
        limit: 1,
      );
      final expectedProfileJson = currentProfileRaw.isNotEmpty
          ? (currentProfileRaw.first['value']?.toString() ??
              jsonEncode(const UserProfile.unconfigured().toJson()))
          : jsonEncode(const UserProfile.unconfigured().toJson());
      final currentProfile = await db.getProfile();
      var nextProfile = currentProfile;
      final diffs = <String>[];
      final beforeParts = <String>[];
      final afterParts = <String>[];

      void applyInt(String key, String label, int? oldVal, int? Function(int) apply) {
        final raw = goalUpdates[key];
        if (raw is! num || !raw.isFinite || raw <= 0) return;
        final newVal = raw.round();
        final applied = apply(newVal);
        if (applied == null) return;
        beforeParts.add('$label ${oldVal ?? '未设'}');
        afterParts.add('$label $applied');
        final delta = oldVal == null ? '' : '（${applied - oldVal >= 0 ? '+' : ''}${applied - oldVal}）';
        diffs.add('$label ${oldVal ?? '未设'} → $applied$delta');
      }

      applyInt('daily_calorie_budget', '基础预算', currentProfile.confirmedBaseBudgetKcal, (v) {
        nextProfile = nextProfile.copyWith(dailyCalorieBudget: v, budgetConfirmed: true, budgetNeedsReview: false);
        return v;
      });
      if (goalUpdates['target_weight_jin'] is num) {
        final w = (goalUpdates['target_weight_jin'] as num).toDouble();
        if (w.isFinite && w > 0) {
          final oldW = currentProfile.targetWeightConfirmed ? currentProfile.targetWeightJin : null;
          nextProfile = nextProfile.copyWith(targetWeightJin: w, targetWeightConfirmed: true);
          beforeParts.add('目标体重 ${oldW?.toStringAsFixed(1) ?? '未设'} 斤');
          afterParts.add('目标体重 ${w.toStringAsFixed(1)} 斤');
          final delta = oldW == null ? '' : '（${(w - oldW) >= 0 ? '+' : ''}${(w - oldW).toStringAsFixed(1)} 斤）';
          diffs.add('目标体重 ${oldW?.toStringAsFixed(1) ?? '未设'} → ${w.toStringAsFixed(1)} 斤$delta');
        }
      }
      applyInt('protein_goal_g', '蛋白目标', currentProfile.proteinGoalG, (v) {
        nextProfile = nextProfile.copyWith(proteinGoalG: v);
        return v;
      });
      applyInt('carbs_goal_g', '碳水目标', currentProfile.carbsGoalG, (v) {
        nextProfile = nextProfile.copyWith(carbsGoalG: v);
        return v;
      });
      applyInt('fat_goal_g', '脂肪目标', currentProfile.fatGoalG, (v) {
        nextProfile = nextProfile.copyWith(fatGoalG: v);
        return v;
      });

      if (diffs.isNotEmpty) {
        items.add(AiChangeItem(
          key: 'goal:profile',
          kind: AiChangeKind.updateGoal,
          targetDate: AppDb.todayIso(),
          targetLabel: '个人目标设置',
          beforeSummary: beforeParts.join(' · '),
          afterSummary: afterParts.join(' · '),
          diffText: diffs.join('；'),
          expectedProfileJson: expectedProfileJson,
          mutationData: {'profile': nextProfile.toJson()},
        ));
      }
    }

    return AiChangeProposal(
      proposalId: proposalId ?? 'ai_${now.microsecondsSinceEpoch}',
      items: items,
      createdAtIso: now.toIso8601String(),
    );
  }

  static String _describeEntry(String kind, String summary, Map<String, dynamic> payload) {
    if (kind == EntryKinds.meal) {
      final kcal = payload['kcal'];
      final kcalText = kcal is num ? '${kcal.round()} kcal' : '热量待补充';
      return '$summary · $kcalText';
    }
    if (kind == EntryKinds.workout) {
      final kcal = payload['active_kcal'];
      final kcalText = kcal is num ? '${kcal.round()} kcal' : '0 kcal';
      return '$summary · 消耗 $kcalText';
    }
    if (kind == EntryKinds.weight) {
      final jin = payload['jin'];
      return jin is num ? '$summary · ${jin.toStringAsFixed(1)} 斤' : summary;
    }
    return summary;
  }

  static String _diffEntry(
    String oldKind,
    Map<String, dynamic> oldPayload,
    String newKind,
    Map<String, dynamic> newPayload, {
    required String oldDate,
    required String newDate,
  }) {
    final parts = <String>[];
    if (oldDate != newDate) parts.add('日期 $oldDate → $newDate');
    if (oldKind != newKind) parts.add('类型 $oldKind → $newKind');
    if (oldKind == EntryKinds.meal && newKind == EntryKinds.meal) {
      final oldK = oldPayload['kcal'] is num ? (oldPayload['kcal'] as num).round() : null;
      final newK = newPayload['kcal'] is num ? (newPayload['kcal'] as num).round() : null;
      if (oldK != newK) {
        final delta = (oldK != null && newK != null)
            ? '（${newK - oldK >= 0 ? '+' : ''}${newK - oldK}）'
            : '';
        parts.add('热量 ${oldK ?? '待补充'} → ${newK ?? '待补充'} kcal$delta');
      }
    }
    if (oldKind == EntryKinds.workout && newKind == EntryKinds.workout) {
      final oldK = oldPayload['active_kcal'] is num ? (oldPayload['active_kcal'] as num).round() : 0;
      final newK = newPayload['active_kcal'] is num ? (newPayload['active_kcal'] as num).round() : 0;
      if (oldK != newK) {
        parts.add('消耗 $oldK → $newK kcal（${newK - oldK >= 0 ? '+' : ''}${newK - oldK}）');
      }
    }
    if (oldKind == EntryKinds.weight && newKind == EntryKinds.weight) {
      final oldW = oldPayload['jin'] is num ? (oldPayload['jin'] as num).toDouble() : null;
      final newW = newPayload['jin'] is num ? (newPayload['jin'] as num).toDouble() : null;
      if (oldW != newW) {
        final delta = (oldW != null && newW != null)
            ? '（${newW - oldW >= 0 ? '+' : ''}${(newW - oldW).toStringAsFixed(1)}）'
            : '';
        parts.add('体重 ${oldW?.toStringAsFixed(1) ?? '未知'} → ${newW?.toStringAsFixed(1) ?? '未知'} 斤$delta');
      }
    }
    return parts.isEmpty ? '更新记录明细或标题' : parts.join('；');
  }

  static Future<AiParseResult> chatWithContext({
    required AiConfig config,
    required String snapshot,
    required String defaultDate,
    required List<ChatMessageItem> history,
    String? userMessage,
    List<String> imageDataUrls = const [],
    AiSendScope? scope,
    Set<int> noteEntryIds = const {},
    Set<int> knownNonNoteEntryIds = const {},
    Set<int> highSodiumEntryIds = const {},
    String? voiceToneInstruction,
    void Function(String status)? onProgress,
    http.Client? client,
  }) async {
    final effectiveImages =
        (scope != null && !scope.includeImages) ? const <String>[] : imageDataUrls;
    final prepared = await _prepareMultimodalInput(
      config,
      userMessage,
      effectiveImages,
      onProgress: onProgress,
      client: client,
    );
    final route = config.resolveRoute(prepared.remainingImages.isNotEmpty);
    if (route.apiKey.isEmpty) {
      throw StateError('未配置 AI API Key，请先在设置中填写。');
    }

    onProgress?.call('AI 正在结合账本生成复盘回复…');
    final toneBlock = (voiceToneInstruction != null && voiceToneInstruction.trim().isNotEmpty)
        ? '\n${voiceToneInstruction.trim()}\n'
        : '';
    final systemPrompt = '''
你是 Delta（个人减脂与生活时间线副驾驶）。
当前本地日期：$defaultDate。
$snapshot

$_sharedDomainRules$toneBlock

【职责】
1. 结合动态状态快照，用简洁、直接的风格回答用户的饮食、运动、路线、作息或复盘问题。
2. **结构化动作铁律（禁止只口头承诺）**：
   - 只要用户在本轮上传了新图片，或提到了任何饮食/运动/体重/睡眠记录，**必须**同步放进 `entries` 生成草稿（禁止只回复不填 `entries`）。
   - 若用户是在更正某条误记、补绑刚发过的历史图片，或说“搞错了，这才是…”：优先用 `replace_entry_id` 原位更新对应 `#id`（补绑历史图片请从历史 `[附带历史图片 ...: /uploads/...]` 原样复制路径到 `media_urls`），并可将彻底作废的旧记录 `#id` 放进 `delete_ids` 软删进回收站，绝不反复堆砌重复条！
3. **误删恢复能力**：如果用户要求恢复误删的记录：
   - 若 `[回收站（近期误删可恢复）]` 里有对应 `#id`，把这些数字 `id` 放进 `"restore_ids": [5]`（不要在 `entries` 里重复新建）。
   - 若回收站里没有、但历史对话里能找到原始描述，则按原日期和内容重新在 `entries` 里生成一条记录恢复。
4. 如果用户只是单纯提问或闲聊、没有汇报任何新记录/更正/删改/恢复请求，`entries`、`restore_ids`、`delete_ids` 返回空数组 `[]`。

【输出格式：必须严格输出合法 JSON 对象】
{
  "reply": "给用户的 Markdown 回复内容（禁止客套废话）",
  "entries": [ ... ],
  "restore_ids": [],
  "delete_ids": []
}

$_sharedEntrySchema
''';

    final apiMessages = <Map<String, dynamic>>[
      {'role': 'system', 'content': systemPrompt},
    ];
    if (scope != null) {
      apiMessages.addAll(filterChatHistoryByScope(
        history: history,
        scope: scope,
        noteEntryIds: noteEntryIds,
        knownNonNoteEntryIds: knownNonNoteEntryIds,
        highSodiumEntryIds: highSodiumEntryIds,
      ));
    } else {
      final recent = history.length > 12 ? history.sublist(history.length - 12) : history;
      for (final h in recent) {
        final msgText = h.mediaUrls.isNotEmpty
            ? '${h.content}\n[附带历史图片 ${h.mediaUrls.length} 张: ${h.mediaUrls.join(', ')}]'
            : h.content;
        apiMessages.add({
          'role': h.role == 'assistant' ? 'assistant' : 'user',
          'content': msgText,
        });
      }
    }

    final finalUserText =
        prepared.effectiveText.trim().isEmpty ? '请看图分析并记录。' : prepared.effectiveText;
    apiMessages.add(_buildUserMessage(finalUserText, prepared.remainingImages));

    final raw = await _callChatCompletions(
      baseUrl: route.baseUrl,
      apiKey: route.apiKey,
      model: route.model,
      messages: apiMessages,
      wantJsonObject: prepared.remainingImages.isEmpty,
      client: client,
    );
    return _parseJsonResponse(raw, defaultDate, userMessage, allowEmptyEntries: true);
  }

  static Future<ExtractedEntry> recalculateEntry({
    required AiConfig config,
    required String snapshot,
    required EntryItem existing,
    String? rawTextOverride,
    String? hint,
    List<String> userEdits = const [],
    List<String> imageDataUrls = const [],
    http.Client? client,
  }) async {
    final trimmedHint = hint?.trim() ?? '';
    final hasUserCorrection = userEdits.isNotEmpty || trimmedHint.isNotEmpty;
    final requirementText = trimmedHint.isNotEmpty
        ? trimmedHint
        : (userEdits.isNotEmpty
            ? '用户已在编辑页手动修正了上述字段或明细，请严格基于修正后的内容与明细重新计算热量、营养素和点评，严禁退回旧识别结果。'
            : '请重新核对图片与食材分量，给出更准确的卡路里、蛋白质和明细。');
    final editsBlock = userEdits.isEmpty
        ? ''
        : '\n【本次手动修正项（最高优先级，必须保留并以此为准）】\n${userEdits.map((e) => '- $e').join('\n')}\n';

    final effectiveInput = '''
【待重算记录（当前编辑态）】
- 日期: ${existing.occurredDate}
- 类型: ${existing.kind}
- 当前标题: ${existing.summary}
- 原始描述: ${rawTextOverride ?? existing.rawText}
- 当前指标: ${jsonEncode(existing.payload)}
$editsBlock- 用户修正/重算要求: $requirementText
''';

    final prepared = await _prepareMultimodalInput(
      config,
      effectiveInput,
      imageDataUrls,
      imagesAreSecondary: hasUserCorrection,
      client: client,
    );
    final route = config.resolveRoute(prepared.remainingImages.isNotEmpty);
    if (route.apiKey.isEmpty) {
      throw StateError('未配置 AI API Key，请先在设置中填写。');
    }

    final systemPrompt = '''
你是 Delta（个人减脂与生活时间线副驾驶）。
当前本地日期：${existing.occurredDate}。
$snapshot

$_sharedDomainRules

【纠错优先级铁律（必须严格遵守）】
1. 用户手动修改的标题、原始描述、食物明细、核心指标、“本次手动修正项”及“用户修正/重算要求”是最高优先级事实来源，严禁退回或改回旧的误识别内容。
2. 附带图片或视觉模型 OCR 结果仅用于补充用户未提及的分量/烹饪方式/遗漏项；凡与用户修正冲突的食物名称、食材种类、运动类型或数值，必须严格以用户修正为准。
3. 若用户修改了食物名称/明细但未手改热量或三大营养素，请依据修正后的食物与分量重新估算 `kcal`、`protein_g`、`carbs_g`、`fat_g`、`items` 与 `ai_comment`；若用户已明确修改某个单品或指标数值，请尊重该数值并同步更新汇总。
4. 若用户仅要求局部调整（如“米饭只吃一半”），请保留其余未提及的正确项。

【任务】
根据上述当前编辑态、手动修正项与修正要求（以及必要的辅助图片信息），**重新计算这一条记录**的 `summary`、`payload`（包括明细 `items` 与总热量 `kcal`）和 `ai_comment`。
只输出 1 条更新后的条目放入 `entries` 数组。

【输出格式：严格输出合法 JSON 对象】
{
  "reply": "一句话说明重算结果",
  "entries": [ ... ]
}

$_sharedEntrySchema
''';

    final messages = [
      {'role': 'system', 'content': systemPrompt},
      _buildUserMessage(prepared.effectiveText, prepared.remainingImages),
    ];

    final raw = await _callChatCompletions(
      baseUrl: route.baseUrl,
      apiKey: route.apiKey,
      model: route.model,
      messages: messages,
      wantJsonObject: prepared.remainingImages.isEmpty,
      client: client,
    );
    final parsed = _parseJsonResponse(
      raw,
      existing.occurredDate,
      rawTextOverride ?? existing.rawText,
      allowEmptyEntries: false,
      strict: true,
    );
    if (parsed.entries.isEmpty) {
      throw const FormatException('AI 未返回有效的重算结果，已保留原记录');
    }
    return parsed.entries.first;
  }

  /// Atomically applies AI-parsed split entries onto an existing offline `pending_ai` record.
  /// Guards against stale/duplicate responses by re-checking `status == 'pending_ai'`
  /// and optional [expectedUpdatedAt] inside a single SQLite transaction.
  static Future<List<EntryItem>> applyPendingAiRetry({
    required AppDb db,
    required EntryItem pendingItem,
    required List<ExtractedEntry> items,
    String? expectedUpdatedAt,
  }) async {
    if (items.isEmpty) return const [];
    final affectedIds = <int>[];

    await db.db.transaction((txn) async {
      final rows = await txn.rawQuery(
        '''
        SELECT id, occurred_date, occurred_at, kind, raw_text, media_json, summary,
               payload_json, ai_comment, status, created_at, sync_uuid, updated_at, deleted_at
        FROM entries
        WHERE id = ?
        LIMIT 1
        ''',
        [pendingItem.id],
      );
      if (rows.isEmpty) return;
      final row = rows.first;
      if (row['deleted_at'] != null) return;
      if ((row['status'] ?? '').toString() != EntryStatuses.pendingAi) return;
      if (expectedUpdatedAt != null &&
          expectedUpdatedAt.isNotEmpty &&
          (row['updated_at'] ?? '').toString() != expectedUpdatedAt) {
        return;
      }

      List<String> mediaUrls = const [];
      try {
        final decoded = jsonDecode((row['media_json'] ?? '[]').toString());
        if (decoded is List) {
          mediaUrls = decoded
              .map((e) => e.toString())
              .where((e) => e.isNotEmpty)
              .toList();
        }
      } catch (_) {}
      final freshOccurredDate = (row['occurred_date'] ?? pendingItem.occurredDate).toString();
      final freshOccurredAt = (row['occurred_at'] ?? pendingItem.occurredAt).toString();
      final freshRawText = (row['raw_text'] ?? pendingItem.rawText).toString();
      final freshKind = (row['kind'] ?? pendingItem.kind).toString();

      final claimedIndexes = <int>{
        for (final item in items)
          for (final idx in item.mediaIndexes)
            if (idx >= 0 && idx < mediaUrls.length) idx,
      };
      final hasExplicitMapping = mediaUrls.isNotEmpty && claimedIndexes.isNotEmpty;
      final unclaimedMedia = hasExplicitMapping
          ? [
              for (var idx = 0; idx < mediaUrls.length; idx++)
                if (!claimedIndexes.contains(idx)) mediaUrls[idx],
            ]
          : const <String>[];

      List<String> pickMedia(ExtractedEntry entry, int index) {
        if (mediaUrls.isEmpty) return const [];
        if (hasExplicitMapping) {
          final picked = entry.mediaIndexes
              .where((idx) => idx >= 0 && idx < mediaUrls.length)
              .toSet()
              .map((idx) => mediaUrls[idx])
              .toList();
          if (index == 0 && unclaimedMedia.isNotEmpty) {
            for (final u in unclaimedMedia) {
              if (!picked.contains(u)) picked.add(u);
            }
          }
          return picked;
        }
        return index == 0 ? mediaUrls : const [];
      }

      final stamp = AppDb.nowSqlStamp();
      final first = items.first;
      // Ordinary pending retries must stay anchored to the original local date.
      final firstDate = freshOccurredDate;
      final firstKind = EntryKinds.all.contains(first.kind) ? first.kind : freshKind;
      final firstTime = _tryParseTime(first.occurredTime);
      final firstOccurredAt = firstTime != null
          ? '${firstDate}T${_formatTimeWithSecOffset(firstTime, 0)}'
          : freshOccurredAt;
      final firstMedia = pickMedia(first, 0);
      final resolvedFirstMedia = firstMedia.isNotEmpty
          ? firstMedia
          : (hasExplicitMapping ? const <String>[] : mediaUrls);

      await txn.update(
        'entries',
        {
          'occurred_date': firstDate,
          'occurred_at': firstOccurredAt,
          'kind': firstKind,
          'summary': first.summary,
          'payload_json': normalizePayloadJson(firstKind, first.payload),
          'ai_comment': first.aiComment,
          'status': EntryStatuses.draft,
          'media_json': jsonEncode(resolvedFirstMedia),
          'updated_at': stamp,
        },
        where: 'id = ? AND status = ? AND deleted_at IS NULL',
        whereArgs: [pendingItem.id, EntryStatuses.pendingAi],
      );
      affectedIds.add(pendingItem.id);
      final dietDatesToReopen = <String>{};
      final oldAffectsDiet = entryAffectsDiet(freshKind, EntryStatuses.pendingAi);
      final newAffectsDiet = entryAffectsDiet(firstKind, EntryStatuses.draft);
      if (oldAffectsDiet || newAffectsDiet) {
        dietDatesToReopen.add(freshOccurredDate);
      }

      final now = DateTime.now();
      for (var i = 1; i < items.length; i++) {
        final item = items[i];
        final itemDate = freshOccurredDate;
        final itemKind = EntryKinds.all.contains(item.kind) ? item.kind : EntryKinds.note;
        final parsedTime = _tryParseTime(item.occurredTime);
        final baseClock = parsedTime ?? now;
        final occurredAt = '${itemDate}T${_formatTimeWithSecOffset(baseClock, i)}';
        final newId = await txn.insert('entries', {
          'occurred_date': itemDate,
          'occurred_at': occurredAt,
          'kind': itemKind,
          'raw_text': freshRawText,
          'media_json': jsonEncode(pickMedia(item, i)),
          'summary': item.summary,
          'payload_json': normalizePayloadJson(itemKind, item.payload),
          'ai_comment': item.aiComment,
          'status': EntryStatuses.draft,
          'created_at': stamp,
          'sync_uuid': DateTime.now().microsecondsSinceEpoch.toRadixString(16),
          'updated_at': stamp,
        });
        affectedIds.add(newId);
        if (entryAffectsDiet(itemKind, EntryStatuses.draft)) {
          dietDatesToReopen.add(itemDate);
        }
      }

      if (dietDatesToReopen.isNotEmpty) {
        await AppDb.reopenDietDatesInTxn(txn, dietDatesToReopen);
      }
    });

    final affected = <EntryItem>[];
    for (final id in affectedIds) {
      final entry = await db.getEntryById(id);
      if (entry != null) affected.add(entry);
    }
    return affected;
  }

  static Future<({String effectiveText, List<String> remainingImages})> _prepareMultimodalInput(
    AiConfig config,
    String? userText,
    List<String> imageDataUrls, {
    bool imagesAreSecondary = false,
    void Function(String status)? onProgress,
    Duration timeout = const Duration(seconds: 90),
    http.Client? client,
  }) async {
    if (imageDataUrls.isEmpty) {
      return (effectiveText: userText ?? '', remainingImages: const <String>[]);
    }

    final vis = config.resolveRoute(true);
    final pri = config.resolveRoute(false);
    final hasDistinctPrimary =
        pri.apiKey.isNotEmpty && vis.model.toLowerCase() != pri.model.toLowerCase();
    final useTwoStageOcr = vis.apiKey.isNotEmpty && (hasDistinctPrimary || imageDataUrls.length >= 3);

    if (!useTwoStageOcr) {
      onProgress?.call('正在识别 ${imageDataUrls.length} 张图片…');
      final header = imagesAreSecondary
          ? '【重要】本次附带 ${imageDataUrls.length} 张图片（图0 ~ 图${imageDataUrls.length - 1}），仅作辅助核对；若与用户手动修正项或修正要求冲突，必须严格以用户修正为准，严禁退回旧识别结果。'
          : '本次共附带 ${imageDataUrls.length} 张图片（按顺序编号为 图0 ~ 图${imageDataUrls.length - 1}），请按各自所属事件拆分 entries 并填写对应的 media_indexes。';
      final combined =
          (userText == null || userText.trim().isEmpty) ? header : '$header\n$userText';
      return (effectiveText: combined, remainingImages: imageDataUrls);
    }

    const ocrPrompt = '''
请客观描述这张图片内容（不要输出JSON，不要做减肥建议）：
- 若是餐食照片：逐一列出看到的食物名称、烹饪方式（如油炸/清蒸/炒）及大致份量。
- 若是运动手表/App截图（如小米运动健康）：精确抄录图上显示的所有指标数字，明确标注单位并区分开“平均速度(km/h)”与“平均心率(BPM)”（运动类型、距离km、时长、均速km/h、活动消耗kcal、平均心率BPM、最大心率BPM、累计上升/下降米数、日期时间）。
- 若是体重秤截图：精确抄录数字和单位。
''';

    // Run bounded concurrency (2) so multi-image batches stay fast and reliable.
    final results = List<String>.filled(imageDataUrls.length, '');
    var completed = 0;
    onProgress?.call('视觉识图中 (0/${imageDataUrls.length})…');
    for (var start = 0; start < imageDataUrls.length; start += 2) {
      final end = (start + 2).clamp(0, imageDataUrls.length);
      final futures = <Future<void>>[];
      for (var idx = start; idx < end; idx++) {
        final imageIdx = idx;
        futures.add(() async {
          final promptText = (userText == null || userText.trim().isEmpty)
              ? '这是【图$imageIdx】，请提取图中食物或运动数字指标：'
              : (imagesAreSecondary
                  ? '这是【图$imageIdx】。用户正在纠错重算，请结合以下说明提取图中对应的分量/烹饪方式/遗漏项（不要否定用户的纠错）：\n$userText'
                  : '这是【图$imageIdx】（用户整体附言：$userText），请提取这张图中的客观信息：');
          final text = await _callChatCompletions(
            baseUrl: vis.baseUrl,
            apiKey: vis.apiKey,
            model: vis.model,
            messages: [
              {'role': 'system', 'content': ocrPrompt},
              _buildUserMessage(promptText, [imageDataUrls[imageIdx]]),
            ],
            wantJsonObject: false,
            timeout: timeout,
            client: client,
          );
          results[imageIdx] = '【图$imageIdx 识别结果】\n${text.trim()}';
          completed++;
          onProgress?.call('视觉识图中 ($completed/${imageDataUrls.length})…');
        }());
      }
      await Future.wait(futures);
    }

    final userEcho =
        (userText == null || userText.trim().isEmpty) ? '' : '用户原话：$userText\n';
    final ocrHeader = imagesAreSecondary
        ? '[原图辅助 OCR（视觉模型：${vis.model}，仅供参考，可能存在误识别；若与用户手动修正项或修正要求冲突，必须严格以用户修正为准）]'
        : '[视觉模型(${vis.model})逐图识别结果]';
    final combined = imagesAreSecondary
        ? '''
$userEcho
$ocrHeader
${results.join('\n\n')}
'''
            .trim()
        : '''
本次共上传 ${imageDataUrls.length} 张图片（编号 0 ~ ${imageDataUrls.length - 1}）。请根据每张图的内容拆分 entries，并为每条填写对应的 `media_indexes`（例如某餐只对应图0填 [0]，某次运动对应图2填 [2]）。
$userEcho$ocrHeader
${results.join('\n\n')}
'''
            .trim();

    return (effectiveText: combined, remainingImages: const <String>[]);
  }

  static Future<String> _callChatCompletions({
    required String baseUrl,
    required String apiKey,
    required String model,
    required List<Map<String, dynamic>> messages,
    required bool wantJsonObject,
    Duration timeout = const Duration(seconds: 90),
    http.Client? client,
  }) async {
    final httpClient = client ?? _httpClient;
    var endpoint = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    if (!endpoint.toLowerCase().endsWith('/chat/completions')) {
      endpoint = '$endpoint/chat/completions';
    }

    final body = <String, dynamic>{
      'model': model,
      'messages': messages,
      'temperature': 0.2,
      if (wantJsonObject) 'response_format': {'type': 'json_object'},
    };

    var resp = await httpClient
        .post(
          Uri.parse(endpoint),
          headers: {
            'Authorization': 'Bearer $apiKey',
            'Content-Type': 'application/json',
          },
          body: jsonEncode(body),
        )
        .timeout(timeout);

    if (resp.statusCode == 400 && wantJsonObject) {
      body.remove('response_format');
      resp = await httpClient
          .post(
            Uri.parse(endpoint),
            headers: {
              'Authorization': 'Bearer $apiKey',
              'Content-Type': 'application/json',
            },
            body: jsonEncode(body),
          )
          .timeout(timeout);
    }

    final bodyText = utf8.decode(resp.bodyBytes);
    if (resp.statusCode < 200 || resp.statusCode >= 300) {
      throw Exception('AI 接口调用失败 (${resp.statusCode}): $bodyText');
    }

    final decoded = jsonDecode(bodyText) as Map<String, dynamic>;
    final choices = decoded['choices'] as List?;
    if (choices == null || choices.isEmpty) {
      throw StateError('AI 返回格式异常: $bodyText');
    }
    final msg = choices[0]['message'] as Map?;
    return (msg?['content'] ?? '').toString();
  }

  static Map<String, dynamic> _buildUserMessage(String text, List<String> imageDataUrls) {
    if (imageDataUrls.isEmpty) {
      return {'role': 'user', 'content': text};
    }
    final parts = <Map<String, dynamic>>[
      {'type': 'text', 'text': text},
    ];
    for (var i = 0; i < imageDataUrls.length; i++) {
      if (imageDataUrls.length > 1) {
        parts.add({'type': 'text', 'text': '【图$i】'});
      }
      parts.add({
        'type': 'image_url',
        'image_url': {'url': imageDataUrls[i]},
      });
    }
    return {'role': 'user', 'content': parts};
  }

  static AiParseResult _parseJsonResponse(
    String rawResponse,
    String defaultDate,
    String? rawFallbackText, {
    required bool allowEmptyEntries,
    bool strict = false,
  }) {
    var cleaned = rawResponse.trim();
    if (cleaned.startsWith('```')) {
      final firstNl = cleaned.indexOf('\n');
      if (firstNl >= 0) cleaned = cleaned.substring(firstNl + 1);
      final lastFence = cleaned.lastIndexOf('```');
      if (lastFence >= 0) cleaned = cleaned.substring(0, lastFence);
      cleaned = cleaned.trim();
    }

    try {
      final root = jsonDecode(cleaned) as Map<String, dynamic>;
      final reply = (root['reply'] ?? '').toString();
      final entries = <ExtractedEntry>[];

      for (final item in (root['entries'] as List? ?? const [])) {
        if (item is! Map) continue;
        final map = Map<String, dynamic>.from(item);

        final rawDate = (map['occurred_date'] ?? '').toString().trim();
        final occurredDate = RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(rawDate) ? rawDate : defaultDate;
        final rawTime = (map['occurred_time'] ?? '').toString().trim();
        final occurredTime = rawTime.isEmpty ? null : rawTime;

        final rawKind = (map['kind'] ?? EntryKinds.note).toString().trim();
        final kind = EntryKinds.all.contains(rawKind) ? rawKind : EntryKinds.note;
        final summary = (map['summary'] ?? '').toString().trim();
        final aiComment = (map['ai_comment'] ?? '').toString().trim();
        final payload = map['payload'] is Map
            ? Map<String, dynamic>.from(map['payload'] as Map)
            : <String, dynamic>{};

        final mediaIndexes = <int>[];
        for (final idx in (map['media_indexes'] as List? ?? const [])) {
          if (idx is num) mediaIndexes.add(idx.toInt());
        }

        final mediaUrls = <String>[];
        for (final u in (map['media_urls'] as List? ?? const [])) {
          final s = u.toString().trim();
          if (s.startsWith('/uploads/')) mediaUrls.add(s);
        }

        final replaceVal = map['replace_entry_id'];
        final replaceId = replaceVal is num && replaceVal.toInt() > 0 ? replaceVal.toInt() : null;

        entries.add(ExtractedEntry(
          occurredDate: occurredDate,
          kind: kind,
          summary: summary.isEmpty ? _truncateSummary(rawFallbackText ?? '记录') : summary,
          aiComment: aiComment,
          payload: payload,
          mediaIndexes: mediaIndexes,
          occurredTime: occurredTime,
          replaceEntryId: replaceId,
          mediaUrls: mediaUrls,
        ));
      }

      final restoreIds = (root['restore_ids'] as List? ?? const [])
          .whereType<num>()
          .map((n) => n.toInt())
          .where((id) => id > 0)
          .toList();
      final deleteIds = (root['delete_ids'] as List? ?? const [])
          .whereType<num>()
          .map((n) => n.toInt())
          .where((id) => id > 0)
          .toList();
      final goalUpdates = root['goal_updates'] is Map
          ? Map<String, dynamic>.from(root['goal_updates'] as Map)
          : null;

      if (entries.isEmpty && !allowEmptyEntries) {
        if (strict) {
          throw const FormatException('AI 未返回有效记录，请稍后重试');
        }
        entries.add(ExtractedEntry(
          occurredDate: defaultDate,
          kind: EntryKinds.note,
          summary: _truncateSummary(rawFallbackText ?? '时间线记录'),
          aiComment: reply,
          payload: const {},
          mediaIndexes: const [0],
        ));
      }

      return AiParseResult(
        reply: reply,
        entries: entries,
        restoreIds: restoreIds,
        deleteIds: deleteIds,
        goalUpdates: goalUpdates,
      );
    } catch (e) {
      if (strict) {
        if (e is FormatException) rethrow;
        throw const FormatException('AI 返回格式异常，已保留原记录');
      }
      final fallbackEntries = allowEmptyEntries
          ? const <ExtractedEntry>[]
          : [
              ExtractedEntry(
                occurredDate: defaultDate,
                kind: EntryKinds.note,
                summary: _truncateSummary(rawFallbackText ?? '时间线记录'),
                aiComment: cleaned.length > 240 ? cleaned.substring(0, 240) : cleaned,
                payload: const {},
                mediaIndexes: const [0],
              ),
            ];
      return AiParseResult(
        reply: rawResponse,
        entries: fallbackEntries,
        restoreIds: const [],
        deleteIds: const [],
      );
    }
  }

  static Future<List<EntryItem>> applyParsedEntries({
    required AppDb db,
    required List<ExtractedEntry> items,
    required String rawText,
    required List<String> mediaUrls,
    List<String>? allowedHistoryMedia,
  }) async {
    final hasExplicitMapping = mediaUrls.isNotEmpty &&
        items.any((item) => item.mediaIndexes.any((idx) => idx >= 0 && idx < mediaUrls.length));

    final affected = <EntryItem>[];
    final now = DateTime.now();

    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      List<String> entryMedia;
      if (mediaUrls.isNotEmpty) {
        entryMedia = hasExplicitMapping
            ? item.mediaIndexes
                .where((idx) => idx >= 0 && idx < mediaUrls.length)
                .toSet()
                .map((idx) => mediaUrls[idx])
                .toList()
            : (i == 0 ? mediaUrls : const []);
      } else if (allowedHistoryMedia != null &&
          allowedHistoryMedia.isNotEmpty &&
          item.mediaUrls.isNotEmpty) {
        final matched = <String>[];
        for (final cand in item.mediaUrls) {
          for (final h in allowedHistoryMedia) {
            if (h.toLowerCase() == cand.toLowerCase() ||
                h.toLowerCase().endsWith('/${cand.replaceFirst(RegExp(r'^/+'), '').toLowerCase()}')) {
              if (!matched.contains(h)) matched.add(h);
              break;
            }
          }
        }
        entryMedia = matched;
      } else {
        entryMedia = const [];
      }

      final parsedTime = _tryParseTime(item.occurredTime);

      if (item.replaceEntryId != null && item.replaceEntryId! > 0) {
        final existing = await db.getEntryById(item.replaceEntryId!);
        if (existing != null) {
          final updatedMedia = entryMedia.isNotEmpty ? entryMedia : existing.mediaUrls;
          final updatedAt = parsedTime != null
              ? '${item.occurredDate}T${_formatTimeWithSecOffset(parsedTime, i)}'
              : (item.occurredDate == existing.occurredDate
                  ? existing.occurredAt
                  : '${item.occurredDate}T${_formatTimeWithSecOffset(now, i)}');
          final updatedRaw =
              (mediaUrls.isNotEmpty || existing.rawText.trim().isEmpty) ? rawText : existing.rawText;

          final updated = await db.updateEntry(
            existing.id,
            occurredDate: item.occurredDate,
            occurredAt: updatedAt,
            kind: item.kind,
            rawText: updatedRaw,
            summary: item.summary,
            payload: item.payload,
            aiComment: item.aiComment,
            status: EntryStatuses.draft,
            mediaUrls: updatedMedia,
          );
          if (updated != null) {
            affected.add(updated);
            continue;
          }
        }
      }

      final baseClock = parsedTime ?? now;
      final occurredAt = '${item.occurredDate}T${_formatTimeWithSecOffset(baseClock, i)}';
      final inserted = await db.insertEntry(
        occurredDate: item.occurredDate,
        occurredAt: occurredAt,
        kind: item.kind,
        rawText: rawText,
        mediaUrls: entryMedia,
        summary: item.summary,
        payload: item.payload,
        aiComment: item.aiComment,
        status: EntryStatuses.draft,
      );
      affected.add(inserted);
    }

    return affected;
  }

  static ({String kind, String summary, Map<String, dynamic> payload}) guessSimpleEntry(
    String rawText, {String? weightUnit}
  ) {
    final match = RegExp(
      r'^\s*(?:体重\s*[:：]?\s*)?(\d{2,3}(?:\.\d{1,2})?)\s*(斤|kg|公斤)?\s*$',
      caseSensitive: false,
    ).firstMatch(rawText);
    if (match != null) {
      final value = double.parse(match[1]!);
      final unit = (match[2] ?? weightUnit)?.toLowerCase();
      final isKg = unit == 'kg' || unit == '公斤';
      if (value > 0 && (isKg || unit == 'jin' || unit == '斤')) {
        final jin = isKg ? value * 2 : value;
        return (
          kind: EntryKinds.weight,
          summary: '体重 $jin 斤',
          payload: {'jin': jin, 'kg': jin / 2},
        );
      }
    }

    final clean = rawText.replaceAll('\r', ' ').replaceAll('\n', ' ').trim();
    return (
      kind: EntryKinds.note,
      summary: clean.isEmpty ? '图片记录' : (clean.length <= 28 ? clean : '${clean.substring(0, 28)}…'),
      payload: <String, dynamic>{},
    );
  }

  static DateTime? _tryParseTime(String? raw) {
    if (raw == null || raw.trim().isEmpty) return null;
    final m = RegExp(r'^(\d{1,2}):(\d{2})(?::(\d{2}))?$').firstMatch(raw.trim());
    if (m == null) return null;
    final h = int.tryParse(m.group(1)!) ?? -1;
    final min = int.tryParse(m.group(2)!) ?? -1;
    final sec = m.group(3) != null ? (int.tryParse(m.group(3)!) ?? 0) : 0;
    if (h < 0 || h > 23 || min < 0 || min > 59 || sec < 0 || sec > 59) return null;
    return DateTime(2000, 1, 1, h, min, sec);
  }

  static String _formatTimeWithSecOffset(DateTime dt, int addSeconds) {
    final shifted = dt.add(Duration(seconds: addSeconds));
    return '${shifted.hour.toString().padLeft(2, '0')}:'
        '${shifted.minute.toString().padLeft(2, '0')}:'
        '${shifted.second.toString().padLeft(2, '0')}';
  }

  static String _truncateSummary(String text) {
    final clean = text.replaceAll('\r', ' ').replaceAll('\n', ' ').trim();
    if (clean.isEmpty) return '记录';
    return clean.length <= 28 ? clean : '${clean.substring(0, 28)}…';
  }
}

String _formatCommaInt(int value) {
  final digits = value.abs().toString();
  final buffer = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) buffer.write(',');
    buffer.write(digits[i]);
  }
  return value < 0 ? '-$buffer' : buffer.toString();
}
