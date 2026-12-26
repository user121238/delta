import 'dart:convert';
import 'dart:math';
import '../models/delta_models.dart';

enum ReviewPeriodKind {
  daily,
  weekly,
  monthly,
  last7;

  String get label => switch (this) {
        ReviewPeriodKind.daily => '日结',
        ReviewPeriodKind.weekly => '周报',
        ReviewPeriodKind.monthly => '月报',
        ReviewPeriodKind.last7 => '近 7 天',
      };
}

class ReviewPeriodRange {
  final ReviewPeriodKind kind;
  final String startDate;
  final String endDate;
  final bool isInProgress;

  const ReviewPeriodRange({
    required this.kind,
    required this.startDate,
    required this.endDate,
    this.isInProgress = false,
  });

  int get totalDays {
    final start = _parseUtcDate(startDate);
    final end = _parseUtcDate(endDate);
    if (start == null || end == null || end.isBefore(start)) return 0;
    return end.difference(start).inDays + 1;
  }

  String get rangeLabel =>
      startDate == endDate ? startDate : '$startDate 至 $endDate';

  String get displayLabel =>
      isInProgress ? '$rangeLabel（截至今天）' : rangeLabel;

  String get shortRangeLabel {
    final s = startDate.length >= 10 ? startDate.substring(5) : startDate;
    final e = endDate.length >= 10 ? endDate.substring(5) : endDate;
    return s == e ? s : '$s 至 $e';
  }

  /// Resolves the default review period for [todayDate].
  /// - `daily`: [todayDate]
  /// - `weekly`: previous complete Monday–Sunday
  /// - `monthly`: previous calendar month
  /// - `last7`: rolling 7 calendar days ending [todayDate] (in progress)
  static ReviewPeriodRange resolveDefault(
    ReviewPeriodKind kind,
    String todayDate, {
    String? referenceDate,
  }) {
    final today = _parseUtcDate(todayDate) ?? _utcToday();
    final ref = _parseUtcDate(referenceDate ?? todayDate) ?? today;
    final clampedRef = ref.isAfter(today) ? today : ref;

    switch (kind) {
      case ReviewPeriodKind.daily:
        final d = _fmtUtcDate(clampedRef);
        return ReviewPeriodRange(
          kind: kind,
          startDate: d,
          endDate: d,
          isInProgress: d == _fmtUtcDate(today),
        );
      case ReviewPeriodKind.weekly:
        final currentMonday =
            clampedRef.subtract(Duration(days: clampedRef.weekday - 1));
        final prevSunday = currentMonday.subtract(const Duration(days: 1));
        final prevMonday = prevSunday.subtract(const Duration(days: 6));
        return ReviewPeriodRange(
          kind: kind,
          startDate: _fmtUtcDate(prevMonday),
          endDate: _fmtUtcDate(prevSunday),
          isInProgress: false,
        );
      case ReviewPeriodKind.monthly:
        final prevStart = DateTime.utc(clampedRef.year, clampedRef.month - 1, 1);
        final prevEnd = DateTime.utc(clampedRef.year, clampedRef.month, 0);
        return ReviewPeriodRange(
          kind: kind,
          startDate: _fmtUtcDate(prevStart),
          endDate: _fmtUtcDate(prevEnd),
          isInProgress: false,
        );
      case ReviewPeriodKind.last7:
        final start = clampedRef.subtract(const Duration(days: 6));
        final endIso = _fmtUtcDate(clampedRef);
        return ReviewPeriodRange(
          kind: kind,
          startDate: _fmtUtcDate(start),
          endDate: endIso,
          isInProgress: endIso == _fmtUtcDate(today),
        );
    }
  }

  /// Steps the period forward (`delta > 0`) or backward (`delta < 0`).
  /// Returns `null` when stepping strictly past [todayDate].
  ReviewPeriodRange? shift(int delta, String todayDate) {
    final today = _parseUtcDate(todayDate) ?? _utcToday();
    final start = _parseUtcDate(startDate);
    final end = _parseUtcDate(endDate);
    if (start == null || end == null || delta == 0) return null;

    switch (kind) {
      case ReviewPeriodKind.daily:
        final next = start.add(Duration(days: delta));
        if (next.isAfter(today)) return null;
        final iso = _fmtUtcDate(next);
        return ReviewPeriodRange(
          kind: kind,
          startDate: iso,
          endDate: iso,
          isInProgress: next == today,
        );
      case ReviewPeriodKind.weekly:
        final nextStart = start.add(Duration(days: 7 * delta));
        if (nextStart.isAfter(today)) return null;
        final rawEnd = nextStart.add(const Duration(days: 6));
        final clampedEnd = rawEnd.isAfter(today) ? today : rawEnd;
        return ReviewPeriodRange(
          kind: kind,
          startDate: _fmtUtcDate(nextStart),
          endDate: _fmtUtcDate(clampedEnd),
          isInProgress: rawEnd.isAfter(today) || clampedEnd == today,
        );
      case ReviewPeriodKind.monthly:
        final nextStart = DateTime.utc(start.year, start.month + delta, 1);
        if (nextStart.isAfter(today)) return null;
        final rawEnd = DateTime.utc(nextStart.year, nextStart.month + 1, 0);
        final clampedEnd = rawEnd.isAfter(today) ? today : rawEnd;
        return ReviewPeriodRange(
          kind: kind,
          startDate: _fmtUtcDate(nextStart),
          endDate: _fmtUtcDate(clampedEnd),
          isInProgress: rawEnd.isAfter(today) || clampedEnd == today,
        );
      case ReviewPeriodKind.last7:
        final nextEnd = end.add(Duration(days: 7 * delta));
        if (nextEnd.isAfter(today) && end == today) return null;
        final clampedEnd = nextEnd.isAfter(today) ? today : nextEnd;
        final nextStart = clampedEnd.subtract(const Duration(days: 6));
        return ReviewPeriodRange(
          kind: kind,
          startDate: _fmtUtcDate(nextStart),
          endDate: _fmtUtcDate(clampedEnd),
          isInProgress: clampedEnd == today,
        );
    }
  }

  List<String> get dates {
    final start = _parseUtcDate(startDate);
    final end = _parseUtcDate(endDate);
    if (start == null || end == null || end.isBefore(start)) return const [];
    final out = <String>[];
    for (var d = start; !d.isAfter(end); d = d.add(const Duration(days: 1))) {
      out.add(_fmtUtcDate(d));
    }
    return out;
  }
}

class ReviewNutrientStats {
  final String key;
  final String label;
  final int completeDays;
  final double? averageG;
  final int? goalG;
  final int goalComparableDays;
  final int goalHitDays;

  const ReviewNutrientStats({
    required this.key,
    required this.label,
    required this.completeDays,
    required this.averageG,
    required this.goalG,
    required this.goalComparableDays,
    required this.goalHitDays,
  });

  String get averageText =>
      averageG == null ? '暂无可比较数据' : '${_fmtNum1(averageG!)}g/天';

  String get goalText {
    if (goalG == null || goalComparableDays == 0) return '暂无可比较数据';
    return '达标 $goalHitDays/$goalComparableDays 天（目标 ${goalG}g）';
  }
}

class ReviewWeightStats {
  final int sampleDays;
  final double? averageJin;
  final double? firstJin;
  final double? lastJin;
  final String? firstDate;
  final String? lastDate;
  final int currentWindowDays;
  final int previousWindowDays;
  final double? windowDeltaJin;
  final List<WeightPoint> points;
  final List<int> entryIds;

  const ReviewWeightStats({
    this.sampleDays = 0,
    this.averageJin,
    this.firstJin,
    this.lastJin,
    this.firstDate,
    this.lastDate,
    this.currentWindowDays = 0,
    this.previousWindowDays = 0,
    this.windowDeltaJin,
    this.points = const [],
    this.entryIds = const [],
  });

  bool get hasData => sampleDays > 0;
}

class ReviewWorkoutStats {
  final int sessionCount;
  final int activeDays;
  final int totalActiveKcal;
  final double totalDistanceKm;
  final int totalDurationMin;
  final int? avgHr;
  final List<int> entryIds;

  const ReviewWorkoutStats({
    this.sessionCount = 0,
    this.activeDays = 0,
    this.totalActiveKcal = 0,
    this.totalDistanceKm = 0,
    this.totalDurationMin = 0,
    this.avgHr,
    this.entryIds = const [],
  });

  bool get hasData => sessionCount > 0;
}

class ReviewDayRecord {
  final String date;
  final DailyEnergySummary energy;
  final double? weightJin;
  final int? weightEntryId;
  final int workoutCount;
  final int workoutKcal;
  final List<int> entryIds;
  final List<int> mealEntryIds;
  final List<int> workoutEntryIds;
  final List<int> noteEntryIds;
  final bool hasHighSodium;
  final double? proteinG;
  final double? carbsG;
  final double? fatG;
  final bool proteinComplete;
  final bool carbsComplete;
  final bool fatComplete;
  final List<String> bodyTags;
  final List<String> sleepFacts;
  final DailyWeather? weather;

  const ReviewDayRecord({
    required this.date,
    required this.energy,
    this.weightJin,
    this.weightEntryId,
    this.workoutCount = 0,
    this.workoutKcal = 0,
    this.entryIds = const [],
    this.mealEntryIds = const [],
    this.workoutEntryIds = const [],
    this.noteEntryIds = const [],
    this.hasHighSodium = false,
    this.proteinG,
    this.carbsG,
    this.fatG,
    this.proteinComplete = false,
    this.carbsComplete = false,
    this.fatComplete = false,
    this.bodyTags = const [],
    this.sleepFacts = const [],
    this.weather,
  });
}

class ReviewLifeContextItem {
  final String date;
  final String category; // 'state' | 'note' | 'workout' | 'weather'
  final String fact;
  final List<int> entryIds;

  const ReviewLifeContextItem({
    required this.date,
    required this.category,
    required this.fact,
    this.entryIds = const [],
  });
}

class ReviewAdjacentObservation {
  final String date;
  final String? relatedDate;
  final String text;
  final List<String> categories;
  final List<int> entryIds;

  const ReviewAdjacentObservation({
    required this.date,
    this.relatedDate,
    required this.text,
    this.categories = const [],
    this.entryIds = const [],
  });
}

class LocalReviewReport {
  final ReviewPeriodRange period;
  final WeeklyDietSummary dietSummary;
  final List<ReviewDayRecord> days;
  final ReviewWeightStats weightStats;
  final ReviewWorkoutStats workoutStats;
  final ReviewNutrientStats proteinStats;
  final ReviewNutrientStats carbsStats;
  final ReviewNutrientStats fatStats;
  final Map<String, int> foodSourceCounts;
  final List<ReviewLifeContextItem> lifeContext;
  final List<ReviewAdjacentObservation> adjacentObservations;
  final String? optionalAction;
  final String? estimatedGoalDate; // Always null until W3 validation passes.
  final int highSodiumDays;
  final int lateSleepDays;
  final bool usesCurrentBudgetSetting;

  const LocalReviewReport({
    required this.period,
    required this.dietSummary,
    required this.days,
    required this.weightStats,
    required this.workoutStats,
    required this.proteinStats,
    required this.carbsStats,
    required this.fatStats,
    required this.foodSourceCounts,
    required this.lifeContext,
    required this.adjacentObservations,
    this.optionalAction,
    this.estimatedGoalDate,
    this.highSodiumDays = 0,
    this.lateSleepDays = 0,
    this.usesCurrentBudgetSetting = true,
  });

  String get coverageHeadline {
    if (dietSummary.totalDays == 0) return '暂无可比较数据';
    final parts = <String>[
      '完整 ${dietSummary.completedDays}/${dietSummary.totalDays} 天',
      '部分 ${dietSummary.partialDays} 天',
      if (dietSummary.pendingDays > 0) '待整理 ${dietSummary.pendingDays} 天',
      '空白 ${dietSummary.emptyDays} 天',
    ];
    return parts.join(' · ');
  }

  String get avgIntakeText => dietSummary.avgCompletedIntakeKcal == null
      ? '暂无可比较数据'
      : '${_fmtComma(dietSummary.avgCompletedIntakeKcal!)} kcal/天';

  String get withinBudgetText => dietSummary.completedWithBudgetDays == 0
      ? '暂无可比较数据'
      : '${dietSummary.withinBudgetDays}/${dietSummary.completedWithBudgetDays} 天';

  List<int> get allEntryIds {
    final ids = <int>{};
    for (final d in days) {
      ids.addAll(d.entryIds);
    }
    return ids.toList()..sort();
  }

  String formatLocalSummaryText({
    bool includeProfile = true,
    bool includeHistory = true,
    bool includeBodyState = true,
    bool includeNotes = true,
    bool includeWeather = true,
    bool includeImages = true,
  }) {
    final sb = StringBuffer();
    sb.writeln('统计区间：${period.displayLabel}（${period.kind.label}）');
    sb.writeln('记录覆盖：$coverageHeadline');
    sb.writeln('完整日均摄入：$avgIntakeText（样本 ${dietSummary.completedDays} 天）');
    if (includeProfile) {
      sb.writeln(
        '预算内天数：$withinBudgetText'
        '${usesCurrentBudgetSetting ? '（按当前设置回算）' : ''}',
      );
    }
    if (weightStats.hasData) {
      sb.writeln(
        '晨重样本：${weightStats.sampleDays} 天'
        '${weightStats.averageJin != null ? '，均值 ${_fmtNum1(weightStats.averageJin!)} 斤' : ''}'
        '${includeHistory && weightStats.windowDeltaJin != null ? '，较前7日窗口 ${_fmtSigned1(weightStats.windowDeltaJin!)} 斤（近7日 ${weightStats.currentWindowDays}/7，前7日 ${weightStats.previousWindowDays}/7）' : ''}',
      );
    } else {
      sb.writeln('晨重样本：暂无可比较数据');
    }
    if (workoutStats.hasData) {
      final hrPart = workoutStats.avgHr != null ? '，均心率 ${workoutStats.avgHr}' : '';
      final kmPart = workoutStats.totalDistanceKm > 0
          ? '，距离 ${_fmtNum1(workoutStats.totalDistanceKm)} km'
          : '';
      sb.writeln(
        '运动记录：${workoutStats.sessionCount} 次 / ${workoutStats.activeDays} 天'
        '，消耗 ${_fmtComma(workoutStats.totalActiveKcal)} kcal$kmPart$hrPart',
      );
    } else {
      sb.writeln('运动记录：暂无可比较数据');
    }
    sb.writeln('营养素（仅统计完整且数据已知日）：');
    for (final n in [proteinStats, carbsStats, fatStats]) {
      final goalPart = includeProfile ? ' · ${n.goalText}' : '';
      sb.writeln('- ${n.label}：样本 ${n.completeDays} 天 · ${n.averageText}$goalPart');
    }
    if (foodSourceCounts.isNotEmpty) {
      final srcLine = foodSourceCounts.entries
          .map((e) => '${e.key} ${e.value}')
          .join('、');
      sb.writeln('食物来源：$srcLine');
    }

    final filteredFacts = lifeContext.where((item) {
      if (item.category == 'state') return includeBodyState;
      if (item.category == 'note') return includeNotes;
      if (item.category == 'weather') return includeWeather;
      if (item.category == 'workout') return true;
      return false;
    }).toList();
    if (filteredFacts.isNotEmpty) {
      sb.writeln('同日/相邻日已记录事实（仅并列展示，不代表因果）：');
      for (final f in filteredFacts.take(16)) {
        sb.writeln('- ${f.date}：${f.fact}');
      }
    }

    final filteredObs = adjacentObservations.where((obs) {
      for (final c in obs.categories) {
        if (c == 'state' && !includeBodyState) return false;
        if (c == 'note' && !includeNotes) return false;
        if (c == 'weather' && !includeWeather) return false;
      }
      return true;
    }).toList();
    if (filteredObs.isNotEmpty) {
      sb.writeln('并列观察：');
      for (final obs in filteredObs.take(8)) {
        sb.writeln('- ${obs.text}');
      }
    }

    if (optionalAction != null &&
        optionalAction!.trim().isNotEmpty &&
        includeHistory) {
      sb.writeln('可选行动（最多 1 条）：$optionalAction');
    }
    return sb.toString().trim();
  }
}

class LocalReviewService {
  LocalReviewService._();

  /// Shared morning-weight deduplication + 7-day rolling mean helper used by
  /// both `AppDb.getTrends` and `LocalReviewService.buildReport`.
  static ({
    List<WeightPoint> points,
    int currentWindowDays,
    int previousWindowDays,
    double? currentWindowMeanJin,
    double? windowDeltaJin,
  }) computeWeightSeries({
    required Iterable<EntryItem> weightEntries,
    required String endDate,
    required String firstVisibleDate,
    required Map<String, List<String>> bodyTags,
    bool includeBodyTags = true,
  }) {
    final sorted = weightEntries
        .where((e) =>
            e.kind == EntryKinds.weight &&
            e.status == EntryStatuses.confirmed &&
            e.occurredDate.compareTo(endDate) <= 0)
        .toList()
      ..sort((a, b) {
        final dc = b.occurredDate.compareTo(a.occurredDate);
        if (dc != 0) return dc;
        final tc = b.occurredAt.compareTo(a.occurredAt);
        if (tc != 0) return tc;
        return b.id.compareTo(a.id);
      });

    final daily = <String, EntryItem>{};
    for (final entry in sorted) {
      final jin = entry.jin;
      if (jin == null || !jin.isFinite || jin <= 0) continue;
      daily.putIfAbsent(entry.occurredDate, () => entry);
    }
    final firstDate = daily.keys.lastOrNull;
    final endUtc = _parseUtcDate(endDate) ?? _utcToday();

    ({int count, double? mean}) window(String winEnd) {
      final date = _parseUtcDate(winEnd) ?? endUtc;
      var total = 0.0;
      var count = 0;
      for (var i = 0; i < 7; i++) {
        final key = _fmtUtcDate(date.subtract(Duration(days: i)));
        final value = daily[key]?.jin;
        if (value == null) continue;
        total += value;
        count++;
      }
      final start = _fmtUtcDate(date.subtract(const Duration(days: 6)));
      final covered = firstDate != null && firstDate.compareTo(start) <= 0;
      return (count: count, mean: covered && count >= 3 ? total / count : null);
    }

    final points = <WeightPoint>[];
    for (final day in daily.keys.toList().reversed) {
      if (day.compareTo(firstVisibleDate) < 0) continue;
      final row = daily[day]!;
      final rolling = window(day);
      points.add(WeightPoint(
        date: day,
        weightJin: double.parse(row.jin!.toStringAsFixed(2)),
        movingAvg7Jin: rolling.mean == null
            ? null
            : double.parse(rolling.mean!.toStringAsFixed(2)),
        sampleDays: rolling.count,
        note: row.summary.trim().isNotEmpty ? row.summary : row.rawText,
        bodyTags: includeBodyTags ? (bodyTags[day] ?? const []) : const [],
      ));
    }

    final currentWeek = window(endDate);
    final prevEndDate = _fmtUtcDate(endUtc.subtract(const Duration(days: 7)));
    final previousWeek = window(prevEndDate);
    final currentMeanRounded = currentWeek.mean == null
        ? null
        : double.parse(currentWeek.mean!.toStringAsFixed(2));
    final delta = currentWeek.mean == null || previousWeek.mean == null
        ? null
        : double.parse((currentWeek.mean! - previousWeek.mean!).toStringAsFixed(2));

    return (
      points: points,
      currentWindowDays: currentWeek.count,
      previousWindowDays: previousWeek.count,
      currentWindowMeanJin: currentMeanRounded,
      windowDeltaJin: delta,
    );
  }

  /// Deterministic offline report builder. Never calls network or AI.
  static LocalReviewReport buildReport({
    required ReviewPeriodRange period,
    required Iterable<EntryItem> entries,
    required UserProfile profile,
    required Set<String> closedDietDays,
    Set<String> reopenedDietDays = const {},
    Map<String, List<String>> bodyTags = const {},
    Map<String, DailyWeather> dailyWeather = const {},
    Map<String, int?>? budgetOverrideByDate,
  }) {
    final periodDates = period.dates;
    final dateSet = periodDates.toSet();
    final activeEntries = entries.toList(growable: false);

    final byDate = <String, List<EntryItem>>{};
    for (final e in activeEntries) {
      if (dateSet.contains(e.occurredDate)) {
        byDate.putIfAbsent(e.occurredDate, () => []).add(e);
      }
    }

    final dayRecords = <ReviewDayRecord>[];
    final dayEnergies = <DailyEnergySummary>[];
    final sourceCounts = <String, int>{};
    final lifeContext = <ReviewLifeContextItem>[];

    var workoutSessions = 0;
    var workoutActiveDays = 0;
    var workoutKcalTotal = 0;
    var workoutDistanceTotal = 0.0;
    var workoutDurationTotal = 0;
    var hrSum = 0;
    var hrCount = 0;
    final workoutEntryIds = <int>[];

    var pCompleteDays = 0;
    var pSumTotal = 0.0;
    var pGoalDays = 0;
    var pHitDays = 0;

    var cCompleteDays = 0;
    var cSumTotal = 0.0;
    var cGoalDays = 0;
    var cHitDays = 0;

    var fCompleteDays = 0;
    var fSumTotal = 0.0;
    var fGoalDays = 0;
    var fHitDays = 0;

    final pGoal = profile.confirmedProteinGoalG;
    final cGoal = profile.confirmedCarbsGoalG;
    final fGoal = profile.confirmedFatGoalG;

    var highSodiumDays = 0;
    var lateSleepDays = 0;

    for (final date in periodDates) {
      final dayEntries = byDate[date] ?? const <EntryItem>[];
      final baseBudget = budgetOverrideByDate != null
          ? budgetOverrideByDate[date]
          : profile.confirmedBaseBudgetKcal;
      final energy = DailyEnergySummary.fromEntries(
        date: date,
        entries: dayEntries,
        baseBudgetKcal: baseBudget,
        exerciseBonusRatio: profile.exerciseBonusRatio,
        isClosedByUser: closedDietDays.contains(date),
        isReopened: reopenedDietDays.contains(date),
      );
      dayEnergies.add(energy);

      final confirmed = dayEntries
          .where((e) => e.status == EntryStatuses.confirmed)
          .toList(growable: false);
      final confirmedMeals =
          confirmed.where((e) => e.kind == EntryKinds.meal).toList(growable: false);
      final confirmedWorkouts =
          confirmed.where((e) => e.kind == EntryKinds.workout).toList(growable: false);
      final confirmedNotes =
          confirmed.where((e) => e.kind == EntryKinds.note).toList(growable: false);
      final confirmedWeights = confirmed
          .where((e) =>
              e.kind == EntryKinds.weight &&
              e.jin != null &&
              e.jin!.isFinite &&
              e.jin! > 0)
          .toList(growable: false)
        ..sort((a, b) {
          final tc = b.occurredAt.compareTo(a.occurredAt);
          if (tc != 0) return tc;
          return b.id.compareTo(a.id);
        });

      final latestWeight = confirmedWeights.firstOrNull;
      final tags = bodyTags[date] ?? const <String>[];
      final highSodiumMeals = confirmedMeals.where((m) => m.isHighSodium).toList();
      final isHighSodiumDay = highSodiumMeals.isNotEmpty || tags.contains('高钠');
      if (isHighSodiumDay) highSodiumDays++;

      if (confirmedWorkouts.isNotEmpty) {
        workoutActiveDays++;
        for (final w in confirmedWorkouts) {
          workoutSessions++;
          workoutEntryIds.add(w.id);
          workoutKcalTotal += w.activeKcal;
          if (w.distanceKm != null && w.distanceKm! > 0) {
            workoutDistanceTotal += w.distanceKm!;
          }
          if (w.durationMin != null && w.durationMin! > 0) {
            workoutDurationTotal += w.durationMin!;
          }
          if (w.avgHr != null && w.avgHr! > 0) {
            hrSum += w.avgHr!;
            hrCount++;
          }
        }
        lifeContext.add(ReviewLifeContextItem(
          date: date,
          category: 'workout',
          fact: '运动 ${confirmedWorkouts.length} 次（共 ${energy.workoutKcal} kcal）',
          entryIds: confirmedWorkouts.map((e) => e.id).toList(),
        ));
      }

      if (tags.isNotEmpty) {
        lifeContext.add(ReviewLifeContextItem(
          date: date,
          category: 'state',
          fact: '身体状态：${tags.join('、')}',
        ));
      }
      if (highSodiumMeals.isNotEmpty) {
        lifeContext.add(ReviewLifeContextItem(
          date: date,
          category: 'state',
          fact: '高钠饮食记录 ${highSodiumMeals.length} 餐',
          entryIds: highSodiumMeals.map((e) => e.id).toList(),
        ));
      }

      final sleepFacts = <String>[];
      var isLateSleepDay = tags.contains('晚睡');
      for (final n in confirmedNotes) {
        final rawTags = n.payload['tags'];
        final noteTags = rawTags is List
            ? rawTags.map((e) => e.toString().toLowerCase()).toSet()
            : <String>{};
        final hasSleepInfo = noteTags.contains('sleep') ||
            n.sleepHours != null ||
            (n.payload['bedtime'] ?? '').toString().trim().isNotEmpty ||
            n.summary.contains('晚睡') ||
            n.rawText.contains('晚睡');
        if (hasSleepInfo) {
          final bits = <String>[];
          final bedtime = (n.payload['bedtime'] ?? '').toString().trim();
          if (bedtime.isNotEmpty) {
            bits.add('入睡 $bedtime');
            final hour = int.tryParse(bedtime.split(':').first);
            if (hour != null && (hour >= 0 && hour < 5 || hour == 23)) {
              isLateSleepDay = true;
            }
          }
          if (n.sleepHours != null && n.sleepHours! > 0) {
            bits.add('睡眠 ${_fmtNum1(n.sleepHours!)} 小时');
          }
          if (n.summary.contains('晚睡') || n.rawText.contains('晚睡')) {
            isLateSleepDay = true;
          }
          final fact = bits.isNotEmpty ? '随记（${bits.join('，')}）' : '随记：${n.summary}';
          sleepFacts.add(fact);
          lifeContext.add(ReviewLifeContextItem(
            date: date,
            category: 'note',
            fact: fact,
            entryIds: [n.id],
          ));
        }
      }
      if (isLateSleepDay) lateSleepDays++;

      final weather = dailyWeather[date];
      if (weather != null) {
        lifeContext.add(ReviewLifeContextItem(
          date: date,
          category: 'weather',
          fact: '天气：${weather.displayText}',
        ));
      }

      // Food source counts (reusing D15 labels)
      for (final m in confirmedMeals) {
        final items = m.mealItems;
        if (items.isEmpty) {
          final src = FoodSourceLabels.normalize(
            m.payload['source']?.toString(),
            fallback: m.knownKcal == null
                ? FoodSourceLabels.pending
                : FoodSourceLabels.manual,
          );
          sourceCounts[src] = (sourceCounts[src] ?? 0) + 1;
        } else {
          for (final item in items) {
            final src = item.displaySource;
            sourceCounts[src] = (sourceCounts[src] ?? 0) + 1;
          }
        }
      }

      // Macro completeness: ONLY completed diet days where every confirmed meal
      // has a non-null (known) value for that specific macro.
      var pKnownAll = energy.dietStatus == DailyDietStatus.completed &&
          confirmedMeals.isNotEmpty;
      var cKnownAll = pKnownAll;
      var fKnownAll = pKnownAll;
      var dayP = 0.0;
      var dayC = 0.0;
      var dayF = 0.0;

      for (final m in confirmedMeals) {
        final kp = m.knownProteinG;
        if (kp == null) {
          pKnownAll = false;
        } else {
          dayP += kp;
        }
        final kc = m.knownCarbsG;
        if (kc == null) {
          cKnownAll = false;
        } else {
          dayC += kc;
        }
        final kf = m.knownFatG;
        if (kf == null) {
          fKnownAll = false;
        } else {
          dayF += kf;
        }
      }

      if (pKnownAll) {
        pCompleteDays++;
        pSumTotal += dayP;
        if (pGoal != null && pGoal > 0) {
          pGoalDays++;
          if (dayP >= pGoal) pHitDays++;
        }
      }
      if (cKnownAll) {
        cCompleteDays++;
        cSumTotal += dayC;
        if (cGoal != null && cGoal > 0) {
          cGoalDays++;
          if (dayC <= cGoal) cHitDays++;
        }
      }
      if (fKnownAll) {
        fCompleteDays++;
        fSumTotal += dayF;
        if (fGoal != null && fGoal > 0) {
          fGoalDays++;
          if (dayF <= fGoal) fHitDays++;
        }
      }

      dayRecords.add(ReviewDayRecord(
        date: date,
        energy: energy,
        weightJin: latestWeight?.jin,
        weightEntryId: latestWeight?.id,
        workoutCount: confirmedWorkouts.length,
        workoutKcal: energy.workoutKcal,
        entryIds: dayEntries.map((e) => e.id).toList(),
        mealEntryIds: confirmedMeals.map((e) => e.id).toList(),
        workoutEntryIds: confirmedWorkouts.map((e) => e.id).toList(),
        noteEntryIds: confirmedNotes.map((e) => e.id).toList(),
        hasHighSodium: isHighSodiumDay,
        proteinG: pKnownAll ? double.parse(dayP.toStringAsFixed(1)) : null,
        carbsG: cKnownAll ? double.parse(dayC.toStringAsFixed(1)) : null,
        fatG: fKnownAll ? double.parse(dayF.toStringAsFixed(1)) : null,
        proteinComplete: pKnownAll,
        carbsComplete: cKnownAll,
        fatComplete: fKnownAll,
        bodyTags: tags,
        sleepFacts: sleepFacts,
        weather: weather,
      ));
    }

    final dietSummary = WeeklyDietSummary.fromEnergies(dayEnergies);

    // Weight stats (uses ALL confirmed weights in period regardless of diet completeness)
    final weightStats = periodDates.isEmpty
        ? const ReviewWeightStats()
        : _buildWeightStats(
            activeEntries: activeEntries,
            period: period,
            bodyTags: bodyTags,
          );

    // Adjacent-day factual observations (never causal)
    final adjacentObservations = _buildAdjacentObservations(
      dayRecords: dayRecords,
      allEntriesByDate: _groupConfirmedByDate(activeEntries),
      bodyTags: bodyTags,
    );

    final proteinStats = ReviewNutrientStats(
      key: 'protein',
      label: '蛋白质',
      completeDays: pCompleteDays,
      averageG: pCompleteDays > 0
          ? double.parse((pSumTotal / pCompleteDays).toStringAsFixed(1))
          : null,
      goalG: pGoal,
      goalComparableDays: pGoalDays,
      goalHitDays: pHitDays,
    );
    final carbsStats = ReviewNutrientStats(
      key: 'carbs',
      label: '碳水',
      completeDays: cCompleteDays,
      averageG: cCompleteDays > 0
          ? double.parse((cSumTotal / cCompleteDays).toStringAsFixed(1))
          : null,
      goalG: cGoal,
      goalComparableDays: cGoalDays,
      goalHitDays: cHitDays,
    );
    final fatStats = ReviewNutrientStats(
      key: 'fat',
      label: '脂肪',
      completeDays: fCompleteDays,
      averageG: fCompleteDays > 0
          ? double.parse((fSumTotal / fCompleteDays).toStringAsFixed(1))
          : null,
      goalG: fGoal,
      goalComparableDays: fGoalDays,
      goalHitDays: fHitDays,
    );

    // At most 1 optional action; null when evidence is insufficient.
    final optionalAction = _pickOptionalAction(
      dietSummary: dietSummary,
      proteinStats: proteinStats,
      highSodiumDays: highSodiumDays,
    );

    return LocalReviewReport(
      period: period,
      dietSummary: dietSummary,
      days: dayRecords,
      weightStats: weightStats,
      workoutStats: ReviewWorkoutStats(
        sessionCount: workoutSessions,
        activeDays: workoutActiveDays,
        totalActiveKcal: workoutKcalTotal,
        totalDistanceKm: double.parse(workoutDistanceTotal.toStringAsFixed(1)),
        totalDurationMin: workoutDurationTotal,
        avgHr: hrCount > 0 ? (hrSum / hrCount).round() : null,
        entryIds: workoutEntryIds,
      ),
      proteinStats: proteinStats,
      carbsStats: carbsStats,
      fatStats: fatStats,
      foodSourceCounts: sourceCounts,
      lifeContext: lifeContext,
      adjacentObservations: adjacentObservations,
      optionalAction: optionalAction,
      estimatedGoalDate: null,
      highSodiumDays: highSodiumDays,
      lateSleepDays: lateSleepDays,
      usesCurrentBudgetSetting: budgetOverrideByDate == null,
    );
  }

  static ReviewWeightStats _buildWeightStats({
    required List<EntryItem> activeEntries,
    required ReviewPeriodRange period,
    required Map<String, List<String>> bodyTags,
  }) {
    final series = computeWeightSeries(
      weightEntries: activeEntries,
      endDate: period.endDate,
      firstVisibleDate: period.startDate,
      bodyTags: bodyTags,
    );
    final pts = series.points;
    if (pts.isEmpty) {
      return ReviewWeightStats(
        currentWindowDays: series.currentWindowDays,
        previousWindowDays: series.previousWindowDays,
      );
    }
    final avg = pts.fold<double>(0, (s, p) => s + p.weightJin) / pts.length;
    final entryIds = activeEntries
        .where((e) =>
            e.kind == EntryKinds.weight &&
            e.status == EntryStatuses.confirmed &&
            e.occurredDate.compareTo(period.startDate) >= 0 &&
            e.occurredDate.compareTo(period.endDate) <= 0)
        .map((e) => e.id)
        .toList();
    return ReviewWeightStats(
      sampleDays: pts.length,
      averageJin: double.parse(avg.toStringAsFixed(2)),
      firstJin: pts.first.weightJin,
      lastJin: pts.last.weightJin,
      firstDate: pts.first.date,
      lastDate: pts.last.date,
      currentWindowDays: series.currentWindowDays,
      previousWindowDays: series.previousWindowDays,
      windowDeltaJin: series.windowDeltaJin,
      points: pts,
      entryIds: entryIds,
    );
  }

  static Map<String, List<EntryItem>> _groupConfirmedByDate(
    List<EntryItem> entries,
  ) {
    final out = <String, List<EntryItem>>{};
    for (final e in entries) {
      if (e.status == EntryStatuses.confirmed) {
        out.putIfAbsent(e.occurredDate, () => []).add(e);
      }
    }
    return out;
  }

  static List<ReviewAdjacentObservation> _buildAdjacentObservations({
    required List<ReviewDayRecord> dayRecords,
    required Map<String, List<EntryItem>> allEntriesByDate,
    required Map<String, List<String>> bodyTags,
  }) {
    final out = <ReviewAdjacentObservation>[];
    for (final day in dayRecords) {
      if (day.weightJin == null) continue;
      final dt = _parseUtcDate(day.date);
      if (dt == null) continue;
      final prevDate = _fmtUtcDate(dt.subtract(const Duration(days: 1)));
      final prevEntries = allEntriesByDate[prevDate] ?? const <EntryItem>[];
      final prevTags = bodyTags[prevDate] ?? const <String>[];
      final prevHighNa =
          prevEntries.any((e) => e.kind == EntryKinds.meal && e.isHighSodium) ||
              prevTags.contains('高钠');
      final prevWorkouts =
          prevEntries.where((e) => e.kind == EntryKinds.workout).toList();
      final prevSleepNotes = prevEntries
          .where((e) =>
              e.kind == EntryKinds.note &&
              (e.summary.contains('晚睡') ||
                  e.rawText.contains('晚睡') ||
                  (e.payload['bedtime'] ?? '').toString().trim().isNotEmpty))
          .toList();

      final sameDayFacts = <String>[];
      final prevDayFacts = <String>[];
      final categories = <String>{};
      final entryIds = <int>{if (day.weightEntryId != null) day.weightEntryId!};

      if (day.bodyTags.isNotEmpty) {
        sameDayFacts.add(day.bodyTags.join('、'));
        categories.add('state');
      }
      if (day.hasHighSodium && !day.bodyTags.contains('高钠')) {
        sameDayFacts.add('高钠饮食');
        categories.add('state');
      }
      if (day.workoutCount > 0) {
        sameDayFacts.add('运动 ${day.workoutCount} 次');
        entryIds.addAll(day.workoutEntryIds);
      }

      if (prevHighNa) {
        prevDayFacts.add('高钠饮食');
        categories.add('state');
        entryIds.addAll(prevEntries
            .where((e) => e.kind == EntryKinds.meal && e.isHighSodium)
            .map((e) => e.id));
      }
      if (prevTags.contains('晚睡')) {
        prevDayFacts.add('晚睡');
        categories.add('state');
      } else if (prevSleepNotes.isNotEmpty) {
        prevDayFacts.add('晚睡/作息随记');
        categories.add('note');
        entryIds.addAll(prevSleepNotes.map((e) => e.id));
      }
      if (prevTags.contains('酸痛')) {
        prevDayFacts.add('酸痛');
        categories.add('state');
      }
      if (prevWorkouts.isNotEmpty) {
        prevDayFacts.add('运动 ${prevWorkouts.length} 次');
        entryIds.addAll(prevWorkouts.map((e) => e.id));
      }

      if (sameDayFacts.isEmpty && prevDayFacts.isEmpty) continue;
      final parts = <String>[
        '${day.date.substring(5)} 晨重 ${_fmtNum1(day.weightJin!)} 斤',
        if (sameDayFacts.isNotEmpty) '同日记录：${sameDayFacts.join('、')}',
        if (prevDayFacts.isNotEmpty)
          '前一日（${prevDate.substring(5)}）记录：${prevDayFacts.join('、')}',
      ];
      out.add(ReviewAdjacentObservation(
        date: day.date,
        relatedDate: prevDayFacts.isNotEmpty ? prevDate : null,
        text: '${parts.join('；')}（并列展示，不代表因果）',
        categories: categories.toList(),
        entryIds: entryIds.toList(),
      ));
    }
    return out;
  }

  static String? _pickOptionalAction({
    required WeeklyDietSummary dietSummary,
    required ReviewNutrientStats proteinStats,
    required int highSodiumDays,
  }) {
    final recordedDays = dietSummary.completedDays + dietSummary.partialDays;
    if (dietSummary.pendingDays > 0) {
      return '如果你方便，下个周期可以先处理待整理记录，会让统计更完整。';
    }
    if (recordedDays == 0 && highSodiumDays == 0) {
      return null;
    }
    if (dietSummary.totalDays >= 5 &&
        recordedDays > 0 &&
        (dietSummary.emptyDays + dietSummary.partialDays) >= 3) {
      return '如果平时早餐或午餐比较固定，可以试试存为常用餐，看能否更轻松记全一天。';
    }
    if (proteinStats.goalG != null &&
        proteinStats.goalComparableDays >= 3 &&
        proteinStats.goalHitDays * 2 < proteinStats.goalComparableDays) {
      return '若觉得方便，下个周期可以留意在常吃的餐次里多搭一份熟悉的蛋白食物。';
    }
    if (highSodiumDays >= 2) {
      return '如果愿意观察对比，下个周期可以试着留意一两餐清淡些的搭配。';
    }
    return null;
  }
}

// ==================== D16-03 Minimal Outbound Scope ====================

class AiSendScope {
  final bool includeProfile;
  final bool includeHistory;
  final bool includeBodyState;
  final bool includeNotes;
  final bool includeWeather;
  final bool includeImages;

  const AiSendScope({
    this.includeProfile = true,
    this.includeHistory = false,
    this.includeBodyState = true,
    this.includeNotes = false,
    this.includeWeather = false,
    this.includeImages = false,
  });

  static const AiSendScope all = AiSendScope(
    includeProfile: true,
    includeHistory: true,
    includeBodyState: true,
    includeNotes: true,
    includeWeather: true,
    includeImages: true,
  );

  static const AiSendScope minimal = AiSendScope(
    includeProfile: false,
    includeHistory: false,
    includeBodyState: false,
    includeNotes: false,
    includeWeather: false,
    includeImages: false,
  );

  AiSendScope copyWith({
    bool? includeProfile,
    bool? includeHistory,
    bool? includeBodyState,
    bool? includeNotes,
    bool? includeWeather,
    bool? includeImages,
  }) =>
      AiSendScope(
        includeProfile: includeProfile ?? this.includeProfile,
        includeHistory: includeHistory ?? this.includeHistory,
        includeBodyState: includeBodyState ?? this.includeBodyState,
        includeNotes: includeNotes ?? this.includeNotes,
        includeWeather: includeWeather ?? this.includeWeather,
        includeImages: includeImages ?? this.includeImages,
      );

  List<String> get enabledLabels => [
        if (includeProfile) '画像',
        if (includeHistory) '历史',
        if (includeBodyState) '状态',
        if (includeNotes) '随记',
        if (includeWeather) '天气',
        if (includeImages) '图片',
      ];

  String get categoriesDescription =>
      enabledLabels.isEmpty ? '仅本地统计摘要（无额外个人数据类别）' : enabledLabels.join('、');

  String get scopeKeySuffix => [
        if (includeProfile) 'p',
        if (includeHistory) 'h',
        if (includeBodyState) 's',
        if (includeNotes) 'n',
        if (includeWeather) 'w',
        if (includeImages) 'i',
      ].join('');
}

/// Single source of truth used to generate BOTH the user-facing preview text
/// AND the exact outbound HTTP request payload. Disabled categories never
/// enter `systemPrompt`, `userPrompt`, `historyMessages`, `imageDataUrls`, or `toolArgs`.
class FilteredAiPayload {
  final AiSendScope scope;
  final String providerHost;
  final String providerModel;
  final String systemPrompt;
  final String userPrompt;
  final String snapshotText;
  final String reviewSummaryText;
  final List<Map<String, dynamic>> historyMessages;
  final List<String> imageDataUrls;
  final Map<String, dynamic> toolArgs;

  const FilteredAiPayload({
    required this.scope,
    required this.providerHost,
    required this.providerModel,
    required this.systemPrompt,
    required this.userPrompt,
    required this.snapshotText,
    required this.reviewSummaryText,
    required this.historyMessages,
    required this.imageDataUrls,
    required this.toolArgs,
  });

  /// Exact text shown in the outbound preview sheet, derived directly from the
  /// same fields transmitted to the provider.
  String get previewText {
    final sb = StringBuffer();
    sb.writeln('服务商：$providerHost');
    sb.writeln('模型：$providerModel');
    sb.writeln('已开启类别：${scope.categoriesDescription}');
    sb.writeln('附加图片：${imageDataUrls.length} 张');
    sb.writeln('历史消息：${historyMessages.length} 条');
    if (reviewSummaryText.trim().isNotEmpty) {
      sb.writeln('\n【复盘摘要】\n${reviewSummaryText.trim()}');
    }
    if (snapshotText.trim().isNotEmpty) {
      sb.writeln('\n【附加上下文】\n${snapshotText.trim()}');
    }
    if (historyMessages.isNotEmpty) {
      sb.writeln('\n【历史对话】');
      for (final m in historyMessages) {
        sb.writeln('- ${m['role']}: ${m['content']}');
      }
    }
    if (toolArgs.isNotEmpty) {
      sb.writeln('\n【工具参数】\n${jsonEncode(toolArgs)}');
    }
    if (userPrompt.trim().isNotEmpty) {
      sb.writeln('\n【发送指令】\n${userPrompt.trim()}');
    }
    return sb.toString().trim();
  }

  /// Exact messages array placed into the HTTP request body.
  List<Map<String, dynamic>> buildRequestMessages() {
    final messages = <Map<String, dynamic>>[
      {'role': 'system', 'content': systemPrompt},
      for (final h in historyMessages) Map<String, dynamic>.from(h),
    ];
    if (imageDataUrls.isEmpty) {
      messages.add({'role': 'user', 'content': userPrompt});
    } else {
      final parts = <Map<String, dynamic>>[
        {'type': 'text', 'text': userPrompt},
        for (var i = 0; i < imageDataUrls.length; i++) ...[
          if (imageDataUrls.length > 1) {'type': 'text', 'text': '【图$i】'},
          {
            'type': 'image_url',
            'image_url': {'url': imageDataUrls[i]},
          },
        ],
      ];
      messages.add({'role': 'user', 'content': parts});
    }
    return messages;
  }
}

FilteredAiPayload buildFilteredAiPayload({
  required AiConfig config,
  required AiSendScope scope,
  required String snapshotText,
  String? userPrompt,
  LocalReviewReport? reviewReport,
  List<ChatMessageItem> history = const [],
  List<String> imageDataUrls = const [],
  Set<int> noteEntryIds = const {},
  Set<int> knownNonNoteEntryIds = const {},
  Set<int> highSodiumEntryIds = const {},
  String? voiceToneInstruction,
}) {
  final effectiveImages =
      scope.includeImages ? List<String>.from(imageDataUrls) : const <String>[];
  final route = config.resolveRoute(effectiveImages.isNotEmpty);
  final host = NetworkConsentScopes.hostOf(route.baseUrl);

  final reviewSummary = reviewReport == null
      ? ''
      : reviewReport.formatLocalSummaryText(
          includeProfile: scope.includeProfile,
          includeHistory: scope.includeHistory,
          includeBodyState: scope.includeBodyState,
          includeNotes: scope.includeNotes,
          includeWeather: scope.includeWeather,
          includeImages: scope.includeImages,
        );

  // Filter chat history strictly by turn-level provenance.
  // When notes or body-state categories are disabled, unlinked/unverifiable
  // legacy turns fail closed so private text cannot leak through history.
  final filteredHistory = filterChatHistoryByScope(
    history: history,
    scope: scope,
    noteEntryIds: noteEntryIds,
    knownNonNoteEntryIds: knownNonNoteEntryIds,
    highSodiumEntryIds: highSodiumEntryIds,
  );

  final toolArgs = <String, dynamic>{
    if (reviewReport != null) 'period_start': reviewReport.period.startDate,
    if (reviewReport != null) 'period_end': reviewReport.period.endDate,
    if (reviewReport != null) 'period_kind': reviewReport.period.kind.name,
    'enabled_categories': scope.enabledLabels,
    'image_count': effectiveImages.length,
    if (scope.includeHistory) 'history_message_count': filteredHistory.length,
  };

  final toneBlock =
      (voiceToneInstruction != null && voiceToneInstruction.trim().isNotEmpty)
          ? '\n${voiceToneInstruction.trim()}\n'
          : '';
  final systemBuf = StringBuffer();
  systemBuf.writeln('你是 Delta 复盘解释助手。');
  systemBuf.writeln('原则：确定性统计数字由本地程序计算，你只做简练解释，不得修改或编造统计数值，不做诊断或惩罚性建议，不把相关性写成因果。');
  systemBuf.writeln('若未提供某类数据，不要猜测该类数据内容。');
  if (toneBlock.isNotEmpty) systemBuf.write(toneBlock);
  if (reviewSummary.isNotEmpty) {
    systemBuf.writeln('\n[本地复盘结果]\n$reviewSummary');
  }
  if (snapshotText.trim().isNotEmpty) {
    systemBuf.writeln('\n${snapshotText.trim()}');
  }
  if (toolArgs.isNotEmpty) {
    systemBuf.writeln('\n[工具参数]\n${jsonEncode(toolArgs)}');
  }

  final effectiveUserPrompt = (userPrompt != null && userPrompt.trim().isNotEmpty)
      ? userPrompt.trim()
      : '请基于已提供的本地复盘数字做简炼客观的解释（不要编造未提供的信息，最多给出 1 条可选建议）。';

  return FilteredAiPayload(
    scope: scope,
    providerHost: host,
    providerModel: route.model,
    systemPrompt: systemBuf.toString().trim(),
    userPrompt: effectiveUserPrompt,
    snapshotText: snapshotText.trim(),
    reviewSummaryText: reviewSummary,
    historyMessages: filteredHistory,
    imageDataUrls: effectiveImages,
    toolArgs: toolArgs,
  );
}

final RegExp _embeddedHistoryImageTag = RegExp(
  r'\n?\[附带历史图片[^\]]*\]',
);

/// Groups chronological chat messages into conversation turns (`user` +
/// following `assistant` replies) and filters strictly by [scope].
///
/// Provenance rule (allowlist, fail-closed — empty allowlist denies all):
/// - Turn linked IDs = union of `linkedEntryIds` across all messages in the turn.
/// - When `includeNotes` is false: every ID in `turnIds` must be present in
///   [knownNonNoteEntryIds] and absent from [noteEntryIds]. Unlinked, deleted,
///   out-of-range, or unknown turns are excluded even when allowlist is empty.
/// - When `includeBodyState` is false: `turnIds` must be non-empty, absent from
///   [highSodiumEntryIds], and every ID must be verified in either
///   [knownNonNoteEntryIds] or [noteEntryIds] (deleted/unknown IDs fail closed).
/// - When `includeImages` is false: omit `mediaUrls` and strip embedded
///   `[附带历史图片 ...]` markers from message text.
List<Map<String, dynamic>> filterChatHistoryByScope({
  required List<ChatMessageItem> history,
  required AiSendScope scope,
  Set<int> noteEntryIds = const {},
  Set<int> knownNonNoteEntryIds = const {},
  Set<int> highSodiumEntryIds = const {},
}) {
  if (!scope.includeHistory || history.isEmpty) return const [];
  final recent =
      history.length > 12 ? history.sublist(history.length - 12) : history;

  // Group into turns so a reply's linked entry IDs protect the preceding user message.
  final turns = <List<ChatMessageItem>>[];
  for (final msg in recent) {
    final isUser = msg.role != 'assistant';
    if (turns.isEmpty || isUser) {
      turns.add([msg]);
    } else {
      turns.last.add(msg);
    }
  }

  final out = <Map<String, dynamic>>[];
  for (final turn in turns) {
    final turnIds = <int>{
      for (final m in turn) ...m.linkedEntryIds,
    };
    if (!scope.includeNotes) {
      if (turnIds.isEmpty) continue;
      if (turnIds.any(noteEntryIds.contains)) continue;
      if (turnIds.any((id) => !knownNonNoteEntryIds.contains(id))) {
        continue;
      }
    }
    if (!scope.includeBodyState) {
      if (turnIds.isEmpty) continue;
      if (turnIds.any(highSodiumEntryIds.contains)) continue;
      if (turnIds.any((id) =>
          !knownNonNoteEntryIds.contains(id) && !noteEntryIds.contains(id))) {
        continue;
      }
    }

    for (final h in turn) {
      var content = h.content;
      if (!scope.includeImages) {
        content = content.replaceAll(_embeddedHistoryImageTag, '').trim();
        if (content.isEmpty) continue;
      } else if (h.mediaUrls.isNotEmpty) {
        content =
            '$content\n[附带历史图片 ${h.mediaUrls.length} 张: ${h.mediaUrls.join(', ')}]';
      }
      out.add({
        'role': h.role == 'assistant' ? 'assistant' : 'user',
        'content': content,
      });
    }
  }
  return out;
}

// ==================== D16-04 Change Confirmation Models ====================

enum AiChangeKind {
  editEntry,
  deleteEntry,
  restoreEntry,
  createEntry,
  updateGoal;

  String get label => switch (this) {
        AiChangeKind.editEntry => '修改记录',
        AiChangeKind.deleteEntry => '删除记录',
        AiChangeKind.restoreEntry => '恢复记录',
        AiChangeKind.createEntry => '新增草稿',
        AiChangeKind.updateGoal => '修改目标',
      };
}

class AiChangeItem {
  final String key;
  final AiChangeKind kind;
  final String targetDate;
  final String targetLabel;
  final int? entryId;
  final String beforeSummary;
  final String afterSummary;
  final String diffText;
  final String? expectedUpdatedAt;
  final String? expectedRowFingerprint;
  final bool? expectedDeleted;
  final String? expectedStatus;
  final String? expectedProfileJson;
  final Map<String, dynamic> mutationData;

  const AiChangeItem({
    required this.key,
    required this.kind,
    required this.targetDate,
    required this.targetLabel,
    this.entryId,
    required this.beforeSummary,
    required this.afterSummary,
    required this.diffText,
    this.expectedUpdatedAt,
    this.expectedRowFingerprint,
    this.expectedDeleted,
    this.expectedStatus,
    this.expectedProfileJson,
    this.mutationData = const {},
  });
}

class AiChangeProposal {
  final String proposalId;
  final List<AiChangeItem> items;
  final String createdAtIso;

  const AiChangeProposal({
    required this.proposalId,
    required this.items,
    required this.createdAtIso,
  });

  int get affectedCount => items.length;

  List<String> get affectedDates {
    final out = <String>{};
    for (final item in items) {
      if (isValidIsoDateKey(item.targetDate)) out.add(item.targetDate);
      final newDate = (item.mutationData['occurredDate'] ?? '').toString().trim();
      if (isValidIsoDateKey(newDate)) out.add(newDate);
    }
    return out.toList()..sort();
  }

  bool get requiresConfirmation =>
      items.length >= 2 ||
      items.any((i) =>
          i.kind == AiChangeKind.editEntry ||
          i.kind == AiChangeKind.deleteEntry ||
          i.kind == AiChangeKind.restoreEntry ||
          i.kind == AiChangeKind.updateGoal);
}

class AiChangeStaleException implements Exception {
  final String message;
  const AiChangeStaleException(this.message);

  @override
  String toString() => message;
}

class AiChangeApplyResult {
  final bool applied;
  final bool alreadyCommitted;
  final int affectedCount;
  final List<int> affectedEntryIds;
  final List<String> affectedDates;
  final bool profileUpdated;

  const AiChangeApplyResult({
    required this.applied,
    this.alreadyCommitted = false,
    this.affectedCount = 0,
    this.affectedEntryIds = const [],
    this.affectedDates = const [],
    this.profileUpdated = false,
  });
}

// ==================== D16-05 Trend Range Experiment ====================

enum TrendRangeCohortKind {
  sparse,
  plateau,
  reversing,
  steady;

  String get label => switch (this) {
        TrendRangeCohortKind.sparse => '稀疏',
        TrendRangeCohortKind.plateau => '平台',
        TrendRangeCohortKind.reversing => '反向',
        TrendRangeCohortKind.steady => '稳定',
      };
}

class TrendRangeCohortResult {
  final TrendRangeCohortKind cohort;
  final int observedDays;
  final List<int> windowSampleCounts;
  final List<double?> weeklyRatesJin;
  final bool eligibleForRange;
  final int? optimisticDays;
  final int? conservativeDays;
  final String? exactGoalDate; // Always null in D16-05.
  final String verdict;

  const TrendRangeCohortResult({
    required this.cohort,
    required this.observedDays,
    required this.windowSampleCounts,
    required this.weeklyRatesJin,
    required this.eligibleForRange,
    this.optimisticDays,
    this.conservativeDays,
    this.exactGoalDate,
    required this.verdict,
  });
}

class TrendRangeEvaluator {
  TrendRangeEvaluator._();

  /// Evaluates PRODUCT_SPEC W3 preconditions on a sequence of confirmed daily
  /// weight readings. Never outputs an exact goal date.
  static TrendRangeCohortResult evaluate({
    required TrendRangeCohortKind cohort,
    required List<({String date, double jin})> dailyReadings,
    required String todayDate,
    required double targetJin,
    bool targetConfirmed = true,
  }) {
    final map = <String, double>{};
    for (final r in dailyReadings) {
      if (r.jin.isFinite && r.jin > 0 && r.date.compareTo(todayDate) <= 0) {
        map[r.date] = r.jin;
      }
    }
    if (map.isEmpty) {
      return TrendRangeCohortResult(
        cohort: cohort,
        observedDays: 0,
        windowSampleCounts: const [0, 0, 0],
        weeklyRatesJin: const [null, null],
        eligibleForRange: false,
        exactGoalDate: null,
        verdict: '无有效样本，不输出预测区间或达标日。',
      );
    }

    final sortedDates = map.keys.toList()..sort();
    final firstDt = _parseUtcDate(sortedDates.first)!;
    final todayDt = _parseUtcDate(todayDate)!;
    final observedDays = todayDt.difference(firstDt).inDays + 1;

    ({int count, double? mean}) weekWindow(int endDaysAgo) {
      final winEnd = todayDt.subtract(Duration(days: endDaysAgo));
      var sum = 0.0;
      var count = 0;
      for (var i = 0; i < 7; i++) {
        final key = _fmtUtcDate(winEnd.subtract(Duration(days: i)));
        final v = map[key];
        if (v != null) {
          sum += v;
          count++;
        }
      }
      return (count: count, mean: count >= 3 ? sum / count : null);
    }

    // Three consecutive 7-day windows: W2 (oldest), W1 (mid), W0 (latest)
    final w0 = weekWindow(0);
    final w1 = weekWindow(7);
    final w2 = weekWindow(14);
    final counts = [w2.count, w1.count, w0.count];
    final rateOld = (w2.mean != null && w1.mean != null)
        ? double.parse((w1.mean! - w2.mean!).toStringAsFixed(2))
        : null;
    final rateNew = (w1.mean != null && w0.mean != null)
        ? double.parse((w0.mean! - w1.mean!).toStringAsFixed(2))
        : null;

    if (!targetConfirmed || observedDays < 21 || counts.any((c) => c < 3)) {
      return TrendRangeCohortResult(
        cohort: cohort,
        observedDays: observedDays,
        windowSampleCounts: counts,
        weeklyRatesJin: [rateOld, rateNew],
        eligibleForRange: false,
        exactGoalDate: null,
        verdict: '未满足 W3 门槛（观察 $observedDays 天 / 三周窗样本 ${counts.join('/')}），仅展示实际趋势。',
      );
    }

    final remaining = w0.mean! - targetJin;
    if (remaining <= 0) {
      return TrendRangeCohortResult(
        cohort: cohort,
        observedDays: observedDays,
        windowSampleCounts: counts,
        weeklyRatesJin: [rateOld, rateNew],
        eligibleForRange: false,
        exactGoalDate: null,
        verdict: '已达到目标体重，不再输出减重达标预测。',
      );
    }

    if (rateOld == null || rateNew == null) {
      return TrendRangeCohortResult(
        cohort: cohort,
        observedDays: observedDays,
        windowSampleCounts: counts,
        weeklyRatesJin: [rateOld, rateNew],
        eligibleForRange: false,
        exactGoalDate: null,
        verdict: '周窗均值不足，仅展示实际趋势。',
      );
    }

    final movingTowardTarget = rateOld < -0.15 && rateNew < -0.15;
    if (!movingTowardTarget) {
      final isPlateau = rateOld.abs() <= 0.15 && rateNew.abs() <= 0.15;
      return TrendRangeCohortResult(
        cohort: cohort,
        observedDays: observedDays,
        windowSampleCounts: counts,
        weeklyRatesJin: [rateOld, rateNew],
        eligibleForRange: false,
        exactGoalDate: null,
        verdict: isPlateau
            ? '连续周窗呈平台期（速率 ${rateOld.toStringAsFixed(2)} / ${rateNew.toStringAsFixed(2)} 斤/周），不外推区间。'
            : '趋势反向或方向不一致（速率 ${rateOld.toStringAsFixed(2)} / ${rateNew.toStringAsFixed(2)} 斤/周），不外推区间。',
      );
    }

    final fastSpeed = max(rateOld.abs(), rateNew.abs());
    final slowSpeed = min(rateOld.abs(), rateNew.abs());
    final optDays = (remaining / fastSpeed * 7).ceil();
    final consDays = (remaining / slowSpeed * 7).ceil();
    return TrendRangeCohortResult(
      cohort: cohort,
      observedDays: observedDays,
      windowSampleCounts: counts,
      weeklyRatesJin: [rateOld, rateNew],
      eligibleForRange: true,
      optimisticDays: optDays,
      conservativeDays: consDays,
      exactGoalDate: null,
      verdict: '满足实验门槛：参考区间约 $optDays–$consDays 天（仅作试验评估，生产界面默认关闭预测日）。',
    );
  }

  /// Four canonical synthetic cohorts for D16-05 reproducibility.
  static List<TrendRangeCohortResult> runStandardExperiment({
    String todayDate = '2026-03-02',
    double targetJin = 132.0,
  }) {
    final today = _parseUtcDate(todayDate)!;
    String day(int ago) => _fmtUtcDate(today.subtract(Duration(days: ago)));

    final sparse = [
      (date: day(20), jin: 142.0),
      (date: day(15), jin: 141.6),
      (date: day(9), jin: 141.2),
      (date: day(4), jin: 140.9),
      (date: day(0), jin: 140.5),
    ];

    final plateau = <({String date, double jin})>[];
    for (var i = 27; i >= 0; i -= 2) {
      plateau.add((date: day(i), jin: 140.0 + ((i % 4 == 0) ? 0.1 : -0.1)));
    }

    final reversing = <({String date, double jin})>[];
    for (var i = 27; i >= 0; i -= 2) {
      final w = i >= 14 ? 140.0 - (27 - i) * 0.05 : 139.4 + (14 - i) * 0.12;
      reversing.add((date: day(i), jin: double.parse(w.toStringAsFixed(2))));
    }

    final steady = <({String date, double jin})>[];
    for (var i = 27; i >= 0; i -= 2) {
      final w = 141.0 - (27 - i) * 0.1; // ~0.7 jin/week
      steady.add((date: day(i), jin: double.parse(w.toStringAsFixed(2))));
    }

    return [
      evaluate(
        cohort: TrendRangeCohortKind.sparse,
        dailyReadings: sparse,
        todayDate: todayDate,
        targetJin: targetJin,
      ),
      evaluate(
        cohort: TrendRangeCohortKind.plateau,
        dailyReadings: plateau,
        todayDate: todayDate,
        targetJin: targetJin,
      ),
      evaluate(
        cohort: TrendRangeCohortKind.reversing,
        dailyReadings: reversing,
        todayDate: todayDate,
        targetJin: targetJin,
      ),
      evaluate(
        cohort: TrendRangeCohortKind.steady,
        dailyReadings: steady,
        todayDate: todayDate,
        targetJin: targetJin,
      ),
    ];
  }
}

// ==================== Helpers ====================

DateTime _utcToday() {
  final now = DateTime.now();
  return DateTime.utc(now.year, now.month, now.day);
}

DateTime? _parseUtcDate(String raw) {
  final clean = raw.trim();
  if (!isValidIsoDateKey(clean)) return null;
  final y = int.tryParse(clean.substring(0, 4));
  final m = int.tryParse(clean.substring(5, 7));
  final d = int.tryParse(clean.substring(8, 10));
  if (y == null || m == null || d == null) return null;
  final dt = DateTime.utc(y, m, d);
  if (dt.year != y || dt.month != m || dt.day != d) return null;
  return dt;
}

String _fmtUtcDate(DateTime dt) =>
    '${dt.year.toString().padLeft(4, '0')}-'
    '${dt.month.toString().padLeft(2, '0')}-'
    '${dt.day.toString().padLeft(2, '0')}';

String _fmtComma(int value) {
  final neg = value < 0;
  final digits = value.abs().toString();
  final sb = StringBuffer();
  for (var i = 0; i < digits.length; i++) {
    if (i > 0 && (digits.length - i) % 3 == 0) sb.write(',');
    sb.write(digits[i]);
  }
  return neg ? '-$sb' : sb.toString();
}

String _fmtNum1(double v) =>
    (v - v.roundToDouble()).abs() < 0.05 ? v.round().toString() : v.toStringAsFixed(1);

String _fmtSigned1(double v) =>
    v > 0 ? '+${_fmtNum1(v)}' : (v < 0 ? _fmtNum1(v) : '0');
