import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../models/delta_models.dart';
import 'delta_scene_backdrop.dart';
import 'shared_widgets.dart';

/// Coordinates displayed vs. user-requested trend window across async switches
/// and background refreshes so out-of-order responses never revert the latest intent
/// and failures never leave `(displayedWindowDays, snapshot)` mismatched.
class TrendWindowCoordinator {
  int _displayedWindowDays;
  int? _requestedWindowDays;
  int _seq = 0;
  TrendsSnapshot? _snapshot;
  bool _loading = false;

  TrendWindowCoordinator({int initialWindowDays = 30})
      : _displayedWindowDays = initialWindowDays;

  int get displayedWindowDays => _displayedWindowDays;
  int? get requestedWindowDays => _requestedWindowDays;
  int get activeTargetWindowDays => _requestedWindowDays ?? _displayedWindowDays;
  TrendsSnapshot? get snapshot => _snapshot;
  bool get isLoading => _loading;

  /// Begins a user-requested window change.
  /// Returns `null` only when idle and already displaying `days`.
  ({int reqId, int days})? beginWindowChange(int days) {
    if (!_loading && _displayedWindowDays == days && _requestedWindowDays == null) {
      return null;
    }
    _requestedWindowDays = days;
    _loading = true;
    return (reqId: ++_seq, days: days);
  }

  /// Begins a mutation/domain refresh using the user's latest requested window.
  ({int reqId, int days}) beginRefresh() {
    final days = activeTargetWindowDays;
    return (reqId: ++_seq, days: days);
  }

  /// Commits a successful fetch only if `reqId` matches the latest request.
  bool completeSuccess({
    required int reqId,
    required int days,
    required TrendsSnapshot fresh,
  }) {
    if (reqId != _seq) return false;
    _displayedWindowDays = days;
    _snapshot = fresh;
    _requestedWindowDays = null;
    _loading = false;
    return true;
  }

  /// Clears loading on failure only for the latest request, keeping prior snapshot intact.
  bool completeFailure({required int reqId}) {
    if (reqId != _seq) return false;
    _requestedWindowDays = null;
    _loading = false;
    return true;
  }
}

/// Shared geometry and coordinate mapping for the dual-theme weight chart.
/// Single source of truth used by BOTH painting and tap/drag hit-testing so
/// margins, calendar-day X spacing, Y scaling, and single-point centering never drift.
@immutable
class DeltaWeightChartGeometry {
  final List<WeightPoint> points;
  final double? confirmedTargetJin;
  final Size size;
  final bool useKg;

  static const double padL = 38.0;
  static const double padR = 14.0;
  static const double padT = 16.0;
  static const double padB = 18.0;

  late final List<int> _utcDays;
  late final int minDay;
  late final int maxDay;
  late final int spanDays;
  late final double step;
  late final double minVal;
  late final double maxVal;
  late final List<double> yTicks;

  DeltaWeightChartGeometry({
    required this.points,
    required this.confirmedTargetJin,
    required this.size,
    required this.useKg,
  }) {
    _utcDays = [for (final p in points) _parseUtcEpochDay(p.date)];
    if (_utcDays.isEmpty) {
      minDay = 0;
      maxDay = 0;
      spanDays = 1;
    } else {
      minDay = _utcDays.reduce(math.min);
      maxDay = _utcDays.reduce(math.max);
      spanDays = math.max(1, maxDay - minDay);
    }

    final vals = <double>[
      if (confirmedTargetJin != null && confirmedTargetJin! > 0)
        _display(confirmedTargetJin!),
      for (final p in points) _display(p.weightJin),
      for (final p in points)
        if (p.movingAvg7Jin != null) _display(p.movingAvg7Jin!),
    ];
    if (vals.isEmpty) {
      step = 1.0;
      minVal = 60.0;
      maxVal = 62.0;
      yTicks = const [60.0, 61.0, 62.0];
      return;
    }

    final rawMin = vals.reduce(math.min);
    final rawMax = vals.reduce(math.max);
    // Constant-value guard: prevent zero span / division by zero.
    final effectiveMin = (rawMax - rawMin).abs() < 1e-6 ? rawMin - 0.5 : rawMin;
    final effectiveMax = (rawMax - rawMin).abs() < 1e-6 ? rawMax + 0.5 : rawMax;
    final rawRange = math.max(0.8, effectiveMax - effectiveMin);

    // 1-2-2.5-5 × 10^k nice step generator scaling cleanly for ANY range (e.g. 180 vs 120),
    // targeting 3–6 evenly spaced readable Y-axis ticks (keeps half-steps & kg precision).
    var chosen = _selectNiceStep(effectiveMin, effectiveMax, rawRange);
    step = chosen;
    minVal = (effectiveMin / step).floor() * step;
    maxVal = math.max(minVal + step * 2, (effectiveMax / step).ceil() * step);

    final ticks = <double>[];
    for (var v = minVal; v <= maxVal + 1e-6; v += step) {
      ticks.add(v);
    }
    yTicks = ticks;
  }

  static double _selectNiceStep(double loRaw, double hiRaw, double rawRange) {
    final baseSteps = <double>[0.5, 1.0, 2.0, 2.5, 5.0];
    var scale = 1.0;
    for (var pow = 0; pow < 5; pow++) {
      for (final b in baseSteps) {
        final candidate = pow == 0 ? b : b * scale;
        if (pow > 0 && candidate <= 5.0) continue;
        final lo = (loRaw / candidate).floor() * candidate;
        final hi = (hiRaw / candidate).ceil() * candidate;
        final intervals = ((hi - lo) / candidate).round();
        if (intervals >= 2 && intervals <= 5) {
          return candidate;
        }
      }
      scale *= 10.0;
    }
    return math.max(1.0, (rawRange / 4.0).ceilToDouble());
  }

  double get plotWidth => math.max(1.0, size.width - padL - padR);
  double get plotHeight => math.max(1.0, size.height - padT - padB);
  double get ySpan => math.max(step, maxVal - minVal);

  double _display(double jin) => useKg ? jin * 0.5 : jin;

  /// X coordinate proportional to **local calendar day**, never point index.
  /// For days 1, 2, 10 → offsets 0, 1, 9 → adjacent distances have exact ratio 1:8.
  double xOfIndex(int index) {
    if (points.length <= 1 || maxDay == minDay) {
      return padL + plotWidth / 2;
    }
    final offset = _utcDays[index] - minDay;
    return padL + (offset / spanDays) * plotWidth;
  }

  double yOfJin(double jin) => yOfDisplay(_display(jin));

  double yOfDisplay(double val) => padT + ((maxVal - val) / ySpan) * plotHeight;

  /// Returns index of the nearest valid weight point along calendar-day X axis.
  int hitTestIndex(double localX) {
    if (points.length <= 1) return 0;
    final clampedX = localX.clamp(padL, padL + plotWidth);
    var bestIdx = 0;
    var bestDist = double.infinity;
    for (var i = 0; i < points.length; i++) {
      final d = (xOfIndex(i) - clampedX).abs();
      if (d < bestDist) {
        bestDist = d;
        bestIdx = i;
      }
    }
    return bestIdx;
  }

  static int _parseUtcEpochDay(String isoDate) {
    if (isoDate.length < 10) return 0;
    final dt = DateTime.tryParse('${isoDate.substring(0, 10)}T00:00:00Z');
    if (dt == null) return 0;
    return dt.millisecondsSinceEpoch ~/ Duration.millisecondsPerDay;
  }

  static int dayDistance(String a, String b) =>
      (_parseUtcEpochDay(a) - _parseUtcEpochDay(b)).abs();
}

/// Resolves the selected weight date key robustly without index drift:
/// - Empty list → `null` (never retain stale readout).
/// - User-selected date still in `points` → keep exact date.
/// - Deleted or slid out of window → nearest valid point by calendar day.
/// - Never selected → follow latest valid point.
String? resolveSelectedWeightDate({
  required List<WeightPoint> points,
  required String? selectedDate,
  required bool userPinned,
}) {
  if (points.isEmpty) return null;
  if (!userPinned || selectedDate == null) return points.last.date;
  for (final p in points) {
    if (p.date == selectedDate) return selectedDate;
  }
  // Nearest calendar day fallback (tie breaks toward the later date).
  var best = points.last;
  var bestDist = DeltaWeightChartGeometry.dayDistance(best.date, selectedDate);
  for (final p in points) {
    final dist = DeltaWeightChartGeometry.dayDistance(p.date, selectedDate);
    if (dist < bestDist || (dist == bestDist && p.date.compareTo(best.date) > 0)) {
      bestDist = dist;
      best = p;
    }
  }
  return best.date;
}

String formatShortMd(String iso) {
  if (iso.length < 10) return iso;
  final mm = int.tryParse(iso.substring(5, 7)) ?? 0;
  final dd = int.tryParse(iso.substring(8, 10)) ?? 0;
  return '$mm月$dd日';
}

String formatSlashMd(String iso) {
  if (iso.length < 10) return iso;
  final mm = int.tryParse(iso.substring(5, 7)) ?? 0;
  final dd = int.tryParse(iso.substring(8, 10)) ?? 0;
  return '$mm/$dd';
}

String formatAxisMd(String iso, {required bool includeYear}) {
  if (iso.length < 10) return iso;
  final yy = iso.substring(2, 4);
  final mm = int.tryParse(iso.substring(5, 7)) ?? 0;
  final dd = int.tryParse(iso.substring(8, 10)) ?? 0;
  return includeYear ? '$yy/$mm/$dd' : '$mm/$dd';
}

/// Compact 112–136px dual-theme scenic banner matching `docs/dual-preview/trends.png`.
/// Reuses `DeltaSceneBackdrop(banner: true)` with zero white card stamped over scenery.
class DeltaTrendsBanner extends StatelessWidget {
  final String? line1;
  final String? line2;

  const DeltaTrendsBanner({
    super.key,
    this.line1,
    this.line2,
  });

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final tokens = DeltaSceneTokens.of(palette);
    final isChestnut = palette.style == DeltaThemeStyle.chestnut;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0).clamp(0.85, 1.55);
    final width = MediaQuery.sizeOf(context).width;
    final narrow = width < 350;
    final baseH = narrow ? 112.0 : 128.0;
    final height = baseH + math.max(0.0, textScale - 1.0) * 32.0;

    final primaryLine = line1 ?? (isChestnut ? '一天一小步，' : '看清节奏，');
    final secondaryLine = line2 ?? (isChestnut ? '慢慢来。' : '不必急着赶路。');

    return Container(
      key: const ValueKey('delta-trends-banner'),
      height: height,
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(palette.cardRadius),
        border: palette.cardBorder,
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
              banner: true,
            ),
          ),
          // Soft readable veil on left side so banner copy stays high contrast in all 4 variants
          Positioned.fill(
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    stops: const [0.0, 0.56, 0.78],
                    colors: isChestnut
                        ? (palette.isDark
                            ? [
                                const Color(0xD438324F),
                                const Color(0x8A38324F),
                                const Color(0x0038324F),
                              ]
                            : [
                                const Color(0xCCFCE9BC),
                                const Color(0x66FCE9BC),
                                const Color(0x00FCE9BC),
                              ])
                        : (palette.isDark
                            ? [
                                const Color(0xCC111E43),
                                const Color(0x70111E43),
                                const Color(0x00111E43),
                              ]
                            : [
                                const Color(0xD4E8F5FF),
                                const Color(0x75E8F5FF),
                                const Color(0x00E8F5FF),
                              ]),
                  ),
                ),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.symmetric(horizontal: narrow ? 16 : 20, vertical: 14),
            child: Align(
              alignment: Alignment.centerLeft,
              child: FractionallySizedBox(
                widthFactor: narrow ? 0.62 : 0.60,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      primaryLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: narrow ? 15.5 : 17.5,
                        height: 1.28,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                        color: tokens.heroInk,
                      ),
                    ),
                    Text(
                      secondaryLine,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: narrow ? 15.5 : 17.5,
                        height: 1.28,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.2,
                        color: tokens.heroInk,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 14天 / 30天 / 90天 / 全部 segmented selector shared by Full & Lite trends pages.
/// Every option keeps a >= 44px touch target height and explicit selected semantics/border.
class DeltaTrendsWindowSelector extends StatelessWidget {
  final int windowDays;
  final ValueChanged<int> onChanged;
  final bool loading;

  const DeltaTrendsWindowSelector({
    super.key,
    required this.windowDays,
    required this.onChanged,
    this.loading = false,
  });

  static const List<(int, String)> options = [
    (14, '14天'),
    (30, '30天'),
    (90, '90天'),
    (3650, '全部'),
  ];

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              for (final opt in options)
                Expanded(
                  child: Semantics(
                    button: true,
                    selected: windowDays == opt.$1,
                    label: '体重趋势区间 ${opt.$2}',
                    child: InkWell(
                      key: ValueKey('trend-window-${opt.$1}'),
                      // Always forward tap to parent so shell coordinators can override
                      // an in-flight switch back to the currently displayed window (R1.1).
                      onTap: () => onChanged(opt.$1),
                      borderRadius: BorderRadius.circular(11),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Container(
                          alignment: Alignment.center,
                          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                          decoration: BoxDecoration(
                            color: windowDays == opt.$1 ? palette.card : Colors.transparent,
                            borderRadius: BorderRadius.circular(11),
                            border: windowDays == opt.$1
                                ? Border.all(
                                    color: palette.accent.withValues(alpha: 0.35),
                                    width: 1,
                                  )
                                : null,
                            boxShadow: windowDays == opt.$1
                                ? [
                                    BoxShadow(
                                      color: Colors.black.withValues(alpha: palette.isDark ? 0.22 : 0.08),
                                      blurRadius: 4,
                                      offset: const Offset(0, 1),
                                    ),
                                  ]
                                : null,
                          ),
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              opt.$2,
                              maxLines: 1,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: windowDays == opt.$1 ? FontWeight.w700 : FontWeight.w500,
                                color: windowDays == opt.$1 ? palette.ink : palette.sub,
                                fontFeatures: kTabularFigures,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        if (windowDays >= 3650 || loading)
          Padding(
            padding: const EdgeInsets.only(top: 5, left: 4),
            child: Row(
              children: [
                if (loading) ...[
                  SizedBox(
                    width: 11,
                    height: 11,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.6,
                      color: palette.accent,
                    ),
                  ),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: Text(
                    loading ? '正在更新区间…' : '最多显示近 3650 天内的记录',
                    style: TextStyle(fontSize: 11.5, color: palette.muted),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}

/// Primary weight trend card matching `docs/dual-preview/trends.png` hierarchy
/// while strictly enforcing calendar-day spacing, target confirmation, and date-key selection.
class DeltaWeightTrendCard extends StatefulWidget {
  final List<WeightPoint> points;
  final String todayDate;
  final String? selectedDate;
  final ValueChanged<String> onSelectDate;
  final UserProfile profile;
  final int windowDays;
  final ValueChanged<int>? onWindowDaysChanged;
  final bool isLoadingWindow;
  final bool showTargetAndDeltaPills;
  final bool compactMode;
  final VoidCallback? onOpenGoal;

  const DeltaWeightTrendCard({
    super.key,
    required this.points,
    required this.todayDate,
    required this.selectedDate,
    required this.onSelectDate,
    required this.profile,
    required this.windowDays,
    this.onWindowDaysChanged,
    this.isLoadingWindow = false,
    this.showTargetAndDeltaPills = true,
    this.compactMode = false,
    this.onOpenGoal,
  });

  @override
  State<DeltaWeightTrendCard> createState() => _DeltaWeightTrendCardState();
}

class _DeltaWeightTrendCardState extends State<DeltaWeightTrendCard> {
  DeltaWeightChartGeometry? _cachedGeom;
  List<WeightPoint>? _cachedPoints;
  double? _cachedTargetJin;
  double? _cachedWidth;
  bool? _cachedUseKg;

  DeltaWeightChartGeometry _geometryFor({
    required List<WeightPoint> points,
    required double? confirmedTargetJin,
    required double width,
    required double height,
    required bool useKg,
  }) {
    final prev = _cachedGeom;
    if (prev != null &&
        identical(_cachedPoints, points) &&
        _cachedTargetJin == confirmedTargetJin &&
        _cachedWidth == width &&
        _cachedUseKg == useKg) {
      return prev;
    }
    final next = DeltaWeightChartGeometry(
      points: points,
      confirmedTargetJin: confirmedTargetJin,
      size: Size(width, height),
      useKg: useKg,
    );
    _cachedGeom = next;
    _cachedPoints = points;
    _cachedTargetJin = confirmedTargetJin;
    _cachedWidth = width;
    _cachedUseKg = useKg;
    return next;
  }

  @override
  Widget build(BuildContext context) {
    final points = widget.points;
    final palette = DeltaPalette.of(context);
    final isChestnut = palette.style == DeltaThemeStyle.chestnut;
    final useKg = isWeightUnitKg;
    final confirmedTargetJin =
        widget.profile.targetWeightConfirmed && widget.profile.targetWeightJin > 0
            ? widget.profile.targetWeightJin
            : null;
    final accentColor = isChestnut ? palette.accent : palette.cobaltAccent;

    final selectedIdx = points.isEmpty
        ? null
        : points.indexWhere((p) => p.date == widget.selectedDate);
    final activeIdx = (selectedIdx == null || selectedIdx < 0)
        ? (points.isEmpty ? null : points.length - 1)
        : selectedIdx;
    final activePoint = activeIdx == null ? null : points[activeIdx];
    final prevPoint =
        (activeIdx != null && activeIdx > 0) ? points[activeIdx - 1] : null;
    final deltaDisplay = (activePoint != null && prevPoint != null)
        ? double.parse(
            jinToDisplayWeight(activePoint.weightJin - prevPoint.weightJin)
                .toStringAsFixed(1),
          )
        : null;
    // R1.2: Always compare target against the SELECTED `activePoint`, never `points.last`.
    final diffFromTargetJin = (confirmedTargetJin != null && activePoint != null)
        ? (activePoint.weightJin - confirmedTargetJin)
        : null;
    final goalReached = diffFromTargetJin != null && diffFromTargetJin <= 0;

    final hasAnyMa = points.any((p) => p.movingAvg7Jin != null);
    final spansYears = points.length >= 2 &&
        points.first.date.length >= 4 &&
        points.last.date.length >= 4 &&
        points.first.date.substring(0, 4) != points.last.date.substring(0, 4);
    final activeDateLabel = activePoint == null
        ? '无记录'
        : activePoint.date == widget.todayDate
            ? '${formatShortMd(activePoint.date)} · 今天'
            : spansYears
                ? '${activePoint.date.substring(0, 4)}年${formatShortMd(activePoint.date)}'
                : formatShortMd(activePoint.date);

    return Container(
      key: const ValueKey('delta-weight-trend-card'),
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(palette.cardRadius),
        border: palette.cardBorder,
        boxShadow: palette.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top row: Title + info tooltip on left, selected date on right
          LayoutBuilder(
            builder: (context, rowConstraints) {
              final scale = MediaQuery.textScalerOf(context).scale(1.0);
              final titleRow = Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '体重趋势',
                    maxLines: 1,
                    style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w700,
                      color: palette.ink,
                    ),
                  ),
                  const SizedBox(width: 4),
                  deltaTapTooltip(
                    message: '横轴按自然日间距排布；观察满 7 天且窗口内至少 3 天记录才展示均线，缺失日不补点不插值。不预测达标日期。',
                    child: SizedBox(
                      width: 28,
                      height: 28,
                      child: Icon(
                        Icons.info_outline_rounded,
                        size: 15,
                        color: palette.muted,
                      ),
                    ),
                  ),
                ],
              );
              final dateLabelWidget = Text(
                activeDateLabel,
                key: const ValueKey('trend-selected-date-label'),
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: palette.sub,
                  fontFeatures: kTabularFigures,
                ),
              );
              if (rowConstraints.maxWidth < 290 || scale >= 1.35) {
                return Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 2,
                  children: [titleRow, dateLabelWidget],
                );
              }
              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [titleRow, dateLabelWidget],
              );
            },
          ),
          const SizedBox(height: 6),

          // Headline reading + unit + optional target badge / delta pill
          if (activePoint != null) ...[
            Semantics(
              label:
                  '选中日期 ${formatShortMd(activePoint.date)}，体重 ${formatWeight(activePoint.weightJin)}'
                  '${activePoint.movingAvg7Jin != null ? '，7日均线 ${formatWeight(activePoint.movingAvg7Jin!)}' : ''}'
                  '，近 7 天记了 ${activePoint.sampleDays} 天',
              child: Wrap(
                spacing: 10,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.end,
                children: [
                  Text.rich(
                    key: const ValueKey('trend-selected-weight-value'),
                    TextSpan(
                      children: [
                        TextSpan(
                          text: formatWeightNum(activePoint.weightJin),
                          style: TextStyle(
                            fontSize: 30,
                            height: 1.05,
                            fontWeight: FontWeight.w700,
                            letterSpacing: -0.6,
                            color: palette.ink,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                        TextSpan(
                          text: ' $weightUnitLabel',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w500,
                            color: palette.sub,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (widget.showTargetAndDeltaPills && deltaDisplay != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: palette.surface,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '较上次 ${deltaDisplay == 0 ? '±0.0' : '${deltaDisplay < 0 ? '↓' : '↑'}${deltaDisplay.abs().toStringAsFixed(1)}'}',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: deltaDisplay == 0
                                ? palette.sub
                                : weightDeltaColor(activePoint.weightJin - prevPoint!.weightJin),
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      ),
                    ),
                  if (widget.showTargetAndDeltaPills && confirmedTargetJin != null && diffFromTargetJin != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 3),
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                        decoration: BoxDecoration(
                          color: goalReached
                              ? palette.positive
                              : palette.positive.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          goalReached
                              ? '已达标'
                              : '还差 ${formatWeight(diffFromTargetJin)}',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: goalReached ? Colors.white : palette.positive,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '${activePoint.sampleDays}/7 天',
                  style: TextStyle(
                    fontSize: 12,
                    color: palette.sub,
                    fontFeatures: kTabularFigures,
                  ),
                ),
                activePoint.movingAvg7Jin != null
                    ? Text(
                        '7日均线 ${formatWeight(activePoint.movingAvg7Jin!)}',
                        style: TextStyle(
                          fontSize: 12,
                          color: palette.ink,
                          fontWeight: FontWeight.w600,
                          fontFeatures: kTabularFigures,
                        ),
                      )
                    : deltaTapTooltip(
                        message: '均线需满 7 个自然日且至少 3 天记录',
                        child: Text(
                          '均线待累积 ⓘ',
                          style: TextStyle(
                            fontSize: 12,
                            color: palette.muted,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      ),
                if (confirmedTargetJin != null)
                  Text(
                    '目标 ${formatWeight(confirmedTargetJin)}',
                    style: TextStyle(
                      fontSize: 12,
                      color: palette.positive,
                      fontFeatures: kTabularFigures,
                    ),
                  )
                else if (widget.onOpenGoal != null)
                  InkWell(
                    key: const ValueKey('trend-open-goal-btn'),
                    onTap: widget.onOpenGoal,
                    borderRadius: BorderRadius.circular(999),
                    child: Container(
                      constraints: const BoxConstraints(minHeight: 32),
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: palette.amberSoftBg,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(color: palette.amberAccent.withValues(alpha: 0.4)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '目标待确认 · 去设置',
                            style: TextStyle(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w600,
                              color: palette.ink,
                            ),
                          ),
                          const SizedBox(width: 2),
                          Icon(
                            Icons.chevron_right_rounded,
                            size: 14,
                            color: palette.ink,
                          ),
                        ],
                      ),
                    ),
                  )
                else
                  Text(
                    '目标待确认',
                    style: TextStyle(fontSize: 12, color: palette.muted),
                  ),
                for (final tag in activePoint.bodyTags)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                    decoration: BoxDecoration(
                      color: palette.surface,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: palette.hairline),
                    ),
                    child: Text(
                      tag,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w500,
                        color: palette.sub,
                      ),
                    ),
                  ),
              ],
            ),
          ] else
            Text(
              '还没有体重记录',
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w600,
                color: palette.muted,
              ),
            ),

          if (widget.onWindowDaysChanged != null) ...[
            const SizedBox(height: 12),
            DeltaTrendsWindowSelector(
              windowDays: widget.windowDays,
              onChanged: widget.onWindowDaysChanged!,
              loading: widget.isLoadingWindow,
            ),
          ],

          const SizedBox(height: 10),
          // Legend
          Wrap(
            spacing: 12,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 7,
                    height: 7,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: palette.card,
                      border: Border.all(color: accentColor, width: 1.8),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Text('晨重', style: TextStyle(fontSize: 11.5, color: palette.muted)),
                ],
              ),
              if (hasAnyMa)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 13,
                      height: 2.5,
                      decoration: BoxDecoration(
                        color: palette.ink,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text('7日均线', style: TextStyle(fontSize: 11.5, color: palette.muted)),
                  ],
                ),
              if (confirmedTargetJin != null)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox(
                      width: 13,
                      height: 2,
                      child: CustomPaint(
                        painter: DeltaHorizontalDashPainter(color: palette.positive),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Text('目标', style: TextStyle(fontSize: 11.5, color: palette.muted)),
                  ],
                ),
            ],
          ),
          const SizedBox(height: 8),

          if (points.isEmpty)
            Container(
              height: 136,
              width: double.infinity,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 18),
              decoration: BoxDecoration(
                color: palette.surface,
                borderRadius: BorderRadius.circular(18),
              ),
              child: Text(
                '点底部「+」记下一次空腹晨重，这里就会按真实日期慢慢连起来。',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, height: 1.5, color: palette.sub),
              ),
            )
          else ...[
            LayoutBuilder(
              builder: (context, constraints) {
                const chartH = 166.0;
                final geom = _geometryFor(
                  points: points,
                  confirmedTargetJin: confirmedTargetJin,
                  width: constraints.maxWidth,
                  height: chartH,
                  useKg: useKg,
                );
                return Column(
                  children: [
                    GestureDetector(
                      key: const ValueKey('delta-weight-chart-gesture'),
                      behavior: HitTestBehavior.opaque,
                      // R1.4: Use `onTapUp` (never `onTapDown`) so vertical scrolling
                      // cancels the tap cleanly without mutating the selected date!
                      onTapUp: (d) {
                        final idx = geom.hitTestIndex(d.localPosition.dx);
                        widget.onSelectDate(points[idx].date);
                      },
                      onHorizontalDragUpdate: (d) {
                        final idx = geom.hitTestIndex(d.localPosition.dx);
                        final targetDate = points[idx].date;
                        if (targetDate != widget.selectedDate) {
                          widget.onSelectDate(targetDate);
                        }
                      },
                      child: SizedBox(
                        width: double.infinity,
                        height: chartH,
                        child: RepaintBoundary(
                          child: CustomPaint(
                            painter: DeltaWeightChartPainter(
                              geometry: geom,
                              selectedIdx: activeIdx!,
                              palette: palette,
                              accentColor: accentColor,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    // R1.7: Axis tick labels aligned EXACTLY to `geom.xOfIndex`
                    _buildAlignedAxisTicks(
                      palette: palette,
                      geometry: geom,
                      spansYears: spansYears,
                    ),
                    const SizedBox(height: 4),
                    _buildDateSteppersAndQuickSelect(
                      palette: palette,
                      accentColor: accentColor,
                      activeIdx: activeIdx,
                      spansYears: spansYears,
                    ),
                  ],
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  /// R1.7 + R2.C: Real X-axis tick labels aligned directly via `geometry.xOfIndex`.
  /// Measures with inherited `DefaultTextStyle`, `TextScaler`, `Directionality`,
  /// and `Locale` so scaled/cross-year labels never clip horizontally or vertically.
  Widget _buildAlignedAxisTicks({
    required DeltaPalette palette,
    required DeltaWeightChartGeometry geometry,
    required bool spansYears,
  }) {
    final pts = geometry.points;
    if (pts.isEmpty) return const SizedBox.shrink();
    final totalW = geometry.size.width;
    final textScaler = MediaQuery.textScalerOf(context);
    final textDirection = Directionality.of(context);
    final locale = Localizations.maybeLocaleOf(context);
    final style = DefaultTextStyle.of(context).style.merge(
          TextStyle(
            fontFamily: kAppFontFamily,
            fontFamilyFallback: kAppFontFallback,
            fontSize: 11,
            color: palette.muted,
            fontFeatures: kTabularFigures,
          ),
        );

    Size measure(String s) {
      final tp = TextPainter(
        text: TextSpan(text: s, style: style),
        textDirection: textDirection,
        textScaler: textScaler,
        locale: locale,
        maxLines: 1,
      )..layout();
      return tp.size;
    }

    if (pts.length == 1) {
      final lbl = formatAxisMd(pts.single.date, includeYear: spansYears);
      final sz = measure(lbl);
      return SizedBox(
        width: totalW,
        height: sz.height + 2.0,
        child: Center(
          child: Text(lbl, style: style, maxLines: 1, softWrap: false),
        ),
      );
    }

    final firstLbl = formatAxisMd(pts.first.date, includeYear: spansYears);
    final lastLbl = formatAxisMd(pts.last.date, includeYear: spansYears);
    final firstSz = measure(firstLbl);
    final lastSz = measure(lastLbl);
    final maxFirstLeft = math.max(0.0, totalW - firstSz.width);
    final maxLastLeft = math.max(0.0, totalW - lastSz.width);
    final firstLeft = (geometry.xOfIndex(0) - firstSz.width / 2)
        .clamp(0.0, maxFirstLeft)
        .toDouble();
    final lastLeft = (geometry.xOfIndex(pts.length - 1) - lastSz.width / 2)
        .clamp(0.0, maxLastLeft)
        .toDouble();
    // Anchor right-clamped label via `right: 0` so sub-pixel rounding never clips!
    final pinLastRight = lastLeft >= maxLastLeft - 0.5;
    final pinFirstLeft = firstLeft <= 0.5;

    var axisH = math.max(firstSz.height, lastSz.height);
    Widget? midWidget;
    if (pts.length >= 3) {
      final midIdx = pts.length ~/ 2;
      final midLbl = formatAxisMd(pts[midIdx].date, includeYear: spansYears);
      final midSz = measure(midLbl);
      final midLeft = (geometry.xOfIndex(midIdx) - midSz.width / 2)
          .clamp(0.0, math.max(0.0, totalW - midSz.width))
          .toDouble();
      const minGap = 10.0;
      final clearLeft = midLeft >= firstLeft + firstSz.width + minGap;
      final clearRight = midLeft + midSz.width + minGap <= lastLeft;
      if (clearLeft && clearRight) {
        axisH = math.max(axisH, midSz.height);
        midWidget = Positioned(
          top: 0,
          left: midLeft,
          child: Text(midLbl, style: style, maxLines: 1, softWrap: false),
        );
      }
    }

    return SizedBox(
      width: totalW,
      height: axisH + 2.0,
      child: Stack(
        children: [
          Positioned(
            top: 0,
            left: pinFirstLeft ? 0.0 : firstLeft,
            child: Text(firstLbl, style: style, maxLines: 1, softWrap: false),
          ),
          ?midWidget,
          pinLastRight
              ? Positioned(
                  top: 0,
                  right: 0.0,
                  child: Text(lastLbl, style: style, maxLines: 1, softWrap: false),
                )
              : Positioned(
                  top: 0,
                  left: lastLeft,
                  child: Text(lastLbl, style: style, maxLines: 1, softWrap: false),
                ),
        ],
      ),
    );
  }

  Widget _buildDateSteppersAndQuickSelect({
    required DeltaPalette palette,
    required Color accentColor,
    required int activeIdx,
    required bool spansYears,
  }) {
    final points = widget.points;
    final activePoint = points[activeIdx];
    final canPrev = activeIdx > 0;
    final canNext = activeIdx < points.length - 1;

    return LayoutBuilder(
      builder: (context, constraints) {
        final textScale = MediaQuery.textScalerOf(context).scale(1.0);
        if (points.length <= 1) return const SizedBox.shrink();

        // Explicit quick-select date buttons (clearly separated from linear axis ticks above!)
        final showPills =
            points.length <= 7 && !widget.compactMode && constraints.maxWidth >= 290 && textScale < 1.3;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showPills) ...[
              Padding(
                padding: const EdgeInsets.only(left: 2, bottom: 2),
                child: Text(
                  '快捷选日',
                  style: TextStyle(fontSize: 10.5, color: palette.muted),
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < points.length; i++)
                    Expanded(
                      child: _datePill(
                        palette: palette,
                        accentColor: accentColor,
                        label: _compactPillLabel(i, spansYears: spansYears),
                        fullDateLabel: formatAxisMd(points[i].date, includeYear: spansYears),
                        selected: i == activeIdx,
                        onTap: () => widget.onSelectDate(points[i].date),
                      ),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 2),
            Row(
              children: [
                Semantics(
                  button: true,
                  enabled: canPrev,
                  label: '查看上一个称重日',
                  child: IconButton(
                    key: const ValueKey('trend-weight-prev'),
                    onPressed: canPrev ? () => widget.onSelectDate(points[activeIdx - 1].date) : null,
                    constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                    iconSize: 20,
                    icon: const Icon(Icons.chevron_left_rounded),
                    color: palette.ink,
                    disabledColor: palette.muted.withValues(alpha: 0.55),
                  ),
                ),
                Expanded(
                  child: Text(
                    '${activeIdx + 1} / ${points.length} · ${formatShortMd(activePoint.date)}',
                    textAlign: TextAlign.center,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12,
                      color: palette.sub,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ),
                Semantics(
                  button: true,
                  enabled: canNext,
                  label: '查看下一个称重日',
                  child: IconButton(
                    key: const ValueKey('trend-weight-next'),
                    onPressed: canNext ? () => widget.onSelectDate(points[activeIdx + 1].date) : null,
                    constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                    iconSize: 20,
                    icon: const Icon(Icons.chevron_right_rounded),
                    color: palette.ink,
                    disabledColor: palette.muted.withValues(alpha: 0.55),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );
  }

  String _compactPillLabel(int index, {required bool spansYears}) {
    final cur = widget.points[index].date;
    if (cur.length < 10) return cur;
    if (index == 0) return formatAxisMd(cur, includeYear: spansYears);
    final prev = widget.points[index - 1].date;
    if (prev.length >= 7 && cur.substring(0, 7) != prev.substring(0, 7)) {
      return formatAxisMd(cur, includeYear: spansYears && cur.substring(0, 4) != prev.substring(0, 4));
    }
    return '${int.tryParse(cur.substring(8, 10)) ?? cur.substring(8, 10)}';
  }

  Widget _datePill({
    required DeltaPalette palette,
    required Color accentColor,
    required String label,
    required String fullDateLabel,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Semantics(
      button: true,
      selected: selected,
      label: '选择日期 $fullDateLabel',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          constraints: const BoxConstraints(minHeight: 44),
          margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
          padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 4),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? palette.tint : Colors.transparent,
            borderRadius: BorderRadius.circular(12),
            border: selected
                ? Border.all(color: accentColor.withValues(alpha: 0.5), width: 1.1)
                : null,
          ),
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: selected ? palette.ink : palette.sub,
                fontFeatures: kTabularFigures,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class DeltaWeightChartPainter extends CustomPainter {
  final DeltaWeightChartGeometry geometry;
  final int selectedIdx;
  final DeltaPalette palette;
  final Color accentColor;

  DeltaWeightChartPainter({
    required this.geometry,
    required this.selectedIdx,
    required this.palette,
    required this.accentColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final pts = geometry.points;
    if (pts.isEmpty) return;

    const padL = DeltaWeightChartGeometry.padL;
    const padR = DeltaWeightChartGeometry.padR;

    final gridPaint = Paint()
      ..color = palette.hairline
      ..strokeWidth = 1;
    final tp = TextPainter(textDirection: TextDirection.ltr);
    final isHalfStep = (geometry.step - geometry.step.round()).abs() > 0.01;

    // 1. Faint dashed horizontal gridlines + crisp Y-axis tick labels
    for (final v in geometry.yTicks) {
      final y = geometry.yOfDisplay(v);
      _drawDashedLine(
        canvas,
        Offset(padL, y),
        Offset(size.width - padR, y),
        gridPaint,
        dash: 3.5,
        gap: 3.5,
      );
      tp.text = TextSpan(
        text: isHalfStep ? v.toStringAsFixed(1) : v.toStringAsFixed(0),
        style: TextStyle(
          fontFamily: kAppFontFamily,
          fontFamilyFallback: kAppFontFallback,
          fontSize: 11,
          color: palette.muted,
          fontFeatures: kTabularFigures,
        ),
      );
      tp.layout();
      tp.paint(canvas, Offset(padL - 8 - tp.width, y - tp.height / 2));
    }

    // 2. Confirmed target dashed line ONLY when confirmed!
    final targetJin = geometry.confirmedTargetJin;
    if (targetJin != null && targetJin > 0) {
      final targetY = geometry.yOfJin(targetJin);
      _drawDashedLine(
        canvas,
        Offset(padL, targetY),
        Offset(size.width - padR, targetY),
        Paint()
          ..color = palette.positive
          ..strokeWidth = 1.25,
        dash: 4.0,
        gap: 3.5,
      );
      final targetLabel = TextPainter(
        textDirection: TextDirection.ltr,
        text: TextSpan(
          text: '目标 ${formatWeight(targetJin)}',
          style: TextStyle(
            fontFamily: kAppFontFamily,
            fontFamilyFallback: kAppFontFallback,
            fontSize: 10.5,
            fontWeight: FontWeight.w600,
            color: palette.positive,
            fontFeatures: kTabularFigures,
          ),
        ),
      )..layout();
      final labelX = size.width - padR - targetLabel.width - 2;
      final placeAbove = targetY > DeltaWeightChartGeometry.padT + targetLabel.height + 4;
      final labelY = placeAbove ? targetY - targetLabel.height - 3 : targetY + 3;
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(labelX - 4, labelY - 1, targetLabel.width + 8, targetLabel.height + 2),
          const Radius.circular(4),
        ),
        Paint()..color = palette.card.withValues(alpha: 0.92),
      );
      targetLabel.paint(canvas, Offset(labelX, labelY));
    }

    // 3. Soft gradient fill under straight polyline (no fake cubic interpolation!)
    if (pts.length >= 2) {
      final rawPath = Path();
      final areaPath = Path();
      final bottomY = size.height - DeltaWeightChartGeometry.padB;
      for (var i = 0; i < pts.length; i++) {
        final pt = Offset(geometry.xOfIndex(i), geometry.yOfJin(pts[i].weightJin));
        if (i == 0) {
          rawPath.moveTo(pt.dx, pt.dy);
          areaPath.moveTo(pt.dx, bottomY);
          areaPath.lineTo(pt.dx, pt.dy);
        } else {
          rawPath.lineTo(pt.dx, pt.dy);
          areaPath.lineTo(pt.dx, pt.dy);
        }
      }
      final lastX = geometry.xOfIndex(pts.length - 1);
      areaPath.lineTo(lastX, bottomY);
      areaPath.close();
      canvas.drawPath(
        areaPath,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              accentColor.withValues(alpha: palette.isDark ? 0.24 : 0.16),
              accentColor.withValues(alpha: 0.0),
            ],
          ).createShader(Rect.fromLTWH(padL, DeltaWeightChartGeometry.padT, geometry.plotWidth, geometry.plotHeight)),
      );
      canvas.drawPath(
        rawPath,
        Paint()
          ..color = accentColor.withValues(alpha: 0.72)
          ..strokeWidth = 1.65
          ..style = PaintingStyle.stroke
          ..strokeCap = StrokeCap.round
          ..strokeJoin = StrokeJoin.round,
      );
    }

    // 4. 7-day moving average line — never substitute raw values when null!
    final maPaint = Paint()
      ..color = palette.ink
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round;
    Offset? prevMa;
    for (var i = 0; i < pts.length; i++) {
      final ma = pts[i].movingAvg7Jin;
      final pt = ma == null ? null : Offset(geometry.xOfIndex(i), geometry.yOfJin(ma));
      if (pt != null) {
        if (prevMa != null) canvas.drawLine(prevMa, pt, maPaint);
        canvas.drawCircle(pt, 2.0, maPaint);
      }
      prevMa = pt;
    }

    // 5. Raw confirmed weight dots with card halo; selected dot clearly enlarged
    final safeSel = selectedIdx.clamp(0, pts.length - 1);
    for (var i = 0; i < pts.length; i++) {
      final pt = Offset(geometry.xOfIndex(i), geometry.yOfJin(pts[i].weightJin));
      final isSel = i == safeSel;
      if (isSel) {
        // Subtle vertical guide anchor for the selected calendar date
        _drawDashedLine(
          canvas,
          Offset(pt.dx, DeltaWeightChartGeometry.padT),
          Offset(pt.dx, size.height - DeltaWeightChartGeometry.padB),
          Paint()
            ..color = accentColor.withValues(alpha: 0.32)
            ..strokeWidth = 1,
          dash: 3,
          gap: 3,
        );
        canvas.drawCircle(pt, 8.5, Paint()..color = accentColor.withValues(alpha: 0.16));
      }
      final r = isSel ? 4.8 : 3.0;
      canvas.drawCircle(pt, r + 1.4, Paint()..color = palette.card);
      canvas.drawCircle(
        pt,
        r,
        Paint()..color = isSel ? accentColor : palette.card,
      );
      if (!isSel) {
        canvas.drawCircle(
          pt,
          r,
          Paint()
            ..color = accentColor
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.6,
        );
      }
    }
  }

  void _drawDashedLine(
    Canvas canvas,
    Offset p1,
    Offset p2,
    Paint paint, {
    double dash = 3.5,
    double gap = 3.0,
  }) {
    final total = (p2 - p1).distance;
    if (total <= 0) return;
    final dir = (p2 - p1) / total;
    var dist = 0.0;
    while (dist < total) {
      final next = math.min(total, dist + dash);
      canvas.drawLine(p1 + dir * dist, p1 + dir * next, paint);
      dist += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant DeltaWeightChartPainter oldDelegate) =>
      oldDelegate.geometry.points != geometry.points ||
      oldDelegate.geometry.confirmedTargetJin != geometry.confirmedTargetJin ||
      oldDelegate.geometry.useKg != geometry.useKg ||
      oldDelegate.geometry.size != geometry.size ||
      oldDelegate.selectedIdx != selectedIdx ||
      oldDelegate.palette.style != palette.style ||
      oldDelegate.palette.isDark != palette.isDark ||
      oldDelegate.accentColor != accentColor;
}

/// Two equal-width rounded summary cards below the weight chart matching `trends.png`.
/// Always reports snapshot-today rolling 7-day metrics (independent of chart window & selected dot!).
class DeltaWeightSummaryPair extends StatelessWidget {
  final double? rollingMean7Jin;
  final WeeklySummary weekly;
  final String todayDate;

  const DeltaWeightSummaryPair({
    super.key,
    required this.rollingMean7Jin,
    required this.weekly,
    required this.todayDate,
  });

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final meanText = rollingMean7Jin == null ? '--' : formatWeightNum(rollingMean7Jin!);
    final delta = weekly.weeklyRateJin ?? weekly.maDeltaJin;
    final deltaLabel = delta == null
        ? '两周各需 ≥3 天才比较'
        : '周均变化 ${delta == 0 ? '±' : delta < 0 ? '↓' : '↑'}${jinToDisplayWeight(delta).abs().toStringAsFixed(2)} $weightUnitLabel';
    final leftCard = _summaryCard(
      palette: palette,
      key: const ValueKey('trend-7d-mean-card'),
      title: '7 日均重',
      subtitle: '截至 ${formatShortMd(todayDate)}',
      value: meanText,
      unit: rollingMean7Jin == null ? '' : weightUnitLabel,
      footnote: rollingMean7Jin == null ? '需满 7 天且 ≥3 天记录' : deltaLabel,
      footnoteColor: delta == null ? palette.muted : weightDeltaColor(delta),
    );
    final rightCard = _summaryCard(
      palette: palette,
      key: const ValueKey('trend-7d-coverage-card'),
      title: '有称重的天数',
      subtitle: '近 7 个自然日',
      value: '${weekly.currentWeightDays}',
      unit: '/ 7 天',
      footnote: weekly.previousWeightDays > 0
          ? '前 7 天 ${weekly.previousWeightDays} / 7 天'
          : '前 7 天暂无记录',
      footnoteColor: palette.muted,
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final scale = MediaQuery.textScalerOf(context).scale(1.0);
        final stack = constraints.maxWidth < 300 || (constraints.maxWidth < 350 && scale >= 1.35);
        if (stack) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              leftCard,
              const SizedBox(height: 10),
              rightCard,
            ],
          );
        }
        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: leftCard),
              const SizedBox(width: 12),
              Expanded(child: rightCard),
            ],
          ),
        );
      },
    );
  }

  Widget _summaryCard({
    required Key key,
    required DeltaPalette palette,
    required String title,
    required String subtitle,
    required String value,
    required String unit,
    required String footnote,
    required Color footnoteColor,
  }) {
    return Container(
      key: key,
      padding: const EdgeInsets.fromLTRB(16, 15, 16, 14),
      decoration: BoxDecoration(
        color: palette.card,
        borderRadius: BorderRadius.circular(palette.cardRadius - 2),
        border: palette.cardBorder,
        boxShadow: palette.cardShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: palette.sub,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: palette.muted),
              ),
            ],
          ),
          const SizedBox(height: 10),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.baseline,
              textBaseline: TextBaseline.alphabetic,
              children: [
                Text(
                  value,
                  style: TextStyle(
                    fontSize: 25,
                    height: 1.05,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.4,
                    color: palette.ink,
                    fontFeatures: kTabularFigures,
                  ),
                ),
                if (unit.isNotEmpty) ...[
                  const SizedBox(width: 4),
                  Text(
                    unit,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w500,
                      color: palette.sub,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 6),
          Text(
            footnote,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: footnoteColor,
              fontFeatures: kTabularFigures,
            ),
          ),
        ],
      ),
    );
  }
}

class DeltaHorizontalDashPainter extends CustomPainter {
  final Color color;

  const DeltaHorizontalDashPainter({required this.color});

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1.2;
    var x = 0.0;
    while (x < size.width) {
      canvas.drawLine(Offset(x, size.height / 2), Offset(math.min(size.width, x + 3), size.height / 2), p);
      x += 6;
    }
  }

  @override
  bool shouldRepaint(covariant DeltaHorizontalDashPainter oldDelegate) =>
      oldDelegate.color != color;
}
