import 'package:flutter/material.dart';
import '../widgets/shared_widgets.dart';
import 'timeline_models.dart';

class WeekCalendarStrip extends StatelessWidget {
  final PageController controller;
  final int itemCount;
  final Map<String, DayRollup> rollups;
  final String selectedDate;
  final String activeDateKey;
  final String today;
  final DateTime Function(int weekIndex) mondayForWeekIndex;
  final ValueChanged<int> onPageChanged;
  final ValueChanged<String> onSelectDate;

  const WeekCalendarStrip({
    super.key,
    required this.controller,
    required this.itemCount,
    required this.rollups,
    required this.selectedDate,
    required this.activeDateKey,
    required this.today,
    required this.mondayForWeekIndex,
    required this.onPageChanged,
    required this.onSelectDate,
  });

  @override
  Widget build(BuildContext context) {
    final todayParsed = DateTime.tryParse(today) ?? DateTime.now();
    final todayUtc = DateTime.utc(todayParsed.year, todayParsed.month, todayParsed.day);
    const weekLabels = ['一', '二', '三', '四', '五', '六', '日'];

    return Container(
      decoration: BoxDecoration(
        color: kCanvas,
        border: Border(bottom: BorderSide(color: kHairline)),
      ),
      child: SizedBox(
        height: 102,
        child: PageView.builder(
          controller: controller,
          itemCount: itemCount,
          onPageChanged: onPageChanged,
          itemBuilder: (ctx, pageIdx) {
            final monday = mondayForWeekIndex(pageIdx);
            return Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
              child: Row(
                children: List.generate(7, (idx) {
                  final dayDt = monday.add(Duration(days: idx));
                  final dateKey = fmtIsoDate(dayDt);
                  final r = rollups[dateKey] ?? const DayRollup();
                  final isSelected = selectedDate == dateKey;
                  final isToday = dateKey == today;
                  final isDisabled = dayDt.isAfter(todayUtc);

                  return Expanded(
                    child: Opacity(
                      opacity: isDisabled ? 0.30 : 1.0,
                      child: InkWell(
                        onTap: isDisabled ? null : () => onSelectDate(dateKey),
                        borderRadius: BorderRadius.circular(12),
                        child: Container(
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? kSelectedBg
                                : isToday
                                    ? kSurface
                                    : Colors.transparent,
                            borderRadius: BorderRadius.circular(12),
                            border: isSelected
                                ? Border.all(color: kSelectedBorder)
                                : null,
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                weekLabels[idx],
                                style: TextStyle(
                                  fontSize: 11,
                                  height: 1.0,
                                  color: isSelected
                                      ? kOnSelected.withValues(alpha: 0.72)
                                      : kMuted,
                                ),
                              ),
                              Text(
                                '${dayDt.day}',
                                style: TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  height: 1.05,
                                  color: isSelected ? kOnSelected : kInk,
                                  fontFeatures: kTabularFigures,
                                ),
                              ),
                              Text(
                                r.weightJin != null ? r.weightJin!.toStringAsFixed(1) : ' ',
                                style: TextStyle(
                                  fontSize: 10.5,
                                  height: 1.0,
                                  fontWeight: FontWeight.w500,
                                  fontFeatures: kTabularFigures,
                                  color: r.weightJin == null
                                      ? Colors.transparent
                                      : isSelected
                                          ? kOnSelected.withValues(alpha: 0.92)
                                          : kSub,
                                ),
                              ),
                              BurnBarIndicator(burnKcal: r.burnKcal, isSelected: isSelected),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }),
              ),
            );
          },
        ),
      ),
    );
  }
}
