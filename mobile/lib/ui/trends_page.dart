import 'dart:math';
import 'package:flutter/material.dart';
import '../models/delta_models.dart';
import 'widgets/shared_widgets.dart';

class TrendsPage extends StatefulWidget {
  final TrendsSnapshot trends;
  final double targetWeightJin;
  final int dailyBudgetKcal;
  final UserProfile? profile;
  final int windowDays;
  final ValueChanged<int>? onWindowDaysChanged;

  const TrendsPage({
    super.key,
    required this.trends,
    required this.targetWeightJin,
    this.dailyBudgetKcal = 1900,
    this.profile,
    this.windowDays = 30,
    this.onWindowDaysChanged,
  });

  @override
  State<TrendsPage> createState() => _TrendsPageState();
}

class _TrendsPageState extends State<TrendsPage> {
  int? _selectedWeightIdx;
  String? _selectedCalorieDate;

  @override
  void didUpdateWidget(covariant TrendsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.trends.weightPoints.isNotEmpty) {
      if (_selectedWeightIdx == null ||
          _selectedWeightIdx! >= widget.trends.weightPoints.length ||
          oldWidget.windowDays != widget.windowDays) {
        _selectedWeightIdx = widget.trends.weightPoints.length - 1;
      }
    } else {
      _selectedWeightIdx = null;
    }
    if (_selectedCalorieDate == null && widget.trends.calorieDays.isNotEmpty) {
      _selectedCalorieDate = widget.trends.calorieDays
          .lastWhere(
            (d) => d.hasConfirmedMeal || d.workoutKcal > 0,
            orElse: () => widget.trends.calorieDays.last,
          )
          .date;
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = widget.trends.today;
    final weightPoints = widget.trends.weightPoints;
    final calorieDays = widget.trends.calorieDays;
    final effectiveProfile = widget.profile ??
        UserProfile(
          targetWeightJin: widget.targetWeightJin,
          dailyCalorieBudget: widget.dailyBudgetKcal,
        );

    final weightIdx = weightPoints.isEmpty
        ? null
        : (_selectedWeightIdx ?? (weightPoints.length - 1))
            .clamp(0, weightPoints.length - 1);
    final activeWeight = weightIdx == null ? null : weightPoints[weightIdx];
    final prevWeight = (weightIdx != null && weightIdx > 0)
        ? weightPoints[weightIdx - 1]
        : null;
    final weightDelta = (activeWeight != null && prevWeight != null)
        ? double.parse((activeWeight.weightJin - prevWeight.weightJin).toStringAsFixed(1))
        : null;
    final weightDeltaDisplay = weightDelta == null
        ? null
        : double.parse(jinToDisplayWeight(weightDelta).toStringAsFixed(1));
    final weightDeltaStr = weightDeltaDisplay == null
        ? ''
        : ' (${weightDeltaDisplay == 0 ? '±0.0' : '${weightDeltaDisplay < 0 ? '↓' : '↑'}${weightDeltaDisplay.abs().toStringAsFixed(1)}'})';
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
        ? '尚未记录饮食，不计算剩余额度'
        : todayEnergy.hasUnknownMealEnergy
            ? '已记小计 ${formatCommaInt(todayEnergy.intakeKcal)} kcal · 热量待补充，不计算剩余额度'
            : todayEnergy.remainingKcal == null
                ? '已记小计 ${formatCommaInt(todayEnergy.intakeKcal)} kcal · 预算待确认，不计算剩余额度'
                : '按已记内容估算 · 按当前设置回算';
    final todayShort = today.date.length >= 10 ? today.date.substring(5) : today.date;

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
                        '${activeEnergy.remainingKcal! < 0 ? '超出 ${formatCommaInt(activeEnergy.remainingKcal!.abs())}' : '剩余 ${formatCommaInt(activeEnergy.remainingKcal!)}'}';

    final latestWeightJin =
        weightPoints.isNotEmpty ? weightPoints.last.weightJin : today.weightJin;
    final double? diffFromTarget =
        latestWeightJin != null ? (latestWeightJin - widget.targetWeightJin) : null;
    final bool goalReached = diffFromTarget != null && diffFromTarget <= 0;
    final weekly = widget.trends.weeklySummary;

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
          decoration: BoxDecoration(
            color: kCanvas,
            border: Border(bottom: BorderSide(color: kHairline)),
          ),
          child: Row(
            children: [
              Text(
                '趋势',
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.2,
                  color: kInk,
                ),
              ),
              const Spacer(),
              Text(
                todayShort,
                style: TextStyle(
                  fontSize: 12.5,
                  color: kMuted,
                  fontFeatures: kTabularFigures,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.only(bottom: 40),
            children: [
        // 1. 今日能量账本
        Container(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
          decoration: BoxDecoration(
            color: kCanvas,
            border: Border(bottom: BorderSide(color: kHairline)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '今日能量账本',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: kInk),
                  ),
                  Text(
                    today.date,
                    style: TextStyle(
                      fontSize: 12,
                      color: kMuted,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: _ledgerMetric(
                          label: '摄入',
                          value: todayIntakeValue,
                          color: kInk,
                        ),
                      ),
                    ),
                    Container(width: 1, color: kHairline),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        child: _ledgerMetric(
                          label: '运动消耗',
                          value: formatCommaInt(todayEnergy.workoutKcal),
                          color: kCobaltAccent,
                        ),
                      ),
                    ),
                    Container(width: 1, color: kHairline),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(left: 10),
                        child: _ledgerMetric(
                          label: '剩余额度',
                          value: todayRemainingValue,
                          color: todayEnergy.remainingKcal != null &&
                                  todayEnergy.remainingKcal! < 0
                              ? kDanger
                              : kEmeraldAccent,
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
                    Text(
                      todayEnergy.effectiveBudgetKcal != null
                          ? '今日预算 ${formatCommaInt(todayEnergy.effectiveBudgetKcal!)} kcal'
                          : '今日预算待确认',
                      style: TextStyle(
                        fontSize: 12,
                        color: kMuted,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(Icons.info_outline_rounded, size: 13.5, color: kMuted),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(
                todayEnergyNote,
                style: TextStyle(
                  fontSize: 11.5,
                  height: 1.4,
                  color: todayEnergy.hasConfirmedMeal &&
                          todayEnergy.remainingKcal != null &&
                          todayEnergy.remainingKcal! < 0
                      ? kDanger
                      : kMuted,
                ),
              ),
              const SizedBox(height: 16),

              if (!todayEnergy.hasConfirmedMeal)
                Text(
                  '尚未记录饮食，不计算营养进度',
                  style: TextStyle(fontSize: 12.5, color: kMuted),
                )
              else if (effectiveProfile.confirmedProteinGoalG == null ||
                  effectiveProfile.confirmedCarbsGoalG == null ||
                  effectiveProfile.confirmedFatGoalG == null) ...[
                _measuredMacroRow('蛋白质', today.proteinText),
                const SizedBox(height: 8),
                _measuredMacroRow('碳水化合物', today.carbsText),
                const SizedBox(height: 8),
                _measuredMacroRow('脂肪', today.fatText),
                const SizedBox(height: 8),
                Text(
                  '预算或营养目标待确认，仅展示已记录数值',
                  style: TextStyle(fontSize: 11.5, color: kMuted),
                ),
              ] else ...[
                _macroBar(
                  label: '蛋白质',
                  grams: today.proteinG,
                  goalGrams: effectiveProfile.confirmedProteinGoalG!.toDouble(),
                  color: kInk,
                  valueText: today.proteinText,
                  hasAnyKnown: today.hasAnyKnownProtein,
                ),
                const SizedBox(height: 14),
                _macroBar(
                  label: '碳水化合物',
                  grams: today.carbsG,
                  goalGrams: effectiveProfile.confirmedCarbsGoalG!.toDouble(),
                  color: kAmberAccent.withValues(alpha: 0.85),
                  valueText: today.carbsText,
                  hasAnyKnown: today.hasAnyKnownCarbs,
                ),
                const SizedBox(height: 14),
                _macroBar(
                  label: '脂肪',
                  grams: today.fatG,
                  goalGrams: effectiveProfile.confirmedFatGoalG!.toDouble(),
                  color: kSub.withValues(alpha: 0.65),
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
                    style: TextStyle(fontSize: 11.5, color: kMuted),
                  ),
                ],
              ],

              if (today.hasHighSodium) ...[
                const SizedBox(height: 14),
                deltaTapTooltip(
                  message: '高钠容易暂时储水，明早称重若微涨属正常波动，多喝温水即可。',
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: kAmberSoftBg,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '今日偏咸 · 注意补水',
                          style: TextStyle(fontSize: 12, color: kDraftFg),
                        ),
                        const SizedBox(width: 4),
                        Icon(Icons.info_outline_rounded, size: 13, color: kDraftFg),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),

        // 2. 体重趋势 (7-Day Moving Average Hero + Range Selector + Pace/ETA)
        Container(
          padding: const EdgeInsets.fromLTRB(18, 20, 18, 20),
          decoration: BoxDecoration(
            color: kCanvas,
            border: Border(bottom: BorderSide(color: kHairline)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _weeklySummaryBand(weekly),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              '体重趋势',
                              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: kInk),
                            ),
                            const SizedBox(width: 5),
                            deltaTapTooltip(
                              message: '观察满 7 天且窗口内有至少 3 天记录才显示均重。周均变化比较近 7 天与此前 7 天，不预测达标日期。',
                              child: Icon(Icons.info_outline_rounded, size: 14.5, color: kMuted),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        _buildChartLegend(weightPoints.any((p) => p.movingAvg7Jin != null)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      if (diffFromTarget != null)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: goalReached
                                ? kEmeraldAccent
                                : kEmeraldAccent.withValues(alpha: 0.10),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            goalReached
                                ? '已达标'
                                : '距目标 -${formatWeight(diffFromTarget)}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: goalReached ? Colors.white : kEmeraldAccent,
                              fontFeatures: kTabularFigures,
                            ),
                          ),
                        ),
                      const SizedBox(height: 4),
                      Text(
                        '目标 ${formatWeight(widget.targetWeightJin)}',
                        style: TextStyle(
                          fontSize: 12,
                          color: kMuted,
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              if (widget.onWindowDaysChanged != null) ...[
                const SizedBox(height: 12),
                _buildWindowSelector(),
              ],
              if (weekly.weeklyRateJin != null) ...[
                const SizedBox(height: 10),
                _buildPaceStrip(weekly),
              ],
              const SizedBox(height: 14),
              if (weightPoints.isEmpty)
                Container(
                  height: 120,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: kSurface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '暂无体重记录',
                    style: TextStyle(fontSize: 13, color: kMuted),
                  ),
                )
              else ...[
                if (activeWeight != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: kTooltipBg,
                            borderRadius: BorderRadius.circular(7),
                            border: Border.all(color: kTooltipBorder),
                          ),
                          child: Text(
                            '${activeWeight.date.substring(5)} · 晨重 ${formatWeightNum(activeWeight.weightJin)}$weightDeltaStr'
                            ' · ${activeWeight.sampleDays}/7 天'
                            '${activeWeight.movingAvg7Jin != null ? ' · 均线 ${formatWeightNum(activeWeight.movingAvg7Jin!, decimals: 2)}' : ''}',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: kInk,
                              fontFeatures: kTabularFigures,
                            ),
                          ),
                        ),
                        for (final tag in activeWeight.bodyTags)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: kSurface,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: kHairline),
                            ),
                            child: Text(
                              tag,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: kSub,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                LayoutBuilder(
                  builder: (ctx, constraints) => GestureDetector(
                    onTapDown: (details) {
                      final idx = _hitTestWeightIndex(
                        details.localPosition.dx,
                        constraints.maxWidth,
                        weightPoints.length,
                      );
                      setState(() => _selectedWeightIdx = idx);
                    },
                    onHorizontalDragUpdate: (details) {
                      final idx = _hitTestWeightIndex(
                        details.localPosition.dx,
                        constraints.maxWidth,
                        weightPoints.length,
                      );
                      setState(() => _selectedWeightIdx = idx);
                    },
                    child: SizedBox(
                      width: double.infinity,
                      height: 164,
                      child: CustomPaint(
                        painter: _WeightChartPainter(
                          points: weightPoints,
                          targetWeightJin: widget.targetWeightJin,
                          selectedIdx: weightIdx!,
                          isDark: isDeltaDarkMode,
                          useKg: isWeightUnitKg,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      weightPoints.first.date.substring(5),
                      style: TextStyle(
                        fontSize: 11,
                        color: kMuted,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                    if (weightPoints.length >= 3)
                      Text(
                        weightPoints[weightPoints.length ~/ 2].date.substring(5),
                        style: TextStyle(
                          fontSize: 11,
                          color: kMuted,
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                    Text(
                      weightPoints.last.date.substring(5),
                      style: TextStyle(
                        fontSize: 11,
                        color: kMuted,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),

        // 3. 近 14 日热量节奏
        Container(
          padding: const EdgeInsets.fromLTRB(18, 20, 18, 24),
          color: kCanvas,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(
                              child: Text(
                                '近 14 日热量节奏',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: kInk),
                              ),
                            ),
                            const SizedBox(width: 5),
                            deltaTapTooltip(
                              message: effectiveProfile.budgetConfirmed
                                  ? '深柱为已记摄入，蓝柱为运动。\n虚线为当日有效预算：基础预算 ${formatCommaInt(effectiveProfile.dailyCalorieBudget)} kcal + 当日运动按 $bonusPct% 折算（按当前设置回算）。'
                                  : '深柱为已记摄入，蓝柱为运动。\n尚未确认每日预算，暂不显示预算虚线。',
                              child: Icon(Icons.info_outline_rounded, size: 14.5, color: kMuted),
                            ),
                          ],
                        ),
                        const SizedBox(height: 5),
                        _buildRhythmLegend(),
                        if (weekly.dietSummary.totalDays > 0) ...[
                          const SizedBox(height: 6),
                          Text(
                            _formatWeeklyDietSummary(weekly.dietSummary),
                            key: const ValueKey('full-weekly-diet-summary'),
                            style: TextStyle(
                              fontSize: 11.5,
                              color: kSub,
                              fontFeatures: kTabularFigures,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  if (activeDaySummary != null)
                    Flexible(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 2, left: 8),
                        child: Text(
                          activeDaySummary,
                          textAlign: TextAlign.right,
                          style: TextStyle(
                            fontSize: 12,
                            color: kSub,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              _buildRhythmBarChart(
                calorieDays,
                activeDay?.date,
                effectiveProfile,
              ),
            ],
          ),
        ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRhythmLegend() {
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
                color: kInk,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 4),
            Text('摄入', style: TextStyle(fontSize: 12, color: kMuted)),
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: kCobaltAccent,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 4),
            Text('运动', style: TextStyle(fontSize: 12, color: kMuted)),
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 12,
              height: 2,
              child: CustomPaint(painter: _HorizontalDashPainter(color: kMuted)),
            ),
            const SizedBox(width: 4),
            Text('有效预算线', style: TextStyle(fontSize: 12, color: kMuted)),
          ],
        ),
      ],
    );
  }

  Widget _buildChartLegend(bool showAverage) {
    return Wrap(
      spacing: 12,
      runSpacing: 4,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6.5,
              height: 6.5,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: kCanvas,
                border: Border.all(color: kMuted, width: 1.4),
              ),
            ),
            const SizedBox(width: 4),
            Text('晨重', style: TextStyle(fontSize: 12, color: kMuted)),
          ],
        ),
        if (showAverage)
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 12,
              height: 2.2,
              decoration: BoxDecoration(
                color: kInk,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(width: 4),
            Text('7日均线', style: TextStyle(fontSize: 12, color: kMuted)),
          ],
        ),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              width: 12,
              height: 2,
              child: CustomPaint(painter: _HorizontalDashPainter(color: kEmeraldAccent)),
            ),
            const SizedBox(width: 4),
            Text('目标', style: TextStyle(fontSize: 12, color: kMuted)),
          ],
        ),
      ],
    );
  }

  Widget _buildWindowSelector() {
    return Container(
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        color: kSurface,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          for (final opt in const [
            (14, '14天'),
            (30, '30天'),
            (90, '90天'),
            (3650, '全部'),
          ])
            Expanded(
              child: InkWell(
                onTap: () {
                  if (widget.windowDays != opt.$1) {
                    widget.onWindowDaysChanged?.call(opt.$1);
                  }
                },
                borderRadius: BorderRadius.circular(8),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: widget.windowDays == opt.$1 ? kCanvas : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                    boxShadow: widget.windowDays == opt.$1
                        ? const [
                            BoxShadow(
                              color: Color(0x14000000),
                              blurRadius: 3,
                              offset: Offset(0, 1),
                            ),
                          ]
                        : null,
                  ),
                  child: Text(
                    opt.$2,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: widget.windowDays == opt.$1 ? FontWeight.w600 : FontWeight.w500,
                      color: widget.windowDays == opt.$1 ? kInk : kSub,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPaceStrip(WeeklySummary weekly) {
    final rate = weekly.weeklyRateJin!;
    final arrow = rate == 0 ? '±' : rate < 0 ? '↓' : '↑';
    final rateColor = weightDeltaColor(rate);
    return Wrap(
      spacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          '周均变化 $arrow${jinToDisplayWeight(rate).abs().toStringAsFixed(2)} $weightUnitLabel',
          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: rateColor),
        ),
        Text(
          '近 7 天（${weekly.currentWeightDays} 天）对比前 7 天（${weekly.previousWeightDays} 天）',
          style: TextStyle(fontSize: 12, color: kSub),
        ),
      ],
    );
  }

  Widget _weeklySummaryBand(WeeklySummary weekly) {
    final ma = weekly.maDeltaJin;
    final maText = ma == null
        ? '--'
        : '${ma == 0 ? '±' : ma < 0 ? '↓' : '↑'}${formatWeightDeltaNum(ma)} $weightUnitLabel';
    final maColor = ma == null ? kMuted : weightDeltaColor(ma);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: kSurface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: _summaryCell(
              label: '7日距离',
              value: '${weekly.distanceKm.toStringAsFixed(1)} km',
              valueColor: kInk,
            ),
          ),
          Container(width: 1, height: 14, color: kHairline),
          Expanded(
            child: _summaryCell(
              label: '均心率',
              value: weekly.avgHr != null ? '${weekly.avgHr}' : '--',
              valueColor: kCobaltAccent,
            ),
          ),
          Container(width: 1, height: 14, color: kHairline),
          Expanded(
            child: _summaryCell(
              label: '7日均重差',
              value: maText,
              valueColor: maColor,
            ),
          ),
        ],
      ),
    );
  }

  Widget _summaryCell({
    required String label,
    required String value,
    required Color valueColor,
  }) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: kMuted)),
          const SizedBox(width: 5),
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

  Widget _ledgerMetric({
    required String label,
    required String value,
    required Color color,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: TextStyle(fontSize: 12, color: kMuted)),
        const SizedBox(height: 5),
        Text(
          value,
          style: TextStyle(
            fontSize: 24,
            height: 1.05,
            fontWeight: FontWeight.w700,
            color: color,
            fontFeatures: kTabularFigures,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          'kcal',
          style: TextStyle(fontSize: 12, color: kMuted, fontFeatures: kTabularFigures),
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

  Widget _measuredMacroRow(String label, String valueText) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: kSub)),
        Text(
          valueText,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: valueText == '待补充' ? kMuted : kInk,
            fontFeatures: kTabularFigures,
          ),
        ),
      ],
    );
  }

  Widget _macroBar({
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
            Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: kSub)),
            Text.rich(
              TextSpan(
                style: const TextStyle(fontSize: 13, fontFeatures: kTabularFigures),
                children: [
                  TextSpan(
                    text: hasAnyKnown ? leftText : '待补充',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: hasAnyKnown ? kInk : kMuted,
                    ),
                  ),
                  TextSpan(
                    text: ' / ${goalGrams.toInt()}g',
                    style: TextStyle(color: kMuted),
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
              backgroundColor: kSurface,
              color: color,
            ),
          ),
        ),
      ],
    );
  }

  int _hitTestWeightIndex(double dx, double width, int count) {
    if (count <= 1) return 0;
    const padL = 36.0;
    const padR = 12.0;
    final usable = max(1.0, width - padL - padR);
    final ratio = ((dx - padL) / usable).clamp(0.0, 1.0);
    return (ratio * (count - 1)).round().clamp(0, count - 1);
  }

  double effectiveProfileMax(UserProfile profile) {
    if (!profile.budgetConfirmed) return 2400.0;
    return max(2400, profile.dailyCalorieBudget + 300).toDouble();
  }

  Widget _buildRhythmBarChart(
    List<CalorieDay> days,
    String? selectedDate,
    UserProfile profile,
  ) {
    if (days.isEmpty) return const SizedBox.shrink();
    final energies = <String, DailyEnergySummary>{
      for (final day in days) day.date: day.resolveEnergy(profile),
    };
    var maxVal = effectiveProfileMax(profile);
    for (final energy in energies.values) {
      maxVal = max(maxVal, energy.intakeKcal.toDouble());
      maxVal = max(maxVal, energy.workoutKcal.toDouble());
      if (energy.effectiveBudgetKcal != null) {
        maxVal = max(maxVal, energy.effectiveBudgetKcal!.toDouble());
      }
    }

    const chartH = 104.0;
    return SizedBox(
      height: chartH + 22,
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
          final showLabel =
              i == 0 || i == days.length ~/ 2 || i == days.length - 1;

          return Expanded(
            child: InkWell(
              onTap: () => setState(() => _selectedCalorieDate = d.date),
              borderRadius: BorderRadius.circular(6),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  Container(
                    height: chartH,
                    decoration: isSel
                        ? BoxDecoration(
                            color: kSurface,
                            borderRadius: BorderRadius.circular(4),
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
                              painter: _HorizontalDashPainter(
                                color: kChartMuted,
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
                                  width: 7.5,
                                  height: inH.clamp(3.0, chartH),
                                  decoration: BoxDecoration(
                                    color: energy.hasUnknownMealEnergy
                                        ? Colors.transparent
                                        : energy.isOverBudget
                                            ? kAmberAccent
                                            : kInk,
                                    border: energy.hasUnknownMealEnergy
                                        ? Border.all(
                                            color: kAmberAccent,
                                            width: 1.5,
                                          )
                                        : null,
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                ),
                              if (energy.hasConfirmedMeal && burnH > 0)
                                const SizedBox(width: 1.5),
                              if (burnH > 0)
                                Container(
                                  key: ValueKey('full-workout-${d.date}'),
                                  width: 4.5,
                                  height: burnH.clamp(6.0, chartH),
                                  decoration: BoxDecoration(
                                    color: kCobaltAccent,
                                    borderRadius: BorderRadius.circular(2),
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
                                fontSize: 11,
                                color: isSel ? kInk : kMuted,
                                fontWeight:
                                    isSel ? FontWeight.w600 : FontWeight.w400,
                                fontFeatures: kTabularFigures,
                              ),
                            ),
                          )
                        : const SizedBox.shrink(),
                  ),
                ],
              ),
            ),
          );
        }),
      ),
    );
  }
}

class _HorizontalDashPainter extends CustomPainter {
  final Color color;

  _HorizontalDashPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1;
    var x = 0.0;
    while (x < size.width) {
      canvas.drawLine(Offset(x, 0), Offset(min(size.width, x + 3), 0), p);
      x += 6;
    }
  }

  @override
  bool shouldRepaint(covariant _HorizontalDashPainter oldDelegate) =>
      oldDelegate.color != color;
}

class _WeightChartPainter extends CustomPainter {
  final List<WeightPoint> points;
  final double targetWeightJin;
  final int selectedIdx;
  final bool isDark;
  final bool useKg;

  _WeightChartPainter({
    required this.points,
    required this.targetWeightJin,
    required this.selectedIdx,
    this.isDark = false,
    this.useKg = false,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const padL = 38.0;
    const padR = 12.0;
    const padT = 14.0;
    const padB = 18.0;

    final targetVal = jinToDisplayWeight(targetWeightJin);
    final vals = <double>[
      targetVal,
      ...points.map((p) => jinToDisplayWeight(p.weightJin)),
      ...points.where((p) => p.movingAvg7Jin != null).map((p) => jinToDisplayWeight(p.movingAvg7Jin!)),
    ];
    final rawMin = vals.reduce(min);
    final rawMax = vals.reduce(max);
    final rawRange = max(1.0, rawMax - rawMin);

    // Choose a clean equidistant step producing 4-5 evenly spaced Y-axis ticks.
    double step = 1.0;
    for (final candidate in const [0.5, 1.0, 2.0, 2.5, 5.0, 10.0]) {
      final lo = (rawMin / candidate).floor() * candidate;
      final hi = (rawMax / candidate).ceil() * candidate;
      final count = ((hi - lo) / candidate).round();
      if (count >= 2 && count <= 4) {
        step = candidate;
        break;
      }
      if (rawRange / candidate <= 4) {
        step = candidate;
        break;
      }
    }
    final minVal = (rawMin / step).floor() * step;
    final maxVal = max(minVal + step * 2, (rawMax / step).ceil() * step);
    final span = max(step, maxVal - minVal);
    final ticks = <double>[];
    for (var v = minVal; v <= maxVal + 1e-6; v += step) {
      ticks.add(v);
    }

    double xOf(int idx) => points.length == 1
        ? (padL + size.width - padR) / 2
        : padL + (idx / (points.length - 1)) * (size.width - padL - padR);
    double yOf(double v) =>
        padT + ((maxVal - v) / span) * (size.height - padT - padB);

    final gridPaint = Paint()
      ..color = kHairline
      ..strokeWidth = 1;
    final tp = TextPainter(textDirection: TextDirection.ltr);
    final isHalfStep = (step - step.round()).abs() > 0.01;

    for (final v in ticks) {
      final y = yOf(v);
      canvas.drawLine(Offset(padL, y), Offset(size.width - padR, y), gridPaint);
      tp.text = TextSpan(
        text: isHalfStep ? v.toStringAsFixed(1) : v.toStringAsFixed(0),
        style: TextStyle(
          fontFamily: kAppFontFamily,
          fontFamilyFallback: kAppFontFallback,
          fontSize: 11,
          color: kMuted,
          fontFeatures: kTabularFigures,
        ),
      );
      tp.layout();
      tp.paint(canvas, Offset(padL - 8 - tp.width, y - tp.height / 2));
    }

    final targetY = yOf(targetVal);
    _drawDashedLine(
      canvas,
      Offset(padL, targetY),
      Offset(size.width - padR, targetY),
      Paint()
        ..color = kEmeraldAccent
        ..strokeWidth = 1.2,
    );

    // Inline target label with subtle canvas halo so it stays crisp over grid lines
    final targetLabel = TextPainter(
      textDirection: TextDirection.ltr,
      text: TextSpan(
        text: '目标 ${formatWeight(targetWeightJin)}',
        style: TextStyle(
          fontFamily: kAppFontFamily,
          fontFamilyFallback: kAppFontFallback,
          fontSize: 10.5,
          fontWeight: FontWeight.w500,
          color: kEmeraldAccent,
          fontFeatures: kTabularFigures,
        ),
      ),
    )..layout();
    final labelX = size.width - padR - targetLabel.width - 2;
    final placeAbove = targetY > padT + targetLabel.height + 4;
    final labelY = placeAbove ? targetY - targetLabel.height - 3 : targetY + 3;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(labelX - 4, labelY - 1, targetLabel.width + 8, targetLabel.height + 2),
        const Radius.circular(4),
      ),
      Paint()..color = kCanvas.withValues(alpha: 0.92),
    );
    targetLabel.paint(canvas, Offset(labelX, labelY));

    if (points.length >= 2) {
      final rawPath = Path()..moveTo(xOf(0), yOf(jinToDisplayWeight(points[0].weightJin)));
      for (var i = 1; i < points.length; i++) {
        rawPath.lineTo(xOf(i), yOf(jinToDisplayWeight(points[i].weightJin)));
      }
      canvas.drawPath(
        rawPath,
        Paint()
          ..color = kChartMuted
          ..strokeWidth = 1.2
          ..style = PaintingStyle.stroke,
      );
    }

    final averagePaint = Paint()
      ..color = kInk
      ..strokeWidth = 2.3
      ..strokeCap = StrokeCap.round;
    Offset? previousAverage;
    for (var i = 0; i < points.length; i++) {
      final ma = points[i].movingAvg7Jin;
      final point = ma == null ? null : Offset(xOf(i), yOf(jinToDisplayWeight(ma)));
      if (point != null) {
        if (previousAverage != null) canvas.drawLine(previousAverage, point, averagePaint);
        canvas.drawCircle(point, 1.6, averagePaint);
      }
      previousAverage = point;
    }

    for (var i = 0; i < points.length; i++) {
      final pt = Offset(xOf(i), yOf(jinToDisplayWeight(points[i].weightJin)));
      if (i == selectedIdx) {
        canvas.drawCircle(pt, 7, Paint()..color = kInk.withValues(alpha: 0.12));
      }
      final r = i == selectedIdx ? 3.5 : 2.6;
      canvas.drawCircle(pt, r, Paint()..color = kCanvas);
      canvas.drawCircle(
        pt,
        r,
        Paint()
          ..color = i == selectedIdx ? kInk : kMuted
          ..style = PaintingStyle.stroke
          ..strokeWidth = i == selectedIdx ? 1.8 : 1.3,
      );
    }
  }

  void _drawDashedLine(Canvas canvas, Offset p1, Offset p2, Paint paint) {
    final total = (p2 - p1).distance;
    if (total <= 0) return;
    final dir = (p2 - p1) / total;
    var dist = 0.0;
    const dash = 3.5;
    const gap = 3.0;
    while (dist < total) {
      final next = min(total, dist + dash);
      canvas.drawLine(p1 + dir * dist, p1 + dir * next, paint);
      dist += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _WeightChartPainter oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.targetWeightJin != targetWeightJin ||
      oldDelegate.selectedIdx != selectedIdx ||
      oldDelegate.isDark != isDark ||
      oldDelegate.useKg != useKg;
}
