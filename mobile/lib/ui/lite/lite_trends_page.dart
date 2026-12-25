import 'dart:math';
import 'package:flutter/material.dart';
import '../../models/delta_models.dart';
import '../../models/voice_persona.dart';
import '../widgets/shared_widgets.dart';
import '../widgets/voice_picker_sheet.dart';

class LiteTrendsPage extends StatefulWidget {
  final TrendsSnapshot trends;
  final List<EntryItem> entries;
  final UserProfile profile;
  final VoiceStyle voiceStyle;
  final ValueChanged<VoiceStyle> onVoiceStyleChanged;
  final VoidCallback onOpenAsk;

  const LiteTrendsPage({
    super.key,
    required this.trends,
    required this.entries,
    required this.profile,
    required this.voiceStyle,
    required this.onVoiceStyleChanged,
    required this.onOpenAsk,
  });

  @override
  State<LiteTrendsPage> createState() => _LiteTrendsPageState();
}

class _LiteTrendsPageState extends State<LiteTrendsPage> {
  int? _focusIdx;

  String _shortMd(String iso) {
    if (iso.length < 10) return iso;
    final mm = int.tryParse(iso.substring(5, 7)) ?? 0;
    final dd = int.tryParse(iso.substring(8, 10)) ?? 0;
    return '$mm月$dd日';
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
    final activeIdx = pts.isEmpty
        ? null
        : (_focusIdx ?? pts.length - 1).clamp(0, pts.length - 1);
    final activePoint = activeIdx == null ? null : pts[activeIdx];
    final headlineParts = persona.trendHeadlineParts(lossJin: lossJin);

    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 16, 22, 36),
      children: [
        Row(
          children: [
            Text(
              '过去 30 天',
              style: TextStyle(fontSize: 12.5, color: palette.muted),
            ),
            const Spacer(),
            InkWell(
              onTap: _pickVoice,
              borderRadius: BorderRadius.circular(99),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(99),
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
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: palette.sub,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text.rich(
          TextSpan(
            children: [
              for (final seg in headlineParts)
                TextSpan(
                  text: seg.text,
                  style: TextStyle(
                    color: seg.isBold ? palette.emeraldAccent : palette.ink,
                    fontWeight: seg.isBold ? FontWeight.w700 : FontWeight.w600,
                  ),
                ),
            ],
          ),
          style: const TextStyle(
            fontSize: 25,
            height: 1.38,
            letterSpacing: -0.4,
            fontFeatures: kTabularFigures,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          lossJin == null
              ? '近 7 天称重 ${weekly.currentWeightDays} 天 · 前 7 天 ${weekly.previousWeightDays} 天。观察满 14 天且两周各有至少 3 天记录后，再比较均重。'
              : persona.trendSubline(),
          style: TextStyle(fontSize: 13.5, height: 1.6, color: palette.sub),
        ),
        const SizedBox(height: 18),

        if (pts.length >= 2) ...[
          GestureDetector(
            onTapDown: (details) => _scrub(details.localPosition.dx, context, pts.length),
            onHorizontalDragUpdate: (details) =>
                _scrub(details.localPosition.dx, context, pts.length),
            child: SizedBox(
              height: 162,
              width: double.infinity,
              child: CustomPaint(
                painter: _CalmWeightPainter(
                  points: pts,
                  targetJin: widget.profile.targetWeightJin,
                  focusIdx: activeIdx ?? pts.length - 1,
                  lineColor: palette.emeraldAccent,
                  dotColor: palette.muted,
                  guideColor: palette.hairline,
                  labelColor: palette.muted,
                ),
              ),
            ),
          ),
          if (activePoint != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Wrap(
                spacing: 10,
                runSpacing: 4,
                children: [
                  Text(
                    '${_shortMd(activePoint.date)} · ${activePoint.sampleDays}/7 天'
                    '${activePoint.movingAvg7Jin == null ? '' : ' · 均线 ${formatWeight(activePoint.movingAvg7Jin!)}'}',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: palette.sub,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                  Text(
                    activePoint.bodyTags.isNotEmpty
                        ? activePoint.bodyTags.join(' / ')
                        : '晨重 ${formatWeight(activePoint.weightJin)}',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: palette.muted,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ],
              ),
            ),
        ] else
          Container(
            height: 110,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Text(
              pts.length == 1
                  ? '已记晨重 ${formatWeight(pts.single.weightJin)} · 1/7 天'
                  : '还没有体重记录',
              style: TextStyle(fontSize: 13, color: palette.muted),
            ),
          ),

        const SizedBox(height: 28),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              '这一周的呼吸感',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: palette.sub,
              ),
            ),
            if (last7Days.isNotEmpty)
              Text(
                dietDays == 0 ? '尚无饮食记录' : '有饮食记录 $dietDays 天 · 已记小计',
                style: TextStyle(fontSize: 12, color: palette.muted),
              ),
          ],
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 68,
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
                                                  .withValues(alpha: 0.78)
                                              : palette.cobaltAccent
                                                  .withValues(alpha: 0.72),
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
                                          .withValues(alpha: 0.76),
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
        const SizedBox(height: 8),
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
        Text(
          '按当前设置回算 · 仅统计已确认记录',
          style: TextStyle(fontSize: 11, color: palette.muted),
        ),

        const SizedBox(height: 28),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '写给这周的你 · ${widget.voiceStyle.label}版',
                style: TextStyle(
                  fontSize: 11.5,
                  color: palette.muted,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 10),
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
                  height: 1.75,
                  color: palette.ink,
                ),
              ),
              const SizedBox(height: 14),
              InkWell(
                onTap: widget.onOpenAsk,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(
                    '顺便回一句 ›',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: palette.amberAccent,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _scrub(double localX, BuildContext context, int count) {
    if (count <= 1) return;
    final box = context.findRenderObject() as RenderBox?;
    final width = (box?.size.width ?? 340) - 44;
    final usable = max(1.0, width - 20);
    final ratio = ((localX - 10) / usable).clamp(0.0, 1.0);
    final idx = (ratio * (count - 1)).round().clamp(0, count - 1);
    if (idx != _focusIdx) setState(() => _focusIdx = idx);
  }

  String _shortDayChar(String iso) {
    final dt = DateTime.tryParse(iso);
    if (dt == null) return '';
    const chars = ['一', '二', '三', '四', '五', '六', '日'];
    return chars[dt.weekday - 1];
  }

  String _latestEnergySummary(DailyEnergySummary? energy) {
    if (energy == null) return '尚无饮食记录 · 不计算剩余额度';
    final date = _shortMd(energy.date);
    final workout = energy.workoutKcal > 0
        ? ' · 运动消耗 ${formatCommaInt(energy.workoutKcal)} kcal'
        : '';
    if (!energy.hasConfirmedMeal) {
      return '最近记录 $date：尚未记录饮食$workout · 不计算剩余额度';
    }
    if (energy.hasUnknownMealEnergy) {
      return '最近记录 $date：已记小计 ${formatCommaInt(energy.intakeKcal)} kcal · '
          '热量待补充（不计算剩余）$workout';
    }
    if (energy.remainingKcal == null) {
      return '最近记录 $date：已记小计 ${formatCommaInt(energy.intakeKcal)} kcal · '
          '预算待确认（不计算剩余）$workout';
    }
    final balance = energy.remainingKcal! < 0
        ? '超出 ${formatCommaInt(energy.remainingKcal!.abs())} kcal'
        : '剩余 ${formatCommaInt(energy.remainingKcal!)} kcal';
    return '最近记录 $date：已记 ${formatCommaInt(energy.intakeKcal)} kcal · '
        '有效预算 ${formatCommaInt(energy.effectiveBudgetKcal!)} kcal · '
        '$balance$workout（按已记内容估算）';
  }
}

class _CalmWeightPainter extends CustomPainter {
  final List<WeightPoint> points;
  final double targetJin;
  final int focusIdx;
  final Color lineColor;
  final Color dotColor;
  final Color guideColor;
  final Color labelColor;

  _CalmWeightPainter({
    required this.points,
    required this.targetJin,
    required this.focusIdx,
    required this.lineColor,
    required this.dotColor,
    required this.guideColor,
    required this.labelColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    const padX = 10.0;
    const padY = 18.0;
    final values = <double>[
      targetJin,
      for (final p in points) p.weightJin,
      for (final p in points) p.movingAvg7Jin ?? p.weightJin,
    ];
    final minV = values.reduce(min) - 0.8;
    final maxV = values.reduce(max) + 0.8;
    final span = max(1.0, maxV - minV);

    double xOf(int i) => padX + (i / (points.length - 1)) * (size.width - padX * 2);
    double yOf(double v) => padY + (1 - (v - minV) / span) * (size.height - padY * 2);

    // Dashed target line
    final targetY = yOf(targetJin);
    final dashPaint = Paint()
      ..color = guideColor
      ..strokeWidth = 1.2;
    for (double x = padX; x < size.width - padX; x += 8) {
      canvas.drawLine(Offset(x, targetY), Offset(min(x + 4, size.width - padX), targetY), dashPaint);
    }
    final tp = TextPainter(
      text: TextSpan(
        text: '目标 ${formatWeight(targetJin)}',
        style: TextStyle(fontSize: 10.5, color: labelColor, fontFeatures: kTabularFigures),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(size.width - padX - tp.width, targetY - tp.height - 4));

    // Never substitute a raw reading for an unavailable average.
    final averagePaint = Paint()
      ..color = lineColor
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    Offset? previous;
    for (var i = 0; i < points.length; i++) {
      final ma = points[i].movingAvg7Jin;
      final dot = ma == null ? null : Offset(xOf(i), yOf(ma));
      if (dot != null) {
        if (previous != null) canvas.drawLine(previous, dot, averagePaint);
        canvas.drawCircle(dot, 2, averagePaint);
      }
      previous = dot;
    }

    // Subtle raw weight dots
    for (var i = 0; i < points.length; i++) {
      final active = i == focusIdx;
      canvas.drawCircle(
        Offset(xOf(i), yOf(points[i].weightJin)),
        active ? 4.8 : 2.3,
        Paint()..color = active ? lineColor : dotColor.withValues(alpha: 0.35),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CalmWeightPainter oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.focusIdx != focusIdx ||
      oldDelegate.targetJin != targetJin ||
      oldDelegate.lineColor != lineColor;
}
