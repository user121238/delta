import 'dart:math' as math;
import 'dart:ui';
import 'package:flutter/material.dart';
import '../../data/solar_terms.dart';
import '../../models/delta_models.dart';
import '../widgets/delta_body_state_strip.dart';
import '../widgets/delta_scene_backdrop.dart';
import '../widgets/shared_widgets.dart';
import 'timeline_models.dart';
import 'weather_sheet.dart';

class RouteMicroStrip extends StatelessWidget {
  final DayRollup rollup;
  final bool embedded;
  final bool isToday;

  const RouteMicroStrip({
    super.key,
    required this.rollup,
    this.embedded = false,
    this.isToday = true,
  });

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    return Container(
      constraints: BoxConstraints(minHeight: embedded ? 32 : 30),
      margin: embedded ? EdgeInsets.zero : const EdgeInsets.symmetric(horizontal: 16),
      padding: EdgeInsets.symmetric(horizontal: embedded ? 11 : 10, vertical: 5),
      decoration: BoxDecoration(
        color: embedded ? palette.fill : palette.backdrop,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (rollup.workoutEntry != null) ...[
            WorkoutRouteThumb(
              seed: rollup.workoutEntry!.id,
              width: 22,
              height: 13,
            ),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                rollup.workoutEntry!.summary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: palette.ink,
                ),
              ),
            ),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                formatWorkoutMetaText(rollup.workoutEntry!, rollup.burnKcal),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  color: palette.muted,
                  fontFeatures: kTabularFigures,
                ),
              ),
            ),
          ] else ...[
            Container(
              width: 5.5,
              height: 5.5,
              decoration: BoxDecoration(
                color: palette.muted.withValues(alpha: 0.5),
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 7),
            Text(
              isToday ? '今日暂无运动记录' : '当日暂无运动记录',
              maxLines: 1,
              style: TextStyle(fontSize: 12, color: palette.muted),
            ),
          ],
        ],
      ),
    );
  }
}

/// Shared frosted three-column budget strip (`有效预算 / 已摄入 / 运动消耗`)
/// anchored at the bottom of both Full `HeroBand` and Lite `LiteTodayPage` scenes.
class DeltaBudgetStrip extends StatelessWidget {
  final String dateKey;
  final DailyEnergySummary energy;
  final DeltaSceneTokens sceneTokens;
  final String keyPrefix; // 'full' or 'lite'
  final String tooltipMessage;
  final VoidCallback? onTap;

  const DeltaBudgetStrip({
    super.key,
    required this.dateKey,
    required this.energy,
    required this.sceneTokens,
    required this.keyPrefix,
    required this.tooltipMessage,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final hasMeal = energy.hasConfirmedMeal;
    final hasUnknown = energy.hasUnknownMealEnergy;
    final effectiveBudget = energy.effectiveBudgetKcal;
    final budgetText = effectiveBudget == null ? '待确认' : formatCommaInt(effectiveBudget);
    final intakeValue = !hasMeal
        ? '—'
        : hasUnknown
            ? (energy.intakeKcal == 0 ? '待补充' : '${formatCommaInt(energy.intakeKcal)}*')
            : formatCommaInt(energy.intakeKcal);
    final workoutValue = energy.workoutKcal == 0 ? '—' : formatCommaInt(energy.workoutKcal);

    final isChestnut = palette.style == DeltaThemeStyle.chestnut;
    final budgetIconColor = isChestnut ? palette.accent : const Color(0xFF126BDB);
    final intakeIconColor = isChestnut ? const Color(0xFFD19A24) : const Color(0xFFF39B39);
    final burnIconColor = palette.positive;

    final stripRadius = BorderRadius.circular(isChestnut ? 22 : 19);
    final strip = Container(
      decoration: BoxDecoration(
        borderRadius: stripRadius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: palette.isDark ? 0.14 : 0.05),
            blurRadius: 12,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: stripRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 12, sigmaY: 12),
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
            decoration: BoxDecoration(
              color: sceneTokens.glassBg,
              borderRadius: stripRadius,
              border: Border.all(color: sceneTokens.glassBorder, width: 1.0),
            ),
            child: IntrinsicHeight(
              child: Row(
                children: [
                  Expanded(
                    child: _cell(
                      icon: Icons.track_changes_rounded,
                      iconColor: sceneTokens.isDark ? sceneTokens.heroInk : budgetIconColor,
                      label: '有效预算',
                      value: budgetText,
                      muted: effectiveBudget == null,
                    ),
                  ),
                  VerticalDivider(width: 1, thickness: 1, color: sceneTokens.glassDivider),
                  Expanded(
                    child: _cell(
                      valueKey: hasMeal ? ValueKey('home-$keyPrefix-intake-$dateKey') : null,
                      icon: Icons.restaurant_outlined,
                      iconColor: sceneTokens.isDark ? sceneTokens.heroInk : intakeIconColor,
                      label: hasUnknown && hasMeal ? '已记小计' : '已摄入',
                      value: intakeValue,
                      muted: !hasMeal,
                    ),
                  ),
                  VerticalDivider(width: 1, thickness: 1, color: sceneTokens.glassDivider),
                  Expanded(
                    child: _cell(
                      valueKey: energy.workoutKcal > 0
                          ? ValueKey('home-$keyPrefix-workout-$dateKey')
                          : null,
                      icon: Icons.local_fire_department_outlined,
                      iconColor: sceneTokens.isDark ? sceneTokens.heroInk : burnIconColor,
                      label: '运动消耗',
                      value: workoutValue,
                      muted: energy.workoutKcal == 0,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    if (onTap != null) {
      return Semantics(
        button: true,
        label: tooltipMessage.replaceAll('\n', '，'),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(isChestnut ? 22 : 19),
          child: strip,
        ),
      );
    }

    return deltaTapTooltip(
      verticalOffset: 38,
      message: tooltipMessage,
      child: strip,
    );
  }

  Widget _cell({
    Key? valueKey,
    required IconData icon,
    required Color iconColor,
    required String label,
    required String value,
    bool muted = false,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 13.5, color: iconColor),
              const SizedBox(width: 3),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w500,
                    color: sceneTokens.heroSub,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              value,
              key: valueKey,
              maxLines: 1,
              style: TextStyle(
                fontSize: 17,
                height: 1.15,
                fontWeight: FontWeight.w700,
                letterSpacing: -0.3,
                color: muted ? sceneTokens.heroSub : sceneTokens.heroInk,
                fontFeatures: kTabularFigures,
              ),
            ),
          ),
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
  final VoidCallback? onManageTags;
  final DailyWeather? weather;
  final VoidCallback? onTapWeather;
  final SolarTerm? solarTerm;
  final VoidCallback? onTapDate;
  final VoidCallback? onBackToToday;
  final VoidCallback? onOpenSearch;
  final VoidCallback? onOpenAppearance;
  final int pendingAiCount;
  final VoidCallback? onCloseDietDay;
  final VoidCallback? onReopenDietDay;
  final bool flushTop;
  final bool isActiveTab;
  final DateTime Function()? nowProvider;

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
    this.onManageTags,
    this.weather,
    this.onTapWeather,
    this.solarTerm,
    this.onTapDate,
    this.onBackToToday,
    this.onOpenSearch,
    this.onOpenAppearance,
    this.pendingAiCount = 0,
    this.onCloseDietDay,
    this.onReopenDietDay,
    this.flushTop = false,
    this.isActiveTab = true,
    this.nowProvider,
  });

  static double _sceneHeightFor(BuildContext context, {double? maxWidth}) {
    final width = maxWidth ?? MediaQuery.sizeOf(context).width;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0).clamp(0.85, 1.6);
    final narrow = width < 350;
    final isChestnut = DeltaPalette.of(context).style == DeltaThemeStyle.chestnut;
    final sceneBase = (narrow ? 256.0 : 256.0) + (isChestnut ? 24.0 : 0.0);
    return sceneBase + math.max(0.0, textScale - 1.0) * (narrow ? 124.0 : 104.0);
  }

  /// Exact vertical height derived from actual font scale and active strips so
  /// `PageView.builder` avoids clipping or excessive dead air at 0.85x–1.5x scale.
  static double preferredHeight(
    BuildContext context, {
    bool hasWeight = false,
    bool showDietAction = false,
    bool hasWorkout = false,
    bool hasBodyStateHint = true,
    double? maxWidth,
  }) {
    final textScale = MediaQuery.textScalerOf(context).scale(1.0).clamp(0.85, 1.6);
    final extra = math.max(0.0, textScale - 1.0);
    final sceneHeight = _sceneHeightFor(context, maxWidth: maxWidth);

    final metaStripH = (hasWorkout || hasWeight) ? (40.0 + extra * 18.0) : 0.0;
    final dietRowH = showDietAction ? (46.0 + extra * 12.0) : 0.0;
    final tagsRowH = 48.0 + extra * 14.0 + (hasBodyStateHint ? (32.0 + extra * 10.0) : 0.0);

    final marginTop = 6.0;
    return sceneHeight + marginTop + metaStripH + dietRowH + tagsRowH + 12.0;
  }

  String _sceneDateLabel() {
    return formatDayHeading(activeDateKey);
  }

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final sceneSpec = resolveDeltaSceneSpec(
      selectedDate: activeDateKey,
      now: (nowProvider ?? DateTime.now)(),
      isDark: palette.isDark,
      weather: weather,
      hasConfirmedWorkout: rollup.workoutEntry != null,
    );
    final sceneTokens = DeltaSceneTokens.of(
      palette,
      isNightScene: DeltaSceneBackdrop.usesDarkSceneAsset(
        palette.style,
        palette.isDark,
        sceneSpec,
      ),
    );
    final isChestnut = palette.style == DeltaThemeStyle.chestnut;
    final resolved = energy ?? rollup.resolveEnergy(profile);
    final hasMeal = resolved.hasConfirmedMeal;
    final hasUnknownMealEnergy = resolved.hasUnknownMealEnergy;
    final effectiveBudget = resolved.effectiveBudgetKcal;
    final remaining = resolved.remainingKcal;
    final rawRatio = hasMeal &&
            !hasUnknownMealEnergy &&
            effectiveBudget != null &&
            effectiveBudget > 0
        ? (resolved.intakeKcal / effectiveBudget)
        : null;
    final ringProgress = (rawRatio ?? 0.0).clamp(0.0, 1.0);
    final pctLabel = rawRatio == null ? '—' : '${(rawRatio * 100).round()}%';
    final isOver = remaining != null && remaining < 0;

    final bonus = resolved.exerciseBonusKcal;
    final intakeText = !hasMeal
        ? '尚无饮食记录'
        : hasUnknownMealEnergy
            ? '已记小计 ${formatCommaInt(resolved.intakeKcal)} kcal · 热量待补充'
            : '摄入 ${formatCommaInt(resolved.intakeKcal)} kcal';
    final budgetText = effectiveBudget == null
        ? '有效预算待确认'
        : '有效预算 ${formatCommaInt(effectiveBudget)} kcal'
            '${resolved.baseBudgetKcal != null && bonus != null && bonus > 0 ? '（基础 ${formatCommaInt(resolved.baseBudgetKcal!)} + 运动加成 ${formatCommaInt(bonus)}）' : ''}';
    final budgetTooltipMsg = '$budgetText\n$intakeText · 运动 ${formatCommaInt(resolved.workoutKcal)} kcal'
        '${remaining == null ? '\n不计算剩余额度' : '\n按已记内容估算'}'
        '${activeDateKey != today ? '\n按当前预算计算' : ''}';

    final showKcalUnit = hasMeal && !(hasUnknownMealEnergy && resolved.intakeKcal == 0);
    final mainValueStr = !hasMeal
        ? (resolved.hasPendingMeal ? '饮食待确认' : '未记录饮食')
        : hasUnknownMealEnergy && resolved.intakeKcal == 0
            ? '待补充'
            : hasUnknownMealEnergy || remaining == null
                ? formatCommaInt(resolved.intakeKcal)
                : isOver
                    ? '超出 ${formatCommaInt(remaining.abs())}'
                    : formatCommaInt(remaining);

    final statusCaption = !hasMeal
        ? (resolved.hasPendingMeal
            ? '待确认饮食'
            : activeDateKey == today
                ? '尚无饮食记录'
                : '${activeDateKey.substring(5)} 无饮食记录')
        : hasUnknownMealEnergy
            ? '热量待补充'
            : remaining == null
                ? '预算待确认'
                : isOver
                    ? '已超有效预算'
                    : activeDateKey == today
                        ? '今日剩余热量'
                        : '${activeDateKey.substring(5)} 剩余热量';

    final width = MediaQuery.sizeOf(context).width;
    final narrow = width < 350;
    final compactHeader = narrow || pendingAiCount > 0 || activeDateKey != today;

    final isToday = activeDateKey == today;
    final metricLabel = !hasMeal
        ? '饮食状态'
        : hasUnknownMealEnergy || remaining == null
            ? '已记小计'
            : isOver
                ? (narrow ? '超出' : '超出热量')
                : !isToday
                    ? '当日剩余'
                    : (isChestnut ? '今天还剩' : '剩余热量');

    final heroRadius = BorderRadius.circular(palette.cardRadius);
    final sceneHeight = _computeSceneHeight(context);

    final metricWidget = deltaTapTooltip(
      verticalOffset: 34,
      message: budgetTooltipMsg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                isOver ? Icons.warning_amber_rounded : Icons.local_fire_department_rounded,
                size: 16,
                color: isOver ? palette.danger : sceneTokens.flameColor,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  metricLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: sceneTokens.heroInk,
                  ),
                ),
              ),
              if (rawRatio != null) ...[
                SizedBox(width: narrow ? 4 : 8),
                deltaTapTooltip(
                  verticalOffset: 24,
                  message:
                      '已摄入占${activeDateKey == today ? '今日' : '当日'}有效预算的比例\n${formatCommaInt(resolved.intakeKcal)} / ${formatCommaInt(effectiveBudget!)} kcal（${isOver ? '已超 ${formatCommaInt(remaining.abs())}' : '剩余 ${formatCommaInt(remaining!)}'}）',
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: narrow ? 5 : 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: sceneTokens.headerChipBg,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: sceneTokens.headerChipBorder, width: 0.8),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        SizedBox(
                          width: 14,
                          height: 14,
                          child: CustomPaint(
                            painter: _HeroRingPainter(
                              progress: ringProgress,
                              trackColor: sceneTokens.glassDivider,
                              arcColor: isOver ? palette.danger : sceneTokens.flameColor,
                              strokeW: 2.2,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          pctLabel,
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: sceneTokens.heroInk,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  mainValueStr,
                  style: TextStyle(
                    fontSize: !hasMeal ? 25 : (isChestnut ? 38 : 44),
                    height: 1.05,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.9,
                    color: isOver ? palette.danger : sceneTokens.heroDigitColor,
                    fontFeatures: kTabularFigures,
                  ),
                ),
                if (showKcalUnit) ...[
                  const SizedBox(width: 5),
                  Text(
                    'kcal',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: sceneTokens.heroSub,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 2),
          Text(
            statusCaption,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              height: 1.3,
              fontWeight: FontWeight.w500,
              color: sceneTokens.heroSub,
            ),
          ),
        ],
      ),
    );

    final heroMetricArea = isChestnut
        ? Transform.rotate(
            angle: -0.022, // subtle organic tilt matching `delta-2-dual.html`
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(22),
                  topRight: Radius.circular(22),
                  bottomLeft: Radius.circular(22),
                  bottomRight: Radius.circular(8),
                ),
                boxShadow: [
                  BoxShadow(
                    color: sceneTokens.numberBubbleShadow,
                    offset: const Offset(0, 4),
                    blurRadius: 10,
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: const BorderRadius.only(
                  topLeft: Radius.circular(22),
                  topRight: Radius.circular(22),
                  bottomLeft: Radius.circular(22),
                  bottomRight: Radius.circular(8),
                ),
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 10, sigmaY: 10),
                  child: Container(
                    padding: EdgeInsets.symmetric(horizontal: narrow ? 8 : 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: sceneTokens.numberBubbleBg,
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(22),
                        topRight: Radius.circular(22),
                        bottomLeft: Radius.circular(22),
                        bottomRight: Radius.circular(8),
                      ),
                      border: Border.all(color: sceneTokens.numberBubbleBorder, width: 1),
                    ),
                    child: metricWidget,
                  ),
                ),
              ),
            ),
          )
        : metricWidget;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Full-bleed dual-theme scenic hero panel (no white card stamped on top!)
        Container(
          key: const ValueKey('delta-hero-data-card'),
          height: sceneHeight,
          margin: flushTop ? EdgeInsets.zero : const EdgeInsets.fromLTRB(16, 6, 16, 0),
          decoration: BoxDecoration(
            color: palette.card,
            borderRadius: flushTop
                ? BorderRadius.vertical(bottom: Radius.circular(palette.cardRadius))
                : heroRadius,
            border: flushTop ? null : palette.cardBorder,
            boxShadow: palette.cardShadow,
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            children: [
              Positioned.fill(
                child: DeltaSceneBackdrop(
                  style: palette.style,
                  isDark: palette.isDark,
                  compact: narrow,
                  sceneSpec: sceneSpec,
                  animate: true,
                  isVisible: isActiveTab,
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(
                  narrow ? 12 : 18,
                  flushTop ? 10 : 12,
                  narrow ? 12 : 18,
                  14,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // 1. Header integrated into scenery
                    Row(
                      children: [
                        Flexible(
                          child: Semantics(
                            button: true,
                            label: '选择日期，当前${_sceneDateLabel()}',
                            child: InkWell(
                              onTap: onTapDate,
                              borderRadius: BorderRadius.circular(12),
                              child: ConstrainedBox(
                                constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  widthFactor: 1.0,
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 2),
                                    child: FittedBox(
                                      fit: BoxFit.scaleDown,
                                      alignment: Alignment.centerLeft,
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            formatDayHeading(activeDateKey),
                                            maxLines: 1,
                                            softWrap: false,
                                            style: TextStyle(
                                              fontSize: (isToday && !compactHeader) ? 15.5 : 15.0,
                                              fontWeight: FontWeight.w700,
                                              letterSpacing: -0.2,
                                              color: sceneTokens.heroInk,
                                              fontFeatures: kTabularFigures,
                                            ),
                                          ),
                                          const SizedBox(width: 2),
                                          Icon(
                                            Icons.keyboard_arrow_down_rounded,
                                            size: 17,
                                            color: sceneTokens.heroSub,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        if (activeDateKey != today && onBackToToday != null)
                          _headerPill(
                            sceneTokens,
                            label: '回今天',
                            onTap: onBackToToday!,
                          )
                        else if (pendingAiCount > 0)
                          _headerPill(
                            sceneTokens,
                            label: '$pendingAiCount 待整理',
                            dotColor: palette.amberAccent,
                          ),
                        if (weather != null || solarTerm != null) ...[
                          const SizedBox(width: 4),
                          Flexible(
                            fit: FlexFit.loose,
                            child: _weatherBadge(sceneTokens, palette, compact: compactHeader),
                          ),
                        ],
                        if (onOpenSearch != null) ...[
                          _headerIconBtn(
                            sceneTokens,
                            icon: Icons.search_rounded,
                            tooltip: '搜索',
                            onTap: onOpenSearch!,
                          ),
                        ],
                        if (onOpenAppearance != null) ...[
                          _headerIconBtn(
                            sceneTokens,
                            icon: Icons.palette_outlined,
                            tooltip: '外观与主题',
                            onTap: onOpenAppearance!,
                          ),
                        ],
                      ],
                    ),

                    const Spacer(),

                    // 2. Hero metric area on left, leaving right open for mountain/Xiao Li!
                    FractionallySizedBox(
                      widthFactor: isChestnut
                          ? (narrow ? 0.56 : 0.54)
                          : (narrow ? 0.62 : 0.58),
                      alignment: Alignment.centerLeft,
                      child: heroMetricArea,
                    ),

                    const SizedBox(height: 12),

                    // 3. Frosted 3-column budget strip anchored at bottom of scene
                    DeltaBudgetStrip(
                      dateKey: activeDateKey,
                      energy: resolved,
                      sceneTokens: sceneTokens,
                      keyPrefix: 'full',
                      tooltipMessage: budgetTooltipMsg,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),

        // Compact secondary meta row BELOW the scenery (workout, weight, diet close, tags)
        if (rollup.workoutEntry != null || displayWeight != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 0),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  if (rollup.workoutEntry != null)
                    ConstrainedBox(
                      constraints: BoxConstraints(maxWidth: width - 32),
                      child: RouteMicroStrip(
                        rollup: rollup,
                        embedded: true,
                        isToday: isToday,
                      ),
                    ),
                  if (rollup.workoutEntry != null && displayWeight != null)
                    const SizedBox(width: 8),
                  if (displayWeight != null)
                    Container(
                      constraints: const BoxConstraints(minHeight: 32),
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                      decoration: BoxDecoration(
                        color: palette.fill,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.monitor_weight_outlined,
                            size: 13.5,
                            color: palette.indigoAccent,
                          ),
                          const SizedBox(width: 6),
                          Text(
                            formatWeight(displayWeight!),
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: palette.ink,
                              fontFeatures: kTabularFigures,
                            ),
                          ),
                          if (displayDelta != null) ...[
                            const SizedBox(width: 5),
                            Text(
                              '${displayDelta! <= 0 ? '↓' : '↑'}${formatWeightDeltaNum(displayDelta!)} $weightUnitLabel',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: weightDeltaColor(displayDelta!),
                                fontFeatures: kTabularFigures,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
              ),
            ),
          ),

        if (onCloseDietDay != null || onReopenDietDay != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
            child: Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3.5),
                  decoration: BoxDecoration(
                    color: resolved.isClosed
                        ? palette.emeraldAccent.withValues(alpha: 0.14)
                        : palette.fill,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    resolved.dietStatus.label,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: resolved.isClosed ? palette.emeraldAccent : palette.sub,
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
                      style: TextStyle(fontSize: 11.5, color: palette.amberAccent),
                    ),
                  ),
                ] else
                  const Spacer(),
                if (resolved.canCloseDiet && onCloseDietDay != null)
                  TextButton(
                    key: ValueKey('close-diet-$activeDateKey'),
                    onPressed: onCloseDietDay,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(44, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      tapTargetSize: MaterialTapTargetSize.padded,
                    ),
                    child: Text(
                      isToday ? '今天就这些了' : '确认当日记录完整',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: palette.accent,
                      ),
                    ),
                  )
                else if (resolved.isClosed && onReopenDietDay != null)
                  TextButton(
                    key: ValueKey('reopen-diet-$activeDateKey'),
                    onPressed: onReopenDietDay,
                    style: TextButton.styleFrom(
                      minimumSize: const Size(44, 44),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      tapTargetSize: MaterialTapTargetSize.padded,
                    ),
                    child: Text(
                      '重新打开',
                      style: TextStyle(fontSize: 12, color: palette.sub),
                    ),
                  ),
              ],
            ),
          ),

        // Body-state strip with semantic icons, 44dp hit targets, and contextual hint
        DeltaBodyStateStrip(
          dayTags: dayTags,
          tagOptions: tagOptions,
          hasHighSodiumMeal: rollup.hasHighSodiumMeal,
          isToday: isToday,
          onToggleTag: onToggleTag,
          onManageTags: onManageTags,
        ),
      ],
    );
  }

  double _computeSceneHeight(BuildContext context) {
    return _sceneHeightFor(context);
  }

  Widget _weatherBadge(
    DeltaSceneTokens sceneTokens,
    DeltaPalette palette, {
    bool compact = false,
  }) {
    final pill = ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            color: sceneTokens.headerChipBg,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: sceneTokens.headerChipBorder, width: 0.9),
          ),
          child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (weather != null) ...[
              Icon(
                weatherIconFor(weather!.condition, weather!.label),
                size: 13,
                color: palette.isDark ? const Color(0xFFFFD782) : const Color(0xFFB56B17),
              ),
              const SizedBox(width: 3),
              Text(
                compact && weather!.tempCurrent != null
                    ? '${weather!.tempCurrent}°'
                    : weather!.displayText,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: sceneTokens.heroInk,
                  fontFeatures: kTabularFigures,
                ),
              ),
            ],
            if (weather != null && solarTerm != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text('·', style: TextStyle(fontSize: 11, color: sceneTokens.heroSub)),
              ),
            if (solarTerm != null)
              Text(
                solarTerm!.name,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: palette.accent,
                ),
              ),
          ],
        ),
      ),
        ),
      ),
    );
    return GestureDetector(
      onTap: weather != null ? onTapWeather : null,
      behavior: HitTestBehavior.opaque,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        child: Center(
          widthFactor: 1.0,
          child: pill,
        ),
      ),
    );
  }

  Widget _headerPill(
    DeltaSceneTokens sceneTokens, {
    required String label,
    Color? dotColor,
    VoidCallback? onTap,
  }) {
    final pill = ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            color: sceneTokens.headerChipBg,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: sceneTokens.headerChipBorder, width: 0.9),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (dotColor != null) ...[
                Container(
                  width: 6,
                  height: 6,
                  decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
                ),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: sceneTokens.heroInk,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (onTap == null) return pill;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
        child: Center(
          widthFactor: 1.0,
          child: pill,
        ),
      ),
    );
  }

  Widget _headerIconBtn(
    DeltaSceneTokens sceneTokens, {
    required IconData icon,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          customBorder: const CircleBorder(),
          child: SizedBox(
            width: 44,
            height: 44,
            child: Center(
              child: ClipOval(
                child: BackdropFilter(
                  filter: ImageFilter.blur(sigmaX: 8, sigmaY: 8),
                  child: Container(
                    width: 34,
                    height: 34,
                    decoration: BoxDecoration(
                      color: sceneTokens.headerChipBg,
                      shape: BoxShape.circle,
                      border: Border.all(color: sceneTokens.headerChipBorder, width: 0.9),
                    ),
                    alignment: Alignment.center,
                    child: Icon(icon, size: 17, color: sceneTokens.heroInk),
                  ),
                ),
              ),
            ),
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
  final double strokeW;

  _HeroRingPainter({
    required this.progress,
    required this.trackColor,
    required this.arcColor,
    this.strokeW = 6.0,
  });

  @override
  void paint(Canvas canvas, Size size) {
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
      oldDelegate.arcColor != arcColor ||
      oldDelegate.strokeW != strokeW;
}
