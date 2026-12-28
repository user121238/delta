import 'dart:math';
import 'package:flutter/material.dart';
import '../../models/delta_models.dart';
import '../../models/voice_persona.dart';
import '../widgets/delta_trends_widgets.dart';
import '../widgets/shared_widgets.dart';
import '../widgets/voice_picker_sheet.dart';

class LiteTrendsPage extends StatefulWidget {
  final TrendsSnapshot trends;
  final List<EntryItem> entries;
  final UserProfile profile;
  final VoiceStyle voiceStyle;
  final ValueChanged<VoiceStyle> onVoiceStyleChanged;
  final VoidCallback onOpenAsk;
  final int windowDays;
  final ValueChanged<int>? onWindowDaysChanged;
  final bool isLoadingWindow;
  final VoidCallback? onOpenAppearance;
  final VoidCallback? onOpenReview;
  final VoidCallback? onOpenGoal;

  const LiteTrendsPage({
    super.key,
    required this.trends,
    required this.entries,
    required this.profile,
    required this.voiceStyle,
    required this.onVoiceStyleChanged,
    required this.onOpenAsk,
    this.windowDays = 30,
    this.onWindowDaysChanged,
    this.isLoadingWindow = false,
    this.onOpenAppearance,
    this.onOpenReview,
    this.onOpenGoal,
  });

  @override
  State<LiteTrendsPage> createState() => _LiteTrendsPageState();
}

class _LiteTrendsPageState extends State<LiteTrendsPage> {
  String? _selectedWeightDate;
  bool _weightDatePinned = false;
  bool _showDetails = false;

  @override
  void initState() {
    super.initState();
    _syncWeightDate();
  }

  @override
  void didUpdateWidget(covariant LiteTrendsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncWeightDate();
  }

  void _syncWeightDate() {
    final pts = widget.trends.weightPoints;
    _selectedWeightDate = resolveSelectedWeightDate(
      points: pts,
      selectedDate: _selectedWeightDate,
      userPinned: _weightDatePinned,
    );
    if (pts.isEmpty) {
      _weightDatePinned = false;
    }
  }

  Future<void> _pickVoice() async {
    final picked = await showVoiceStylePickerSheet(
      context,
      current: widget.voiceStyle,
    );
    if (picked != null && picked != widget.voiceStyle) {
      widget.onVoiceStyleChanged(picked);
    }
  }

  String _dateRangeSubtitle() {
    final pts = widget.trends.weightPoints;
    if (pts.length >= 2) {
      return '${formatShortMd(pts.first.date)} — ${formatShortMd(pts.last.date)}';
    }
    if (pts.length == 1) {
      return '${formatShortMd(pts.single.date)} · ${widget.windowDays >= 3650 ? '最多3650天' : '近 ${widget.windowDays} 天'}';
    }
    return widget.windowDays >= 3650
        ? '最多近 3650 天'
        : '近 ${widget.windowDays} 天';
  }

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final persona = VoicePersona(widget.voiceStyle);
    final pts = widget.trends.weightPoints;
    final weekly = widget.trends.weeklySummary;
    final lossJin = weekly.weeklyRateJin;

    // 7-day summary for the weekly letter
    final today = DateTime.tryParse(widget.trends.today.date) ?? DateTime.now();
    final cutoff = today.subtract(const Duration(days: 6));
    final recentEntries = widget.entries.where((e) {
      final dt = DateTime.tryParse(e.occurredDate);
      return dt != null && !dt.isBefore(cutoff) && e.status == EntryStatuses.confirmed;
    }).toList();
    final workouts7 = recentEntries.where((e) => e.kind == EntryKinds.workout).toList();
    final km7 = workouts7.fold<double>(0, (s, e) => s + (e.distanceKm ?? 0));
    final highNaDays7 = recentEntries
        .where((e) => e.kind == EntryKinds.meal && e.isHighSodium)
        .map((e) => e.occurredDate)
        .toSet()
        .length;

    // 7-day record coverage; blank days never enter the denominator.
    final last7Days = widget.trends.calorieDays.length > 7
        ? widget.trends.calorieDays.sublist(widget.trends.calorieDays.length - 7)
        : widget.trends.calorieDays;
    final dayEnergies = <String, DailyEnergySummary>{
      for (final day in last7Days) day.date: day.resolveEnergy(widget.profile),
    };
    final dietDays = dayEnergies.values.where((d) => d.hasConfirmedMeal).length;
    final hasUnknownMealEnergy7 =
        dayEnergies.values.any((d) => d.hasUnknownMealEnergy);
    final overBudgetDays7 =
        dayEnergies.values.where((d) => d.isOverBudget).length;
    var chartMax = 1;
    for (final energy in dayEnergies.values) {
      chartMax = max(chartMax, energy.intakeKcal);
      chartMax = max(chartMax, energy.workoutKcal);
      if (energy.effectiveBudgetKcal != null) {
        chartMax = max(chartMax, energy.effectiveBudgetKcal!);
      }
    }
    final latestEnergy = last7Days.isEmpty
        ? null
        : dayEnergies[last7Days.last.date]!;
    final latestSummary = _latestEnergySummary(latestEnergy);

    final dietSummary = weekly.dietSummary.totalDays > 0
        ? weekly.dietSummary
        : WeeklyDietSummary.fromEnergies(dayEnergies.values);
    final dietSummaryParts = <String>[dietSummary.coverageText];
    if (dietSummary.completedDays > 0) {
      if (dietSummary.withinBudgetText != null) {
        dietSummaryParts.add(dietSummary.withinBudgetText!);
      }
      if (dietSummary.avgCompletedIntakeKcal != null) {
        dietSummaryParts.add(
          '完整日均 ${formatCommaInt(dietSummary.avgCompletedIntakeKcal!)} kcal',
        );
      }
    }
    final headlineParts = persona.trendHeadlineParts(lossJin: lossJin);

    final header = Padding(
      padding: const EdgeInsets.fromLTRB(4, 2, 0, 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '趋势',
                  style: TextStyle(
                    fontSize: 25,
                    height: 1.15,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                    color: palette.ink,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _dateRangeSubtitle(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    color: palette.sub,
                    fontFeatures: kTabularFigures,
                  ),
                ),
              ],
            ),
          ),
          Semantics(
            button: true,
            label: '切换语气，当前${widget.voiceStyle.label}',
            child: InkWell(
              onTap: _pickVoice,
              borderRadius: BorderRadius.circular(999),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Center(
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                    decoration: BoxDecoration(
                      color: palette.card,
                      borderRadius: BorderRadius.circular(999),
                      border: palette.cardBorder,
                      boxShadow: palette.cardShadow,
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            color: palette.amberAccent,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          widget.voiceStyle.label,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: palette.sub,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          if (widget.onOpenAppearance != null)
            Tooltip(
              message: '外观与主题',
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  onTap: widget.onOpenAppearance,
                  customBorder: const CircleBorder(),
                  child: SizedBox(
                    width: 44,
                    height: 44,
                    child: Center(
                      child: Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: palette.card,
                          shape: BoxShape.circle,
                          border: palette.cardBorder,
                          boxShadow: palette.cardShadow,
                        ),
                        alignment: Alignment.center,
                        child: Icon(
                          Icons.palette_outlined,
                          size: 18,
                          color: palette.ink,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );

    final banner = const DeltaTrendsBanner();

    final weightCard = DeltaWeightTrendCard(
      points: pts,
      todayDate: widget.trends.today.date,
      selectedDate: _selectedWeightDate,
      onSelectDate: (d) => setState(() {
        _selectedWeightDate = d;
        _weightDatePinned = true;
      }),
      profile: widget.profile,
      windowDays: widget.windowDays,
      onWindowDaysChanged: widget.onWindowDaysChanged,
      isLoadingWindow: widget.isLoadingWindow,
      showTargetAndDeltaPills: false,
      compactMode: true,
      onOpenGoal: widget.onOpenGoal,
    );

    final summaryPair = DeltaWeightSummaryPair(
      rollingMean7Jin: widget.trends.today.movingAvg7Jin,
      weekly: weekly,
      todayDate: widget.trends.today.date,
    );

    final breathingCard = Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(palette.cardRadius),
        border: palette.cardBorder,
        boxShadow: palette.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 2,
            children: [
              Text(
                '这一周的呼吸感',
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                  color: palette.ink,
                ),
              ),
              Text(
                '近 7 日 · ${dietDays == 0 ? '尚无饮食记录' : '已记 $dietDays 天'}',
                style: TextStyle(fontSize: 11.5, color: palette.muted),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SizedBox(
            height: 46.0 + 6.0 + 18.0 * MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.55),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final day in last7Days)
                  Expanded(
                    child: Builder(
                      builder: (context) {
                        final energy = dayEnergies[day.date]!;
                        final intakeHeight = energy.hasConfirmedMeal
                            ? max(3.0, energy.intakeKcal / chartMax * 46)
                                .clamp(3.0, 46.0)
                            : 0.0;
                        final workoutHeight = energy.workoutKcal > 0
                            ? max(3.0, energy.workoutKcal / chartMax * 46)
                                .clamp(3.0, 46.0)
                            : 0.0;
                        return Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            SizedBox(
                              height: 46,
                              child: Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  if (energy.hasConfirmedMeal)
                                    Container(
                                      key: ValueKey('lite-intake-${day.date}'),
                                      width: 12,
                                      height: intakeHeight,
                                      decoration: BoxDecoration(
                                        color: energy.hasUnknownMealEnergy
                                            ? Colors.transparent
                                            : energy.isOverBudget
                                                ? palette.amberAccent
                                                    .withValues(alpha: 0.82)
                                                : palette.cobaltAccent
                                                    .withValues(alpha: 0.78),
                                        border: energy.hasUnknownMealEnergy
                                            ? Border.all(
                                                color: palette.amberAccent,
                                                width: 1.5,
                                              )
                                            : null,
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                    ),
                                  if (energy.hasConfirmedMeal &&
                                      workoutHeight > 0)
                                    const SizedBox(width: 3),
                                  if (workoutHeight > 0)
                                    Container(
                                      key: ValueKey('lite-workout-${day.date}'),
                                      width: 6,
                                      height: workoutHeight,
                                      decoration: BoxDecoration(
                                        color: palette.emeraldAccent
                                            .withValues(alpha: 0.80),
                                        borderRadius: BorderRadius.circular(99),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              _shortDayChar(day.date),
                              style: TextStyle(fontSize: 11, color: palette.muted),
                            ),
                          ],
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            latestSummary,
            style: TextStyle(
              fontSize: 12.5,
              height: 1.5,
              color: palette.sub,
              fontFeatures: kTabularFigures,
            ),
          ),
          if (last7Days.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              dietSummaryParts.join(' · '),
              key: const ValueKey('lite-weekly-diet-summary'),
              style: TextStyle(
                fontSize: 11.5,
                color: palette.sub,
                fontFeatures: kTabularFigures,
              ),
            ),
          ],
          const SizedBox(height: 2),
          deltaTapTooltip(
            message: '近 7 日已确认记录（按当前预算）。',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '近 7 日',
                  style: TextStyle(fontSize: 11, color: palette.muted),
                ),
                const SizedBox(width: 3),
                Icon(Icons.info_outline_rounded, size: 12, color: palette.muted),
              ],
            ),
          ),
        ],
      ),
    );

    final letterCard = Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(palette.cardRadius),
        border: palette.cardBorder,
        boxShadow: palette.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text.rich(
            TextSpan(
              children: [
                for (final seg in headlineParts)
                  TextSpan(
                    text: seg.text,
                    style: TextStyle(
                      color: seg.isBold ? palette.positive : palette.ink,
                      fontWeight: seg.isBold ? FontWeight.w700 : FontWeight.w600,
                    ),
                  ),
              ],
            ),
            style: const TextStyle(
              fontSize: 21,
              height: 1.35,
              letterSpacing: -0.3,
              fontFeatures: kTabularFigures,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            '写给这周的你 · ${widget.voiceStyle.label}版',
            style: TextStyle(
              fontSize: 11.5,
              color: palette.muted,
              letterSpacing: 0.4,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            key: const ValueKey('weekly-letter'),
            persona.weeklyLetter(
              workoutKm7: km7,
              workoutCount7: workouts7.length,
              highSodiumDays7: highNaDays7,
              dietRecordedDays7: dietDays,
              hasUnknownMealEnergy7: hasUnknownMealEnergy7,
              overBudgetDays7: overBudgetDays7,
            ),
            style: TextStyle(
              fontSize: 14,
              height: 1.72,
              color: palette.ink,
            ),
          ),
          if (_showDetails) ...[
            const SizedBox(height: 10),
            Text(
              lossJin == null
                  ? '近 7 天称重 ${weekly.currentWeightDays} 天 · 前 7 天 ${weekly.previousWeightDays} 天。观察满 14 天且两周各有至少 3 天记录后，再比较均重。'
                  : persona.trendSubline(),
              style: TextStyle(fontSize: 12.5, height: 1.55, color: palette.sub),
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 12,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              TextButton(
                onPressed: widget.onOpenAsk,
                style: TextButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
                child: Text(
                  '顺便回一句 ›',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: palette.accent,
                  ),
                ),
              ),
              if (widget.onOpenReview != null)
                TextButton(
                  onPressed: widget.onOpenReview,
                  style: TextButton.styleFrom(
                    minimumSize: const Size(44, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    tapTargetSize: MaterialTapTargetSize.padded,
                  ),
                  child: Text(
                    '看看复盘 ›',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: palette.sub,
                    ),
                  ),
                ),
              TextButton(
                onPressed: () => setState(() => _showDetails = !_showDetails),
                style: TextButton.styleFrom(
                  minimumSize: const Size(44, 44),
                  padding: const EdgeInsets.symmetric(horizontal: 6),
                  tapTargetSize: MaterialTapTargetSize.padded,
                ),
                child: Text(
                  _showDetails ? '收起说明' : '计算说明',
                  style: TextStyle(fontSize: 12, color: palette.muted),
                ),
              ),
            ],
          ),
        ],
      ),
    );

    return ColoredBox(
      color: palette.canvas,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= 820;
          final bottomPad = 124 + MediaQuery.paddingOf(context).bottom;
          if (isWide) {
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 1080),
                child: ListView(
                  padding: EdgeInsets.fromLTRB(20, 14, 20, bottomPad),
                  children: [
                    header,
                    const SizedBox(height: 12),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          flex: 6,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              banner,
                              const SizedBox(height: 14),
                              weightCard,
                            ],
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          flex: 4,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              summaryPair,
                              const SizedBox(height: 14),
                              breathingCard,
                              const SizedBox(height: 14),
                              letterCard,
                            ],
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }

          return ListView(
            padding: EdgeInsets.fromLTRB(16, 12, 16, bottomPad),
            children: [
              header,
              const SizedBox(height: 12),
              banner,
              const SizedBox(height: 14),
              weightCard,
              const SizedBox(height: 14),
              summaryPair,
              const SizedBox(height: 14),
              breathingCard,
              const SizedBox(height: 14),
              letterCard,
            ],
          );
        },
      ),
    );
  }

  String _shortDayChar(String iso) {
    final dt = DateTime.tryParse(iso);
    if (dt == null) return '';
    const chars = ['一', '二', '三', '四', '五', '六', '日'];
    return chars[dt.weekday - 1];
  }

  String _latestEnergySummary(DailyEnergySummary? energy) {
    if (energy == null) return '尚无饮食记录';
    final date = formatShortMd(energy.date);
    final isToday = energy.date == widget.trends.today.date;
    final tag = isToday ? '今日 $date' : date;
    final workout = energy.workoutKcal > 0
        ? ' · 运动 ${formatCommaInt(energy.workoutKcal)} kcal'
        : '';
    if (!energy.hasConfirmedMeal) {
      return '$tag：未记录饮食$workout';
    }
    if (energy.hasUnknownMealEnergy) {
      return '$tag：已记 ${formatCommaInt(energy.intakeKcal)} kcal · 热量待补充$workout';
    }
    if (energy.remainingKcal == null) {
      return '$tag：已记 ${formatCommaInt(energy.intakeKcal)} kcal · 预算待确认$workout';
    }
    final balance = energy.remainingKcal! < 0
        ? '超 ${formatCommaInt(energy.remainingKcal!.abs())}'
        : '剩 ${formatCommaInt(energy.remainingKcal!)}';
    return '$tag：已记 ${formatCommaInt(energy.intakeKcal)} kcal / '
        '预算 ${formatCommaInt(energy.effectiveBudgetKcal!)} · $balance$workout';
  }
}
