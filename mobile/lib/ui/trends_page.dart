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
            (d) => d.intakeKcal > 0 || d.workoutKcal > 0,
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

    final activeDay = calorieDays.isEmpty
        ? null
        : calorieDays.firstWhere(
            (d) => d.date == _selectedCalorieDate,
            orElse: () => calorieDays.lastWhere(
              (d) => d.intakeKcal > 0 || d.workoutKcal > 0,
              orElse: () => calorieDays.last,
            ),
          );

    final latestWeightJin =
        weightPoints.isNotEmpty ? weightPoints.last.weightJin : today.weightJin;
    final double? diffFromTarget =
        latestWeightJin != null ? (latestWeightJin - widget.targetWeightJin) : null;
    final bool goalReached = diffFromTarget != null && diffFromTarget <= 0;
    final weekly = widget.trends.weeklySummary;

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        // 1. 今日能量账本
        Container(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
          decoration: const BoxDecoration(
            color: kCanvas,
            border: Border(bottom: BorderSide(color: kHairline)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    '今日能量账本',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: kInk),
                  ),
                  Text(
                    today.date,
                    style: const TextStyle(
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
                          label: '已确认摄入',
                          value: formatCommaInt(today.intakeKcal),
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
                          value: formatCommaInt(today.workoutKcal),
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
                          value: formatCommaInt(today.remainingKcal),
                          color: today.remainingKcal < 0 ? kDanger : kEmeraldAccent,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),

              _macroBar(
                label: '蛋白质',
                grams: today.proteinG,
                goalGrams: effectiveProfile.effectiveProteinGoalG.toDouble(),
                color: kInk,
              ),
              const SizedBox(height: 14),
              _macroBar(
                label: '碳水化合物',
                grams: today.carbsG,
                goalGrams: effectiveProfile.effectiveCarbsGoalG.toDouble(),
                color: kAmberAccent.withValues(alpha: 0.85),
              ),
              const SizedBox(height: 14),
              _macroBar(
                label: '脂肪',
                grams: today.fatG,
                goalGrams: effectiveProfile.effectiveFatGoalG.toDouble(),
                color: kSub.withValues(alpha: 0.65),
              ),

              if (today.hasHighSodium) ...[
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Text(
                    '今日含高钠餐食，明早称重若微涨多为储水，注意多喝温水。',
                    style: TextStyle(fontSize: 12.5, color: Color(0xFF92400E)),
                  ),
                ),
              ],
            ],
          ),
        ),

        // 2. 体重趋势 (7-Day Moving Average Hero + Range Selector + Pace/ETA)
        Container(
          padding: const EdgeInsets.fromLTRB(18, 20, 18, 20),
          decoration: const BoxDecoration(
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
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '体重趋势',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: kInk),
                        ),
                        SizedBox(height: 3),
                        Text(
                          '粗线为 7 日均线 · 圆点为晨重',
                          style: TextStyle(fontSize: 13, color: kMuted),
                        ),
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
                                : '距目标 -${diffFromTarget.toStringAsFixed(1)} 斤',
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
                        '目标 ${widget.targetWeightJin.toStringAsFixed(1)} 斤',
                        style: const TextStyle(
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
                  child: const Text(
                    '暂无确认的体重记录，点底部「+ 记一笔」记录晨重',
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
                            color: kInk,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            '${activeWeight.date.substring(5)} · 晨重 ${activeWeight.weightJin.toStringAsFixed(1)}'
                            '${activeWeight.movingAvg7Jin != null ? ' · 均线 ${activeWeight.movingAvg7Jin!.toStringAsFixed(2)}' : ''}',
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w500,
                              color: Colors.white,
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
                              style: const TextStyle(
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
                      height: 148,
                      child: CustomPaint(
                        painter: _WeightChartPainter(
                          points: weightPoints,
                          targetWeightJin: widget.targetWeightJin,
                          selectedIdx: weightIdx!,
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
                      style: const TextStyle(
                        fontSize: 11,
                        color: kMuted,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                    if (weightPoints.length >= 3)
                      Text(
                        weightPoints[weightPoints.length ~/ 2].date.substring(5),
                        style: const TextStyle(
                          fontSize: 11,
                          color: kMuted,
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                    Text(
                      weightPoints.last.date.substring(5),
                      style: const TextStyle(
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
          padding: const EdgeInsets.fromLTRB(18, 20, 18, 16),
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
                        const Text(
                          '近 14 日热量节奏',
                          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600, color: kInk),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '深柱摄入 · 蓝柱运动 · 虚线 ${widget.dailyBudgetKcal} · 折算 ${(effectiveProfile.exerciseBonusRatio * 100).round()}%',
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: kMuted,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (activeDay != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text.rich(
                        TextSpan(
                          style: const TextStyle(
                            fontSize: 12,
                            color: kSub,
                            fontFeatures: kTabularFigures,
                          ),
                          children: [
                            TextSpan(text: '${activeDay.date.substring(5)} · '),
                            TextSpan(
                              text: '${activeDay.intakeKcal}',
                              style: const TextStyle(fontWeight: FontWeight.w700, color: kInk),
                            ),
                            const TextSpan(text: ' / '),
                            TextSpan(
                              text: '${activeDay.workoutKcal}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                color: kCobaltAccent,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              _buildRhythmBarChart(
                calorieDays,
                activeDay?.date,
                effectiveProfile.exerciseBonusRatio,
              ),
            ],
          ),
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
    final arrow = rate <= 0 ? '↓' : '↑';
    final rateColor = rate <= 0 ? kEmeraldAccent : kAmberAccent;
    final eta = weekly.estimatedGoalDate;
    final etaShort = eta != null && eta.length >= 10 ? eta.substring(5) : eta;

    return Row(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          decoration: BoxDecoration(
            color: rateColor.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(6),
          ),
          child: Text(
            '变化速率 $arrow${rate.abs().toStringAsFixed(2)} 斤/周',
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w600,
              color: rateColor,
              fontFeatures: kTabularFigures,
            ),
          ),
        ),
        if (etaShort != null) ...[
          const SizedBox(width: 8),
          Text(
            '按当前节奏预计 $etaShort 达标',
            style: const TextStyle(
              fontSize: 12,
              color: kSub,
              fontFeatures: kTabularFigures,
            ),
          ),
        ],
      ],
    );
  }

  Widget _weeklySummaryBand(WeeklySummary weekly) {
    final ma = weekly.maDeltaJin;
    final maText = ma == null
        ? '--'
        : '${ma <= 0 ? '↓' : '↑'}${ma.abs().toStringAsFixed(1)} 斤';
    final maColor = ma == null ? kMuted : (ma <= 0 ? kEmeraldAccent : kAmberAccent);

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
              label: '7日均重',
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
          Text(label, style: const TextStyle(fontSize: 12, color: kMuted)),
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
        Text(label, style: const TextStyle(fontSize: 12, color: kMuted)),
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
        const Text(
          'kcal',
          style: TextStyle(fontSize: 12, color: kMuted, fontFeatures: kTabularFigures),
        ),
      ],
    );
  }

  Widget _macroBar({
    required String label,
    required double grams,
    required double goalGrams,
    required Color color,
  }) {
    final pct = goalGrams > 0 ? (grams / goalGrams).clamp(0.0, 1.0) : 0.0;
    return Column(
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(label, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: kSub)),
            Text.rich(
              TextSpan(
                style: const TextStyle(fontSize: 13, fontFeatures: kTabularFigures),
                children: [
                  TextSpan(
                    text: grams.toStringAsFixed(1),
                    style: const TextStyle(fontWeight: FontWeight.w600, color: kInk),
                  ),
                  TextSpan(
                    text: ' / ${goalGrams.toInt()}g',
                    style: const TextStyle(color: kMuted),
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

  Widget _buildRhythmBarChart(
    List<CalorieDay> days,
    String? selectedDate,
    double exerciseBonusRatio,
  ) {
    if (days.isEmpty) return const SizedBox.shrink();
    var maxVal = max(2400, widget.dailyBudgetKcal + 300);
    for (final d in days) {
      maxVal = max(maxVal, max(d.intakeKcal, d.workoutKcal));
    }

    const chartH = 104.0;
    final budgetRatio = (widget.dailyBudgetKcal / maxVal).clamp(0.0, 1.0);
    final budgetTopOffset = chartH - (chartH * budgetRatio);

    return SizedBox(
      height: chartH + 22,
      child: Stack(
        children: [
          Positioned(
            left: 0,
            right: 0,
            top: budgetTopOffset,
            child: CustomPaint(
              size: const Size(double.infinity, 1),
              painter: _HorizontalDashPainter(color: const Color(0xFFD1D5DB)),
            ),
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: List.generate(days.length, (i) {
              final d = days[i];
              final isSel = d.date == selectedDate;
              final isEmptyDay = d.intakeKcal == 0 && d.workoutKcal == 0;
              final inH = d.intakeKcal > 0
                  ? max(6.0, (d.intakeKcal / maxVal) * chartH)
                  : 0.0;
              final burnH = d.workoutKcal > 0
                  ? max(6.0, (d.workoutKcal / maxVal) * chartH)
                  : 0.0;
              final over =
                  d.intakeKcal > d.budgetKcal + (d.workoutKcal * exerciseBonusRatio).round();
              final showLabel = i == 0 || i == days.length ~/ 2 || i == days.length - 1;

              return Expanded(
                child: InkWell(
                  onTap: () => setState(() => _selectedCalorieDate = d.date),
                  borderRadius: BorderRadius.circular(6),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Container(
                        height: chartH,
                        alignment: Alignment.bottomCenter,
                        decoration: isSel
                            ? BoxDecoration(
                                color: kSurface,
                                borderRadius: BorderRadius.circular(4),
                              )
                            : null,
                        child: isEmptyDay
                            ? Container(
                                width: 11,
                                height: 14,
                                decoration: BoxDecoration(
                                  color: kBackdrop,
                                  borderRadius: BorderRadius.circular(2.5),
                                ),
                              )
                            : Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  if (inH > 0)
                                    Container(
                                      width: 7.5,
                                      height: inH.clamp(6.0, chartH),
                                      decoration: BoxDecoration(
                                        color: over ? kAmberAccent : kInk,
                                        borderRadius: BorderRadius.circular(2),
                                      ),
                                    ),
                                  if (inH > 0 && burnH > 0) const SizedBox(width: 1.5),
                                  if (burnH > 0)
                                    Container(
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
                                    fontWeight: isSel ? FontWeight.w600 : FontWeight.w400,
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
        ],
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

  _WeightChartPainter({
    required this.points,
    required this.targetWeightJin,
    required this.selectedIdx,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const padL = 36.0;
    const padR = 12.0;
    const padT = 10.0;
    const padB = 10.0;

    final vals = <double>[
      targetWeightJin,
      ...points.map((p) => p.weightJin),
      ...points.where((p) => p.movingAvg7Jin != null).map((p) => p.movingAvg7Jin!),
    ];
    final minVal = (vals.reduce(min) - 0.6).floorToDouble();
    final maxVal = (vals.reduce(max) + 0.6).ceilToDouble();
    final span = max(1.0, maxVal - minVal);

    double xOf(int idx) => points.length == 1
        ? (padL + size.width - padR) / 2
        : padL + (idx / (points.length - 1)) * (size.width - padL - padR);
    double yOf(double v) =>
        padT + ((maxVal - v) / span) * (size.height - padT - padB);

    final gridPaint = Paint()
      ..color = kHairline
      ..strokeWidth = 1;
    final tp = TextPainter(textDirection: TextDirection.ltr);

    for (final v in [minVal, (minVal + maxVal) / 2, maxVal]) {
      final y = yOf(v);
      canvas.drawLine(Offset(padL, y), Offset(size.width - padR, y), gridPaint);
      tp.text = TextSpan(
        text: v.toStringAsFixed(0),
        style: const TextStyle(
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

    final targetY = yOf(targetWeightJin);
    _drawDashedLine(
      canvas,
      Offset(padL, targetY),
      Offset(size.width - padR, targetY),
      Paint()
        ..color = kEmeraldAccent
        ..strokeWidth = 1.2,
    );

    if (points.length >= 2) {
      final rawPath = Path()..moveTo(xOf(0), yOf(points[0].weightJin));
      for (var i = 1; i < points.length; i++) {
        rawPath.lineTo(xOf(i), yOf(points[i].weightJin));
      }
      canvas.drawPath(
        rawPath,
        Paint()
          ..color = const Color(0xFFD1D5DB)
          ..strokeWidth = 1.3
          ..style = PaintingStyle.stroke,
      );
    }

    final maOffsets = <Offset>[];
    for (var i = 0; i < points.length; i++) {
      final ma = points[i].movingAvg7Jin;
      if (ma != null) maOffsets.add(Offset(xOf(i), yOf(ma)));
    }
    if (maOffsets.length >= 2) {
      final maPath = Path()..moveTo(maOffsets[0].dx, maOffsets[0].dy);
      for (var i = 1; i < maOffsets.length; i++) {
        maPath.lineTo(maOffsets[i].dx, maOffsets[i].dy);
      }
      canvas.drawPath(
        maPath,
        Paint()
          ..color = kInk
          ..strokeWidth = 2.4
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round
          ..style = PaintingStyle.stroke,
      );
    }

    for (var i = 0; i < points.length; i++) {
      final pt = Offset(xOf(i), yOf(points[i].weightJin));
      if (i == selectedIdx) {
        canvas.drawCircle(pt, 7, Paint()..color = kInk.withValues(alpha: 0.10));
      }
      canvas.drawCircle(pt, i == selectedIdx ? 3.8 : 3.2, Paint()..color = kCanvas);
      canvas.drawCircle(
        pt,
        i == selectedIdx ? 3.8 : 3.2,
        Paint()
          ..color = i == selectedIdx ? kInk : kMuted
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
    }

    if (maOffsets.isNotEmpty) {
      final lastMa = maOffsets.last;
      canvas.drawCircle(lastMa, 4.0, Paint()..color = kInk);
      canvas.drawCircle(
        lastMa,
        4.0,
        Paint()
          ..color = kCanvas
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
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
      oldDelegate.selectedIdx != selectedIdx;
}
