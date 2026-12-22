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
  final double? displayWeight;
  final double? displayDelta;
  final List<String> dayTags;
  final List<String> tagOptions;
  final ValueChanged<String> onToggleTag;
  final DailyWeather? weather;
  final VoidCallback? onTapWeather;
  final SolarTerm? solarTerm;
  final VoidCallback? onTapDate;

  const HeroBand({
    super.key,
    required this.activeDateKey,
    required this.today,
    required this.rollup,
    required this.profile,
    this.displayWeight,
    this.displayDelta,
    required this.dayTags,
    this.tagOptions = kBodyStateTags,
    required this.onToggleTag,
    this.weather,
    this.onTapWeather,
    this.solarTerm,
    this.onTapDate,
  });

  /// Exact vertical height derived from the card's actual text metrics and fixed paddings,
  /// avoiding brittle magic constants across font scales (0.90x–1.40x).
  static double preferredHeight(BuildContext context, {bool hasWeight = false}) {
    final scaler = MediaQuery.textScalerOf(context);
    const outerMargins = 16.0; // top 8 + bottom 8
    const innerPadding = 40.0; // top 20 + bottom 20
    const sectionGaps = 18.0 + 20.0 + 14.0;
    const routeStripH = 34.0;
    final weightStripH = hasWeight ? (8.0 + 34.0) : 0.0;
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
        chipRowH +
        sectionGaps +
        8.0;
  }

  @override
  Widget build(BuildContext context) {
    final effBudget =
        profile.dailyCalorieBudget + (rollup.burnKcal * profile.exerciseBonusRatio).round();
    final remaining = effBudget - rollup.intakeKcal;
    final denom = effBudget > 0 ? effBudget : 1900;
    final rawRatio = rollup.intakeKcal / denom;
    final ringProgress = rawRatio.clamp(0.0, 1.0);
    final pctLabel = '${(rawRatio * 100).round()}%';

    final chipTags = <String>[
      ...tagOptions,
      for (final t in dayTags)
        if (!tagOptions.contains(t)) t,
    ];

    final dateHeading = formatDayHeading(activeDateKey);
    final budgetTooltipMsg = '有效预算 ${formatCommaInt(effBudget)} kcal'
        '${rollup.burnKcal > 0 ? '（基础 ${formatCommaInt(profile.dailyCalorieBudget)} + 运动加成 ${(rollup.burnKcal * profile.exerciseBonusRatio).round()}）' : ''}'
        '\n摄入 ${formatCommaInt(rollup.intakeKcal)} kcal · 运动 ${formatCommaInt(rollup.burnKcal)} kcal';

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
      decoration: BoxDecoration(
        color: kSurface,
        borderRadius: BorderRadius.circular(26),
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
                              formatCommaInt(remaining),
                              style: TextStyle(
                                fontSize: 34,
                                height: 1.05,
                                fontWeight: FontWeight.w700,
                                letterSpacing: -0.8,
                                color: remaining < 0 ? kDanger : kInk,
                                fontFeatures: kTabularFigures,
                              ),
                            ),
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
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        activeDateKey == today
                            ? '今日剩余热量额度'
                            : '${activeDateKey.substring(5)} 剩余热量额度',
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
                message:
                    '已摄入占今日有效预算的比例\n${formatCommaInt(rollup.intakeKcal)} / ${formatCommaInt(effBudget)} kcal（${remaining < 0 ? '已超 ${formatCommaInt(remaining.abs())}' : '剩余 ${formatCommaInt(remaining)}'}）',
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
                          arcColor: remaining < 0 ? kDanger : kAmberAccent,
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

          const SizedBox(height: 14),

          // 4. Body-state micro pills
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
