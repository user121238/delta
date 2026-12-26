import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../data/solar_terms.dart';
import '../../models/delta_models.dart';
import '../widgets/shared_widgets.dart';
import 'timeline_models.dart';
import 'weather_sheet.dart';

class RouteMicroStrip extends StatelessWidget {
  final DayRollup rollup;
  final bool embedded;

  const RouteMicroStrip({
    super.key,
    required this.rollup,
    this.embedded = false,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: embedded ? 34 : 30,
      margin: embedded ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: 20),
      padding: EdgeInsets.symmetric(horizontal: embedded ? 12 : 10),
      decoration: BoxDecoration(
        color: embedded ? kCanvas.withValues(alpha: 0.72) : kBackdrop,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        children: [
          if (rollup.workoutEntry != null) ...[
            WorkoutRouteThumb(
              seed: rollup.workoutEntry!.id,
              width: 24,
              height: 14,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                rollup.workoutEntry!.summary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: kInk,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                formatWorkoutMetaText(rollup.workoutEntry!, rollup.burnKcal),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  color: kMuted,
                  fontFeatures: kTabularFigures,
                ),
              ),
            ),
          ] else ...[
            Container(
              width: 5.5,
              height: 5.5,
              decoration: BoxDecoration(color: kMuted.withValues(alpha: 0.5), shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '今日暂无运动记录',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: kMuted),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class HeroBand extends StatelessWidget {
  final String activeDateKey;
  final String today;
  final DayRollup rollup;
  final UserProfile profile;
  final DailyEnergySummary? energy;
  final double? displayWeight;
  final double? displayDelta;
  final List<String> dayTags;
  final List<String> tagOptions;
  final ValueChanged<String> onToggleTag;
  final DailyWeather? weather;
  final VoidCallback? onTapWeather;
  final SolarTerm? solarTerm;
  final VoidCallback? onTapDate;
  final VoidCallback? onCloseDietDay;
  final VoidCallback? onReopenDietDay;

  const HeroBand({
    super.key,
    required this.activeDateKey,
    required this.today,
    required this.rollup,
    required this.profile,
    this.energy,
    this.displayWeight,
    this.displayDelta,
    required this.dayTags,
    this.tagOptions = kBodyStateTags,
    required this.onToggleTag,
    this.weather,
    this.onTapWeather,
    this.solarTerm,
    this.onTapDate,
    this.onCloseDietDay,
    this.onReopenDietDay,
  });

  /// Exact vertical height derived from the card's actual text metrics and fixed paddings,
  /// avoiding brittle magic constants across font scales (0.90x–1.40x).
  static double preferredHeight(
    BuildContext context, {
    bool hasWeight = false,
    bool showDietAction = false,
  }) {
    final scaler = MediaQuery.textScalerOf(context);
    const outerMargins = 16.0; // top 8 + bottom 8
    const innerPadding = 40.0; // top 20 + bottom 20
    const sectionGaps = 18.0 + 20.0 + 14.0;
    const routeStripH = 34.0;
    final weightStripH = hasWeight ? (8.0 + 34.0) : 0.0;
    final dietRowH = showDietAction ? (8.0 + 28.0) : 0.0;
    const chipVPadding = 12.0; // top 6 + bottom 6

    final headerH = math.max(scaler.scale(17.5) * 1.25, 22.0);
    final metricLeftH = scaler.scale(34.0) * 1.10 + 4.0 + scaler.scale(12.5) * 1.30;
    final metricRowH = math.max(60.0, metricLeftH);
    final chipRowH = scaler.scale(12.0) * 1.25 + chipVPadding + 2.0;

    return outerMargins +
        innerPadding +
        headerH +
        metricRowH +
        routeStripH +
        weightStripH +
        dietRowH +
        chipRowH +
        sectionGaps +
        8.0;
  }

  @override
  Widget build(BuildContext context) {
    final resolved = energy ?? rollup.resolveEnergy(profile);
    final hasMeal = resolved.hasConfirmedMeal;
    final hasUnknownMealEnergy = resolved.hasUnknownMealEnergy;
    final effectiveBudget = resolved.effectiveBudgetKcal;
    final remaining = resolved.remainingKcal;
    final rawRatio = hasMeal &&
            !hasUnknownMealEnergy &&
            effectiveBudget != null &&
            effectiveBudget > 0
        ? resolved.intakeKcal / effectiveBudget
        : null;
    final ringProgress = rawRatio?.clamp(0.0, 1.0) ?? 0.0;
    final pctLabel =
        rawRatio == null ? '—' : '${(rawRatio * 100).round()}%';

    final chipTags = <String>[
      ...tagOptions,
      for (final t in dayTags)
        if (!tagOptions.contains(t)) t,
    ];

    final dateHeading = formatDayHeading(activeDateKey);
    final bonus = resolved.exerciseBonusKcal;
    final intakeText = !hasMeal
        ? '未记录饮食'
        : hasUnknownMealEnergy
            ? '已记小计 ${formatCommaInt(resolved.intakeKcal)} kcal · 热量待补充'
            : '摄入 ${formatCommaInt(resolved.intakeKcal)} kcal';
    final budgetText = effectiveBudget == null
        ? '有效预算待确认'
        : '有效预算 ${formatCommaInt(effectiveBudget)} kcal'
            '${resolved.baseBudgetKcal != null && bonus != null && bonus > 0 ? '（基础 ${formatCommaInt(resolved.baseBudgetKcal!)} + 运动加成 ${formatCommaInt(bonus)}）' : ''}';
    final budgetTooltipMsg = '$budgetText\n$intakeText · 运动 ${formatCommaInt(resolved.workoutKcal)} kcal'
        '${remaining == null ? '\n不计算剩余额度' : '\n按已记内容估算'}'
        '${activeDateKey != today ? '\n按当前设置回算' : ''}';

    final palette = DeltaPalette.of(context);
    return Container(
      key: const ValueKey('delta-hero-data-card'),
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(palette.cardRadius),
        border: palette.cardBorder,
        boxShadow: palette.cardShadow,
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // 1. Prominent Date (left) + Weather & Solar Term (top-right)
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: GestureDetector(
                  onTap: onTapDate,
                  behavior: HitTestBehavior.opaque,
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          dateHeading,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 17.5,
                            height: 1.15,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.3,
                            color: kInk,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      ),
                      const SizedBox(width: 2),
                      Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 18,
                        color: kSub,
                      ),
                    ],
                  ),
                ),
              ),
              if (weather != null || solarTerm != null) ...[
                const SizedBox(width: 8),
                Flexible(
                  fit: FlexFit.loose,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerRight,
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (weather != null)
                          GestureDetector(
                            onTap: onTapWeather,
                            behavior: HitTestBehavior.opaque,
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  weatherIconFor(weather!.condition, weather!.label),
                                  size: 13,
                                  color: kSub,
                                ),
                                const SizedBox(width: 3),
                                Text(
                                  weather!.displayText,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: kSub,
                                    fontFeatures: kTabularFigures,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        if (weather != null && solarTerm != null)
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 4),
                            child: Text('·', style: TextStyle(fontSize: 11.5, color: kMuted)),
                          ),
                        if (solarTerm != null)
                          Text(
                            solarTerm!.name,
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: kAmberAccent,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),

          const SizedBox(height: 18),

          // 2. Remaining kcal + tight caption (left) <-> Percentage ring (right)
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: deltaTapTooltip(
                  verticalOffset: 36,
                  message: budgetTooltipMsg,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: Alignment.centerLeft,
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.baseline,
                          textBaseline: TextBaseline.alphabetic,
                          children: [
                            Text(
                              !hasMeal
                                  ? (resolved.hasPendingMeal ? '饮食待确认' : '未记录饮食')
                                  : hasUnknownMealEnergy || remaining == null
                                      ? formatCommaInt(resolved.intakeKcal)
                                      : remaining < 0
                                          ? '超出 ${formatCommaInt(remaining.abs())}'
                                          : formatCommaInt(remaining),
                              style: TextStyle(
                                fontSize: !hasMeal ? 26 : 34,
                                height: 1.05,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.8,
                                color: remaining != null && remaining < 0
                                    ? kDanger
                                    : kInk,
                                fontFeatures: kTabularFigures,
                              ),
                            ),
                            if (hasMeal) ...[
                              const SizedBox(width: 5),
                              Text(
                                'kcal',
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w500,
                                  color: kSub,
                                  fontFeatures: kTabularFigures,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        !hasMeal
                            ? (resolved.hasPendingMeal
                                ? '饮食记录待确认，不估算剩余'
                                : activeDateKey == today
                                    ? '今日尚未记录饮食'
                                    : '${activeDateKey.substring(5)} 尚未记录饮食')
                            : hasUnknownMealEnergy
                                ? '已记小计 · 热量待补充（不计算剩余）'
                                : remaining == null
                                    ? '已记小计 · 预算待确认（不计算剩余）'
                                    : remaining < 0
                                        ? '已超有效预算 · 按已记内容估算'
                                        : activeDateKey == today
                                            ? '今日剩余热量额度 · 按已记内容估算'
                                            : '${activeDateKey.substring(5)} 剩余热量额度 · 按已记内容估算（按当前设置回算）',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 12.5,
                          color: kSub,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 16),
              deltaTapTooltip(
                verticalOffset: 34,
                message: rawRatio == null
                    ? '尚无确定摄入占比\n仅统计已确认饮食记录'
                    : '已摄入占${activeDateKey == today ? '今日' : '当日'}有效预算的比例\n${formatCommaInt(resolved.intakeKcal)} / ${formatCommaInt(effectiveBudget!)} kcal（${remaining! < 0 ? '已超 ${formatCommaInt(remaining.abs())}' : '剩余 ${formatCommaInt(remaining)}'}）',
                child: SizedBox(
                  width: 60,
                  height: 60,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      CustomPaint(
                        size: const Size(60, 60),
                        painter: _HeroRingPainter(
                          progress: ringProgress,
                          trackColor: kCanvas,
                          arcColor:
                              remaining != null && remaining < 0 ? kDanger : kAmberAccent,
                        ),
                      ),
                      Text(
                        pctLabel,
                        style: TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: kInk,
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 20),

          // 3. Embedded Workout Route Micro Strip
          RouteMicroStrip(
            rollup: rollup,
            embedded: true,
          ),

          if (displayWeight != null) ...[
            const SizedBox(height: 8),
            Container(
              height: 34,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: kCanvas.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Row(
                children: [
                  Icon(Icons.monitor_weight_outlined, size: 14, color: kIndigoAccent),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '体重',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: kInk),
                    ),
                  ),
                  Flexible(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerRight,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            formatWeight(displayWeight!),
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: kInk,
                              fontFeatures: kTabularFigures,
                            ),
                          ),
                          if (displayDelta != null) ...[
                            const SizedBox(width: 6),
                            Text(
                              '${displayDelta! <= 0 ? '↓' : '↑'}${formatWeightDeltaNum(displayDelta!)} $weightUnitLabel',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: weightDeltaColor(displayDelta!),
                                fontFeatures: kTabularFigures,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],

          // 4. Optional diet completeness / voluntary close row
          if (onCloseDietDay != null || onReopenDietDay != null) ...[
            const SizedBox(height: 8),
            SizedBox(
              height: 28,
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: resolved.isClosed
                          ? kEmeraldAccent.withValues(alpha: 0.12)
                          : kCanvas.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      resolved.dietStatus.label,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: resolved.isClosed ? kEmeraldAccent : kSub,
                      ),
                    ),
                  ),
                  if (resolved.isReopened &&
                      resolved.dietStatus != DailyDietStatus.completed) ...[
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        '记录已变更，请重新确认',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: kAmberAccent),
                      ),
                    ),
                  ] else
                    const Spacer(),
                  if (resolved.canCloseDiet && onCloseDietDay != null)
                    TextButton(
                      key: ValueKey('close-diet-$activeDateKey'),
                      onPressed: onCloseDietDay,
                      style: TextButton.styleFrom(
                        minimumSize: Size.zero,
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(
                        '今天就这些了',
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w600,
                          color: kInk,
                        ),
                      ),
                    )
                  else if (resolved.isClosed && onReopenDietDay != null)
                    TextButton(
                      key: ValueKey('reopen-diet-$activeDateKey'),
                      onPressed: onReopenDietDay,
                      style: TextButton.styleFrom(
                        minimumSize: Size.zero,
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      child: Text(
                        '重新打开',
                        style: TextStyle(fontSize: 11.5, color: kSub),
                      ),
                    ),
                ],
              ),
            ),
          ],

          const SizedBox(height: 14),

          // 5. Body-state micro pills
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < chipTags.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  _bodyStateChip(
                    tag: chipTags[i],
                    active: dayTags.contains(chipTags[i]),
                    onTap: () => onToggleTag(chipTags[i]),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _bodyStateChip({
    required String tag,
    required bool active,
    required VoidCallback onTap,
  }) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: active ? kInk : kCanvas,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Text(
          active ? '• $tag' : tag,
          style: TextStyle(
            fontSize: 12,
            height: 1.15,
            fontWeight: active ? FontWeight.w600 : FontWeight.w400,
            color: active ? kOnInk : kSub,
          ),
        ),
      ),
    );
  }
}

class _HeroRingPainter extends CustomPainter {
  final double progress;
  final Color trackColor;
  final Color arcColor;

  _HeroRingPainter({
    required this.progress,
    required this.trackColor,
    required this.arcColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const strokeW = 6.0;
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) - strokeW) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..color = trackColor
        ..strokeWidth = strokeW
        ..style = PaintingStyle.stroke,
    );

    if (progress > 0.001) {
      canvas.drawArc(
        rect,
        -math.pi / 2,
        2 * math.pi * progress.clamp(0.0, 1.0),
        false,
        Paint()
          ..color = arcColor
          ..strokeWidth = strokeW
          ..strokeCap = StrokeCap.round
          ..style = PaintingStyle.stroke,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _HeroRingPainter oldDelegate) =>
      oldDelegate.progress != progress ||
      oldDelegate.trackColor != trackColor ||
      oldDelegate.arcColor != arcColor;
}
