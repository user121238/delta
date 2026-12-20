import 'dart:convert';

abstract final class EntryKinds {
  static const String meal = 'meal';
  static const String workout = 'workout';
  static const String weight = 'weight';
  static const String note = 'note';

  static const Set<String> all = {meal, workout, weight, note};
}

abstract final class EntryStatuses {
  static const String draft = 'draft';
  static const String confirmed = 'confirmed';
  static const String pendingAi = 'pending_ai';
}

const List<String> kBodyStateTags = ['晚睡', '酸痛', '高钠', '储水'];

class MealItem {
  final String name;
  final String? amount;
  final int kcal;

  const MealItem({
    required this.name,
    this.amount,
    required this.kcal,
  });

  factory MealItem.fromJson(Map<String, dynamic> json) {
    return MealItem(
      name: (json['name'] ?? '').toString(),
      amount: json['amount']?.toString(),
      kcal: _toInt(json['kcal']),
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        if (amount != null && amount!.isNotEmpty) 'amount': amount,
        'kcal': kcal,
      };

  MealItem copyWith({String? name, String? amount, int? kcal}) {
    return MealItem(
      name: name ?? this.name,
      amount: amount ?? this.amount,
      kcal: kcal ?? this.kcal,
    );
  }
}

class EntryItem {
  final int id;
  final String occurredDate;
  final String occurredAt;
  final String kind;
  final String rawText;
  final List<String> mediaUrls;
  final String summary;
  final Map<String, dynamic> payload;
  final String aiComment;
  final String status;
  final String createdAt;
  final String syncUuid;
  final String updatedAt;

  const EntryItem({
    required this.id,
    required this.occurredDate,
    required this.occurredAt,
    required this.kind,
    required this.rawText,
    required this.mediaUrls,
    required this.summary,
    required this.payload,
    required this.aiComment,
    required this.status,
    required this.createdAt,
    this.syncUuid = '',
    this.updatedAt = '',
  });

  int get kcal => _toInt(payload['kcal']);
  double get proteinG => _toDouble(payload['protein_g']) ?? 0;
  double get carbsG => _toDouble(payload['carbs_g']) ?? 0;
  double get fatG => _toDouble(payload['fat_g']) ?? 0;
  bool get isHighSodium => _toBool(payload['is_high_sodium']);
  bool get isHalved => _toBool(payload['is_halved']);
  int get activeKcal => _toInt(payload['active_kcal']);
  double? get distanceKm => _toDouble(payload['distance_km']);
  int? get durationMin => payload['duration_min'] == null ? null : _toInt(payload['duration_min']);
  int? get avgHr => payload['avg_hr'] == null ? null : _toInt(payload['avg_hr']);
  double? get jin => _toDouble(payload['jin']);
  double? get kg => _toDouble(payload['kg']);
  double? get sleepHours => _toDouble(payload['sleep_hours']);

  List<MealItem> get mealItems {
    final raw = payload['items'];
    if (raw is! List) return const [];
    return raw
        .whereType<Map>()
        .map((e) => MealItem.fromJson(Map<String, dynamic>.from(e)))
        .toList();
  }

  factory EntryItem.fromJson(Map<String, dynamic> json) {
    final media = (json['mediaUrls'] as List? ?? const [])
        .map((e) => e.toString())
        .where((e) => e.isNotEmpty)
        .toList();
    final payloadRaw = json['payload'];
    final payload = payloadRaw is Map
        ? Map<String, dynamic>.from(payloadRaw)
        : <String, dynamic>{};

    return EntryItem(
      id: _toInt(json['id']),
      occurredDate: (json['occurredDate'] ?? '').toString(),
      occurredAt: (json['occurredAt'] ?? '').toString(),
      kind: (json['kind'] ?? EntryKinds.note).toString(),
      rawText: (json['rawText'] ?? '').toString(),
      mediaUrls: media,
      summary: (json['summary'] ?? '').toString(),
      payload: payload,
      aiComment: (json['aiComment'] ?? '').toString(),
      status: (json['status'] ?? EntryStatuses.confirmed).toString(),
      createdAt: (json['createdAt'] ?? '').toString(),
      syncUuid: (json['syncUuid'] ?? '').toString(),
      updatedAt: (json['updatedAt'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toExportJson() => {
        'id': id,
        'occurredDate': occurredDate,
        'occurredAt': occurredAt,
        'kind': kind,
        'rawText': rawText,
        'mediaUrls': mediaUrls,
        'summary': summary,
        'payload': payload,
        'aiComment': aiComment,
        'status': status,
        'createdAt': createdAt,
      };
}

class ChatMessageItem {
  final int id;
  final String role;
  final String content;
  final List<String> mediaUrls;
  final List<int> linkedEntryIds;
  final String createdAt;
  final String syncUuid;

  const ChatMessageItem({
    required this.id,
    required this.role,
    required this.content,
    required this.mediaUrls,
    required this.linkedEntryIds,
    required this.createdAt,
    this.syncUuid = '',
  });

  factory ChatMessageItem.fromJson(Map<String, dynamic> json) {
    return ChatMessageItem(
      id: _toInt(json['id']),
      role: (json['role'] ?? 'user').toString() == 'assistant' ? 'assistant' : 'user',
      content: (json['content'] ?? '').toString(),
      mediaUrls: (json['mediaUrls'] as List? ?? const []).map((e) => e.toString()).toList(),
      linkedEntryIds: (json['linkedEntryIds'] as List? ?? const [])
          .map((e) => _toInt(e))
          .where((id) => id > 0)
          .toList(),
      createdAt: (json['createdAt'] ?? '').toString(),
      syncUuid: (json['syncUuid'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toExportJson() => {
        'id': id,
        'role': role,
        'content': content,
        'mediaUrls': mediaUrls,
        'linkedEntryIds': linkedEntryIds,
        'createdAt': createdAt,
      };
}

class UserProfile {
  final String gender;
  final int age;
  final double heightCm;
  final int bmrKcal;
  final int sedentaryTdeeKcal;
  final double targetWeightJin;
  final int dailyCalorieBudget;
  final double exerciseBonusRatio;
  final int? proteinGoalG;
  final int? carbsGoalG;
  final int? fatGoalG;
  final String preferences;

  const UserProfile({
    this.gender = '男',
    this.age = 31,
    this.heightCm = 165,
    this.bmrKcal = 1590,
    this.sedentaryTdeeKcal = 1900,
    this.targetWeightJin = 132.0,
    this.dailyCalorieBudget = 1900,
    this.exerciseBonusRatio = 0.5,
    this.proteinGoalG,
    this.carbsGoalG,
    this.fatGoalG,
    this.preferences = '工作日上下班骑行通勤约20km；中午吃食堂；晚餐15分钟快手菜；希望稳步减脂不掉代谢',
  });

  /// Mifflin-St Jeor BMR estimation based on gender, age, height and weight (jin).
  int estimateBmr({double? currentWeightJin}) {
    final weightKg = ((currentWeightJin ?? targetWeightJin) / 2.0).clamp(30.0, 200.0);
    final base = 10 * weightKg + 6.25 * heightCm - 5 * age;
    final adjusted = gender == '女' ? base - 161 : base + 5;
    return adjusted.round().clamp(900, 3500);
  }

  /// Sedentary TDEE estimate (~1.2x BMR).
  int estimateSedentaryTdee({double? currentWeightJin}) {
    return (estimateBmr(currentWeightJin: currentWeightJin) * 1.2).round();
  }

  /// Effective macro goals: user override if set, otherwise derived dynamically
  /// from dailyCalorieBudget (25% protein, 48% carbs, 27% fat).
  int get effectiveProteinGoalG {
    if (proteinGoalG != null && proteinGoalG! > 0) return proteinGoalG!;
    return ((dailyCalorieBudget * 0.25) / 4.0).round().clamp(60, 260);
  }

  int get effectiveCarbsGoalG {
    if (carbsGoalG != null && carbsGoalG! > 0) return carbsGoalG!;
    return ((dailyCalorieBudget * 0.48) / 4.0).round().clamp(80, 450);
  }

  int get effectiveFatGoalG {
    if (fatGoalG != null && fatGoalG! > 0) return fatGoalG!;
    return ((dailyCalorieBudget * 0.27) / 9.0).round().clamp(30, 140);
  }

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    final rawRatio = _toDouble(json['exerciseBonusRatio']) ?? 0.5;
    final rawP = json['proteinGoalG'] != null ? _toInt(json['proteinGoalG']) : null;
    final rawC = json['carbsGoalG'] != null ? _toInt(json['carbsGoalG']) : null;
    final rawF = json['fatGoalG'] != null ? _toInt(json['fatGoalG']) : null;
    return UserProfile(
      gender: (json['gender'] ?? '男').toString(),
      age: _toInt(json['age'], fallback: 31),
      heightCm: _toDouble(json['heightCm']) ?? 165,
      bmrKcal: _toInt(json['bmrKcal'], fallback: 1590),
      sedentaryTdeeKcal: _toInt(json['sedentaryTdeeKcal'], fallback: 1900),
      targetWeightJin: _toDouble(json['targetWeightJin']) ?? 132.0,
      dailyCalorieBudget: _toInt(json['dailyCalorieBudget'], fallback: 1900),
      exerciseBonusRatio: rawRatio.clamp(0.0, 1.0).toDouble(),
      proteinGoalG: rawP != null && rawP > 0 ? rawP : null,
      carbsGoalG: rawC != null && rawC > 0 ? rawC : null,
      fatGoalG: rawF != null && rawF > 0 ? rawF : null,
      preferences: (json['preferences'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'gender': gender,
        'age': age,
        'heightCm': heightCm,
        'bmrKcal': bmrKcal,
        'sedentaryTdeeKcal': sedentaryTdeeKcal,
        'targetWeightJin': targetWeightJin,
        'dailyCalorieBudget': dailyCalorieBudget,
        'exerciseBonusRatio': exerciseBonusRatio,
        if (proteinGoalG != null && proteinGoalG! > 0) 'proteinGoalG': proteinGoalG,
        if (carbsGoalG != null && carbsGoalG! > 0) 'carbsGoalG': carbsGoalG,
        if (fatGoalG != null && fatGoalG! > 0) 'fatGoalG': fatGoalG,
        'preferences': preferences,
      };

  UserProfile copyWith({
    String? gender,
    int? age,
    double? heightCm,
    int? bmrKcal,
    int? sedentaryTdeeKcal,
    double? targetWeightJin,
    int? dailyCalorieBudget,
    double? exerciseBonusRatio,
    int? proteinGoalG,
    bool clearProteinGoal = false,
    int? carbsGoalG,
    bool clearCarbsGoal = false,
    int? fatGoalG,
    bool clearFatGoal = false,
    String? preferences,
  }) {
    return UserProfile(
      gender: gender ?? this.gender,
      age: age ?? this.age,
      heightCm: heightCm ?? this.heightCm,
      bmrKcal: bmrKcal ?? this.bmrKcal,
      sedentaryTdeeKcal: sedentaryTdeeKcal ?? this.sedentaryTdeeKcal,
      targetWeightJin: targetWeightJin ?? this.targetWeightJin,
      dailyCalorieBudget: dailyCalorieBudget ?? this.dailyCalorieBudget,
      exerciseBonusRatio: (exerciseBonusRatio ?? this.exerciseBonusRatio).clamp(0.0, 1.0).toDouble(),
      proteinGoalG: clearProteinGoal ? null : (proteinGoalG ?? this.proteinGoalG),
      carbsGoalG: clearCarbsGoal ? null : (carbsGoalG ?? this.carbsGoalG),
      fatGoalG: clearFatGoal ? null : (fatGoalG ?? this.fatGoalG),
      preferences: preferences ?? this.preferences,
    );
  }
}

class AiPreset {
  final String id;
  final String title;
  final String baseUrl;
  final String model;
  final String visionBaseUrl;
  final String visionModel;
  final String note;
  final String apiKey;

  const AiPreset({
    required this.id,
    required this.title,
    required this.baseUrl,
    required this.model,
    required this.visionBaseUrl,
    required this.visionModel,
    required this.note,
    this.apiKey = '',
  });

  factory AiPreset.fromJson(Map<String, dynamic> json) {
    return AiPreset(
      id: (json['id'] ?? '').toString(),
      title: (json['title'] ?? '').toString(),
      baseUrl: (json['baseUrl'] ?? '').toString(),
      model: (json['model'] ?? '').toString(),
      visionBaseUrl: (json['visionBaseUrl'] ?? '').toString(),
      visionModel: (json['visionModel'] ?? '').toString(),
      note: (json['note'] ?? '').toString(),
      apiKey: (json['apiKey'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'baseUrl': baseUrl,
        'model': model,
        'visionBaseUrl': visionBaseUrl,
        'visionModel': visionModel,
        'note': note,
        if (apiKey.trim().isNotEmpty) 'apiKey': apiKey.trim(),
      };
}

const List<AiPreset> kAiPresets = [
  AiPreset(
    id: 'sensenova-6.9-flash',
    title: '商汤 · SenseNova 6.9 Flash',
    baseUrl: 'https://token.sensenova.cn/v1',
    model: 'sensenova-6.9-flash',
    visionBaseUrl: '',
    visionModel: '',
    note: '原生多模态，文字与图片一体解析（推荐主力）',
  ),
  AiPreset(
    id: 'sensenova-kimi-k3',
    title: '商汤 · Kimi K3 + 6.9 Flash 识图',
    baseUrl: 'https://token.sensenova.cn/v1',
    model: 'kimi-k3',
    visionBaseUrl: 'https://token.sensenova.cn/v1',
    visionModel: 'sensenova-6.9-flash',
    note: '长文复盘推理更强，图片自动走 6.9 Flash OCR',
  ),
  AiPreset(
    id: 'zhipu-free',
    title: '智谱 · GLM-4 Flash + 4V Flash',
    baseUrl: 'https://open.bigmodel.cn/api/paas/v4',
    model: 'glm-4-flash-250414',
    visionBaseUrl: 'https://open.bigmodel.cn/api/paas/v4',
    visionModel: 'glm-4v-flash',
    note: '免费组合：文本与视觉分流',
  ),
  AiPreset(
    id: 'deepseek-chat',
    title: 'DeepSeek · deepseek-chat',
    baseUrl: 'https://api.deepseek.com/v1',
    model: 'deepseek-chat',
    visionBaseUrl: 'https://open.bigmodel.cn/api/paas/v4',
    visionModel: 'glm-4v-flash',
    note: '纯文本主力，可搭配智谱 4V 识图',
  ),
];

class AiConfig {
  final String baseUrl;
  final String apiKey;
  final String model;
  final String visionBaseUrl;
  final String visionApiKey;
  final String visionModel;
  final Map<String, String> providerKeys;
  final List<AiPreset> customProviders;
  final List<String> hiddenPresetIds;

  const AiConfig({
    this.baseUrl = 'https://token.sensenova.cn/v1',
    this.apiKey = '',
    this.model = 'sensenova-6.9-flash',
    this.visionBaseUrl = '',
    this.visionApiKey = '',
    this.visionModel = '',
    this.providerKeys = const {},
    this.customProviders = const [],
    this.hiddenPresetIds = const [],
  });

  static String normalizeEndpoint(String? url) {
    final trimmed = (url ?? '').trim();
    if (trimmed.isEmpty) return '';
    return trimmed.replaceAll(RegExp(r'/+$'), '').toLowerCase();
  }

  ({String baseUrl, String apiKey, String model}) resolveRoute(bool hasImages) {
    final normPrimary = normalizeEndpoint(baseUrl);
    final resolvedPrimaryKey = apiKey.trim().isNotEmpty
        ? apiKey.trim()
        : (providerKeys[normPrimary] ?? '');

    if (hasImages && visionModel.trim().isNotEmpty) {
      final vUrl = visionBaseUrl.trim().isNotEmpty ? visionBaseUrl.trim() : baseUrl.trim();
      final normVision = normalizeEndpoint(vUrl);
      final vKey = visionApiKey.trim().isNotEmpty
          ? visionApiKey.trim()
          : (providerKeys[normVision] ?? resolvedPrimaryKey);
      return (baseUrl: vUrl, apiKey: vKey, model: visionModel.trim());
    }

    return (baseUrl: baseUrl.trim(), apiKey: resolvedPrimaryKey, model: model.trim());
  }

  factory AiConfig.fromJson(Map<String, dynamic> json) {
    final rawKeys = json['providerKeys'];
    final mappedKeys = <String, String>{};
    if (rawKeys is Map) {
      for (final entry in rawKeys.entries) {
        final nk = normalizeEndpoint(entry.key.toString());
        final val = entry.value.toString().trim();
        if (nk.isNotEmpty && val.isNotEmpty) {
          mappedKeys[nk] = val;
        }
      }
    }
    final bUrl = (json['baseUrl'] ?? 'https://token.sensenova.cn/v1').toString();
    final key = (json['apiKey'] ?? '').toString();
    final vUrl = (json['visionBaseUrl'] ?? '').toString();
    final vKey = (json['visionApiKey'] ?? '').toString();
    if (bUrl.isNotEmpty && key.trim().isNotEmpty) {
      mappedKeys[normalizeEndpoint(bUrl)] = key.trim();
    }
    if (vUrl.isNotEmpty && vKey.trim().isNotEmpty) {
      mappedKeys[normalizeEndpoint(vUrl)] = vKey.trim();
    }

    final rawCustom = json['customProviders'];
    final parsedCustom = <AiPreset>[];
    if (rawCustom is List) {
      for (final item in rawCustom) {
        if (item is Map) {
          final preset = AiPreset.fromJson(Map<String, dynamic>.from(item));
          if (preset.title.trim().isNotEmpty &&
              preset.baseUrl.trim().isNotEmpty &&
              preset.model.trim().isNotEmpty) {
            parsedCustom.add(preset);
          }
        }
      }
    }

    final rawHidden = json['hiddenPresetIds'];
    final parsedHidden = <String>[];
    if (rawHidden is List) {
      for (final item in rawHidden) {
        final s = item.toString().trim();
        if (s.isNotEmpty) parsedHidden.add(s);
      }
    }

    return AiConfig(
      baseUrl: bUrl,
      apiKey: key,
      model: (json['model'] ?? 'sensenova-6.9-flash').toString(),
      visionBaseUrl: vUrl,
      visionApiKey: vKey,
      visionModel: (json['visionModel'] ?? '').toString(),
      providerKeys: mappedKeys,
      customProviders: parsedCustom,
      hiddenPresetIds: parsedHidden,
    );
  }

  Map<String, dynamic> toJson() => {
        'baseUrl': baseUrl,
        'apiKey': apiKey,
        'model': model,
        'visionBaseUrl': visionBaseUrl,
        'visionApiKey': visionApiKey,
        'visionModel': visionModel,
        'providerKeys': providerKeys,
        if (customProviders.isNotEmpty)
          'customProviders': customProviders.map((e) => e.toJson()).toList(),
        if (hiddenPresetIds.isNotEmpty) 'hiddenPresetIds': hiddenPresetIds,
      };
}

class SyncConfig {
  final String serverUrl;
  final String pin;
  final String lastSyncAt;

  const SyncConfig({
    this.serverUrl = '',
    this.pin = '',
    this.lastSyncAt = '',
  });

  factory SyncConfig.fromJson(Map<String, dynamic> json) {
    return SyncConfig(
      serverUrl: (json['serverUrl'] ?? '').toString(),
      pin: (json['pin'] ?? '').toString(),
      lastSyncAt: (json['lastSyncAt'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'serverUrl': serverUrl,
        'pin': pin,
        'lastSyncAt': lastSyncAt,
      };
}

class DailySummary {
  final String date;
  final int intakeKcal;
  final double proteinG;
  final double carbsG;
  final double fatG;
  final int workoutKcal;
  final int budgetKcal;
  final int remainingKcal;
  final double? weightJin;
  final double? movingAvg7Jin;
  final bool hasHighSodium;
  final int draftCount;
  final int pendingAiCount;

  const DailySummary({
    required this.date,
    required this.intakeKcal,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    required this.workoutKcal,
    required this.budgetKcal,
    required this.remainingKcal,
    required this.weightJin,
    required this.movingAvg7Jin,
    required this.hasHighSodium,
    required this.draftCount,
    this.pendingAiCount = 0,
  });
}

class WeightPoint {
  final String date;
  final double weightJin;
  final double? movingAvg7Jin;
  final String? note;
  final List<String> bodyTags;

  const WeightPoint({
    required this.date,
    required this.weightJin,
    required this.movingAvg7Jin,
    this.note,
    this.bodyTags = const [],
  });
}

class WeeklySummary {
  final double distanceKm;
  final int? avgHr;
  final double? maDeltaJin;
  final double? weeklyRateJin;
  final String? estimatedGoalDate;

  const WeeklySummary({
    this.distanceKm = 0,
    this.avgHr,
    this.maDeltaJin,
    this.weeklyRateJin,
    this.estimatedGoalDate,
  });
}

class CalorieDay {
  final String date;
  final int intakeKcal;
  final int workoutKcal;
  final int budgetKcal;

  const CalorieDay({
    required this.date,
    required this.intakeKcal,
    required this.workoutKcal,
    required this.budgetKcal,
  });
}

class TrendsSnapshot {
  final DailySummary today;
  final List<WeightPoint> weightPoints;
  final List<CalorieDay> calorieDays;
  final WeeklySummary weeklySummary;

  const TrendsSnapshot({
    required this.today,
    required this.weightPoints,
    required this.calorieDays,
    this.weeklySummary = const WeeklySummary(),
  });
}

class FrequentEntryTemplate {
  final EntryItem sample;
  final int count;

  const FrequentEntryTemplate({
    required this.sample,
    required this.count,
  });
}

class ExportSnapshot {
  final String exportedAt;
  final UserProfile profile;
  final List<EntryItem> entries;
  final List<EntryItem> trashEntries;
  final List<ChatMessageItem> messages;
  final Map<String, List<String>> bodyTags;
  final Map<String, int> waterIntakeMl;
  final AiConfig? aiConfig;

  const ExportSnapshot({
    required this.exportedAt,
    required this.profile,
    required this.entries,
    required this.trashEntries,
    required this.messages,
    this.bodyTags = const {},
    this.waterIntakeMl = const {},
    this.aiConfig,
  });

  factory ExportSnapshot.fromJson(Map<String, dynamic> json) {
    final parsedTags = <String, List<String>>{};
    final rawTags = json['bodyTags'];
    if (rawTags is Map) {
      for (final entry in rawTags.entries) {
        final date = entry.key.toString().trim();
        if (date.isEmpty || entry.value is! List) continue;
        final tags = (entry.value as List)
            .map((e) => e.toString().trim())
            .where((e) => e.isNotEmpty)
            .toSet()
            .toList();
        if (tags.isNotEmpty) parsedTags[date] = tags;
      }
    }

    final parsedWater = <String, int>{};
    final rawWater = json['waterIntakeMl'];
    if (rawWater is Map) {
      for (final entry in rawWater.entries) {
        final date = entry.key.toString().trim();
        final ml = _toInt(entry.value);
        if (date.isNotEmpty && ml > 0) parsedWater[date] = ml;
      }
    }

    return ExportSnapshot(
      exportedAt: (json['exportedAt'] ?? '').toString(),
      profile: json['profile'] is Map
          ? UserProfile.fromJson(Map<String, dynamic>.from(json['profile'] as Map))
          : const UserProfile(),
      entries: (json['entries'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => EntryItem.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      trashEntries: (json['trashEntries'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => EntryItem.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      messages: (json['messages'] as List? ?? const [])
          .whereType<Map>()
          .map((e) => ChatMessageItem.fromJson(Map<String, dynamic>.from(e)))
          .toList(),
      bodyTags: parsedTags,
      waterIntakeMl: parsedWater,
      aiConfig: json['aiConfig'] is Map
          ? AiConfig.fromJson(Map<String, dynamic>.from(json['aiConfig'] as Map))
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
        'exportedAt': exportedAt,
        'profile': profile.toJson(),
        'entries': entries.map((e) => e.toExportJson()).toList(),
        'trashEntries': trashEntries.map((e) => e.toExportJson()).toList(),
        'messages': messages.map((m) => m.toExportJson()).toList(),
        if (bodyTags.isNotEmpty) 'bodyTags': bodyTags,
        if (waterIntakeMl.isNotEmpty) 'waterIntakeMl': waterIntakeMl,
        if (aiConfig != null) 'aiConfig': aiConfig!.toJson(),
      };
}

class ImportResult {
  final String mode;
  final int importedEntries;
  final int importedTrash;
  final int importedMessages;
  final int importedMediaFiles;
  final int skippedDuplicates;
  final bool profileRestored;
  final bool aiConfigImported;
  final int importedAiProviders;

  const ImportResult({
    required this.mode,
    required this.importedEntries,
    required this.importedTrash,
    required this.importedMessages,
    required this.importedMediaFiles,
    required this.skippedDuplicates,
    required this.profileRestored,
    this.aiConfigImported = false,
    this.importedAiProviders = 0,
  });
}

String normalizePayloadJson(String kind, Map<String, dynamic> raw) {
  final map = Map<String, dynamic>.from(raw);
  if (kind == EntryKinds.weight) {
    final jin = _toDouble(map['jin']);
    final kg = _toDouble(map['kg']);
    if (jin != null && kg == null) {
      map['kg'] = double.parse((jin / 2.0).toStringAsFixed(2));
    } else if (kg != null && jin == null) {
      map['jin'] = double.parse((kg * 2.0).toStringAsFixed(2));
    }
  }
  return jsonEncode(map);
}

int _toInt(Object? v, {int fallback = 0}) {
  if (v is int) return v;
  if (v is num) return v.round();
  if (v is String) return double.tryParse(v.trim())?.round() ?? fallback;
  return fallback;
}

double? _toDouble(Object? v) {
  if (v is double) return v;
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v.trim());
  return null;
}

bool _toBool(Object? v) {
  if (v is bool) return v;
  if (v is num) return v != 0;
  if (v is String) return v.trim().toLowerCase() == 'true';
  return false;
}
