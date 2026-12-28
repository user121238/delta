import 'package:flutter/material.dart';
import '../../models/delta_models.dart';
import '../widgets/shared_widgets.dart';

class DayRollup {
  final int intakeKcal;
  final int burnKcal;
  final double? weightJin;
  final double? weightDelta;
  final double proteinG;
  final double carbsG;
  final double fatG;
  final EntryItem? workoutEntry;
  final int entryCount;
  final DailyEnergySummary? energy;
  final bool hasHighSodiumMeal;

  const DayRollup({
    this.intakeKcal = 0,
    this.burnKcal = 0,
    this.weightJin,
    this.weightDelta,
    this.proteinG = 0,
    this.carbsG = 0,
    this.fatG = 0,
    this.workoutEntry,
    this.entryCount = 0,
    this.energy,
    this.hasHighSodiumMeal = false,
  });

  DailyEnergySummary resolveEnergy(UserProfile profile) {
    return energy ??
        DailyEnergySummary.fromTotals(
          date: '',
          baseBudgetKcal: profile.confirmedBaseBudgetKcal,
          exerciseBonusRatio: profile.exerciseBonusRatio,
          workoutKcal: burnKcal,
          knownIntakeKcal: intakeKcal,
          confirmedMealCount: intakeKcal > 0 ? 1 : 0,
          hasConfirmedMeal: intakeKcal > 0,
        );
  }
}

Map<String, DayRollup> computeDailyRollups(
  List<EntryItem> entries, {
  UserProfile profile = const UserProfile(),
  Set<String> closedDietDays = const {},
  Set<String> reopenedDietDays = const {},
}) {
  final byDate = <String, List<EntryItem>>{};
  for (final e in entries) {
    if (e.occurredDate.isEmpty) continue;
    byDate.putIfAbsent(e.occurredDate, () => []).add(e);
  }
  final sortedDates = byDate.keys.toList()..sort();
  final rollups = <String, DayRollup>{};
  double? prevWeight;

  for (final date in sortedDates) {
    final list = byDate[date]!;
    final energy = DailyEnergySummary.fromEntries(
      date: date,
      entries: list,
      baseBudgetKcal: profile.confirmedBaseBudgetKcal,
      exerciseBonusRatio: profile.exerciseBonusRatio,
      isClosedByUser: closedDietDays.contains(date),
      isReopened: reopenedDietDays.contains(date),
    );
    double protein = 0;
    double carbs = 0;
    double fat = 0;
    double? weightJin;
    EntryItem? workoutEntry;
    bool hasHighSodiumMeal = false;

    for (final e in list) {
      if (e.status != EntryStatuses.confirmed) continue;
      if (e.kind == EntryKinds.meal) {
        protein += e.proteinG;
        carbs += e.carbsG;
        fat += e.fatG;
        if (e.isHighSodium) hasHighSodiumMeal = true;
      } else if (e.kind == EntryKinds.workout) {
        workoutEntry ??= e;
      } else if (e.kind == EntryKinds.weight && weightJin == null && e.jin != null && e.jin! > 0) {
        weightJin = e.jin;
      }
    }

    double? delta;
    if (weightJin != null && prevWeight != null) {
      delta = double.parse((weightJin - prevWeight).toStringAsFixed(1));
    }
    if (weightJin != null) {
      prevWeight = weightJin;
    }

    rollups[date] = DayRollup(
      intakeKcal: energy.intakeKcal,
      burnKcal: energy.workoutKcal,
      weightJin: weightJin,
      weightDelta: delta,
      proteinG: double.parse(protein.toStringAsFixed(1)),
      carbsG: double.parse(carbs.toStringAsFixed(1)),
      fatG: double.parse(fat.toStringAsFixed(1)),
      workoutEntry: workoutEntry,
      entryCount: list.length,
      energy: energy,
      hasHighSodiumMeal: hasHighSodiumMeal,
    );
  }
  return rollups;
}

String formatWorkoutMetaText(EntryItem w, int totalBurn) {
  final parts = <String>[
    if (w.distanceKm != null && w.distanceKm! > 0) '${w.distanceKm!.toStringAsFixed(1)} km',
    if (totalBurn > 0) '$totalBurn kcal',
  ];
  return parts.join(' · ');
}

(String, Color) formatEntryMetric(EntryItem entry) {
  if (entry.kind == EntryKinds.meal) {
    final kcal = entry.knownKcal;
    return kcal == null ? ('待补充', kMuted) : ('$kcal kcal', kInk);
  }
  if (entry.kind == EntryKinds.workout && entry.activeKcal > 0) {
    return ('${entry.activeKcal} kcal', kCobaltAccent);
  }
  if (entry.kind == EntryKinds.weight && entry.jin != null) {
    return (formatWeight(entry.jin!), kIndigoAccent);
  }
  if (entry.sleepHours != null && entry.sleepHours! > 0) {
    return ('${entry.sleepHours} h', kInk);
  }
  return ('', kInk);
}

String formatEntryDetailLine(EntryItem entry) {
  if (entry.kind == EntryKinds.meal) {
    if (entry.mealItems.isNotEmpty) {
      return entry.mealItems
          .map((m) => m.amount != null && m.amount!.isNotEmpty ? '${m.name} ${m.amount}' : m.name)
          .join(' · ');
    }
    final macros = <String>[
      if (entry.proteinG > 0) '蛋白质 ${entry.proteinG.toStringAsFixed(1)}g',
      if (entry.carbsG > 0) '碳水 ${entry.carbsG.toStringAsFixed(1)}g',
      if (entry.fatG > 0) '脂肪 ${entry.fatG.toStringAsFixed(1)}g',
    ];
    if (macros.isNotEmpty) return macros.join(' · ');
  }
  if (entry.kind == EntryKinds.workout) {
    final parts = <String>[
      if (entry.distanceKm != null && entry.distanceKm! > 0) '${entry.distanceKm} km',
      if (entry.durationMin != null && entry.durationMin! > 0) '${entry.durationMin} 分钟',
      if (entry.avgHr != null && entry.avgHr! > 0) '均心率 ${entry.avgHr} BPM',
    ];
    if (parts.isNotEmpty) return parts.join(' · ');
  }
  if (entry.rawText.trim().isNotEmpty && entry.rawText.trim() != entry.summary.trim()) {
    return entry.rawText.trim();
  }
  return '';
}

class BurnBarIndicator extends StatelessWidget {
  final int burnKcal;
  final bool isSelected;

  const BurnBarIndicator({
    super.key,
    required this.burnKcal,
    required this.isSelected,
  });

  @override
  Widget build(BuildContext context) {
    if (burnKcal <= 0) {
      return const SizedBox(width: 28, height: 3);
    }
    final factor = (burnKcal / 800.0).clamp(0.22, 1.0);
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: Container(
        width: 28,
        height: 3,
        color: isSelected ? kOnSelected.withValues(alpha: 0.24) : kHairline,
        alignment: Alignment.centerLeft,
        child: FractionallySizedBox(
          widthFactor: factor,
          heightFactor: 1.0,
          child: Container(
            decoration: BoxDecoration(
              color: isSelected ? kSelectedSubAccent : kCobaltAccent,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
        ),
      ),
    );
  }
}
