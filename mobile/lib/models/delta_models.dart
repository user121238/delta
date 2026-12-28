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

enum DailyDietStatus {
  pending,
  empty,
  partial,
  completed;

  String get label => switch (this) {
        DailyDietStatus.pending => '待整理',
        DailyDietStatus.empty => '未记录',
        DailyDietStatus.partial => '部分记录',
        DailyDietStatus.completed => '已完成',
      };
}

abstract final class NetworkConsentScopes {
  static const String onlinePoem = 'poem:v2.jinrishici.com';
  static const String weatherForecast = 'weather:api.open-meteo.com';
  static const String weatherSearch = 'weather_search:online';

  static String hostOf(String baseUrl) {
    final trimmed = baseUrl.trim();
    if (trimmed.isEmpty) return '';
    final uri = Uri.tryParse(trimmed);
    if (uri != null && uri.host.trim().isNotEmpty) {
      return uri.host.trim().toLowerCase();
    }
    return trimmed.replaceAll(RegExp(r'^https?://'), '').split('/').first.toLowerCase();
  }

  static String aiHost(String baseUrl) {
    final host = hostOf(baseUrl);
    return host.isEmpty ? 'ai:unknown' : 'ai:$host';
  }

  static String aiPing(String baseUrl) => '${aiHost(baseUrl)}:ping';
  static String aiText(String baseUrl) => '${aiHost(baseUrl)}:text';
  static String aiImages(String baseUrl) => '${aiHost(baseUrl)}:images';
  static String aiVisionOcr(String baseUrl) => '${aiHost(baseUrl)}:vision_ocr';
  static String aiExplain(String baseUrl, String scopeKeySuffix) =>
      '${aiHost(baseUrl)}:explain:${scopeKeySuffix.isEmpty ? 'none' : scopeKeySuffix}';

  static bool isScopedExplainScope(String scope) =>
      scope.startsWith('ai:') && scope.contains(':explain:');

  /// Legacy bare `ai:<host>` scopes did not distinguish data categories
  /// (e.g. ping vs photos) and must never auto-authorize new requests.
  static bool isLegacyBareAiHostScope(String scope) =>
      scope.startsWith('ai:') && !scope.substring(3).contains(':');
}

final RegExp isoDateKeyPattern = RegExp(r'^\d{4}-\d{2}-\d{2}$');

bool isValidIsoDateKey(String raw) => isoDateKeyPattern.hasMatch(raw.trim());

bool entryAffectsDiet(String kind, String status) =>
    kind == EntryKinds.meal ||
    (kind == EntryKinds.note && status == EntryStatuses.pendingAi);

abstract final class FoodSourceLabels {
  static const String packaging = '包装标注';
  static const String personalCalibration = '个人校准';
  static const String offlineReference = '离线食物参考';
  static const String aiEstimate = 'AI 估算';
  static const String manual = '手动输入';
  static const String pending = '待补充';

  static const List<String> all = [
    packaging,
    personalCalibration,
    offlineReference,
    aiEstimate,
    manual,
    pending,
  ];

  static String normalize(String? raw, {String fallback = pending}) {
    final clean = (raw ?? '').trim();
    if (clean.isEmpty) return fallback;
    if (clean == '食物参考表' || clean == '食物参考' || clean == '参考成分表') {
      return offlineReference;
    }
    return clean;
  }
}

abstract final class MealSlots {
  static const String breakfast = 'breakfast';
  static const String lunch = 'lunch';
  static const String dinner = 'dinner';
  static const String snack = 'snack';
  static const String any = 'any';

  static const List<String> ordered = [breakfast, lunch, dinner, snack, any];

  static String labelOf(String slot) => switch (slot) {
        breakfast => '早餐',
        lunch => '午餐',
        dinner => '晚餐',
        snack => '加餐',
        _ => '通用',
      };

  static String normalize(String? raw) {
    final clean = (raw ?? '').trim().toLowerCase();
    return ordered.contains(clean) ? clean : any;
  }

  static String recommendFor(DateTime time) {
    final minutes = time.hour * 60 + time.minute;
    if (minutes >= 240 && minutes < 630) return breakfast; // 04:00 - 10:29
    if (minutes >= 630 && minutes < 870) return lunch; // 10:30 - 14:29
    if (minutes >= 1020 && minutes < 1230) return dinner; // 17:00 - 20:29
    return snack;
  }

  static String inferFromOccurredAt(String occurredAt) {
    final dt = DateTime.tryParse(occurredAt);
    if (dt != null) return recommendFor(dt);
    return any;
  }
}

double roundMacro1(double value) =>
    double.parse(value.toStringAsFixed(1));

String formatQtyNumber(double value) {
  if (!value.isFinite) return '0';
  final rounded = double.parse(value.toStringAsFixed(2));
  if ((rounded - rounded.round()).abs() < 0.01) return rounded.round().toString();
  final oneDec = double.parse(rounded.toStringAsFixed(1));
  if ((rounded - oneDec).abs() < 0.01) return oneDec.toStringAsFixed(1);
  return rounded.toStringAsFixed(2);
}

String buildFoodSpecKey({
  required String name,
  String brandOrSpec = '',
  String portion = '1份',
}) {
  final n = name.trim().toLowerCase();
  final b = brandOrSpec.trim().toLowerCase();
  final p = (portion.trim().isEmpty ? '1份' : portion.trim()).toLowerCase();
  return '$n|$b|$p';
}

const List<String> kBodyStateTags = ['晚睡', '酸痛', '高钠', '储水'];

abstract final class WeatherConditions {
  static const String sunny = 'sunny';
  static const String cloudy = 'cloudy';
  static const String rain = 'rain';
  static const String cold = 'cold';
  static const String warm = 'warm';

  static const Set<String> all = {sunny, cloudy, rain, cold, warm};
}

String classifyWeatherCondition({
  int? wmoCode,
  double? tempMin,
  double? tempMax,
}) {
  if (wmoCode != null && wmoCode >= 51 && wmoCode <= 99) {
    return WeatherConditions.rain;
  }
  if (tempMin != null && tempMin <= 13.0) {
    return WeatherConditions.cold;
  }
  if (tempMax != null && tempMax >= 29.0) {
    return WeatherConditions.warm;
  }
  if (wmoCode == 0 || wmoCode == 1) {
    return WeatherConditions.sunny;
  }
  return WeatherConditions.cloudy;
}

String wmoWeatherLabel(int? code) {
  if (code == null) return '多云';
  if (code == 0) return '晴';
  if (code == 1) return '少云';
  if (code == 2) return '多云';
  if (code == 3) return '阴';
  if (code == 45 || code == 48) return '雾';
  if (code >= 51 && code <= 55) return '毛毛雨';
  if (code == 56 || code == 57) return '冻雨';
  if (code == 61) return '小雨';
  if (code == 63) return '中雨';
  if (code == 65) return '大雨';
  if (code == 66 || code == 67) return '冻雨';
  if (code == 71) return '小雪';
  if (code == 73) return '中雪';
  if (code == 75 || code == 77) return '大雪';
  if (code >= 80 && code <= 82) return '阵雨';
  if (code == 85 || code == 86) return '阵雪';
  if (code >= 95 && code <= 99) return '雷阵雨';
  return '多云';
}

class DailyWeather {
  final String date;
  final int? wmoCode;
  final String condition;
  final String label;
  final double? tempMin;
  final double? tempMax;
  final double? tempCurrent;
  final bool isManual;
  final String updatedAt;

  const DailyWeather({
    required this.date,
    this.wmoCode,
    required this.condition,
    required this.label,
    this.tempMin,
    this.tempMax,
    this.tempCurrent,
    this.isManual = false,
    required this.updatedAt,
  });

  String get displayText {
    final tempStr = _formatTempText();
    final cleanLabel = label.trim();
    if (tempStr.isEmpty) return cleanLabel;
    if (cleanLabel.isEmpty) return tempStr;
    return '$tempStr $cleanLabel';
  }

  String _formatTempText() {
    if (tempCurrent != null) {
      return '${tempCurrent!.round()}°';
    }
    if (tempMin != null && tempMax != null) {
      return '${tempMin!.round()}°–${tempMax!.round()}°';
    }
    if (tempMin != null) return '${tempMin!.round()}°';
    if (tempMax != null) return '${tempMax!.round()}°';
    return '';
  }

  factory DailyWeather.fromJson(Map<String, dynamic> json) {
    final rawWmo = json['wmoCode'] ?? json['wmo_code'];
    final wmo = rawWmo == null ? null : _toInt(rawWmo);
    final tMin = _toDouble(json['tempMin'] ?? json['temp_min']);
    final tMax = _toDouble(json['tempMax'] ?? json['temp_max']);
    final tCur = _toDouble(json['tempCurrent'] ?? json['temp_current']);
    final rawCond = (json['condition'] ?? '').toString().trim();
    final cond = WeatherConditions.all.contains(rawCond)
        ? rawCond
        : classifyWeatherCondition(wmoCode: wmo, tempMin: tMin, tempMax: tMax);
    final rawLabel = (json['label'] ?? '').toString().trim();
    return DailyWeather(
      date: (json['date'] ?? '').toString().trim(),
      wmoCode: wmo,
      condition: cond,
      label: rawLabel.isNotEmpty ? rawLabel : wmoWeatherLabel(wmo),
      tempMin: tMin,
      tempMax: tMax,
      tempCurrent: tCur,
      isManual: _toBool(json['isManual'] ?? json['is_manual']),
      updatedAt: (json['updatedAt'] ?? json['updated_at'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'date': date,
        if (wmoCode != null) 'wmoCode': wmoCode,
        'condition': condition,
        'label': label,
        if (tempMin != null) 'tempMin': tempMin,
        if (tempMax != null) 'tempMax': tempMax,
        if (tempCurrent != null) 'tempCurrent': tempCurrent,
        'isManual': isManual,
        'updatedAt': updatedAt,
      };
}

class WeatherSettings {
  final bool enabled;
  final String cityName;
  final double? latitude;
  final double? longitude;

  const WeatherSettings({
    this.enabled = false,
    this.cityName = '',
    this.latitude,
    this.longitude,
  });

  bool get hasCity =>
      cityName.trim().isNotEmpty && latitude != null && longitude != null;

  factory WeatherSettings.fromJson(Map<String, dynamic> json) {
    return WeatherSettings(
      enabled: _toBool(json['enabled']),
      cityName: (json['cityName'] ?? '').toString().trim(),
      latitude: _toDouble(json['latitude']),
      longitude: _toDouble(json['longitude']),
    );
  }

  Map<String, dynamic> toJson() => {
        'enabled': enabled,
        'cityName': cityName,
        if (latitude != null) 'latitude': latitude,
        if (longitude != null) 'longitude': longitude,
      };

  WeatherSettings copyWith({
    bool? enabled,
    String? cityName,
    double? latitude,
    double? longitude,
    bool clearCity = false,
  }) {
    return WeatherSettings(
      enabled: enabled ?? this.enabled,
      cityName: clearCity ? '' : (cityName ?? this.cityName),
      latitude: clearCity ? null : (latitude ?? this.latitude),
      longitude: clearCity ? null : (longitude ?? this.longitude),
    );
  }
}

class MealItem {
  final String name;
  final String? brandOrSpec;
  final double? quantity;
  final String? unit;
  final String? amount;
  final int kcal;
  final bool kcalKnown;
  final double? proteinG;
  final double? carbsG;
  final double? fatG;
  final String? source;

  const MealItem({
    required this.name,
    this.brandOrSpec,
    this.quantity,
    this.unit,
    this.amount,
    required this.kcal,
    this.kcalKnown = true,
    this.proteinG,
    this.carbsG,
    this.fatG,
    this.source,
  });

  int? get knownKcal => kcalKnown ? kcal : null;
  bool get hasMacros => proteinG != null || carbsG != null || fatG != null;
  bool get hasUnknownMacros => proteinG == null || carbsG == null || fatG == null;
  String get displaySource => FoodSourceLabels.normalize(source);
  String get specKey => buildFoodSpecKey(
        name: name,
        brandOrSpec: brandOrSpec ?? '',
        portion: (amount != null && amount!.trim().isNotEmpty)
            ? amount!.trim()
            : (quantity != null && unit != null && unit!.trim().isNotEmpty)
                ? '${formatQtyNumber(quantity!)}${unit!.trim()}'
                : '1份',
      );

  String? get displayAmount {
    if (amount != null && amount!.trim().isNotEmpty) return amount!.trim();
    if (quantity != null && quantity! > 0 && unit != null && unit!.trim().isNotEmpty) {
      return '${formatQtyNumber(quantity!)}${unit!.trim()}';
    }
    if (quantity != null && quantity! > 0) {
      return '${formatQtyNumber(quantity!)}份';
    }
    return null;
  }

  /// Scales this immutable base item by [multiplier] without cumulative rounding drift.
  MealItem scaleFromBase(double multiplier) {
    final m = (!multiplier.isFinite || multiplier <= 0) ? 1.0 : multiplier;
    final nextQty = quantity != null && quantity! > 0
        ? double.parse((quantity! * m).toStringAsFixed(2))
        : null;
    String? nextAmount = amount;
    if (nextQty != null && unit != null && unit!.trim().isNotEmpty) {
      nextAmount = '${formatQtyNumber(nextQty)}${unit!.trim()}';
    } else if ((m - 1.0).abs() >= 0.01 && amount != null && amount!.trim().isNotEmpty) {
      nextAmount = '${formatQtyNumber(m)}×${amount!.trim()}';
    }
    return MealItem(
      name: name,
      brandOrSpec: brandOrSpec,
      quantity: nextQty,
      unit: unit,
      amount: nextAmount,
      kcal: kcalKnown ? (kcal * m).round().clamp(0, 50000) : 0,
      kcalKnown: kcalKnown,
      proteinG: proteinG != null ? roundMacro1(proteinG! * m) : null,
      carbsG: carbsG != null ? roundMacro1(carbsG! * m) : null,
      fatG: fatG != null ? roundMacro1(fatG! * m) : null,
      source: source,
    );
  }

  MealItem copyWith({
    String? name,
    String? brandOrSpec,
    bool clearBrandOrSpec = false,
    double? quantity,
    bool clearQuantity = false,
    String? unit,
    bool clearUnit = false,
    String? amount,
    bool clearAmount = false,
    int? kcal,
    bool? kcalKnown,
    double? proteinG,
    bool clearProtein = false,
    double? carbsG,
    bool clearCarbs = false,
    double? fatG,
    bool clearFat = false,
    String? source,
    bool clearSource = false,
  }) {
    return MealItem(
      name: name ?? this.name,
      brandOrSpec: clearBrandOrSpec ? null : (brandOrSpec ?? this.brandOrSpec),
      quantity: clearQuantity ? null : (quantity ?? this.quantity),
      unit: clearUnit ? null : (unit ?? this.unit),
      amount: clearAmount ? null : (amount ?? this.amount),
      kcal: kcal ?? this.kcal,
      kcalKnown: kcalKnown ?? this.kcalKnown,
      proteinG: clearProtein ? null : (proteinG ?? this.proteinG),
      carbsG: clearCarbs ? null : (carbsG ?? this.carbsG),
      fatG: clearFat ? null : (fatG ?? this.fatG),
      source: clearSource ? null : (source ?? this.source),
    );
  }

  factory MealItem.fromJson(Map<String, dynamic> json) {
    final hasExplicitKnown = json.containsKey('kcal_known');
    final rawKcal = json['kcal'];
    final kcalKnown = hasExplicitKnown
        ? _toBool(json['kcal_known'])
        : (json.containsKey('kcal') ? rawKcal != null : true);
    final rawBrand = (json['brand_or_spec'] ?? json['brandOrSpec'] ?? '').toString().trim();
    final rawUnit = (json['unit'] ?? '').toString().trim();
    final rawSource = (json['source'] ?? '').toString().trim();
    return MealItem(
      name: (json['name'] ?? '').toString(),
      brandOrSpec: rawBrand.isEmpty ? null : rawBrand,
      quantity: _nonNegDouble(json['quantity']),
      unit: rawUnit.isEmpty ? null : rawUnit,
      amount: json['amount']?.toString(),
      kcal: kcalKnown ? _toInt(rawKcal) : 0,
      kcalKnown: kcalKnown,
      proteinG: _nonNegDouble(json['protein_g']),
      carbsG: _nonNegDouble(json['carbs_g']),
      fatG: _nonNegDouble(json['fat_g']),
      source: rawSource.isEmpty ? null : FoodSourceLabels.normalize(rawSource),
    );
  }

  Map<String, dynamic> toJson() => {
        'name': name,
        if (brandOrSpec != null && brandOrSpec!.trim().isNotEmpty)
          'brand_or_spec': brandOrSpec!.trim(),
        if (quantity != null && quantity!.isFinite && quantity! > 0)
          'quantity': quantity,
        if (unit != null && unit!.trim().isNotEmpty) 'unit': unit!.trim(),
        if (amount != null && amount!.isNotEmpty) 'amount': amount,
        if (kcalKnown) 'kcal': kcal else 'kcal': null,
        if (!kcalKnown) 'kcal_known': false,
        if (proteinG != null && proteinG!.isFinite) 'protein_g': proteinG,
        if (carbsG != null && carbsG!.isFinite) 'carbs_g': carbsG,
        if (fatG != null && fatG!.isFinite) 'fat_g': fatG,
        if (source != null && source!.trim().isNotEmpty)
          'source': FoodSourceLabels.normalize(source),
      };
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

  /// Explicit zero is known energy; a missing or invalid kcal value is unknown.
  int? get knownKcal {
    final raw = payload['kcal'];
    double? value;
    if (raw is num) {
      value = raw.toDouble();
    } else if (raw is String) {
      value = double.tryParse(raw.trim());
    }
    if (value == null || !value.isFinite || value < 0) return null;
    return value.round();
  }

  int get kcal => knownKcal ?? 0;
  double? get knownProteinG => _nonNegDouble(payload['protein_g']);
  double? get knownCarbsG => _nonNegDouble(payload['carbs_g']);
  double? get knownFatG => _nonNegDouble(payload['fat_g']);
  double get proteinG => knownProteinG ?? 0;
  double get carbsG => knownCarbsG ?? 0;
  double get fatG => knownFatG ?? 0;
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
  final bool budgetConfirmed;
  final bool budgetNeedsReview;
  final bool targetWeightConfirmed;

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
    this.budgetConfirmed = true,
    this.budgetNeedsReview = false,
    this.targetWeightConfirmed = true,
  });

  const UserProfile.unconfigured({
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
    this.preferences = '',
  })  : budgetConfirmed = false,
        budgetNeedsReview = false,
        targetWeightConfirmed = false;

  int? get confirmedBaseBudgetKcal => budgetConfirmed ? dailyCalorieBudget : null;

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

  /// Confirmed macro goals return null when the user has neither set custom
  /// macro goals nor confirmed a daily calorie budget.
  int? get confirmedProteinGoalG {
    if (proteinGoalG != null && proteinGoalG! > 0) return proteinGoalG!;
    return budgetConfirmed ? effectiveProteinGoalG : null;
  }

  int? get confirmedCarbsGoalG {
    if (carbsGoalG != null && carbsGoalG! > 0) return carbsGoalG!;
    return budgetConfirmed ? effectiveCarbsGoalG : null;
  }

  int? get confirmedFatGoalG {
    if (fatGoalG != null && fatGoalG! > 0) return fatGoalG!;
    return budgetConfirmed ? effectiveFatGoalG : null;
  }

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    final rawRatio = _toDouble(json['exerciseBonusRatio']) ?? 0.5;
    final rawP = json['proteinGoalG'] != null ? _toInt(json['proteinGoalG']) : null;
    final rawC = json['carbsGoalG'] != null ? _toInt(json['carbsGoalG']) : null;
    final rawF = json['fatGoalG'] != null ? _toInt(json['fatGoalG']) : null;
    final hasConfirmedKey = json.containsKey('budgetConfirmed');
    final budgetConfirmed = hasConfirmedKey ? _toBool(json['budgetConfirmed']) : false;
    final budgetNeedsReview = json.containsKey('budgetNeedsReview')
        ? _toBool(json['budgetNeedsReview'])
        : !hasConfirmedKey;
    final targetWeightConfirmed = json.containsKey('targetWeightConfirmed')
        ? _toBool(json['targetWeightConfirmed'])
        : false;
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
      budgetConfirmed: budgetConfirmed,
      budgetNeedsReview: budgetNeedsReview,
      targetWeightConfirmed: targetWeightConfirmed,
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
        'budgetConfirmed': budgetConfirmed,
        if (budgetNeedsReview) 'budgetNeedsReview': budgetNeedsReview,
        'targetWeightConfirmed': targetWeightConfirmed,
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
    bool? budgetConfirmed,
    bool? budgetNeedsReview,
    bool? targetWeightConfirmed,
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
      budgetConfirmed: budgetConfirmed ?? this.budgetConfirmed,
      budgetNeedsReview: budgetNeedsReview ?? this.budgetNeedsReview,
      targetWeightConfirmed: targetWeightConfirmed ?? this.targetWeightConfirmed,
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

  static const String providerIdKeyPrefix = 'id:';

  static String keySlotForProviderId(String id) => '$providerIdKeyPrefix${id.trim()}';

  static bool isProviderIdKey(String key) => key.startsWith(providerIdKeyPrefix);

  static String? findPresetId({
    required String baseUrl,
    required String model,
    List<AiPreset> customProviders = const [],
  }) {
    final norm = normalizeEndpoint(baseUrl);
    final m = model.trim();
    if (norm.isEmpty || m.isEmpty) return null;
    for (final p in customProviders) {
      if (normalizeEndpoint(p.baseUrl) == norm && p.model.trim() == m) {
        return p.id;
      }
    }
    for (final p in kAiPresets) {
      if (normalizeEndpoint(p.baseUrl) == norm && p.model.trim() == m) {
        return p.id;
      }
    }
    return null;
  }

  String keyForPreset(AiPreset preset) {
    if (preset.apiKey.trim().isNotEmpty) return preset.apiKey.trim();
    final idKey = (providerKeys[keySlotForProviderId(preset.id)] ?? '').trim();
    if (idKey.isNotEmpty) return idKey;
    return (providerKeys[normalizeEndpoint(preset.baseUrl)] ?? '').trim();
  }

  ({String baseUrl, String apiKey, String model}) resolveRoute(bool hasImages) {
    final normPrimary = normalizeEndpoint(baseUrl);
    final matchedId = findPresetId(
      baseUrl: baseUrl,
      model: model,
      customProviders: customProviders,
    );
    final idPrimaryKey =
        matchedId != null ? (providerKeys[keySlotForProviderId(matchedId)] ?? '').trim() : '';
    final resolvedPrimaryKey = apiKey.trim().isNotEmpty
        ? apiKey.trim()
        : (idPrimaryKey.isNotEmpty ? idPrimaryKey : (providerKeys[normPrimary] ?? ''));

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
        final rawKey = entry.key.toString().trim();
        final val = entry.value.toString().trim();
        if (rawKey.isEmpty || val.isEmpty) continue;
        if (isProviderIdKey(rawKey)) {
          mappedKeys[rawKey] = val;
        } else {
          final nk = normalizeEndpoint(rawKey);
          if (nk.isNotEmpty) mappedKeys[nk] = val;
        }
      }
    }
    final bUrl = (json['baseUrl'] ?? 'https://token.sensenova.cn/v1').toString();
    final key = (json['apiKey'] ?? '').toString();
    final vUrl = (json['visionBaseUrl'] ?? '').toString();
    final vKey = (json['visionApiKey'] ?? '').toString();
    final modelStr = (json['model'] ?? 'sensenova-6.9-flash').toString();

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
            if (preset.apiKey.trim().isNotEmpty) {
              mappedKeys.putIfAbsent(
                keySlotForProviderId(preset.id),
                () => preset.apiKey.trim(),
              );
            }
          }
        }
      }
    }

    if (bUrl.isNotEmpty && key.trim().isNotEmpty) {
      final matchedId = findPresetId(
        baseUrl: bUrl,
        model: modelStr,
        customProviders: parsedCustom,
      );
      if (matchedId != null) {
        mappedKeys[keySlotForProviderId(matchedId)] = key.trim();
      } else {
        mappedKeys[normalizeEndpoint(bUrl)] = key.trim();
      }
    }
    if (vUrl.isNotEmpty && vKey.trim().isNotEmpty) {
      mappedKeys[normalizeEndpoint(vUrl)] = vKey.trim();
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
      model: modelStr,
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

class DailyEnergySummary {
  final String date;
  final int? baseBudgetKcal;
  final int workoutKcal;
  final int? exerciseBonusKcal;
  final int? effectiveBudgetKcal;
  final int intakeKcal;
  final int? remainingKcal;
  final int confirmedMealCount;
  final bool hasConfirmedMeal;
  final bool hasUnknownMealEnergy;
  final bool hasPendingMeal;
  final bool isClosedByUser;
  final bool isReopened;

  const DailyEnergySummary({
    required this.date,
    required this.baseBudgetKcal,
    required this.workoutKcal,
    required this.exerciseBonusKcal,
    required this.effectiveBudgetKcal,
    required this.intakeKcal,
    required this.remainingKcal,
    required this.confirmedMealCount,
    required this.hasConfirmedMeal,
    required this.hasUnknownMealEnergy,
    required this.hasPendingMeal,
    this.isClosedByUser = false,
    this.isReopened = false,
  });

  bool get hasDeterminedRemaining => remainingKcal != null;
  bool get isOverBudget => remainingKcal != null && remainingKcal! < 0;

  DailyDietStatus get dietStatus {
    if (hasPendingMeal || hasUnknownMealEnergy) {
      return DailyDietStatus.pending;
    }
    if (!hasConfirmedMeal) {
      return DailyDietStatus.empty;
    }
    return isClosedByUser ? DailyDietStatus.completed : DailyDietStatus.partial;
  }

  bool get isClosed => dietStatus == DailyDietStatus.completed;
  bool get canCloseDiet =>
      hasConfirmedMeal && !hasPendingMeal && !hasUnknownMealEnergy && !isClosedByUser;

  factory DailyEnergySummary.fromTotals({
    required String date,
    required int? baseBudgetKcal,
    required double? exerciseBonusRatio,
    required int workoutKcal,
    required int knownIntakeKcal,
    int confirmedMealCount = 0,
    required bool hasConfirmedMeal,
    bool hasUnknownMealEnergy = false,
    bool hasPendingMeal = false,
    bool isClosedByUser = false,
    bool isReopened = false,
  }) {
    int? exerciseBonusKcal;
    if (exerciseBonusRatio != null && exerciseBonusRatio.isFinite) {
      exerciseBonusKcal = (workoutKcal * exerciseBonusRatio).round();
    }
    int? effectiveBudgetKcal;
    if (baseBudgetKcal != null && exerciseBonusKcal != null) {
      effectiveBudgetKcal = baseBudgetKcal + exerciseBonusKcal;
    }
    int? remainingKcal;
    if (hasConfirmedMeal &&
        !hasUnknownMealEnergy &&
        effectiveBudgetKcal != null) {
      remainingKcal = effectiveBudgetKcal - knownIntakeKcal;
    }
    return DailyEnergySummary(
      date: date,
      baseBudgetKcal: baseBudgetKcal,
      workoutKcal: workoutKcal,
      exerciseBonusKcal: exerciseBonusKcal,
      effectiveBudgetKcal: effectiveBudgetKcal,
      intakeKcal: knownIntakeKcal,
      remainingKcal: remainingKcal,
      confirmedMealCount: confirmedMealCount,
      hasConfirmedMeal: hasConfirmedMeal,
      hasUnknownMealEnergy: hasUnknownMealEnergy,
      hasPendingMeal: hasPendingMeal,
      isClosedByUser: isClosedByUser,
      isReopened: isReopened,
    );
  }

  factory DailyEnergySummary.fromEntries({
    required String date,
    required Iterable<EntryItem> entries,
    required int? baseBudgetKcal,
    required double? exerciseBonusRatio,
    bool isClosedByUser = false,
    bool isReopened = false,
  }) {
    var workoutKcal = 0;
    var intakeKcal = 0;
    var confirmedMealCount = 0;
    var hasUnknownMealEnergy = false;
    var hasPendingMeal = false;

    for (final entry in entries) {
      if (entry.occurredDate != date) continue;
      if (entry.status == EntryStatuses.confirmed) {
        if (entry.kind == EntryKinds.meal) {
          confirmedMealCount++;
          final kcal = entry.knownKcal;
          if (kcal == null) {
            hasUnknownMealEnergy = true;
          } else {
            intakeKcal += kcal;
          }
        } else if (entry.kind == EntryKinds.workout) {
          workoutKcal += entry.activeKcal;
        }
      } else if (entryAffectsDiet(entry.kind, entry.status)) {
        hasPendingMeal = true;
      }
    }

    return DailyEnergySummary.fromTotals(
      date: date,
      baseBudgetKcal: baseBudgetKcal,
      exerciseBonusRatio: exerciseBonusRatio,
      workoutKcal: workoutKcal,
      knownIntakeKcal: intakeKcal,
      confirmedMealCount: confirmedMealCount,
      hasConfirmedMeal: confirmedMealCount > 0,
      hasUnknownMealEnergy: hasUnknownMealEnergy,
      hasPendingMeal: hasPendingMeal,
      isClosedByUser: isClosedByUser,
      isReopened: isReopened,
    );
  }
}

class WeeklyDietSummary {
  final int totalDays;
  final int completedDays;
  final int partialDays;
  final int emptyDays;
  final int pendingDays;
  final int completedWithBudgetDays;
  final int withinBudgetDays;
  final int? avgCompletedIntakeKcal;

  const WeeklyDietSummary({
    this.totalDays = 0,
    this.completedDays = 0,
    this.partialDays = 0,
    this.emptyDays = 0,
    this.pendingDays = 0,
    this.completedWithBudgetDays = 0,
    this.withinBudgetDays = 0,
    this.avgCompletedIntakeKcal,
  });

  factory WeeklyDietSummary.fromEnergies(Iterable<DailyEnergySummary> days) {
    var total = 0;
    var completed = 0;
    var partial = 0;
    var empty = 0;
    var pending = 0;
    var withBudget = 0;
    var withinBudget = 0;
    var completedIntakeSum = 0;

    for (final day in days) {
      total++;
      switch (day.dietStatus) {
        case DailyDietStatus.completed:
          completed++;
          completedIntakeSum += day.intakeKcal;
          if (day.effectiveBudgetKcal != null && day.remainingKcal != null) {
            withBudget++;
            if (day.remainingKcal! >= 0) withinBudget++;
          }
        case DailyDietStatus.partial:
          partial++;
        case DailyDietStatus.empty:
          empty++;
        case DailyDietStatus.pending:
          pending++;
      }
    }

    return WeeklyDietSummary(
      totalDays: total,
      completedDays: completed,
      partialDays: partial,
      emptyDays: empty,
      pendingDays: pending,
      completedWithBudgetDays: withBudget,
      withinBudgetDays: withinBudget,
      avgCompletedIntakeKcal:
          completed > 0 ? (completedIntakeSum / completed).round() : null,
    );
  }

  String get coverageText =>
      totalDays > 0 ? '完整度 $completedDays/$totalDays 天' : '暂无可比较数据';

  String? get withinBudgetText => completedWithBudgetDays > 0
      ? '预算内 $withinBudgetDays/$completedWithBudgetDays'
      : null;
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
  final DailyEnergySummary? energy;
  final bool hasAnyKnownProtein;
  final bool hasAnyKnownCarbs;
  final bool hasAnyKnownFat;
  final bool hasUnknownProtein;
  final bool hasUnknownCarbs;
  final bool hasUnknownFat;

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
    this.energy,
    this.hasAnyKnownProtein = true,
    this.hasAnyKnownCarbs = true,
    this.hasAnyKnownFat = true,
    this.hasUnknownProtein = false,
    this.hasUnknownCarbs = false,
    this.hasUnknownFat = false,
  });

  bool get hasConfirmedMeal => energy?.hasConfirmedMeal ?? intakeKcal > 0;
  bool get hasUnknownMealEnergy => energy?.hasUnknownMealEnergy ?? false;
  bool get hasPendingMeal => energy?.hasPendingMeal ?? false;

  String formatMacroText(double value, {required bool hasAnyKnown, required bool hasUnknown}) {
    if (!hasConfirmedMeal) return '未记录';
    if (!hasAnyKnown) return '待补充';
    final numText = value == value.roundToDouble()
        ? '${value.round()}g'
        : '${value.toStringAsFixed(1)}g';
    return hasUnknown ? '已记 $numText（部分待补充）' : numText;
  }

  String get proteinText => formatMacroText(
        proteinG,
        hasAnyKnown: hasAnyKnownProtein,
        hasUnknown: hasUnknownProtein,
      );
  String get carbsText => formatMacroText(
        carbsG,
        hasAnyKnown: hasAnyKnownCarbs,
        hasUnknown: hasUnknownCarbs,
      );
  String get fatText => formatMacroText(
        fatG,
        hasAnyKnown: hasAnyKnownFat,
        hasUnknown: hasUnknownFat,
      );

  DailyEnergySummary resolveEnergy(UserProfile profile) {
    if (energy != null) return energy!;
    final hasMeal = intakeKcal > 0;
    final baseBudget = profile.confirmedBaseBudgetKcal;
    final bonus = baseBudget == null ? (workoutKcal * profile.exerciseBonusRatio).round() : budgetKcal - baseBudget;
    final effectiveBudget = baseBudget == null ? null : budgetKcal;
    return DailyEnergySummary(
      date: date,
      baseBudgetKcal: baseBudget,
      workoutKcal: workoutKcal,
      exerciseBonusKcal: bonus >= 0 ? bonus : null,
      effectiveBudgetKcal: effectiveBudget,
      intakeKcal: intakeKcal,
      remainingKcal: (hasMeal && effectiveBudget != null) ? remainingKcal : null,
      confirmedMealCount: hasMeal ? 1 : 0,
      hasConfirmedMeal: hasMeal,
      hasUnknownMealEnergy: false,
      hasPendingMeal: false,
    );
  }
}

class WeightPoint {
  final String date;
  final double weightJin;
  final int sampleDays;
  final double? movingAvg7Jin;
  final String? note;
  final List<String> bodyTags;

  const WeightPoint({
    required this.date,
    required this.weightJin,
    required this.movingAvg7Jin,
    this.sampleDays = 1,
    this.note,
    this.bodyTags = const [],
  });
}

class WeeklySummary {
  final double distanceKm;
  final int? avgHr;
  final double? maDeltaJin;
  final int currentWeightDays;
  final int previousWeightDays;
  final double? weeklyRateJin;
  final String? estimatedGoalDate;
  final WeeklyDietSummary dietSummary;

  const WeeklySummary({
    this.distanceKm = 0,
    this.avgHr,
    this.maDeltaJin,
    this.currentWeightDays = 0,
    this.previousWeightDays = 0,
    this.weeklyRateJin,
    this.estimatedGoalDate,
    this.dietSummary = const WeeklyDietSummary(),
  });
}

class CalorieDay {
  final String date;
  final int intakeKcal;
  final int workoutKcal;
  final int budgetKcal;
  final DailyEnergySummary? energy;

  const CalorieDay({
    required this.date,
    required this.intakeKcal,
    required this.workoutKcal,
    required this.budgetKcal,
    this.energy,
  });

  bool get hasConfirmedMeal => energy?.hasConfirmedMeal ?? intakeKcal > 0;

  DailyEnergySummary resolveEnergy(UserProfile profile) {
    return energy ??
        DailyEnergySummary.fromTotals(
          date: date,
          baseBudgetKcal: profile.confirmedBaseBudgetKcal,
          exerciseBonusRatio: profile.exerciseBonusRatio,
          workoutKcal: workoutKcal,
          knownIntakeKcal: intakeKcal,
          confirmedMealCount: intakeKcal > 0 ? 1 : 0,
          hasConfirmedMeal: intakeKcal > 0,
        );
  }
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

class CalibratedFood {
  final String id;
  final String name;
  final String brandOrSpec;
  final String portion;
  final double kcal;
  final double protein;
  final double carbs;
  final double fat;
  final bool proteinKnown;
  final bool carbsKnown;
  final bool fatKnown;
  final String source;
  final String note;
  final String updatedAt;

  const CalibratedFood({
    required this.id,
    required this.name,
    this.brandOrSpec = '',
    required this.portion,
    required this.kcal,
    this.protein = 0,
    this.carbs = 0,
    this.fat = 0,
    this.proteinKnown = true,
    this.carbsKnown = true,
    this.fatKnown = true,
    this.source = FoodSourceLabels.personalCalibration,
    this.note = '',
    required this.updatedAt,
  });

  double? get knownProteinG => proteinKnown ? protein : null;
  double? get knownCarbsG => carbsKnown ? carbs : null;
  double? get knownFatG => fatKnown ? fat : null;

  String get normalizedKey => buildFoodSpecKey(
        name: name,
        brandOrSpec: brandOrSpec,
        portion: portion,
      );

  String get displayLabel {
    final brand = brandOrSpec.trim();
    return brand.isNotEmpty ? '$name（$brand）· $portion' : '$name · $portion';
  }

  String formatForPrompt() {
    String fmt(double v) => (v - v.round()).abs() < 0.05
        ? v.round().toString()
        : v.toStringAsFixed(1);
    final macros = [
      '蛋白 ${proteinKnown ? '${fmt(protein)}g' : '待补充'}',
      '碳水 ${carbsKnown ? '${fmt(carbs)}g' : '待补充'}',
      '脂肪 ${fatKnown ? '${fmt(fat)}g' : '待补充'}',
    ].join(' / ');
    final cleanBrand = brandOrSpec.trim();
    final brandSuffix = cleanBrand.isNotEmpty ? ' [$cleanBrand]' : '';
    final cleanNote = note.trim();
    final noteSuffix = cleanNote.isNotEmpty ? '（$cleanNote）' : '';
    return '- $name$brandSuffix ($portion)$noteSuffix: ${fmt(kcal)} kcal | $macros';
  }

  factory CalibratedFood.fromJson(Map<String, dynamic> json) {
    final hasPKnown = json.containsKey('protein_known') || json.containsKey('proteinKnown');
    final hasCKnown = json.containsKey('carbs_known') || json.containsKey('carbsKnown');
    final hasFKnown = json.containsKey('fat_known') || json.containsKey('fatKnown');
    final rawP = json['protein'];
    final rawC = json['carbs'];
    final rawF = json['fat'];
    final pKnown = hasPKnown
        ? _toBool(json['protein_known'] ?? json['proteinKnown'])
        : (!json.containsKey('protein') ? true : rawP != null);
    final cKnown = hasCKnown
        ? _toBool(json['carbs_known'] ?? json['carbsKnown'])
        : (!json.containsKey('carbs') ? true : rawC != null);
    final fKnown = hasFKnown
        ? _toBool(json['fat_known'] ?? json['fatKnown'])
        : (!json.containsKey('fat') ? true : rawF != null);
    return CalibratedFood(
      id: (json['id'] ?? '').toString().trim(),
      name: (json['name'] ?? '').toString().trim(),
      brandOrSpec: (json['brand_or_spec'] ?? json['brandOrSpec'] ?? '').toString().trim(),
      portion: (json['portion'] ?? '1份').toString().trim(),
      kcal: _toDouble(json['kcal']) ?? 0,
      protein: pKnown ? (_toDouble(rawP) ?? 0) : 0,
      carbs: cKnown ? (_toDouble(rawC) ?? 0) : 0,
      fat: fKnown ? (_toDouble(rawF) ?? 0) : 0,
      proteinKnown: pKnown,
      carbsKnown: cKnown,
      fatKnown: fKnown,
      source: FoodSourceLabels.normalize(
        json['source']?.toString(),
        fallback: FoodSourceLabels.personalCalibration,
      ),
      note: (json['note'] ?? '').toString().trim(),
      updatedAt: (json['updatedAt'] ?? json['updated_at'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        if (brandOrSpec.trim().isNotEmpty) 'brandOrSpec': brandOrSpec.trim(),
        'portion': portion,
        'kcal': kcal,
        'protein': proteinKnown ? protein : null,
        'carbs': carbsKnown ? carbs : null,
        'fat': fatKnown ? fat : null,
        'proteinKnown': proteinKnown,
        'carbsKnown': carbsKnown,
        'fatKnown': fatKnown,
        'source': FoodSourceLabels.normalize(
          source,
          fallback: FoodSourceLabels.personalCalibration,
        ),
        if (note.isNotEmpty) 'note': note,
        'updatedAt': updatedAt,
      };
}

class SavedMeal {
  final String id;
  final String name;
  final String mealSlot;
  final List<MealItem> items;
  final int? defaultKcal;
  final String note;
  final int useCount;
  final String? lastUsedAt;
  final String createdAt;
  final String updatedAt;

  const SavedMeal({
    required this.id,
    required this.name,
    this.mealSlot = MealSlots.any,
    required this.items,
    this.defaultKcal,
    this.note = '',
    this.useCount = 0,
    this.lastUsedAt,
    required this.createdAt,
    required this.updatedAt,
  });

  bool get hasUnknownKcal =>
      items.isNotEmpty ? items.any((i) => !i.kcalKnown) : defaultKcal == null;

  int? get totalKnownKcal {
    if (items.isEmpty) return defaultKcal;
    if (items.any((i) => !i.kcalKnown)) return null;
    return items.fold<int>(0, (sum, i) => sum + i.kcal);
  }

  int get knownKcalSubtotal {
    if (items.isEmpty) return defaultKcal ?? 0;
    return items.fold<int>(0, (sum, i) => sum + (i.kcalKnown ? i.kcal : 0));
  }

  bool get hasUnknownProtein => items.isEmpty || items.any((i) => i.proteinG == null);
  bool get hasUnknownCarbs => items.isEmpty || items.any((i) => i.carbsG == null);
  bool get hasUnknownFat => items.isEmpty || items.any((i) => i.fatG == null);
  bool get hasAnyKnownProtein => items.any((i) => i.proteinG != null);
  bool get hasAnyKnownCarbs => items.any((i) => i.carbsG != null);
  bool get hasAnyKnownFat => items.any((i) => i.fatG != null);

  double? get totalKnownProteinG {
    if (!hasAnyKnownProtein) return null;
    return roundMacro1(items.fold<double>(0, (s, i) => s + (i.proteinG ?? 0)));
  }

  double? get totalKnownCarbsG {
    if (!hasAnyKnownCarbs) return null;
    return roundMacro1(items.fold<double>(0, (s, i) => s + (i.carbsG ?? 0)));
  }

  double? get totalKnownFatG {
    if (!hasAnyKnownFat) return null;
    return roundMacro1(items.fold<double>(0, (s, i) => s + (i.fatG ?? 0)));
  }

  /// Exact content signature used during merge import deduplication.
  String get contentSignature {
    final normItems = items.map((e) => e.toJson()).toList();
    return jsonEncode({
      'name': name.trim().toLowerCase(),
      'mealSlot': MealSlots.normalize(mealSlot),
      'defaultKcal': defaultKcal,
      'items': normItems,
    });
  }

  /// Computes a brand-new list of scaled items from the immutable base items.
  List<MealItem> scaledItems(double multiplier) =>
      items.map((item) => item.scaleFromBase(multiplier)).toList(growable: false);

  /// Builds an independent entry payload snapshot from [items] (or defaults)
  /// scaled by [multiplier] without mutating this template.
  Map<String, dynamic> buildEntryPayload({
    required double multiplier,
    List<MealItem>? overrideBaseItems,
  }) {
    final m = (!multiplier.isFinite || multiplier <= 0) ? 1.0 : multiplier;
    final isHalved = (m - 0.5).abs() < 0.01;
    final baseList = List<MealItem>.unmodifiable(overrideBaseItems ?? items);
    final scaled = baseList.map((e) => e.scaleFromBase(m)).toList(growable: false);
    final payload = <String, dynamic>{
      'saved_meal_id': id,
      'saved_meal_name': name,
      'portion_multiplier': double.parse(m.toStringAsFixed(2)),
      'is_halved': isHalved,
    };

    if (baseList.isNotEmpty) {
      payload['base_items'] = baseList.map((e) => e.toJson()).toList();
      payload['items'] = scaled.map((e) => e.toJson()).toList();
      final anyUnknownKcal = scaled.any((e) => !e.kcalKnown);
      if (!anyUnknownKcal) {
        payload['kcal'] = scaled.fold<int>(0, (sum, e) => sum + e.kcal);
      }
      if (scaled.any((e) => e.proteinG != null)) {
        payload['protein_g'] =
            roundMacro1(scaled.fold<double>(0, (s, e) => s + (e.proteinG ?? 0)));
      }
      if (scaled.any((e) => e.carbsG != null)) {
        payload['carbs_g'] =
            roundMacro1(scaled.fold<double>(0, (s, e) => s + (e.carbsG ?? 0)));
      }
      if (scaled.any((e) => e.fatG != null)) {
        payload['fat_g'] =
            roundMacro1(scaled.fold<double>(0, (s, e) => s + (e.fatG ?? 0)));
      }
      if (isHalved) {
        // Store the exact unhalved snapshot of the user's chosen items so restore never drifts.
        final snapshot = <String, dynamic>{
          'items': baseList.map((e) => e.toJson()).toList(),
          'portion_multiplier': 1.0,
        };
        if (!baseList.any((e) => !e.kcalKnown)) {
          snapshot['kcal'] = baseList.fold<int>(0, (sum, e) => sum + e.kcal);
        }
        if (baseList.any((e) => e.proteinG != null)) {
          snapshot['protein_g'] =
              roundMacro1(baseList.fold<double>(0, (s, e) => s + (e.proteinG ?? 0)));
        }
        if (baseList.any((e) => e.carbsG != null)) {
          snapshot['carbs_g'] =
              roundMacro1(baseList.fold<double>(0, (s, e) => s + (e.carbsG ?? 0)));
        }
        if (baseList.any((e) => e.fatG != null)) {
          snapshot['fat_g'] =
              roundMacro1(baseList.fold<double>(0, (s, e) => s + (e.fatG ?? 0)));
        }
        payload['halve_snapshot'] = snapshot;
      }
      final sources = scaled
          .map((e) => e.displaySource)
          .toSet()
          .toList(growable: false);
      if (sources.length == 1) {
        payload['source'] = sources.first;
      } else {
        payload['source'] = '混合来源（${sources.join('、')}）';
      }
    } else if (defaultKcal != null) {
      payload['base_kcal'] = defaultKcal;
      payload['kcal'] = (defaultKcal! * m).round().clamp(0, 50000);
      if (isHalved) {
        payload['halve_snapshot'] = <String, dynamic>{
          'kcal': defaultKcal,
          'portion_multiplier': 1.0,
        };
      }
      payload['source'] = FoodSourceLabels.manual;
    } else {
      if (isHalved) {
        payload['halve_snapshot'] = <String, dynamic>{
          'portion_multiplier': 1.0,
        };
      }
      payload['source'] = FoodSourceLabels.pending;
    }
    return payload;
  }

  static SavedMeal fromEntry(
    EntryItem entry, {
    required String id,
    required String name,
    String? mealSlot,
    String? note,
    String? nowIso,
  }) {
    final stamp = nowIso ?? DateTime.now().toIso8601String();
    final rawSource = entry.payload['source']?.toString();
    final existingItems = entry.mealItems;
    final baseItems = existingItems.isNotEmpty
        ? existingItems
            .map((item) => item.copyWith(
                  source: (item.source == null || item.source!.trim().isEmpty)
                      ? FoodSourceLabels.normalize(rawSource, fallback: FoodSourceLabels.manual)
                      : FoodSourceLabels.normalize(item.source),
                ))
            .toList(growable: false)
        : <MealItem>[
            MealItem(
              name: name.trim().isNotEmpty ? name.trim() : entry.summary.trim(),
              quantity: 1,
              unit: '份',
              amount: '1份',
              kcal: entry.knownKcal ?? 0,
              kcalKnown: entry.knownKcal != null,
              proteinG: entry.knownProteinG,
              carbsG: entry.knownCarbsG,
              fatG: entry.knownFatG,
              source: FoodSourceLabels.normalize(
                rawSource,
                fallback: entry.knownKcal != null
                    ? FoodSourceLabels.manual
                    : FoodSourceLabels.pending,
              ),
            ),
          ];
    return SavedMeal(
      id: id,
      name: name.trim().isNotEmpty ? name.trim() : entry.summary.trim(),
      mealSlot: mealSlot != null
          ? MealSlots.normalize(mealSlot)
          : MealSlots.inferFromOccurredAt(entry.occurredAt),
      items: baseItems,
      defaultKcal: entry.knownKcal,
      note: (note ?? '').trim(),
      createdAt: stamp,
      updatedAt: stamp,
    );
  }

  SavedMeal copyWith({
    String? id,
    String? name,
    String? mealSlot,
    List<MealItem>? items,
    int? defaultKcal,
    bool clearDefaultKcal = false,
    String? note,
    int? useCount,
    String? lastUsedAt,
    String? createdAt,
    String? updatedAt,
  }) {
    return SavedMeal(
      id: id ?? this.id,
      name: name ?? this.name,
      mealSlot: mealSlot != null ? MealSlots.normalize(mealSlot) : this.mealSlot,
      items: items ?? this.items,
      defaultKcal: clearDefaultKcal ? null : (defaultKcal ?? this.defaultKcal),
      note: note ?? this.note,
      useCount: useCount ?? this.useCount,
      lastUsedAt: lastUsedAt ?? this.lastUsedAt,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory SavedMeal.fromJson(Map<String, dynamic> json) {
    List<MealItem> parsedItems = const [];
    final rawItems = json['items'] ?? json['items_json'];
    if (rawItems is String && rawItems.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawItems);
        if (decoded is List) {
          parsedItems = decoded
              .whereType<Map>()
              .map((e) => MealItem.fromJson(Map<String, dynamic>.from(e)))
              .toList(growable: false);
        }
      } catch (_) {}
    } else if (rawItems is List) {
      parsedItems = rawItems
          .whereType<Map>()
          .map((e) => MealItem.fromJson(Map<String, dynamic>.from(e)))
          .toList(growable: false);
    }
    final rawDefaultKcal = json['defaultKcal'] ?? json['default_kcal'];
    final now = DateTime.now().toIso8601String();
    return SavedMeal(
      id: (json['id'] ?? '').toString().trim(),
      name: (json['name'] ?? '').toString().trim(),
      mealSlot: MealSlots.normalize((json['mealSlot'] ?? json['meal_slot'])?.toString()),
      items: parsedItems,
      defaultKcal: rawDefaultKcal == null ? null : _toInt(rawDefaultKcal),
      note: (json['note'] ?? '').toString().trim(),
      useCount: _toInt(json['useCount'] ?? json['use_count']),
      lastUsedAt: (json['lastUsedAt'] ?? json['last_used_at'])?.toString(),
      createdAt: (json['createdAt'] ?? json['created_at'] ?? now).toString(),
      updatedAt: (json['updatedAt'] ?? json['updated_at'] ?? now).toString(),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'mealSlot': MealSlots.normalize(mealSlot),
        'items': items.map((i) => i.toJson()).toList(),
        if (defaultKcal != null) 'defaultKcal': defaultKcal,
        if (note.isNotEmpty) 'note': note,
        'useCount': useCount,
        if (lastUsedAt != null && lastUsedAt!.isNotEmpty) 'lastUsedAt': lastUsedAt,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
      };
}

/// Prioritizes foods matching [queryHint], then fills remaining slots up to [limit]
/// ordered by [updatedAt] descending.
List<CalibratedFood> selectCalibratedFoodsForPrompt(
  List<CalibratedFood> all, {
  String queryHint = '',
  int limit = 30,
}) {
  if (all.isEmpty || limit <= 0) return const [];
  final sorted = List<CalibratedFood>.from(all)
    ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  if (sorted.length <= limit) return sorted;

  final q = queryHint.trim().toLowerCase();
  if (q.isEmpty) return sorted.take(limit).toList(growable: false);

  final matched = <CalibratedFood>[];
  final others = <CalibratedFood>[];
  for (final item in sorted) {
    final name = item.name.trim().toLowerCase();
    final note = item.note.trim().toLowerCase();
    final hit = (name.isNotEmpty && (q.contains(name) || _hasOverlapToken(q, name))) ||
        (note.isNotEmpty && q.contains(note));
    if (hit) {
      matched.add(item);
    } else {
      others.add(item);
    }
  }
  return [...matched, ...others].take(limit).toList(growable: false);
}

bool _hasOverlapToken(String query, String target) {
  final tokens = query
      .split(RegExp(r'[\s,，。、；;+/()（）]+'))
      .where((t) => t.length >= 2);
  for (final tok in tokens) {
    if (target.contains(tok)) return true;
  }
  return false;
}

class ExportSnapshot {
  final String exportedAt;
  final UserProfile profile;
  final List<EntryItem> entries;
  final List<EntryItem> trashEntries;
  final List<ChatMessageItem> messages;
  final Map<String, List<String>> bodyTags;
  final List<String> bodyTagOptions;
  final Map<String, DailyWeather> dailyWeather;
  final List<CalibratedFood> calibratedFoods;
  final List<SavedMeal> savedMeals;
  final Set<String> closedDietDays;
  final AiConfig? aiConfig;

  const ExportSnapshot({
    required this.exportedAt,
    required this.profile,
    required this.entries,
    required this.trashEntries,
    required this.messages,
    this.bodyTags = const {},
    this.bodyTagOptions = const [],
    this.dailyWeather = const {},
    this.calibratedFoods = const [],
    this.savedMeals = const [],
    this.closedDietDays = const {},
    this.aiConfig,
  });

  /// Validates an imported backup JSON object before any DB write or media overwrite.
  /// Rejects missing/malformed top-level fields and invalid entry/message structures
  /// while preserving legitimate empty backups and legacy optional fields.
  factory ExportSnapshot.fromBackupJson(Map<String, dynamic> json) {
    final exportedAt = json['exportedAt'];
    if (exportedAt is! String || exportedAt.trim().isEmpty) {
      throw const FormatException('备份缺少有效的 exportedAt 时间戳');
    }
    if (json['profile'] is! Map) {
      throw const FormatException('备份缺少有效的 profile 字段');
    }
    final entriesRaw = json['entries'];
    if (entriesRaw is! List) {
      throw const FormatException('备份缺少有效的 entries 列表');
    }
    final trashRaw = json['trashEntries'];
    if (trashRaw is! List) {
      throw const FormatException('备份缺少有效的 trashEntries 列表');
    }
    final messagesRaw = json['messages'];
    if (messagesRaw is! List) {
      throw const FormatException('备份缺少有效的 messages 列表');
    }

    void validateEntryList(List rawList, String fieldName) {
      for (var i = 0; i < rawList.length; i++) {
        final item = rawList[i];
        if (item is! Map) {
          throw FormatException('备份 $fieldName[$i] 不是有效对象');
        }
        final map = Map<String, dynamic>.from(item);
        final date = map['occurredDate'];
        if (date is! String || !isValidIsoDateKey(date)) {
          throw FormatException('备份 $fieldName[$i] 缺少有效日期 occurredDate');
        }
        final kind = map['kind'];
        if (kind is! String || kind.trim().isEmpty) {
          throw FormatException('备份 $fieldName[$i] 缺少有效类型 kind');
        }
        if (map.containsKey('payload') &&
            map['payload'] != null &&
            map['payload'] is! Map) {
          throw FormatException('备份 $fieldName[$i] payload 格式无效');
        }
        if (map.containsKey('mediaUrls') &&
            map['mediaUrls'] != null &&
            map['mediaUrls'] is! List) {
          throw FormatException('备份 $fieldName[$i] mediaUrls 格式无效');
        }
      }
    }

    validateEntryList(entriesRaw, 'entries');
    validateEntryList(trashRaw, 'trashEntries');

    for (var i = 0; i < messagesRaw.length; i++) {
      final item = messagesRaw[i];
      if (item is! Map) {
        throw FormatException('备份 messages[$i] 不是有效对象');
      }
      final map = Map<String, dynamic>.from(item);
      if (map['role'] is! String || map['role'].toString().trim().isEmpty) {
        throw FormatException('备份 messages[$i] 缺少有效 role');
      }
      if (map['content'] is! String) {
        throw FormatException('备份 messages[$i] 缺少有效 content');
      }
    }

    if (json['bodyTags'] != null && json['bodyTags'] is! Map) {
      throw const FormatException('备份 bodyTags 格式无效');
    }
    if (json['bodyTagOptions'] != null && json['bodyTagOptions'] is! List) {
      throw const FormatException('备份 bodyTagOptions 格式无效');
    }
    if (json['dailyWeather'] != null && json['dailyWeather'] is! Map) {
      throw const FormatException('备份 dailyWeather 格式无效');
    }
    final rawCal = json['calibratedFoods'] ?? json['calibrated_foods'];
    if (rawCal != null && rawCal is! List) {
      throw const FormatException('备份 calibratedFoods 格式无效');
    }
    bool isValidNonNegNum(Object? v) {
      if (v is num) return v.isFinite && v >= 0;
      if (v is String) {
        final parsed = double.tryParse(v.trim());
        return parsed != null && parsed.isFinite && parsed >= 0;
      }
      return false;
    }

    final rawSavedMeals = json['savedMeals'] ?? json['saved_meals'];
    if (rawSavedMeals != null && rawSavedMeals is! List) {
      throw const FormatException('备份 savedMeals 格式无效');
    }
    if (rawSavedMeals is List) {
      for (var i = 0; i < rawSavedMeals.length; i++) {
        final rawMeal = rawSavedMeals[i];
        if (rawMeal is! Map) {
          throw FormatException('备份 savedMeals[$i] 不是有效对象');
        }
        final mealMap = Map<String, dynamic>.from(rawMeal);
        final mealName = mealMap['name'];
        if (mealName is! String || mealName.trim().isEmpty) {
          throw FormatException('备份 savedMeals[$i] 缺少有效名称 name');
        }
        final rawDefaultKcal = mealMap['defaultKcal'] ?? mealMap['default_kcal'];
        if (rawDefaultKcal != null && !isValidNonNegNum(rawDefaultKcal)) {
          throw FormatException('备份 savedMeals[$i] defaultKcal 格式无效');
        }
        final rawItems = mealMap['items'] ?? mealMap['items_json'];
        if (rawItems != null) {
          List<dynamic> itemList;
          if (rawItems is List) {
            itemList = rawItems;
          } else if (rawItems is String) {
            try {
              final decoded = jsonDecode(rawItems);
              if (decoded is! List) {
                throw FormatException('备份 savedMeals[$i] items_json 不是列表');
              }
              itemList = decoded;
            } catch (_) {
              throw FormatException('备份 savedMeals[$i] items_json JSON 无效');
            }
          } else {
            throw FormatException('备份 savedMeals[$i] items 格式无效');
          }
          for (var j = 0; j < itemList.length; j++) {
            final rawItem = itemList[j];
            if (rawItem is! Map) {
              throw FormatException('备份 savedMeals[$i].items[$j] 不是有效对象');
            }
            final itemMap = Map<String, dynamic>.from(rawItem);
            final itemName = itemMap['name'];
            if (itemName is! String || itemName.trim().isEmpty) {
              throw FormatException('备份 savedMeals[$i].items[$j] 缺少有效名称 name');
            }
            final itemKcal = itemMap['kcal'];
            if (itemKcal != null && !isValidNonNegNum(itemKcal)) {
              throw FormatException('备份 savedMeals[$i].items[$j] kcal 格式无效');
            }
            for (final macroKey in const ['protein_g', 'carbs_g', 'fat_g', 'quantity']) {
              final mv = itemMap[macroKey];
              if (mv != null && !isValidNonNegNum(mv)) {
                throw FormatException('备份 savedMeals[$i].items[$j] $macroKey 格式无效');
              }
            }
          }
        }
      }
    }
    final rawClosed = json['closedDietDays'] ?? json['closed_diet_days'];
    if (rawClosed != null && rawClosed is! List) {
      throw const FormatException('备份 closedDietDays 格式无效');
    }
    if (json['aiConfig'] != null && json['aiConfig'] is! Map) {
      throw const FormatException('备份 aiConfig 格式无效');
    }

    return ExportSnapshot.fromJson(json);
  }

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

    final parsedTagOptions = <String>[];
    final rawTagOptions = json['bodyTagOptions'];
    if (rawTagOptions is List) {
      final seen = <String>{};
      for (final item in rawTagOptions) {
        final tag = item.toString().trim();
        if (tag.isNotEmpty && seen.add(tag)) {
          parsedTagOptions.add(tag);
        }
      }
    }

    final parsedWeather = <String, DailyWeather>{};
    final rawWeather = json['dailyWeather'];
    if (rawWeather is Map) {
      for (final entry in rawWeather.entries) {
        final date = entry.key.toString().trim();
        if (date.isEmpty || entry.value is! Map) continue;
        final map = Map<String, dynamic>.from(entry.value as Map);
        map.putIfAbsent('date', () => date);
        final item = DailyWeather.fromJson(map);
        if (item.date.isNotEmpty) {
          parsedWeather[item.date] = item;
        }
      }
    }

    final parsedCalibratedFoods = <CalibratedFood>[];
    final rawCalibrated = json['calibratedFoods'] ?? json['calibrated_foods'];
    if (rawCalibrated is List) {
      for (final item in rawCalibrated) {
        if (item is! Map) continue;
        final food = CalibratedFood.fromJson(Map<String, dynamic>.from(item));
        if (food.name.isNotEmpty) {
          parsedCalibratedFoods.add(food);
        }
      }
    }

    final parsedSavedMeals = <SavedMeal>[];
    final rawSavedMeals = json['savedMeals'] ?? json['saved_meals'];
    if (rawSavedMeals is List) {
      for (final item in rawSavedMeals) {
        if (item is! Map) continue;
        final meal = SavedMeal.fromJson(Map<String, dynamic>.from(item));
        if (meal.name.isNotEmpty) {
          parsedSavedMeals.add(meal);
        }
      }
    }

    final parsedClosedDays = <String>{};
    final rawClosedDays = json['closedDietDays'] ?? json['closed_diet_days'];
    if (rawClosedDays is List) {
      for (final item in rawClosedDays) {
        final d = item.toString().trim();
        if (isValidIsoDateKey(d)) parsedClosedDays.add(d);
      }
    }

    return ExportSnapshot(
      exportedAt: (json['exportedAt'] ?? '').toString(),
      profile: json['profile'] is Map
          ? UserProfile.fromJson(Map<String, dynamic>.from(json['profile'] as Map))
          : const UserProfile.unconfigured(),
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
      bodyTagOptions: parsedTagOptions,
      dailyWeather: parsedWeather,
      calibratedFoods: parsedCalibratedFoods,
      savedMeals: parsedSavedMeals,
      closedDietDays: parsedClosedDays,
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
        if (bodyTagOptions.isNotEmpty) 'bodyTagOptions': bodyTagOptions,
        if (dailyWeather.isNotEmpty)
          'dailyWeather': {
            for (final kv in dailyWeather.entries) kv.key: kv.value.toJson(),
          },
        if (calibratedFoods.isNotEmpty)
          'calibratedFoods': calibratedFoods.map((f) => f.toJson()).toList(),
        if (savedMeals.isNotEmpty)
          'savedMeals': savedMeals.map((m) => m.toJson()).toList(),
        if (closedDietDays.isNotEmpty)
          'closedDietDays': (closedDietDays.toList()..sort()),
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

/// Read-only comparison counts produced before importing a backup snapshot.
class BackupDbStats {
  final int duplicateEntryCount;
  final int duplicateTrashCount;
  final int duplicateMessageCount;
  final int duplicateSavedMealCount;
  final int savedMealIdConflictCount;
  final int duplicateCalibratedFoodCount;
  final int calibratedFoodIdConflictCount;
  final int existingActiveEntryCount;
  final int existingTrashCount;
  final int existingMessageCount;
  final int existingSavedMealCount;
  final int existingCalibratedFoodCount;

  const BackupDbStats({
    required this.duplicateEntryCount,
    required this.duplicateTrashCount,
    required this.duplicateMessageCount,
    required this.duplicateSavedMealCount,
    required this.savedMealIdConflictCount,
    required this.duplicateCalibratedFoodCount,
    required this.calibratedFoodIdConflictCount,
    required this.existingActiveEntryCount,
    required this.existingTrashCount,
    required this.existingMessageCount,
    required this.existingSavedMealCount,
    required this.existingCalibratedFoodCount,
  });

  int get totalDuplicates =>
      duplicateEntryCount +
      duplicateTrashCount +
      duplicateMessageCount +
      duplicateSavedMealCount +
      duplicateCalibratedFoodCount;

  int get totalIdConflicts =>
      savedMealIdConflictCount + calibratedFoodIdConflictCount;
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
  if (v is num) return v.isFinite ? v.round() : fallback;
  if (v is String) {
    final parsed = double.tryParse(v.trim());
    return (parsed != null && parsed.isFinite) ? parsed.round() : fallback;
  }
  return fallback;
}

double? _toDouble(Object? v) {
  if (v is double) return v.isFinite ? v : null;
  if (v is num) {
    final d = v.toDouble();
    return d.isFinite ? d : null;
  }
  if (v is String) {
    final parsed = double.tryParse(v.trim());
    return (parsed != null && parsed.isFinite) ? parsed : null;
  }
  return null;
}

double? _nonNegDouble(Object? v) {
  final d = _toDouble(v);
  if (d == null || !d.isFinite || d < 0) return null;
  return d;
}

bool _toBool(Object? v) {
  if (v is bool) return v;
  if (v is num) return v != 0;
  if (v is String) return v.trim().toLowerCase() == 'true';
  return false;
}
