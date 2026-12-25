import 'dart:convert';
import 'package:flutter/services.dart';
import '../models/delta_models.dart';

class FoodUnit {
  final String label;
  final double grams;

  const FoodUnit(this.label, this.grams);
}

class FoodCatalogItem {
  final String name;
  final String category;
  final int kcal;
  final double proteinG;
  final double carbsG;
  final double fatG;
  final double fiberG;
  final double sodiumMg;

  const FoodCatalogItem({
    required this.name,
    required this.category,
    required this.kcal,
    required this.proteinG,
    required this.carbsG,
    required this.fatG,
    required this.fiberG,
    required this.sodiumMg,
  });

  /// Returns nutrition scaled from the per-100g edible baseline to [grams].
  ({double kcal, double protein, double carbs, double fat}) scaleToGrams(double grams) {
    final safeGrams = (!grams.isFinite || grams <= 0) ? 100.0 : grams;
    final ratio = safeGrams / 100.0;
    return (
      kcal: (kcal * ratio).roundToDouble(),
      protein: double.parse((proteinG * ratio).toStringAsFixed(1)),
      carbs: double.parse((carbsG * ratio).toStringAsFixed(1)),
      fat: double.parse((fatG * ratio).toStringAsFixed(1)),
    );
  }
}

class OfflineFoodCandidate {
  final String name;
  final String sourceLabel;
  final String basisText;
  final String detailHint;
  final FoodCatalogItem? catalogItem;
  final CalibratedFood? calibratedFood;
  final List<FoodUnit> units;

  const OfflineFoodCandidate({
    required this.name,
    required this.sourceLabel,
    required this.basisText,
    this.detailHint = '',
    this.catalogItem,
    this.calibratedFood,
    this.units = const [],
  });

  bool get isCalibrated => calibratedFood != null;
  bool get hasReliableUnit => isCalibrated || units.isNotEmpty;

  ({
    int kcal,
    double? protein,
    double? carbs,
    double? fat,
    String amountLabel,
    String conversionNote,
  }) estimate({double count = 1.0, FoodUnit? unit, double? customGrams}) {
    if (calibratedFood != null) {
      final cal = calibratedFood!;
      final safeCount = (!count.isFinite || count <= 0) ? 1.0 : count;
      final pLabel = cal.portion.trim().isEmpty ? '1份' : cal.portion.trim();
      final amountLabel = (safeCount - 1.0).abs() < 0.01
          ? pLabel
          : '${FoodCatalog.formatNumber(safeCount)}×$pLabel';
      final kcal = (cal.kcal * safeCount).round().clamp(0, 20000);
      final protein = cal.proteinKnown
          ? double.parse((cal.protein * safeCount).toStringAsFixed(1))
          : null;
      final carbs = cal.carbsKnown
          ? double.parse((cal.carbs * safeCount).toStringAsFixed(1))
          : null;
      final fat = cal.fatKnown
          ? double.parse((cal.fat * safeCount).toStringAsFixed(1))
          : null;
      final brandPart = cal.brandOrSpec.trim().isNotEmpty ? '（${cal.brandOrSpec.trim()}）' : '';
      return (
        kcal: kcal,
        protein: protein,
        carbs: carbs,
        fat: fat,
        amountLabel: amountLabel,
        conversionNote: '$amountLabel$brandPart · 按个人校准 ${FoodCatalog.formatNumber(cal.kcal)} kcal/$pLabel 换算',
      );
    }

    final item = catalogItem!;
    final grams = customGrams ??
        ((unit ?? (units.isNotEmpty ? units.first : null))?.grams ?? 100.0) *
            ((!count.isFinite || count <= 0) ? 1.0 : count);
    final scaled = item.scaleToGrams(grams);
    final amountLabel = customGrams != null
        ? FoodCatalog.formatGrams(grams)
        : FoodCatalog.formatPickAmount(
            grams,
            unit: unit ?? (units.isNotEmpty ? units.first : null),
            count: count,
          );
    return (
      kcal: scaled.kcal.round().clamp(0, 20000),
      protein: scaled.protein,
      carbs: scaled.carbs,
      fat: scaled.fat,
      amountLabel: amountLabel,
      conversionNote: '$amountLabel · 按每 100g 可食部 ${item.kcal} kcal 换算',
    );
  }
}

class FoodCatalogData {
  final List<String> categories;
  final List<FoodCatalogItem> items;

  const FoodCatalogData({
    required this.categories,
    required this.items,
  });
}

/// Offline read-only food composition table based on《中国食物成分表标准版（第 6 版）》
/// (sourced from Sanotsu/china-food-composition-data). Never merged into `calibrated_foods`
/// so personal overrides, backups, and AI prompt context stay lean and clean.
class FoodCatalog {
  FoodCatalog._();

  static const String assetPath = 'assets/data/food_calories.json';
  static FoodCatalogData? _cache;

  static Future<FoodCatalogData> load({AssetBundle? bundle}) async {
    if (_cache != null && bundle == null) return _cache!;
    final raw = await (bundle ?? rootBundle).loadString(assetPath);
    final parsed = parseJson(raw);
    if (bundle == null) _cache = parsed;
    return parsed;
  }

  static FoodCatalogData parseJson(String rawJson) {
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map) {
      return const FoodCatalogData(categories: [], items: []);
    }
    final rawCats = decoded['c'];
    final rawItems = decoded['i'];
    if (rawCats is! List || rawItems is! List) {
      return const FoodCatalogData(categories: [], items: []);
    }
    final categories = rawCats.map((e) => e.toString().trim()).toList();
    final items = <FoodCatalogItem>[];
    for (final row in rawItems) {
      if (row is! List || row.length < 8) continue;
      final name = row[0].toString().trim();
      final catIdx = (row[1] as num?)?.toInt() ?? 0;
      if (name.isEmpty || catIdx < 0 || catIdx >= categories.length) continue;
      items.add(
        FoodCatalogItem(
          name: name,
          category: categories[catIdx],
          kcal: (row[2] as num?)?.round() ?? 0,
          proteinG: (row[3] as num?)?.toDouble() ?? 0,
          carbsG: (row[4] as num?)?.toDouble() ?? 0,
          fatG: (row[5] as num?)?.toDouble() ?? 0,
          fiberG: (row[6] as num?)?.toDouble() ?? 0,
          sodiumMg: (row[7] as num?)?.toDouble() ?? 0,
        ),
      );
    }
    return FoodCatalogData(categories: categories, items: items);
  }

  static String _normalizeSearchQuery(String raw) {
    final base = _baseName(raw.trim().toLowerCase());
    return base
        .replaceAll(RegExp(r'\d+(?:\.\d+)?\s*(?:g|kg|ml|l|克|毫升|碗|个|根|杯|盒|勺|份|块|颗|片|串|角)?'), '')
        .replaceAll(RegExp(r'[\s·,，、/]+'), '')
        .trim();
  }

  static const List<String> _categoryDisplayOrder = [
    '谷类及其制品',
    '禽肉类及其制品',
    '畜肉类及其制品',
    '鱼虾蟹贝类',
    '蛋类及其制品',
    '乳类及其制品',
    '蔬菜类及其制品',
    '水果类及其制品',
    '薯类淀粉及其制品',
    '干豆类及其制品',
    '坚果种子类',
    '菌藻类',
    '植物油',
    '动物油脂类',
    '其他类',
  ];

  /// Returns categories ordered from daily meal staples to oils/misc.
  static List<String> sortedCategories(List<String> categories) {
    final out = List<String>.from(categories);
    out.sort((a, b) {
      final ia = _categoryDisplayOrder.indexOf(a);
      final ib = _categoryDisplayOrder.indexOf(b);
      final ra = ia < 0 ? 999 : ia;
      final rb = ib < 0 ? 999 : ib;
      return ra != rb ? ra.compareTo(rb) : a.compareTo(b);
    });
    return out;
  }

  /// Everyday Chinese foods pinned to the top when browsing without a search query.
  static const List<String> _commonFoodPriority = [
    '米饭（蒸，代表值）',
    '鸡蛋（煮）',
    '纯牛奶（代表值，全脂）',
    '鸡胸脯肉',
    '牛肉（代表值，瘦，fat3g）',
    '馒头（代表值）',
    '纯牛奶（代表值，低脂）',
    '纯牛奶（代表值，脱脂）',
    '酸奶（代表值，全脂）',
    '豆浆',
    '面条（富强粉，煮）',
    '香蕉',
    '苹果（代表值）',
    '燕麦',
    '甘薯',
    '马铃薯',
    '豆腐（代表值）',
    '鸡蛋（代表值）',
    '荷包蛋（煮）',
    '鸡蛋白',
    '鸡蛋黄',
    '牛肉（代表值，fat9g）',
    '猪肉（代表值，fat30g）',
    '羊肉（代表值，fat7g）',
    '鸡腿',
    '鸡（代表值）',
    '鸭（代表值）',
    '鸭胸脯肉',
    '基围虾',
    '虾仁',
    '对虾',
    '鲑鱼',
    '鳕鱼',
    '鲈鱼',
    '带鱼',
    '鲫鱼',
    '番茄',
    '黄瓜',
    '西兰花',
    '生菜',
    '菠菜',
    '小白菜',
    '大白菜（代表值）',
    '胡萝卜',
    '洋葱',
    '圆白菜，卷心菜',
    '冬瓜',
    '丝瓜',
    '茄子（代表值）',
    '香菇',
    '金针菇',
    '木耳',
    '橙',
    '梨（代表值）',
    '葡萄（代表值）',
    '西瓜（代表值）',
    '桃（代表值）',
    '草莓',
    '芒果',
    '柚',
    '小米粥',
    '挂面（代表值）',
    '稻米（代表值）',
    '小麦粉（代表值）',
    '油条',
    '豆腐干（代表值）',
    '核桃',
    '花生',
    '杏仁',
    '开心果（熟）',
    '橄榄油',
    '花生油',
    '菜籽油',
    '玉米油',
    '芝麻油',
    '猪油（炼）',
  ];

  static final RegExp _obscureFoodPattern = RegExp(
    r'牌|中老年|雪花|婴儿|婴幼儿|孕产妇|儿童|配方|罐头|脱水|乌梢蛇|刺猬皮|团螵蛸|牛黄|珍珠|蛤蚧|蛤蟆油',
  );

  static int _browsePriorityScore(FoodCatalogItem item) {
    final name = item.name;
    final base = _baseName(name);

    // Exact match on priority list.
    final exactIdx = _commonFoodPriority.indexOf(name);
    if (exactIdx >= 0) return exactIdx * 2;

    // Base-name match for plain fresh entries (avoid pushing dried/canned/powders to the top).
    if (!name.contains('干') &&
        !name.contains('脱水') &&
        !name.contains('罐头') &&
        !name.contains('粉') &&
        !name.contains('酱') &&
        !name.contains('籽') &&
        !name.contains('子') &&
        !_obscureFoodPattern.hasMatch(name)) {
      final baseIdx = _commonFoodPriority.indexOf(base);
      if (baseIdx >= 0) return baseIdx * 2 + 1;
    }

    // Representative baselines next.
    if (name.contains('代表值') && !_obscureFoodPattern.hasMatch(name)) {
      return 1000 + name.length;
    }

    // Deprioritize branded, infant/elderly formula, canned, and medicinal entries.
    if (_obscureFoodPattern.hasMatch(name) || item.category == '其他类') {
      return 3000 + name.length;
    }

    return 2000 + name.length;
  }

  static List<FoodCatalogItem> search(
    FoodCatalogData data,
    String query, {
    String? category,
    int limit = 80,
    bool fuzzy = false,
  }) {
    final clean = query.trim().toLowerCase();
    final filterCat = (category ?? '').trim();
    final scored = <({int score, FoodCatalogItem item})>[];

    for (final item in data.items) {
      if (filterCat.isNotEmpty && item.category != filterCat) continue;
      if (clean.isEmpty) {
        scored.add((score: _browsePriorityScore(item), item: item));
        continue;
      }
      final lowerName = item.name.toLowerCase();
      final lowerCat = item.category.toLowerCase();
      int rank = -1;
      if (lowerName == clean) {
        rank = 0;
      } else if (lowerName.startsWith(clean)) {
        rank = item.name.contains('代表值') ? 1 : 2;
      } else if (lowerName.contains(clean)) {
        rank = item.name.contains('代表值') ? 3 : 4;
      } else if (lowerCat.contains(clean)) {
        rank = 5;
      }
      if (rank < 0) continue;
      scored.add((score: rank * 1000 + item.name.length, item: item));
    }

    // Optional fuzzy fallback: strip parenthetical/weight noise, then score 2-gram / char overlap.
    if (fuzzy && clean.isNotEmpty && scored.isEmpty) {
      final norm = _normalizeSearchQuery(clean);
      if (norm.isNotEmpty) {
        for (final item in data.items) {
          if (filterCat.isNotEmpty && item.category != filterCat) continue;
          final target = _baseName(item.name).toLowerCase();
          if (target.contains(norm) || norm.contains(target)) {
            scored.add((
              score: (item.name.contains('代表值') ? 6000 : 6100) + item.name.length,
              item: item,
            ));
            continue;
          }
          if (norm.length >= 2) {
            var bigramHits = 0;
            for (var i = 0; i < norm.length - 1; i++) {
              final bg = norm.substring(i, i + 2);
              if (target.contains(bg)) bigramHits++;
            }
            if (bigramHits > 0) {
              scored.add((
                score: 8000 - bigramHits * 200 + item.name.length,
                item: item,
              ));
              continue;
            }
          }
          final chars = norm.split('').toSet();
          var charHits = 0;
          for (final ch in chars) {
            if (target.contains(ch)) charHits++;
          }
          if (charHits >= 2) {
            scored.add((
              score: 9500 - charHits * 100 + item.name.length,
              item: item,
            ));
          }
        }
      }
    }

    scored.sort((a, b) => a.score.compareTo(b.score));
    return scored.take(limit).map((e) => e.item).toList();
  }

  static const Set<String> _ignoredStems = {
    '中国', '代表', '其他', '普通', '鲜品', '干品', '熟制', '全脂', '低脂', '脱脂', '无糖', '甜味',
  };

  static String _baseName(String raw) {
    final idxCn = raw.indexOf('（');
    final idxEn = raw.indexOf('(');
    final idxBrCn = raw.indexOf('［');
    final idxBrEn = raw.indexOf('[');
    var cut = raw.length;
    if (idxCn > 0 && idxCn < cut) cut = idxCn;
    if (idxEn > 0 && idxEn < cut) cut = idxEn;
    if (idxBrCn > 0 && idxBrCn < cut) cut = idxBrCn;
    if (idxBrEn > 0 && idxBrEn < cut) cut = idxBrEn;
    return raw.substring(0, cut).trim();
  }

  /// Formats edible weight cleanly, e.g. `180g` or `12.5g`.
  static String formatGrams(double grams) {
    final g = grams <= 0 ? 100.0 : grams;
    return (g - g.round()).abs() < 0.05 ? '${g.round()}g' : '${g.toStringAsFixed(1)}g';
  }

  /// Formats a human-readable amount label, e.g. `1碗 (180g)` or `150g`.
  static String formatPickAmount(
    double grams, {
    FoodUnit? unit,
    double? count,
  }) {
    final gStr = formatGrams(grams);
    if (unit == null || count == null || count <= 0) return gStr;
    final cStr = (count - count.round()).abs() < 0.05
        ? count.round().toString()
        : count.toStringAsFixed(1);
    return '$cStr${unit.label} ($gStr)';
  }

  /// Returns common household portions (`unit -> edible grams`) for high-frequency foods.
  /// Returns an empty list when no trustworthy natural unit applies so the UI falls back to `克`.
  static List<FoodUnit> unitsFor(FoodCatalogItem item) {
    final name = item.name;
    final base = _baseName(name);
    final cat = item.category;

    // Cooked rice & porridge.
    if (base.contains('米饭')) {
      return const [
        FoodUnit('小碗', 120),
        FoodUnit('碗', 180),
        FoodUnit('大碗', 250),
        FoodUnit('勺', 25),
      ];
    }
    if (base.endsWith('粥')) {
      return const [
        FoodUnit('小碗', 200),
        FoodUnit('碗', 300),
        FoodUnit('大碗', 400),
      ];
    }
    if (base.startsWith('馒头') || base.startsWith('花卷') || base.startsWith('窝头')) {
      return const [
        FoodUnit('个(小)', 60),
        FoodUnit('个', 100),
        FoodUnit('个(大)', 140),
      ];
    }
    if (name.contains('面条') && name.contains('煮')) {
      return const [
        FoodUnit('小碗', 150),
        FoodUnit('碗', 250),
        FoodUnit('大碗', 350),
      ];
    }
    if (base == '油条') {
      return const [FoodUnit('根', 55)];
    }
    if (base == '燕麦' || base.contains('燕麦片')) {
      return const [
        FoodUnit('勺', 15),
        FoodUnit('份', 40),
      ];
    }

    // Tubers.
    if (cat == '薯类淀粉及其制品' &&
        (base == '甘薯' || base == '马铃薯' || base == '芋头' || base == '山药') &&
        !name.contains('脱水') &&
        !name.contains('粉')) {
      return const [
        FoodUnit('个(小)', 100),
        FoodUnit('个(中)', 150),
        FoodUnit('个(大)', 250),
      ];
    }

    // Whole eggs (exclude powders / separated whites or yolks).
    if (cat == '蛋类及其制品' &&
        !name.contains('粉') &&
        !base.contains('蛋白') &&
        !base.contains('蛋黄')) {
      if (base.contains('鹌鹑蛋')) return const [FoodUnit('个', 10)];
      if (base.contains('鹅蛋')) return const [FoodUnit('个', 150)];
      if (base.contains('鸭蛋') || base.contains('松花蛋')) {
        return const [FoodUnit('个', 65)];
      }
      if (base.contains('鸡蛋') || base.contains('荷包蛋')) {
        return const [
          FoodUnit('个(中)', 50),
          FoodUnit('个(大)', 60),
        ];
      }
    }

    // Liquid dairy & soy milk.
    if (cat == '乳类及其制品' &&
        !name.contains('粉') &&
        !name.contains('干') &&
        !name.contains('奶酪') &&
        !name.contains('疙瘩')) {
      if (base.contains('酸奶')) {
        return const [
          FoodUnit('小杯', 100),
          FoodUnit('杯', 150),
          FoodUnit('大杯', 250),
        ];
      }
      if (base.contains('牛奶') || base.contains('调制乳') || base.contains('牛乳')) {
        return const [
          FoodUnit('杯', 200),
          FoodUnit('盒', 250),
          FoodUnit('大杯', 300),
        ];
      }
    }
    if (base == '豆浆') {
      return const [
        FoodUnit('杯', 200),
        FoodUnit('碗', 300),
      ];
    }

    // Oils.
    if (cat == '植物油' || cat == '动物油脂类') {
      return const [
        FoodUnit('茶匙', 5),
        FoodUnit('汤匙', 10),
        FoodUnit('瓷勺', 15),
      ];
    }

    // Nuts & seeds (edible handfuls).
    if (cat == '坚果种子类' && !base.contains('粉') && !base.contains('酱')) {
      return const [
        FoodUnit('一小把', 15),
        FoodUnit('一把', 30),
      ];
    }

    // Poultry breasts & tofu.
    if (base == '鸡胸脯肉' || base == '火鸡胸脯肉') {
      return const [
        FoodUnit('小块', 100),
        FoodUnit('整块', 150),
        FoodUnit('大块', 200),
      ];
    }
    if (base == '豆腐' || base == '南豆腐' || base == '北豆腐' || base == '内酯豆腐') {
      return const [
        FoodUnit('半块', 75),
        FoodUnit('块', 150),
      ];
    }

    // Whole fresh fruits (strict category + exclude dried/canned/apple-named banana).
    if (cat == '水果类及其制品' &&
        !name.contains('干') &&
        !name.contains('罐头') &&
        !name.contains('汁') &&
        !name.contains('酱')) {
      if (base == '香蕉') {
        return const [
          FoodUnit('根(小)', 80),
          FoodUnit('根(中)', 110),
          FoodUnit('根(大)', 140),
        ];
      }
      if (base.endsWith('苹果') || base.endsWith('梨') || base == '橙') {
        return const [
          FoodUnit('个(小)', 130),
          FoodUnit('个(中)', 180),
          FoodUnit('个(大)', 250),
        ];
      }
      if (base.contains('猕猴桃') || base.endsWith('桃') || base.endsWith('橘')) {
        return const [
          FoodUnit('个(中)', 90),
          FoodUnit('个(大)', 130),
        ];
      }
      if (base.endsWith('葡萄') && !base.contains('柚')) {
        return const [
          FoodUnit('小串', 100),
          FoodUnit('串', 200),
        ];
      }
      if (base == '草莓') {
        return const [
          FoodUnit('颗', 15),
          FoodUnit('小盒', 150),
        ];
      }
      if (base.contains('西瓜') && !base.contains('子')) {
        return const [
          FoodUnit('角', 250),
          FoodUnit('大块', 400),
        ];
      }
    }

    return const [];
  }

  /// Picks the single best default household unit (usually the middle size) for quick display/add.
  static FoodUnit? defaultUnit(FoodCatalogItem item) {
    final units = unitsFor(item);
    if (units.isEmpty) return null;
    if (units.length >= 3 && units[1].label != '大碗') return units[1];
    return units.first;
  }

  /// Formats a numeric macro/weight value cleanly without trailing `.0`.
  static String formatNumber(double v) {
    if (!v.isFinite) return '0';
    return (v - v.round()).abs() < 0.05 ? v.round().toString() : v.toStringAsFixed(1);
  }

  static List<String> _extractAliases(String raw) {
    final out = <String>[];
    for (final m in RegExp(r'[［\[]([^］\]]+)[］\]]').allMatches(raw)) {
      final inner = m.group(1) ?? '';
      for (final part in inner.split(RegExp(r'[、，,/]'))) {
        final clean = part.trim().toLowerCase();
        if (clean.length >= 2) out.add(clean);
      }
    }
    return out;
  }

  /// Extracts high-precision food baseline matches mentioned inside free-form user text
  /// (e.g. "午餐吃了150g鸡胸肉和一碗米饭，还有2个鸡蛋") for compact AI prompt injection.
  static List<FoodCatalogItem> matchFromText(
    FoodCatalogData data,
    String text, {
    int limit = 8,
  }) {
    final cleanText = text.trim().toLowerCase();
    if (cleanText.length < 2) return const [];

    const derivativeChars = ['粉', '油', '脂', '淀粉', '酱', '籽'];
    final candidates = <({int score, String baseKey, FoodCatalogItem item})>[];
    for (final item in data.items) {
      final lowerFull = item.name.toLowerCase();
      final base = _baseName(item.name).toLowerCase();
      if (base.length < 2) continue;

      final isDerivativeMismatch = derivativeChars.any(
        (d) => base.contains(d) && !cleanText.contains(d),
      );
      if (isDerivativeMismatch) continue;

      int rank = -1;
      if (cleanText.contains(lowerFull)) {
        rank = 0;
      } else if (cleanText.contains(base)) {
        rank = item.name.contains('代表值') ? 1 : 2;
      } else if ((base.startsWith('纯') || base.startsWith('鲜')) &&
          base.length >= 3 &&
          cleanText.contains(base.substring(1))) {
        // Match "牛奶" -> "纯牛奶（代表值，全脂）" / "鲜牛奶（代表值，全脂）".
        rank = item.name.contains('代表值') ? 1 : 2;
      } else {
        for (final alias in _extractAliases(item.name)) {
          if (cleanText.contains(alias)) {
            rank = item.name.contains('代表值') ? 2 : 3;
            break;
          }
        }
      }
      if (rank < 0 && base.length >= 3 && !_obscureFoodPattern.hasMatch(item.name)) {
        // Only allow high-signal fresh shorthand like "鸡胸" -> "鸡胸脯肉".
        final stem2 = base.substring(0, 2);
        final suffix = base[base.length - 1];
        const safeSuffixes = '肉饭面蛋片条块';
        if (safeSuffixes.contains(suffix) &&
            !_ignoredStems.contains(stem2) &&
            cleanText.contains(stem2)) {
          rank = item.name.contains('代表值') ? 4 : 5;
        }
      }
      if (rank < 0) continue;
      candidates.add((
        score: rank * 1000 + item.name.length,
        baseKey: base,
        item: item,
      ));
    }

    candidates.sort((a, b) => a.score.compareTo(b.score));
    final out = <FoodCatalogItem>[];
    final seenBase = <String>{};
    for (final c in candidates) {
      if (!seenBase.add(c.baseKey)) continue;
      out.add(c.item);
      if (out.length >= limit) break;
    }
    return out;
  }

  /// Matches offline food candidates from user text.
  /// Personal calibrated foods are strictly prioritized before the local reference table,
  /// and duplicate names with distinct portions/notes are preserved for confirmation.
  static List<OfflineFoodCandidate> matchOfflineCandidates({
    required String rawText,
    required List<CalibratedFood> calibratedFoods,
    FoodCatalogData? catalog,
    int limit = 8,
  }) {
    final cleanText = rawText.trim().toLowerCase();
    if (cleanText.length < 2) return const [];

    final out = <OfflineFoodCandidate>[];
    for (final cal in calibratedFoods) {
      final name = cal.name.trim();
      if (name.length < 2) continue;
      final lower = name.toLowerCase();
      final base = _baseName(lower);
      final hit = cleanText.contains(lower) ||
          (base.length >= 2 && cleanText.contains(base));
      if (!hit) continue;
      final pLabel = cal.portion.trim().isEmpty ? '1份' : cal.portion.trim();
      final brandPart = cal.brandOrSpec.trim().isNotEmpty ? '${cal.brandOrSpec.trim()} · ' : '';
      final notePart = cal.note.trim().isNotEmpty ? ' · ${cal.note.trim()}' : '';
      out.add(
        OfflineFoodCandidate(
          name: name,
          sourceLabel: FoodSourceLabels.normalize(
            cal.source,
            fallback: FoodSourceLabels.personalCalibration,
          ),
          basisText: '${formatNumber(cal.kcal)} kcal / $pLabel',
          detailHint: '$brandPart$pLabel$notePart',
          calibratedFood: cal,
        ),
      );
      if (out.length >= limit) return out;
    }

    if (catalog != null) {
      final remaining = limit - out.length;
      if (remaining > 0) {
        final refMatches = matchFromText(catalog, rawText, limit: remaining);
        for (final item in refMatches) {
          final units = unitsFor(item);
          out.add(
            OfflineFoodCandidate(
              name: item.name,
              sourceLabel: FoodSourceLabels.offlineReference,
              basisText: '${item.kcal} kcal / 100g 可食部',
              detailHint: item.category,
              catalogItem: item,
              units: units,
            ),
          );
        }
      }
    }
    return out;
  }

  /// Formats a compact single-line summary for AI prompt context.
  static String formatForPrompt(FoodCatalogItem item) {
    final sodiumPart =
        item.sodiumMg >= 1 ? ' | Na ${formatNumber(item.sodiumMg)}mg' : '';
    return '- ${item.name}: ${item.kcal} kcal/100g '
        '(P ${formatNumber(item.proteinG)}g, C ${formatNumber(item.carbsG)}g, F ${formatNumber(item.fatG)}g)$sodiumPart';
  }
}
