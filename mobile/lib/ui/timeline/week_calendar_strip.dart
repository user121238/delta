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
      color: kCanvas,
      child: SizedBox(
        height: 82,
        child: PageView.builder(
          controller: controller,
          itemCount: itemCount,
          onPageChanged: onPageChanged,
          itemBuilder: (ctx, pageIdx) {
            final monday = mondayForWeekIndex(pageIdx);
            return Padding(
              padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
              child: Row(
                children: List.generate(7, (idx) {
                  final dayDt = monday.add(Duration(days: idx));
                  final dateKey = fmtIsoDate(dayDt);
                  final r = rollups[dateKey] ?? const DayRollup();
                  final isSelected = selectedDate == dateKey;
                  final isToday = dateKey == today;
                  final isDisabled = dayDt.isAfter(todayUtc);
                  final hasEntries = r.entryCount > 0 || r.burnKcal > 0 || r.weightJin != null;

                  return Expanded(
                    child: Opacity(
                      opacity: isDisabled ? 0.35 : 1.0,
                      child: InkWell(
                        onTap: isDisabled ? null : () => onSelectDate(dateKey),
                        borderRadius: BorderRadius.circular(14),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 160),
                          margin: const EdgeInsets.symmetric(horizontal: 2.5),
                          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
                          decoration: BoxDecoration(
                            color: isSelected
                                ? kInk
                                : isToday
                                    ? kSurface.withValues(alpha: 0.72)
                                    : Colors.transparent,
                            borderRadius: BorderRadius.circular(14),
                          ),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                weekLabels[idx],
                                style: TextStyle(
                                  fontSize: 11.5,
                                  height: 1.0,
                                  color: isSelected
                                      ? kOnInk.withValues(alpha: 0.72)
                                      : kMuted,
                                ),
                              ),
                              Text(
                                '${dayDt.day}',
                                style: TextStyle(
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w600,
                                  height: 1.05,
                                  color: isSelected ? kOnInk : kInk,
                                  fontFeatures: kTabularFigures,
                                ),
                              ),
                              Container(
                                width: 5,
                                height: 5,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: !hasEntries
                                      ? Colors.transparent
                                      : isSelected
                                          ? kOnInk
                                          : kAmberAccent,
                                ),
                              ),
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
