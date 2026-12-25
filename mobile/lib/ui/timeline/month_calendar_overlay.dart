import 'package:flutter/material.dart';
import '../../data/solar_terms.dart';
import '../../models/delta_models.dart';
import '../widgets/shared_widgets.dart';
import 'timeline_models.dart';
import 'weather_sheet.dart';

Future<void> showMonthCalendarSheet({
  required BuildContext context,
  required DateTime initialMonth,
  required Map<String, DayRollup> rollups,
  required Map<String, DailyWeather> dailyWeather,
  required String initialSelectedDate,
  required String today,
  UserProfile profile = const UserProfile(),
  required ValueChanged<DateTime> onChangeCalendarMonth,
  required ValueChanged<String> onSelectDate,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: kCanvas,
    barrierColor: Colors.black.withValues(alpha: 0.32),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    clipBehavior: Clip.antiAlias,
    builder: (sheetCtx) => _MonthCalendarSheetBody(
      initialMonth: initialMonth,
      rollups: rollups,
      dailyWeather: dailyWeather,
      initialSelectedDate: initialSelectedDate,
      today: today,
      profile: profile,
      onChangeCalendarMonth: onChangeCalendarMonth,
      onSelectDate: onSelectDate,
    ),
  );
}

class _MonthCalendarSheetBody extends StatefulWidget {
  final DateTime initialMonth;
  final Map<String, DayRollup> rollups;
  final Map<String, DailyWeather> dailyWeather;
  final String initialSelectedDate;
  final String today;
  final UserProfile profile;
  final ValueChanged<DateTime> onChangeCalendarMonth;
  final ValueChanged<String> onSelectDate;

  const _MonthCalendarSheetBody({
    required this.initialMonth,
    required this.rollups,
    required this.dailyWeather,
    required this.initialSelectedDate,
    required this.today,
    required this.profile,
    required this.onChangeCalendarMonth,
    required this.onSelectDate,
  });

  @override
  State<_MonthCalendarSheetBody> createState() => _MonthCalendarSheetBodyState();
}

class _MonthCalendarSheetBodyState extends State<_MonthCalendarSheetBody> {
  late PageController _pageCtrl;
  late DateTime _month;
  late String _selectedDate;
  bool _syncingPage = false;
  int _syncToken = 0;

  int _monthIndex(int year, int month) {
    final idx = (year - 2020) * 12 + (month - 1);
    return idx < 0 ? 0 : idx;
  }

  DateTime _monthFromIndex(int index) {
    final y = 2020 + (index ~/ 12);
    final m = (index % 12) + 1;
    return DateTime(y, m);
  }

  @override
  void initState() {
    super.initState();
    _month = DateTime(widget.initialMonth.year, widget.initialMonth.month);
    _selectedDate = widget.initialSelectedDate;
    _pageCtrl = PageController(initialPage: _monthIndex(_month.year, _month.month));
  }

  @override
  void dispose() {
    _pageCtrl.dispose();
    super.dispose();
  }

  void _changeMonth(DateTime nextMonth) {
    final targetIdx = _monthIndex(nextMonth.year, nextMonth.month);
    setState(() => _month = DateTime(nextMonth.year, nextMonth.month));
    widget.onChangeCalendarMonth(_month);
    if (_pageCtrl.hasClients && (_pageCtrl.page?.round() ?? targetIdx) != targetIdx) {
      final token = ++_syncToken;
      _syncingPage = true;
      _pageCtrl
          .animateToPage(
            targetIdx,
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
          )
          .whenComplete(() {
        if (token == _syncToken) _syncingPage = false;
      });
    }
  }

  void _selectDate(String dateKey) {
    setState(() {
      _selectedDate = dateKey;
      final parsed = DateTime.tryParse(dateKey);
      if (parsed != null) {
        _month = DateTime(parsed.year, parsed.month);
      }
    });
    widget.onSelectDate(dateKey);
  }

  @override
  Widget build(BuildContext context) {
    final todayParsed = DateTime.tryParse(widget.today) ?? DateTime.now();
    final activeDateKey = _selectedDate;
    final activeRollup = widget.rollups[activeDateKey] ?? const DayRollup();
    final activeEnergy = activeRollup.resolveEnergy(widget.profile);

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.85,
      ),
      child: SingleChildScrollView(
        child: MonthCalendarOverlay(
          controller: _pageCtrl,
          calendarMonth: _month,
          maxMonthIndex: _monthIndex(todayParsed.year, todayParsed.month),
          currentMonthIndex: _monthIndex(_month.year, _month.month),
          monthFromIndex: _monthFromIndex,
          rollups: widget.rollups,
          dailyWeather: widget.dailyWeather,
          selectedDate: _selectedDate,
          activeDateKey: activeDateKey,
          activeRollup: activeRollup,
          activeEnergy: activeEnergy,
          today: widget.today,
          onChangeCalendarMonth: _changeMonth,
          onMonthPageChanged: (pageIdx) {
            if (_syncingPage) return;
            final nextM = _monthFromIndex(pageIdx);
            if (nextM.year != _month.year || nextM.month != _month.month) {
              setState(() => _month = nextM);
              widget.onChangeCalendarMonth(nextM);
            }
          },
          onSelectDate: _selectDate,
          onClose: () => Navigator.of(context).pop(),
        ),
      ),
    );
  }
}

class MonthCalendarOverlay extends StatelessWidget {
  final PageController controller;
  final DateTime calendarMonth;
  final int maxMonthIndex;
  final int currentMonthIndex;
  final DateTime Function(int index) monthFromIndex;
  final Map<String, DayRollup> rollups;
  final Map<String, DailyWeather> dailyWeather;
  final String selectedDate;
  final String activeDateKey;
  final DayRollup activeRollup;
  final DailyEnergySummary activeEnergy;
  final String today;
  final ValueChanged<DateTime> onChangeCalendarMonth;
  final ValueChanged<int> onMonthPageChanged;
  final ValueChanged<String> onSelectDate;
  final VoidCallback onClose;

  const MonthCalendarOverlay({
    super.key,
    required this.controller,
    required this.calendarMonth,
    required this.maxMonthIndex,
    required this.currentMonthIndex,
    required this.monthFromIndex,
    required this.rollups,
    this.dailyWeather = const {},
    required this.selectedDate,
    required this.activeDateKey,
    required this.activeRollup,
    required this.activeEnergy,
    required this.today,
    required this.onChangeCalendarMonth,
    required this.onMonthPageChanged,
    required this.onSelectDate,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final year = calendarMonth.year;
    final month = calendarMonth.month;
    final atMaxMonth = currentMonthIndex >= maxMonthIndex;
    const double fixedGridHeight = 382.0;

    final hasPreviewContent = activeRollup.workoutEntry != null ||
        activeRollup.weightJin != null ||
        activeRollup.intakeKcal > 0 ||
        activeRollup.entryCount > 0;
    final energyLine = !activeEnergy.hasConfirmedMeal
        ? '尚未记录饮食 · 消耗 ${formatCommaInt(activeEnergy.workoutKcal)} kcal'
        : activeEnergy.hasUnknownMealEnergy
            ? '已记小计 ${formatCommaInt(activeEnergy.intakeKcal)} kcal · 热量待补充（不计算剩余） · 消耗 ${formatCommaInt(activeEnergy.workoutKcal)} kcal'
            : activeEnergy.remainingKcal == null
                ? '已记小计 ${formatCommaInt(activeEnergy.intakeKcal)} kcal · 预算待确认（不计算剩余） · 消耗 ${formatCommaInt(activeEnergy.workoutKcal)} kcal'
                : '已记小计 ${formatCommaInt(activeEnergy.intakeKcal)} kcal · 有效预算 ${formatCommaInt(activeEnergy.effectiveBudgetKcal!)} kcal · '
                    '${activeEnergy.remainingKcal! < 0 ? '超出 ${formatCommaInt(activeEnergy.remainingKcal!.abs())}' : '剩余 ${formatCommaInt(activeEnergy.remainingKcal!)}'} kcal · '
                    '消耗 ${formatCommaInt(activeEnergy.workoutKcal)} kcal';
    final energyNote = activeEnergy.hasConfirmedMeal
        ? '按已记内容估算${activeDateKey != today ? ' · 按当前设置回算' : ''}'
        : (activeDateKey != today ? '按当前设置回算' : '');

    final atMinMonth = currentMonthIndex <= 0;
    return SafeArea(
      top: false,
      child: Container(
        decoration: BoxDecoration(color: kCanvas),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 10),
            Center(
              child: Container(
                width: 36,
                height: 4,
                decoration: BoxDecoration(
                  color: kHairline,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 16, 6),
              child: Row(
                children: [
                  InkWell(
                    onTap: atMinMonth ? null : () => onChangeCalendarMonth(DateTime(year, month - 1)),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Icon(
                        Icons.chevron_left_rounded,
                        size: 20,
                        color: atMinMonth ? kHairline : kSub,
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Text(
                      '$year年$month月',
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: kInk,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                  ),
                  InkWell(
                    onTap: atMaxMonth ? null : () => onChangeCalendarMonth(DateTime(year, month + 1)),
                    borderRadius: BorderRadius.circular(8),
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Icon(
                        Icons.chevron_right_rounded,
                        size: 20,
                        color: atMaxMonth ? kHairline : kSub,
                      ),
                    ),
                  ),
                  const Spacer(),
                  _legendDot(kCobaltAccent, '轨迹'),
                  const SizedBox(width: 10),
                  _legendBar(kCobaltAccent, '消耗'),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
            child: Row(
              children: [
                for (final w in const ['一', '二', '三', '四', '五', '六', '日'])
                  Expanded(
                    child: Center(
                      child: Text(w, style: TextStyle(fontSize: 12, color: kMuted)),
                    ),
                  ),
              ],
            ),
          ),
          SizedBox(
            height: fixedGridHeight,
            child: PageView.builder(
              controller: controller,
              itemCount: maxMonthIndex + 1,
              onPageChanged: onMonthPageChanged,
              itemBuilder: (ctx, pageIdx) {
                final m = monthFromIndex(pageIdx);
                return Align(
                  alignment: Alignment.topCenter,
                  child: _buildMonthGridFor(m.year, m.month),
                );
              },
            ),
          ),
          Container(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: kSurface,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: kHairline),
            ),
            child: hasPreviewContent
                ? Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                      Text(
                                        activeDateKey.substring(5),
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                          color: kInk,
                                          fontFeatures: kTabularFigures,
                                        ),
                                      ),
                                      if (dailyWeather[activeDateKey] != null ||
                                          getSolarTermForIsoDate(activeDateKey) != null) ...[
                                        const SizedBox(width: 8),
                                        if (dailyWeather[activeDateKey] != null) ...[
                                          Icon(
                                            weatherIconFor(
                                              dailyWeather[activeDateKey]!.condition,
                                              dailyWeather[activeDateKey]!.label,
                                            ),
                                            size: 12.5,
                                            color: kMuted,
                                          ),
                                          const SizedBox(width: 3),
                                          Text(
                                            dailyWeather[activeDateKey]!.displayText,
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: kMuted,
                                              fontFeatures: kTabularFigures,
                                            ),
                                          ),
                                        ],
                                        if (getSolarTermForIsoDate(activeDateKey) != null) ...[
                                          if (dailyWeather[activeDateKey] != null)
                                            Text(' · ', style: TextStyle(fontSize: 12, color: kMuted)),
                                          Text(
                                            getSolarTermForIsoDate(activeDateKey)!.name,
                                            style: TextStyle(fontSize: 12, color: kMuted),
                                          ),
                                        ],
                                      ],
                                    if (activeRollup.weightJin != null) ...[
                                      const SizedBox(width: 8),
                                      Text(
                                        formatWeight(activeRollup.weightJin!),
                                        style: TextStyle(
                                          fontSize: 15,
                                          fontWeight: FontWeight.w700,
                                          color: kInk,
                                          fontFeatures: kTabularFigures,
                                        ),
                                      ),
                                    ],
                                    if (activeRollup.weightDelta != null) ...[
                                      const SizedBox(width: 6),
                                      Text(
                                        '${activeRollup.weightDelta! <= 0 ? '↓' : '↑'}${formatWeightDeltaNum(activeRollup.weightDelta!)}',
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          fontFeatures: kTabularFigures,
                                          color: weightDeltaColor(activeRollup.weightDelta!),
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  activeRollup.workoutEntry != null
                                      ? '运动：${activeRollup.workoutEntry!.summary}'
                                      : '当日记录 ${activeRollup.entryCount} 条 · 无运动记录',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontSize: 13, color: kSub),
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  energyLine,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: kMuted,
                                    fontFeatures: kTabularFigures,
                                  ),
                                ),
                                if (energyNote.isNotEmpty) ...[
                                  const SizedBox(height: 2),
                                  Text(
                                    energyNote,
                                    style: TextStyle(fontSize: 11, color: kMuted),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (activeRollup.workoutEntry != null) ...[
                            const SizedBox(width: 10),
                            Container(
                              width: 54,
                              height: 42,
                              decoration: BoxDecoration(
                                color: kCanvas,
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(color: kHairline),
                              ),
                              child: Center(
                                child: WorkoutRouteThumb(
                                  seed: activeRollup.workoutEntry!.id,
                                  width: 40,
                                  height: 26,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 10),
                      Divider(height: 1, color: kHairline),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            '点击日期切换当日明细',
                            style: TextStyle(fontSize: 12, color: kMuted),
                          ),
                          InkWell(
                            onTap: onClose,
                            child: Text(
                              '查看时间线 →',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w500,
                                color: kInk,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  )
                : Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                activeDateKey.substring(5),
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w600,
                                  color: kInk,
                                  fontFeatures: kTabularFigures,
                                ),
                              ),
                              if (dailyWeather[activeDateKey] != null ||
                                  getSolarTermForIsoDate(activeDateKey) != null) ...[
                                const SizedBox(width: 8),
                                if (dailyWeather[activeDateKey] != null) ...[
                                  Icon(
                                    weatherIconFor(
                                      dailyWeather[activeDateKey]!.condition,
                                      dailyWeather[activeDateKey]!.label,
                                    ),
                                    size: 12.5,
                                    color: kMuted,
                                  ),
                                  const SizedBox(width: 3),
                                  Text(
                                    dailyWeather[activeDateKey]!.displayText,
                                    style: TextStyle(
                                      fontSize: 12,
                                      color: kMuted,
                                      fontFeatures: kTabularFigures,
                                    ),
                                  ),
                                ],
                                if (getSolarTermForIsoDate(activeDateKey) != null) ...[
                                  if (dailyWeather[activeDateKey] != null)
                                    Text(' · ', style: TextStyle(fontSize: 12, color: kMuted)),
                                  Text(
                                    getSolarTermForIsoDate(activeDateKey)!.name,
                                    style: TextStyle(fontSize: 12, color: kMuted),
                                  ),
                                ],
                              ],
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '当日暂无体重、饮食或运动记录',
                            style: TextStyle(fontSize: 13, color: kMuted),
                          ),
                        ],
                      ),
                      TextButton(
                        onPressed: onClose,
                        child: Text('收起', style: TextStyle(fontSize: 13, color: kSub)),
                      ),
                    ],
                  ),
          ),
        ],
      ),
    ),
    );
  }

  Widget _buildMonthGridFor(int year, int month) {
    final firstDay = DateTime.utc(year, month, 1);
    final leadingBlanks = firstDay.weekday - 1;
    final daysInMonth = DateTime(year, month + 1, 0).day;
    final todayParsed = DateTime.tryParse(today) ?? DateTime.now();
    final todayUtc = DateTime.utc(todayParsed.year, todayParsed.month, todayParsed.day);

    final cells = <Widget>[];
    for (var i = 0; i < leadingBlanks; i++) {
      cells.add(const SizedBox(height: 58));
    }
    for (var day = 1; day <= daysInMonth; day++) {
      final dt = DateTime.utc(year, month, day);
      final dateKey = fmtIsoDate(dt);
      final r = rollups[dateKey] ?? const DayRollup();
      final isSelected = selectedDate == dateKey;
      final isToday = dateKey == today;
      final isFuture = dt.isAfter(todayUtc);
      final hasWorkout = r.workoutEntry != null;
      final hasAny = r.entryCount > 0;

      cells.add(
        Opacity(
          opacity: isFuture ? 0.30 : 1.0,
          child: InkWell(
            onTap: isFuture ? null : () => onSelectDate(dateKey),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              height: 58,
              margin: const EdgeInsets.all(1.5),
              padding: const EdgeInsets.symmetric(vertical: 5, horizontal: 2),
              decoration: BoxDecoration(
                color: isSelected
                    ? kSelectedBg
                    : isToday
                        ? kSurface
                        : kCanvas,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isSelected
                      ? kSelectedBorder
                      : isToday
                          ? kInk.withValues(alpha: 0.30)
                          : Colors.transparent,
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Stack(
                    alignment: Alignment.center,
                    children: [
                      Center(
                        child: Text(
                          '$day',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            height: 1.0,
                            color: isSelected ? kOnSelected : kInk,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      ),
                      if (hasWorkout || hasAny)
                        Positioned(
                          right: 2,
                          top: 0,
                          child: Container(
                            width: 5,
                            height: 5,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: hasWorkout
                                  ? (isSelected ? kSelectedSubAccent : kCobaltAccent)
                                  : (isSelected ? kOnSelected.withValues(alpha: 0.60) : kMuted),
                            ),
                          ),
                        ),
                    ],
                  ),
                  Text(
                    r.weightJin != null ? formatWeightNum(r.weightJin!) : ' ',
                    style: TextStyle(
                      fontSize: 10.5,
                      height: 1.0,
                      fontWeight: FontWeight.w500,
                      fontFeatures: kTabularFigures,
                      color: r.weightJin == null
                          ? Colors.transparent
                          : isSelected
                              ? kOnSelected.withValues(alpha: 0.92)
                              : kInk,
                    ),
                  ),
                  BurnBarIndicator(burnKcal: r.burnKcal, isSelected: isSelected),
                ],
              ),
            ),
          ),
        ),
      );
    }

    while (cells.length % 7 != 0) {
      cells.add(const SizedBox(height: 58));
    }
    final rows = <Widget>[];
    for (var i = 0; i < cells.length; i += 7) {
      rows.add(
        Row(
          children: [
            for (var j = 0; j < 7; j++) Expanded(child: cells[i + j]),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
      child: Column(mainAxisSize: MainAxisSize.min, children: rows),
    );
  }

  Widget _legendDot(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(width: 6, height: 6, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
        const SizedBox(width: 4),
        Text(label, style: TextStyle(fontSize: 11, color: kMuted)),
      ],
    );
  }

  Widget _legendBar(Color color, String label) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 12,
          height: 3,
          decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(999)),
        ),
        const SizedBox(width: 4),
        Text(label, style: TextStyle(fontSize: 11, color: kMuted)),
      ],
    );
  }
}
