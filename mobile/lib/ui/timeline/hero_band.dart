import 'package:flutter/material.dart';
import '../../data/solar_terms.dart';
import '../../models/delta_models.dart';
import '../widgets/shared_widgets.dart';
import 'timeline_models.dart';
import 'weather_sheet.dart';

class RouteMicroStrip extends StatelessWidget {
  final DayRollup rollup;
  final bool isAllMode;

  const RouteMicroStrip({
    super.key,
    required this.rollup,
    required this.isAllMode,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 38,
      padding: const EdgeInsets.fromLTRB(16, 0, 14, 0),
      decoration: BoxDecoration(
        color: kSurface.withValues(alpha: 0.65),
        border: Border(bottom: BorderSide(color: kHairline)),
      ),
      child: Row(
        children: [
          if (isAllMode) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: kInk, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '当前正在查看全部历史日期记录',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: kInk),
              ),
            ),
          ] else if (rollup.workoutEntry != null) ...[
            WorkoutRouteThumb(
              seed: rollup.workoutEntry!.id,
              width: 26,
              height: 16,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                rollup.workoutEntry!.summary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: kInk,
                ),
              ),
            ),
            const SizedBox(width: 8),
            Text(
              formatWorkoutMetaText(rollup.workoutEntry!, rollup.burnKcal),
              style: TextStyle(
                fontSize: 12,
                color: kMuted,
                fontFeatures: kTabularFigures,
              ),
            ),
          ] else ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: kHairline, shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '当日暂无运动轨迹记录',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: kMuted),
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

  const HeroBand({
    super.key,
    required this.activeDateKey,
    required this.today,
    required this.rollup,
    required this.profile,
    required this.displayWeight,
    required this.displayDelta,
    required this.dayTags,
    this.tagOptions = kBodyStateTags,
    required this.onToggleTag,
    this.weather,
    this.onTapWeather,
  });

  @override
  Widget build(BuildContext context) {
    final effBudget =
        profile.dailyCalorieBudget + (rollup.burnKcal * profile.exerciseBonusRatio).round();
    final remaining = effBudget - rollup.intakeKcal;
    final denom = effBudget > 0 ? effBudget : 1900;
    final intakePct = (rollup.intakeKcal / denom).clamp(0.0, 0.85);
    final burnPct = (rollup.burnKcal / denom).clamp(0.0, (1.0 - intakePct).clamp(0.0, 1.0));
    final solarTerm = getSolarTermForIsoDate(activeDateKey);

    return Container(
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
      decoration: BoxDecoration(
        color: kCanvas,
        border: Border(bottom: BorderSide(color: kHairline)),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Left: Remaining kcal
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Flexible(
                              child: Text(
                                activeDateKey == today
                                    ? '今日剩余 kcal'
                                    : '${activeDateKey.substring(5)} 剩余 kcal',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w500,
                                  color: kMuted,
                                ),
                              ),
                            ),
                            if (weather != null || solarTerm != null) ...[
                              const SizedBox(width: 8),
                              GestureDetector(
                                onTap: weather != null ? onTapWeather : null,
                                behavior: HitTestBehavior.opaque,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(vertical: 1),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (weather != null) ...[
                                        Icon(
                                          weatherIconFor(weather!.condition, weather!.label),
                                          size: 13,
                                          color: kMuted,
                                        ),
                                        const SizedBox(width: 3),
                                        Text(
                                          weather!.displayText,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w400,
                                            color: kMuted,
                                            fontFeatures: kTabularFigures,
                                          ),
                                        ),
                                      ],
                                      if (solarTerm != null) ...[
                                        if (weather != null)
                                          Text(' · ', style: TextStyle(fontSize: 12, color: kMuted)),
                                        Text(
                                          solarTerm.name,
                                          style: TextStyle(
                                            fontSize: 12,
                                            fontWeight: FontWeight.w400,
                                            color: kMuted,
                                          ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          formatCommaInt(remaining),
                          style: TextStyle(
                            fontSize: 38,
                            height: 1.0,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.8,
                            color: remaining < 0 ? kDanger : kInk,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                        const SizedBox(height: 10),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text.rich(
                                TextSpan(
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: kSub,
                                    fontFeatures: kTabularFigures,
                                  ),
                                  children: [
                                    const TextSpan(text: '摄入 '),
                                    TextSpan(
                                      text: '${rollup.intakeKcal}',
                                      style: TextStyle(fontWeight: FontWeight.w600, color: kInk),
                                    ),
                                    TextSpan(text: ' / $effBudget'),
                                  ],
                                ),
                              ),
                              Padding(
                                padding: EdgeInsets.symmetric(horizontal: 6),
                                child: Text('|', style: TextStyle(fontSize: 12, color: kHairline)),
                              ),
                              Text.rich(
                                TextSpan(
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: kSub,
                                    fontFeatures: kTabularFigures,
                                  ),
                                  children: [
                                    const TextSpan(text: '运动 '),
                                    TextSpan(
                                      text: '+${rollup.burnKcal}',
                                      style: TextStyle(
                                        fontWeight: FontWeight.w600,
                                        color: kCobaltAccent,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                Container(
                  width: 1,
                  margin: const EdgeInsets.symmetric(vertical: 4),
                  color: kHairline,
                ),

                // Right: Weight
                SizedBox(
                  width: 140,
                  child: Padding(
                    padding: const EdgeInsets.only(left: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '空腹体重',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w500,
                                color: kMuted,
                              ),
                            ),
                            Text(
                              displayDelta == null
                                  ? '--'
                                  : '${displayDelta! <= 0 ? '↓' : '↑'}${displayDelta!.abs().toStringAsFixed(1)}',
                              style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                fontFeatures: kTabularFigures,
                                color: (displayDelta != null && displayDelta! <= 0)
                                    ? kEmeraldAccent
                                    : kMuted,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.baseline,
                            textBaseline: TextBaseline.alphabetic,
                            children: [
                              Text(
                                displayWeight != null ? displayWeight!.toStringAsFixed(1) : '--.-',
                                style: TextStyle(
                                  fontSize: 34,
                                  height: 1.0,
                                  fontWeight: FontWeight.w700,
                                  letterSpacing: -0.6,
                                  color: kInk,
                                  fontFeatures: kTabularFigures,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Text(
                                '斤',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w500,
                                  color: kSub,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 10),
                        Text(
                          '目标 ${profile.targetWeightJin.toStringAsFixed(1)} 斤',
                          style: TextStyle(
                            fontSize: 12,
                            color: kMuted,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // Animated Ultra-thin 4px Segmented Energy Bar
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (ctx, constraints) {
              final maxW = constraints.maxWidth;
              final inW = maxW * intakePct;
              final gapW = (intakePct > 0 && burnPct > 0) ? 2.0 : 0.0;
              final burnW = (maxW * burnPct).clamp(0.0, (maxW - inW - gapW).clamp(0.0, maxW));
              return ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  height: 4,
                  width: maxW,
                  color: kSurface,
                  child: Row(
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.easeOutCubic,
                        width: inW,
                        height: 4,
                        decoration: BoxDecoration(
                          color: remaining < 0 ? kAmberAccent : kInk,
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                      if (gapW > 0) SizedBox(width: gapW),
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 300),
                        curve: Curves.easeOutCubic,
                        width: burnW,
                        height: 4,
                        decoration: BoxDecoration(
                          color: kCobaltAccent.withValues(alpha: 0.85),
                          borderRadius: BorderRadius.circular(999),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),

          // Lightweight Body-State Micro Tags
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.only(top: 10),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: kHairline, width: 0.7)),
            ),
            child: Builder(
              builder: (_) {
                final chipTags = <String>[
                  ...tagOptions,
                  for (final t in dayTags)
                    if (!tagOptions.contains(t)) t,
                ];
                return Row(
                  children: [
                    Text('状态', style: TextStyle(fontSize: 12, color: kMuted)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        reverse: true,
                        child: Row(
                          children: [
                            for (var i = 0; i < chipTags.length; i++) ...[
                              if (i > 0) const SizedBox(width: 6),
                              _bodyStateChip(
                                tag: chipTags[i],
                                active: dayTags.contains(chipTags[i]),
                                onTap: () => onToggleTag(chipTags[i]),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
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
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: active ? kInk : kCanvas,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: active ? kInk : kHairline),
        ),
        child: Text(
          tag,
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
