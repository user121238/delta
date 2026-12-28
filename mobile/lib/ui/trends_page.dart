import 'dart:math';
import 'package:flutter/material.dart';
import '../models/delta_models.dart';
import 'widgets/delta_nav_bar.dart';
import 'widgets/delta_trends_widgets.dart';
import 'widgets/shared_widgets.dart';

class TrendsPage extends StatefulWidget {
  final TrendsSnapshot trends;
  final double targetWeightJin;
  final int dailyBudgetKcal;
  final UserProfile? profile;
  final int windowDays;
  final ValueChanged<int>? onWindowDaysChanged;
  final bool isLoadingWindow;
  final VoidCallback? onOpenAppearance;
  final VoidCallback? onOpenReview;
  final VoidCallback? onOpenGoal;

  const TrendsPage({
    super.key,
    required this.trends,
    required this.targetWeightJin,
    this.dailyBudgetKcal = 1900,
    this.profile,
    this.windowDays = 30,
    this.onWindowDaysChanged,
    this.isLoadingWindow = false,
    this.onOpenAppearance,
    this.onOpenReview,
    this.onOpenGoal,
  });

  @override
  State<TrendsPage> createState() => _TrendsPageState();
}

class _TrendsPageState extends State<TrendsPage> {
  String? _selectedWeightDate;
  bool _weightDatePinned = false;
  String? _selectedCalorieDate;
  final ScrollController _rhythmScrollCtrl = ScrollController();
  bool _rhythmNeedsAutoScroll = true;

  @override
  void dispose() {
    _rhythmScrollCtrl.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _syncSelections(resetCalorieIfMissing: true);
  }

  @override
  void didUpdateWidget(covariant TrendsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncSelections(resetCalorieIfMissing: false);
  }

  void _syncSelections({required bool resetCalorieIfMissing}) {
    final pts = widget.trends.weightPoints;
    final resolved = resolveSelectedWeightDate(
      points: pts,
      selectedDate: _selectedWeightDate,
      userPinned: _weightDatePinned,
    );
    _selectedWeightDate = resolved;
    if (pts.isEmpty) {
      _weightDatePinned = false;
    }

    final days = widget.trends.calorieDays;
    if (days.isEmpty) {
      _selectedCalorieDate = null;
      _rhythmNeedsAutoScroll = false;
    } else if (resetCalorieIfMissing ||
        _selectedCalorieDate == null ||
        !days.any((d) => d.date == _selectedCalorieDate)) {
      _selectedCalorieDate = days
          .lastWhere(
            (d) => d.hasConfirmedMeal || d.workoutKcal > 0,
            orElse: () => days.last,
          )
          .date;
      _rhythmNeedsAutoScroll = true;
    }
  }

  void _scheduleRhythmAutoScroll({
    required List<CalorieDay> days,
    required String? selectedDate,
    required double colW,
    required double viewportW,
  }) {
    if (!_rhythmNeedsAutoScroll || selectedDate == null || days.isEmpty) return;
    final idx = days.indexWhere((d) => d.date == selectedDate);
    if (idx < 0) {
      _rhythmNeedsAutoScroll = false;
      return;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_rhythmNeedsAutoScroll || !_rhythmScrollCtrl.hasClients) {
        return;
      }
      final pos = _rhythmScrollCtrl.position;
      if (!pos.hasContentDimensions) return;
      final totalW = colW * days.length;
      if (totalW <= viewportW) {
        _rhythmNeedsAutoScroll = false;
        return;
      }
      // Center the selected bar inside the visible viewport, clamped cleanly to [0, max].
      final desiredCenter = idx * colW - (viewportW - colW) / 2;
      final target = desiredCenter.clamp(0.0, pos.maxScrollExtent).toDouble();
      _rhythmScrollCtrl.jumpTo(target);
      _rhythmNeedsAutoScroll = false;
    });
  }

  String _dateRangeSubtitle(BuildContext context) {
    final pts = widget.trends.weightPoints;
    final compact = MediaQuery.sizeOf(context).width < 350 ||
        MediaQuery.textScalerOf(context).scale(1.0) >= 1.25;
    if (pts.length >= 2) {
      return compact
          ? '${formatSlashMd(pts.first.date)} — ${formatSlashMd(pts.last.date)}'
          : '${formatShortMd(pts.first.date)} — ${formatShortMd(pts.last.date)}';
    }
    if (pts.length == 1) {
      return '${compact ? formatSlashMd(pts.single.date) : formatShortMd(pts.single.date)} · 窗口 ${widget.windowDays >= 3650 ? '最多3650天' : '${widget.windowDays}天'}';
    }
    return widget.windowDays >= 3650
        ? '最多近 3650 天'
        : '近 ${widget.windowDays} 天';
  }

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final today = widget.trends.today;
    final weightPoints = widget.trends.weightPoints;
    final calorieDays = widget.trends.calorieDays;
    final weekly = widget.trends.weeklySummary;
    final effectiveProfile = widget.profile ??
        UserProfile(
          targetWeightJin: widget.targetWeightJin,
          dailyCalorieBudget: widget.dailyBudgetKcal,
        );

    final bonusPct = (effectiveProfile.exerciseBonusRatio * 100).round();
    final todayEnergy = today.resolveEnergy(effectiveProfile);
    final todayIntakeValue = todayEnergy.hasConfirmedMeal
        ? formatCommaInt(todayEnergy.intakeKcal)
        : '未记录';
    final todayRemainingValue = todayEnergy.hasConfirmedMeal &&
            !todayEnergy.hasUnknownMealEnergy &&
            todayEnergy.remainingKcal != null
        ? (todayEnergy.remainingKcal! < 0
            ? '超出 ${formatCommaInt(todayEnergy.remainingKcal!.abs())}'
            : formatCommaInt(todayEnergy.remainingKcal!))
        : '—';
    final todayEnergyNote = !todayEnergy.hasConfirmedMeal
        ? '未记录饮食'
        : todayEnergy.hasUnknownMealEnergy
            ? '已记 ${formatCommaInt(todayEnergy.intakeKcal)} kcal · 热量待补充'
            : todayEnergy.remainingKcal == null
                ? '已记 ${formatCommaInt(todayEnergy.intakeKcal)} kcal · 预算待确认'
                : '按已记内容估算';

    final activeDay = calorieDays.isEmpty
        ? null
        : calorieDays.firstWhere(
            (d) => d.date == _selectedCalorieDate,
            orElse: () => calorieDays.lastWhere(
              (d) => d.hasConfirmedMeal || d.workoutKcal > 0,
              orElse: () => calorieDays.last,
            ),
          );
    final activeEnergy = activeDay?.resolveEnergy(effectiveProfile);
    // R1.8: Clearly disclose estimate on partial days without mislabeling completed days.
    final activeDaySummary = activeDay == null || activeEnergy == null
        ? null
        : !activeEnergy.hasConfirmedMeal
            ? '${activeDay.date.substring(5)} · 尚未记录饮食'
                '${activeEnergy.workoutKcal > 0 ? ' · 运动 ${formatCommaInt(activeEnergy.workoutKcal)}' : ''}'
            : activeEnergy.hasUnknownMealEnergy
                ? '${activeDay.date.substring(5)} · 已记小计 ${formatCommaInt(activeEnergy.intakeKcal)} · 热量待补充'
                : activeEnergy.remainingKcal == null
                    ? '${activeDay.date.substring(5)} · 已记小计 ${formatCommaInt(activeEnergy.intakeKcal)} · 预算待确认'
                    : '${activeDay.date.substring(5)} · 已记 ${formatCommaInt(activeEnergy.intakeKcal)} · '
                        '有效预算 ${formatCommaInt(activeEnergy.effectiveBudgetKcal!)} · '
                        '${activeEnergy.remainingKcal! < 0 ? '超出 ${formatCommaInt(activeEnergy.remainingKcal!.abs())}' : '剩余 ${formatCommaInt(activeEnergy.remainingKcal!)}'}'
                        '${activeEnergy.dietStatus == DailyDietStatus.partial ? '（按已记内容估算）' : ''}';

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
                  _dateRangeSubtitle(context),
                  maxLines: 2,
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
          if (widget.onOpenReview != null)
            TextButton(
              onPressed: widget.onOpenReview,
              style: TextButton.styleFrom(
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                tapTargetSize: MaterialTapTargetSize.padded,
              ),
              child: Text(
                '看看复盘',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: palette.accent,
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
      points: weightPoints,
      todayDate: today.date,
      selectedDate: _selectedWeightDate,
      onSelectDate: (d) => setState(() {
        _selectedWeightDate = d;
        _weightDatePinned = true;
      }),
      profile: effectiveProfile,
      windowDays: widget.windowDays,
      onWindowDaysChanged: widget.onWindowDaysChanged,
      isLoadingWindow: widget.isLoadingWindow,
      onOpenGoal: widget.onOpenGoal,
    );

    final summaryPair = DeltaWeightSummaryPair(
      rollingMean7Jin: today.movingAvg7Jin,
      weekly: weekly,
      todayDate: today.date,
    );

    final workoutMetaBand = _weeklyWorkoutBand(palette, weekly);

    final todayNutritionCard = _buildTodayNutritionCard(
      palette: palette,
      today: today,
      todayEnergy: todayEnergy,
      effectiveProfile: effectiveProfile,
      bonusPct: bonusPct,
      todayIntakeValue: todayIntakeValue,
      todayRemainingValue: todayRemainingValue,
      todayEnergyNote: todayEnergyNote,
    );

    final rhythmCard = _buildRhythmCard(
      palette: palette,
      calorieDays: calorieDays,
      activeDay: activeDay,
      activeDaySummary: activeDaySummary,
      effectiveProfile: effectiveProfile,
      weekly: weekly,
      bonusPct: bonusPct,
    );

    return ColoredBox(
      color: palette.canvas,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth >= kDeltaWideBreakpoint;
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
                              const SizedBox(height: 14),
                              rhythmCard,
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
                              const SizedBox(height: 12),
                              workoutMetaBand,
                              const SizedBox(height: 14),
                              todayNutritionCard,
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
              const SizedBox(height: 12),
              workoutMetaBand,
              const SizedBox(height: 14),
              todayNutritionCard,
              const SizedBox(height: 14),
              rhythmCard,
            ],
          );
        },
      ),
    );
  }

  Widget _weeklyWorkoutBand(DeltaPalette palette, WeeklySummary weekly) {
    final ma = weekly.maDeltaJin;
    final maText = ma == null
        ? '--'
        : '${ma == 0 ? '±' : ma < 0 ? '↓' : '↑'}${formatWeightDeltaNum(ma)} $weightUnitLabel';
    final maColor = ma == null ? palette.muted : weightDeltaColor(ma);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(palette.cardRadius - 6),
        border: palette.cardBorder,
        boxShadow: palette.cardShadow,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final scale = MediaQuery.textScalerOf(context).scale(1.0);
          final stacked = constraints.maxWidth < 340 || scale >= 1.25;
          if (stacked) {
            return Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 6,
              children: [
                _summaryInlinePair(palette, '7日距离', '${weekly.distanceKm.toStringAsFixed(1)} km', palette.ink),
                _summaryInlinePair(palette, '均心率', weekly.avgHr != null ? '${weekly.avgHr}' : '--', palette.cobaltAccent),
                _summaryInlinePair(palette, '7日均重差', maText, maColor),
              ],
            );
          }
          return Row(
            children: [
              Expanded(
                child: _summaryCell(
                  palette: palette,
                  label: '7日距离',
                  value: '${weekly.distanceKm.toStringAsFixed(1)} km',
                  valueColor: palette.ink,
                ),
              ),
              Container(width: 1, height: 14, color: palette.hairline),
              Expanded(
                child: _summaryCell(
                  palette: palette,
                  label: '均心率',
                  value: weekly.avgHr != null ? '${weekly.avgHr}' : '--',
                  valueColor: palette.cobaltAccent,
                ),
              ),
              Container(width: 1, height: 14, color: palette.hairline),
              Expanded(
                child: _summaryCell(
                  palette: palette,
                  label: '7日均重差',
                  value: maText,
                  valueColor: maColor,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _summaryInlinePair(DeltaPalette palette, String label, String value, Color valueColor) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: palette.muted)),
        const SizedBox(width: 4),
        Text(
          value,
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: valueColor,
            fontFeatures: kTabularFigures,
          ),
        ),
      ],
    );
  }

  Widget _summaryCell({
    required DeltaPalette palette,
    required String label,
    required String value,
    required Color valueColor,
  }) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: TextStyle(fontSize: 11.5, color: palette.muted)),
          const SizedBox(width: 4),
          Text(
            value,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: valueColor,
              fontFeatures: kTabularFigures,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTodayNutritionCard({
    required DeltaPalette palette,
    required DailySummary today,
    required DailyEnergySummary todayEnergy,
    required UserProfile effectiveProfile,
    required int bonusPct,
    required String todayIntakeValue,
    required String todayRemainingValue,
    required String todayEnergyNote,
  }) {
    return Container(
      key: const ValueKey('trend-today-nutrition-card'),
      padding: const EdgeInsets.fromLTRB(18, 17, 18, 18),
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
            runSpacing: 6,
            children: [
              Text(
                '今日能量账本',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: palette.ink,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '今日 · ${today.date}',
                  style: TextStyle(
                    fontSize: 11.5,
                    color: palette.sub,
                    fontFeatures: kTabularFigures,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: _ledgerMetric(
                      palette: palette,
                      label: '今日摄入',
                      value: todayIntakeValue,
                      color: palette.ink,
                    ),
                  ),
                ),
                Container(width: 1, color: palette.hairline),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: _ledgerMetric(
                      palette: palette,
                      label: '运动消耗',
                      value: formatCommaInt(todayEnergy.workoutKcal),
                      color: palette.cobaltAccent,
                    ),
                  ),
                ),
                Container(width: 1, color: palette.hairline),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(left: 8),
                    child: _ledgerMetric(
                      palette: palette,
                      label: '剩余额度',
                      value: todayRemainingValue,
                      color: todayEnergy.remainingKcal != null &&
                              todayEnergy.remainingKcal! < 0
                          ? palette.danger
                          : palette.positive,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          deltaTapTooltip(
            message: todayEnergy.effectiveBudgetKcal != null
                ? '基础预算 ${formatCommaInt(todayEnergy.baseBudgetKcal!)} kcal'
                    ' + 运动加成 ${formatCommaInt(todayEnergy.exerciseBonusKcal ?? 0)} kcal（折算 $bonusPct%）'
                : '基础预算或运动折算比例待确认',
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Flexible(
                  child: Text(
                    todayEnergy.effectiveBudgetKcal != null
                        ? '今日预算 ${formatCommaInt(todayEnergy.effectiveBudgetKcal!)} kcal'
                        : '今日预算待确认',
                    style: TextStyle(
                      fontSize: 12,
                      color: palette.sub,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                Icon(Icons.info_outline_rounded, size: 13.5, color: palette.muted),
              ],
            ),
          ),
          const SizedBox(height: 5),
          Text(
            todayEnergyNote,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.4,
              color: todayEnergy.hasConfirmedMeal &&
                      todayEnergy.remainingKcal != null &&
                      todayEnergy.remainingKcal! < 0
                  ? palette.danger
                  : palette.muted,
            ),
          ),
          const SizedBox(height: 14),
          if (!todayEnergy.hasConfirmedMeal)
            Text(
              '尚未记录饮食，不计算营养进度',
              style: TextStyle(fontSize: 12.5, color: palette.muted),
            )
          else if (effectiveProfile.confirmedProteinGoalG == null ||
              effectiveProfile.confirmedCarbsGoalG == null ||
              effectiveProfile.confirmedFatGoalG == null) ...[
            _measuredMacroRow(palette, '蛋白质', today.proteinText),
            const SizedBox(height: 8),
            _measuredMacroRow(palette, '碳水化合物', today.carbsText),
            const SizedBox(height: 8),
            _measuredMacroRow(palette, '脂肪', today.fatText),
            const SizedBox(height: 8),
            if (widget.onOpenGoal != null)
              InkWell(
                key: const ValueKey('trends-nutrition-open-goal-btn'),
                onTap: widget.onOpenGoal,
                borderRadius: BorderRadius.circular(10),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 40),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Flexible(
                          child: Text(
                            effectiveProfile.budgetConfirmed
                                ? '目标未设 · 去设置三大营养素'
                                : '目标未设 · 去「个人目标」确认预算或自定义',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: palette.accent,
                            ),
                          ),
                        ),
                        const SizedBox(width: 2),
                        Icon(
                          Icons.chevron_right_rounded,
                          size: 16,
                          color: palette.accent,
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else
              Text(
                '目标未设，仅显示已记数值',
                style: TextStyle(fontSize: 11.5, color: palette.muted),
              ),
          ] else ...[
            _macroBar(
              palette: palette,
              label: '蛋白质',
              grams: today.proteinG,
              goalGrams: effectiveProfile.confirmedProteinGoalG!.toDouble(),
              color: palette.cobaltAccent,
              valueText: today.proteinText,
              hasAnyKnown: today.hasAnyKnownProtein,
            ),
            const SizedBox(height: 12),
            _macroBar(
              palette: palette,
              label: '碳水化合物',
              grams: today.carbsG,
              goalGrams: effectiveProfile.confirmedCarbsGoalG!.toDouble(),
              color: palette.amberAccent.withValues(alpha: 0.90),
              valueText: today.carbsText,
              hasAnyKnown: today.hasAnyKnownCarbs,
            ),
            const SizedBox(height: 12),
            _macroBar(
              palette: palette,
              label: '脂肪',
              grams: today.fatG,
              goalGrams: effectiveProfile.confirmedFatGoalG!.toDouble(),
              color: palette.emeraldAccent,
              valueText: today.fatText,
              hasAnyKnown: today.hasAnyKnownFat,
            ),
            if (todayEnergy.hasUnknownMealEnergy ||
                today.hasUnknownProtein ||
                today.hasUnknownCarbs ||
                today.hasUnknownFat) ...[
              const SizedBox(height: 10),
              Text(
                '部分记录的热量或营养素未知，已留空或标注待补充',
                style: TextStyle(fontSize: 11.5, color: palette.muted),
              ),
            ],
          ],
          if (today.hasHighSodium) ...[
            const SizedBox(height: 12),
            deltaTapTooltip(
              message: '高钠容易暂时储水，明早称重若微涨属正常波动，多喝温水即可。',
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: palette.amberSoftBg,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      '今日偏咸 · 注意补水',
                      style: TextStyle(fontSize: 12, color: palette.draftFg),
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.info_outline_rounded, size: 13, color: palette.draftFg),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRhythmCard({
    required DeltaPalette palette,
    required List<CalorieDay> calorieDays,
    required CalorieDay? activeDay,
    required String? activeDaySummary,
    required UserProfile effectiveProfile,
    required WeeklySummary weekly,
    required int bonusPct,
  }) {
    return Container(
      key: const ValueKey('trend-calorie-rhythm-card'),
      padding: const EdgeInsets.fromLTRB(18, 17, 18, 18),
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
            runSpacing: 4,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      '近 14 日热量节奏',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: palette.ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  deltaTapTooltip(
                    message: effectiveProfile.budgetConfirmed
                        ? '近 14 日 · 虚线为当日预算（基础 ${formatCommaInt(effectiveProfile.dailyCalorieBudget)} + 运动按 $bonusPct% 折算）。'
                        : '近 14 日 · 确认每日预算后显示预算虚线。',
                    child: Icon(Icons.info_outline_rounded, size: 14.5, color: palette.muted),
                  ),
                ],
              ),
              Text(
                '固定近 14 个自然日',
                style: TextStyle(fontSize: 11.5, color: palette.muted),
              ),
            ],
          ),
          const SizedBox(height: 6),
          _buildRhythmLegend(palette),
          if (weekly.dietSummary.totalDays > 0) ...[
            const SizedBox(height: 6),
            Text(
              '近 7 日：${_formatWeeklyDietSummary(weekly.dietSummary)}',
              key: const ValueKey('full-weekly-diet-summary'),
              style: TextStyle(
                fontSize: 11.5,
                color: palette.sub,
                fontFeatures: kTabularFigures,
              ),
            ),
          ],
          if (activeDaySummary != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Text(
                activeDaySummary,
                key: const ValueKey('full-calorie-selected-summary'),
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: palette.ink,
                  fontFeatures: kTabularFigures,
                ),
              ),
            ),
          ],
          const SizedBox(height: 14),
          _buildRhythmBarChart(
            palette,
            calorieDays,
            activeDay?.date,
            effectiveProfile,
          ),
        ],
      ),
    );
  }

  Widget _buildRhythmLegend(DeltaPalette palette) {
    return Wrap(
      spacing: 12,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: palette.ink,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 4),
            Text('摄入', style: TextStyle(fontSize: 11.5, color: palette.muted)),
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: palette.cobaltAccent,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 4),
            Text('运动', style: TextStyle(fontSize: 11.5, color: palette.muted)),
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: palette.amberAccent,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 4),
            Text('超预算 / 待补充', style: TextStyle(fontSize: 11.5, color: palette.muted)),
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 12,
              height: 2,
              child: CustomPaint(painter: DeltaHorizontalDashPainter(color: palette.muted)),
            ),
            const SizedBox(width: 4),
            Text('有效预算线', style: TextStyle(fontSize: 11.5, color: palette.muted)),
          ],
        ),
      ],
    );
  }

  Widget _ledgerMetric({
    required DeltaPalette palette,
    required String label,
    required String value,
    required Color color,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 12, color: palette.muted),
        ),
        const SizedBox(height: 5),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            value,
            style: TextStyle(
              fontSize: 22,
              height: 1.05,
              fontWeight: FontWeight.w700,
              color: color,
              fontFeatures: kTabularFigures,
            ),
          ),
        ),
        const SizedBox(height: 3),
        Text(
          'kcal',
          style: TextStyle(fontSize: 11.5, color: palette.muted, fontFeatures: kTabularFigures),
        ),
      ],
    );
  }

  String _formatWeeklyDietSummary(WeeklyDietSummary summary) {
    final parts = <String>[summary.coverageText];
    if (summary.completedDays > 0) {
      if (summary.withinBudgetText != null) {
        parts.add(summary.withinBudgetText!);
      }
      if (summary.avgCompletedIntakeKcal != null) {
        parts.add('完整日均 ${formatCommaInt(summary.avgCompletedIntakeKcal!)} kcal');
      }
    } else {
      parts.add('暂无完整日可比较');
    }
    return parts.join(' · ');
  }

  Widget _measuredMacroRow(DeltaPalette palette, String label, String valueText) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: palette.sub)),
        Text(
          valueText,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: valueText == '待补充' ? palette.muted : palette.ink,
            fontFeatures: kTabularFigures,
          ),
        ),
      ],
    );
  }

  Widget _macroBar({
    required DeltaPalette palette,
    required String label,
    required double grams,
    required double goalGrams,
    required Color color,
    String? valueText,
    bool hasAnyKnown = true,
  }) {
    final pct = (hasAnyKnown && goalGrams > 0) ? (grams / goalGrams).clamp(0.0, 1.0) : 0.0;
    final leftText = valueText ?? grams.toStringAsFixed(1);
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: palette.sub),
              ),
            ),
            const SizedBox(width: 8),
            Text.rich(
              TextSpan(
                style: const TextStyle(fontSize: 13, fontFeatures: kTabularFigures),
                children: [
                  TextSpan(
                    text: hasAnyKnown ? leftText : '待补充',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: hasAnyKnown ? palette.ink : palette.muted,
                    ),
                  ),
                  TextSpan(
                    text: ' / ${goalGrams.toInt()}g',
                    style: TextStyle(color: palette.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: SizedBox(
            height: 6,
            child: LinearProgressIndicator(
              value: pct,
              backgroundColor: palette.surface,
              color: color,
            ),
          ),
        ),
      ],
    );
  }

  double _effectiveProfileMax(UserProfile profile) {
    if (!profile.budgetConfirmed) return 2400.0;
    return max(2400, profile.dailyCalorieBudget + 300).toDouble();
  }

  Widget _buildRhythmBarChart(
    DeltaPalette palette,
    List<CalorieDay> days,
    String? selectedDate,
    UserProfile profile,
  ) {
    if (days.isEmpty) {
      return Container(
        height: 92,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: palette.surface,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Text(
          '近 14 日暂无饮食或运动记录',
          style: TextStyle(fontSize: 12.5, color: palette.muted),
        ),
      );
    }
    final energies = <String, DailyEnergySummary>{
      for (final day in days) day.date: day.resolveEnergy(profile),
    };
    var maxVal = _effectiveProfileMax(profile);
    for (final energy in energies.values) {
      maxVal = max(maxVal, energy.intakeKcal.toDouble());
      maxVal = max(maxVal, energy.workoutKcal.toDouble());
      if (energy.effectiveBudgetKcal != null) {
        maxVal = max(maxVal, energy.effectiveBudgetKcal!.toDouble());
      }
    }

    const chartH = 108.0;
    const minColW = 44.0;
    return LayoutBuilder(
      builder: (context, constraints) {
        final colW = max(minColW, constraints.maxWidth / days.length);
        final totalW = colW * days.length;
        _scheduleRhythmAutoScroll(
          days: days,
          selectedDate: selectedDate,
          colW: colW,
          viewportW: constraints.maxWidth,
        );
        return SingleChildScrollView(
          controller: _rhythmScrollCtrl,
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: totalW,
            height: chartH + 28,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: List.generate(days.length, (i) {
                final d = days[i];
                final energy = energies[d.date]!;
                final isSel = d.date == selectedDate;
                final inH = energy.hasConfirmedMeal
                    ? (energy.intakeKcal > 0
                        ? max(6.0, energy.intakeKcal / maxVal * chartH)
                        : 3.0)
                    : 0.0;
                final burnH = energy.workoutKcal > 0
                    ? max(6.0, energy.workoutKcal / maxVal * chartH)
                    : 0.0;
                final budgetRatio = energy.effectiveBudgetKcal == null
                    ? null
                    : (energy.effectiveBudgetKcal! / maxVal).clamp(0.0, 1.0);
                final showLabel = i == 0 ||
                    i == days.length - 1 ||
                    i.isEven ||
                    isSel;

                return SizedBox(
                  width: colW,
                  child: Semantics(
                    button: true,
                    selected: isSel,
                    label:
                        '${d.date.substring(5)}，${energy.hasConfirmedMeal ? '已记 ${energy.intakeKcal} 千卡' : '未记录饮食'}'
                        '${energy.workoutKcal > 0 ? '，运动 ${energy.workoutKcal} 千卡' : ''}',
                    child: InkWell(
                      key: ValueKey('full-calorie-bar-${d.date}'),
                      onTap: () => setState(() => _selectedCalorieDate = d.date),
                      borderRadius: BorderRadius.circular(8),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Container(
                            height: chartH,
                            width: colW,
                            decoration: isSel
                                ? BoxDecoration(
                                    color: palette.surface,
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: palette.accent.withValues(alpha: 0.35),
                                      width: 1,
                                    ),
                                  )
                                : null,
                            child: Stack(
                              alignment: Alignment.bottomCenter,
                              children: [
                                if (budgetRatio != null)
                                  Positioned(
                                    left: 0,
                                    right: 0,
                                    bottom: chartH * budgetRatio,
                                    child: CustomPaint(
                                      size: const Size(double.infinity, 1),
                                      painter: DeltaHorizontalDashPainter(
                                        color: palette.chartMuted,
                                      ),
                                    ),
                                  ),
                                Align(
                                  alignment: Alignment.bottomCenter,
                                  child: Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      if (energy.hasConfirmedMeal)
                                        Container(
                                          key: ValueKey('full-intake-${d.date}'),
                                          width: 10.0,
                                          height: inH.clamp(3.0, chartH),
                                          decoration: BoxDecoration(
                                            color: energy.hasUnknownMealEnergy
                                                ? Colors.transparent
                                                : energy.isOverBudget
                                                    ? palette.amberAccent
                                                    : palette.ink,
                                            border: energy.hasUnknownMealEnergy
                                                ? Border.all(
                                                    color: palette.amberAccent,
                                                    width: 1.5,
                                                  )
                                                : null,
                                            borderRadius: BorderRadius.circular(2.5),
                                          ),
                                        ),
                                      if (energy.hasConfirmedMeal && burnH > 0)
                                        const SizedBox(width: 2.5),
                                      if (burnH > 0)
                                        Container(
                                          key: ValueKey('full-workout-${d.date}'),
                                          width: 6.0,
                                          height: burnH.clamp(6.0, chartH),
                                          decoration: BoxDecoration(
                                            color: palette.cobaltAccent,
                                            borderRadius: BorderRadius.circular(2.5),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 5),
                          SizedBox(
                            height: 16,
                            child: showLabel
                                ? FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(
                                      d.date.substring(5),
                                      style: TextStyle(
                                        fontSize: 10.5,
                                        color: isSel ? palette.ink : palette.muted,
                                        fontWeight:
                                            isSel ? FontWeight.w700 : FontWeight.w400,
                                        fontFeatures: kTabularFigures,
                                      ),
                                    ),
                                  )
                                : const SizedBox.shrink(),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
            ),
          ),
        );
      },
    );
  }
}
