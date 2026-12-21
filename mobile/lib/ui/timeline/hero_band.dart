import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../models/delta_models.dart';
import '../widgets/shared_widgets.dart';
import 'timeline_models.dart';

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
      height: 30,
      margin: const EdgeInsets.symmetric(horizontal: 20),
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: kBackdrop,
        borderRadius: BorderRadius.circular(999),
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
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: kInk),
              ),
            ),
          ] else if (rollup.workoutEntry != null) ...[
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
              width: 5.5,
              height: 5.5,
              decoration: BoxDecoration(color: kMuted.withValues(alpha: 0.5), shape: BoxShape.circle),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                '当日暂无运动轨迹记录',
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
    final rawRatio = rollup.intakeKcal / denom;
    final ringProgress = rawRatio.clamp(0.0, 1.0);
    final pctLabel = '${(rawRatio * 100).round()}%';

    final chipTags = <String>[
      ...tagOptions,
      for (final t in dayTags)
        if (!tagOptions.contains(t)) t,
    ];

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 8, 16, 6),
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: kSurface,
        borderRadius: BorderRadius.circular(26),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          // Top: Remaining kcal + 64x64 circular progress ring
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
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
                              fontSize: 31,
                              height: 1.05,
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.6,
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
                    const SizedBox(height: 5),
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
              const SizedBox(width: 14),
              SizedBox(
                width: 64,
                height: 64,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    CustomPaint(
                      size: const Size(64, 64),
                      painter: _HeroRingPainter(
                        progress: ringProgress,
                        trackColor: kCanvas,
                        arcColor: remaining < 0 ? kDanger : kAmberAccent,
                      ),
                    ),
                    Text(
                      pctLabel,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: kInk,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),

          // Middle: Hairline + Effective budget & intake/burn summary
          Column(
            children: [
              Divider(height: 1, color: kHairline),
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text.rich(
                    TextSpan(
                      style: TextStyle(
                        fontSize: 12,
                        color: kSub,
                        fontFeatures: kTabularFigures,
                      ),
                      children: [
                        const TextSpan(text: '有效预算 '),
                        TextSpan(
                          text: formatCommaInt(effBudget),
                          style: TextStyle(fontWeight: FontWeight.w600, color: kInk),
                        ),
                      ],
                    ),
                  ),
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
                        const TextSpan(text: ' · 运动 '),
                        TextSpan(
                          text: '${rollup.burnKcal}',
                          style: TextStyle(fontWeight: FontWeight.w600, color: kEmeraldAccent),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),

          // Bottom: Body-state micro pills
          Align(
            alignment: Alignment.centerLeft,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var i = 0; i < chipTags.length; i++) ...[
                    if (i > 0) const SizedBox(width: 7),
                    _bodyStateChip(
                      tag: chipTags[i],
                      active: dayTags.contains(chipTags[i]),
                      onTap: () => onToggleTag(chipTags[i]),
                    ),
                  ],
                  if (displayWeight != null) ...[
                    const SizedBox(width: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: kCanvas.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${displayWeight!.toStringAsFixed(1)}斤'
                        '${displayDelta != null ? ' ${displayDelta! <= 0 ? '↓' : '↑'}${displayDelta!.abs().toStringAsFixed(1)}' : ''}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                          color: kSub,
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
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
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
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
    const strokeW = 6.5;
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
