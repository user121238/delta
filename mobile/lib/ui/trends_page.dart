import 'dart:math';
import 'package:flutter/material.dart';
import '../../models/delta_models.dart';
import 'widgets/shared_widgets.dart';

class TrendsPage extends StatefulWidget {
  final TrendsSnapshot trends;
  final double targetWeightJin;

  const TrendsPage({
    super.key,
    required this.trends,
    required this.targetWeightJin,
  });

  @override
  State<TrendsPage> createState() => _TrendsPageState();
}

class _TrendsPageState extends State<TrendsPage> {
  int? _selectedWeightIdx;
  String? _selectedCalorieDate;

  @override
  void didUpdateWidget(covariant TrendsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.trends.weightPoints.isNotEmpty) {
      if (_selectedWeightIdx == null ||
          _selectedWeightIdx! >= widget.trends.weightPoints.length) {
        _selectedWeightIdx = widget.trends.weightPoints.length - 1;
      }
    } else {
      _selectedWeightIdx = null;
    }
    if (_selectedCalorieDate == null && widget.trends.calorieDays.isNotEmpty) {
      final active = widget.trends.calorieDays
          .lastWhere(
            (d) => d.intakeKcal > 0 || d.workoutKcal > 0,
            orElse: () => widget.trends.calorieDays.last,
          )
          .date;
      _selectedCalorieDate = active;
    }
  }

  @override
  Widget build(BuildContext context) {
    final today = widget.trends.today;
    final weightPoints = widget.trends.weightPoints;
    final calorieDays = widget.trends.calorieDays;

    final weightIdx = weightPoints.isEmpty
        ? null
        : (_selectedWeightIdx ?? (weightPoints.length - 1))
            .clamp(0, weightPoints.length - 1);
    final activeWeight = weightIdx == null ? null : weightPoints[weightIdx];

    final activeDay = calorieDays.isEmpty
        ? null
        : calorieDays.firstWhere(
            (d) => d.date == _selectedCalorieDate,
            orElse: () => calorieDays.lastWhere(
              (d) => d.intakeKcal > 0 || d.workoutKcal > 0,
              orElse: () => calorieDays.last,
            ),
          );

    return ListView(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 24),
      children: [
        // 今日能量账本
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  const Text(
                    '今日能量账本',
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: kInk),
                  ),
                  Text(today.date, style: const TextStyle(fontSize: 12.5, color: kMuted)),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _metricBox('已确认摄入', '${today.intakeKcal}', 'kcal', kInk),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _metricBox('运动消耗', '${today.workoutKcal}', 'kcal', const Color(0xFF0369A1)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _metricBox(
                      '剩余额度',
                      '${today.remainingKcal}',
                      'kcal',
                      today.remainingKcal < 0
                          ? const Color(0xFFE11D48)
                          : const Color(0xFF047857),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFF4F4F5),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('蛋白质 ${today.proteinG}g',
                        style: const TextStyle(fontSize: 13, color: kInk, fontWeight: FontWeight.w600)),
                    Text('碳水 ${today.carbsG}g',
                        style: const TextStyle(fontSize: 13, color: kInk, fontWeight: FontWeight.w600)),
                    Text('脂肪 ${today.fatG}g',
                        style: const TextStyle(fontSize: 13, color: kInk, fontWeight: FontWeight.w600)),
                  ],
                ),
              ),
              if (today.hasHighSodium) ...[
                const SizedBox(height: 8),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFFFBEB),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Text(
                    '今日含高钠餐食，明早称重若微涨多为储水，注意多喝温水。',
                    style: TextStyle(fontSize: 11, color: Color(0xFF92400E)),
                  ),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 体重趋势
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('体重趋势（斤）',
                            style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: kInk)),
                        SizedBox(height: 2),
                        Text('实线=空腹称重 · 紫虚线=7日移动均线 · 绿线=目标',
                            style: TextStyle(fontSize: 11.5, color: kMuted)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF5F3FF),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '目标 ${widget.targetWeightJin} 斤',
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF6D28D9),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (weightPoints.isEmpty)
                Container(
                  height: 120,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: kBorder),
                  ),
                  child: const Text(
                    '暂无确认的体重记录，记一句“140.2”试试',
                    style: TextStyle(fontSize: 12, color: kMuted),
                  ),
                )
              else ...[
                LayoutBuilder(
                  builder: (ctx, constraints) => GestureDetector(
                    onTapDown: (details) {
                      final idx = _hitTestWeightIndex(
                        details.localPosition.dx,
                        constraints.maxWidth,
                        weightPoints.length,
                      );
                      setState(() => _selectedWeightIdx = idx);
                    },
                    onHorizontalDragUpdate: (details) {
                      final idx = _hitTestWeightIndex(
                        details.localPosition.dx,
                        constraints.maxWidth,
                        weightPoints.length,
                      );
                      setState(() => _selectedWeightIdx = idx);
                    },
                    child: SizedBox(
                      width: double.infinity,
                      height: 150,
                      child: CustomPaint(
                        painter: _WeightChartPainter(
                          points: weightPoints,
                          targetWeightJin: widget.targetWeightJin,
                          selectedIdx: weightIdx!,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(weightPoints.first.date.substring(5),
                        style: const TextStyle(fontSize: 11.5, color: kMuted)),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        '${activeWeight!.date.substring(5)} · ${activeWeight.weightJin} 斤'
                        '${activeWeight.movingAvg7Jin != null ? ' (均 ${activeWeight.movingAvg7Jin})' : ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w600,
                          color: kInk,
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(weightPoints.last.date.substring(5),
                        style: const TextStyle(fontSize: 11.5, color: kMuted)),
                  ],
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 12),

        // 近14日热量节奏
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('近14日热量节奏',
                  style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700, color: kInk)),
              const SizedBox(height: 2),
              const Text('深柱=饮食摄入 · 蓝条=运动消耗（点击查看当日明细）',
                  style: TextStyle(fontSize: 11.5, color: kMuted)),
              const SizedBox(height: 12),
              _buildBarChart(calorieDays, activeDay?.date),
              if (activeDay != null) ...[
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF4F4F5),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        activeDay.date.substring(5),
                        style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: kInk),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          '摄入 ${activeDay.intakeKcal} · 运动 ${activeDay.workoutKcal} · 预算 ${activeDay.budgetKcal} kcal',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: const TextStyle(fontSize: 12, color: kMuted),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  int _hitTestWeightIndex(double dx, double width, int count) {
    if (count <= 1) return 0;
    const padX = 28.0;
    final usable = max(1.0, width - padX * 2);
    final ratio = ((dx - padX) / usable).clamp(0.0, 1.0);
    return (ratio * (count - 1)).round().clamp(0, count - 1);
  }

  Widget _buildBarChart(List<CalorieDay> days, String? selectedDate) {
    if (days.isEmpty) return const SizedBox.shrink();
    var maxVal = 2200;
    for (final d in days) {
      maxVal = max(maxVal, max(d.intakeKcal, d.budgetKcal));
    }

    return SizedBox(
      height: 124,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: days.map((d) {
          final isSel = d.date == selectedDate;
          final intakeH = (d.intakeKcal / maxVal).clamp(0.0, 1.0);
          final burnH = (d.workoutKcal / maxVal).clamp(0.0, 1.0);
          final over = d.intakeKcal > d.budgetKcal + (d.workoutKcal * 0.5).round();

          return Expanded(
            child: InkWell(
              onTap: () => setState(() => _selectedCalorieDate = d.date),
              borderRadius: BorderRadius.circular(6),
              child: Container(
                padding: const EdgeInsets.symmetric(vertical: 2),
                decoration: BoxDecoration(
                  color: isSel ? const Color(0xFFF4F4F5) : Colors.transparent,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Expanded(
                      child: Align(
                        alignment: Alignment.bottomCenter,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Container(
                              width: 7,
                              height: max(d.intakeKcal > 0 ? 5.0 : 2.0, 90.0 * intakeH),
                              decoration: BoxDecoration(
                                color: d.intakeKcal == 0
                                    ? const Color(0xFFE4E4E7)
                                    : over
                                        ? const Color(0xFFF43F5E)
                                        : kInk,
                                borderRadius: const BorderRadius.vertical(top: Radius.circular(2)),
                              ),
                            ),
                            if (d.workoutKcal > 0) ...[
                              const SizedBox(width: 1.5),
                              Container(
                                width: 5,
                                height: max(5.0, 90.0 * burnH),
                                decoration: const BoxDecoration(
                                  color: Color(0xFF0EA5E9),
                                  borderRadius: BorderRadius.vertical(top: Radius.circular(2)),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      d.date.substring(8),
                      style: TextStyle(
                        fontSize: 9.5,
                        fontWeight: isSel ? FontWeight.w700 : FontWeight.w400,
                        color: isSel ? kInk : kMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: kBorder),
      ),
      child: child,
    );
  }

  Widget _metricBox(String label, String value, String unit, Color valColor) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFFAFAFA),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Text(label, style: const TextStyle(fontSize: 12, color: kMuted)),
          const SizedBox(height: 4),
          Text(
            value,
            style: TextStyle(fontSize: 21, fontWeight: FontWeight.w700, color: valColor),
          ),
          Text(unit, style: const TextStyle(fontSize: 11, color: kMuted)),
        ],
      ),
    );
  }
}

class _WeightChartPainter extends CustomPainter {
  final List<WeightPoint> points;
  final double targetWeightJin;
  final int selectedIdx;

  _WeightChartPainter({
    required this.points,
    required this.targetWeightJin,
    required this.selectedIdx,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const padX = 28.0;
    const padY = 14.0;
    final vals = <double>[
      targetWeightJin,
      ...points.map((p) => p.weightJin),
      ...points.where((p) => p.movingAvg7Jin != null).map((p) => p.movingAvg7Jin!),
    ];
    final minVal = (vals.reduce(min) - 0.8).floorToDouble();
    final maxVal = (vals.reduce(max) + 0.8).ceilToDouble();
    final span = max(1.0, maxVal - minVal);

    double xOf(int idx) => points.length == 1
        ? size.width / 2
        : padX + (idx / (points.length - 1)) * (size.width - padX * 2);
    double yOf(double v) =>
        size.height - padY - ((v - minVal) / span) * (size.height - padY * 2);

    final gridPaint = Paint()
      ..color = kBorder
      ..strokeWidth = 1;
    final tp = TextPainter(textDirection: TextDirection.ltr);

    for (final v in [minVal, (minVal + maxVal) / 2, maxVal]) {
      final y = yOf(v);
      canvas.drawLine(Offset(padX, y), Offset(size.width - 8, y), gridPaint);
      tp.text = TextSpan(
        text: v.toStringAsFixed(0),
        style: const TextStyle(fontSize: 9.5, color: kMuted),
      );
      tp.layout();
      tp.paint(canvas, Offset(2, y - tp.height / 2));
    }

    // Target dashed line
    final targetY = yOf(targetWeightJin);
    _drawDashedLine(
      canvas,
      Offset(padX, targetY),
      Offset(size.width - 8, targetY),
      Paint()
        ..color = const Color(0xFF10B981)
        ..strokeWidth = 1.2,
    );

    // Moving average dashed path
    final avgPoints = <Offset>[];
    for (var i = 0; i < points.length; i++) {
      final avg = points[i].movingAvg7Jin;
      if (avg != null) avgPoints.add(Offset(xOf(i), yOf(avg)));
    }
    if (avgPoints.length >= 2) {
      final avgPaint = Paint()
        ..color = const Color(0xFF8B5CF6)
        ..strokeWidth = 1.6
        ..style = PaintingStyle.stroke;
      for (var i = 0; i < avgPoints.length - 1; i++) {
        _drawDashedLine(canvas, avgPoints[i], avgPoints[i + 1], avgPaint);
      }
    }

    // Raw weight solid line
    if (points.length >= 2) {
      final path = Path()..moveTo(xOf(0), yOf(points[0].weightJin));
      for (var i = 1; i < points.length; i++) {
        path.lineTo(xOf(i), yOf(points[i].weightJin));
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = kInk
          ..strokeWidth = 2
          ..style = PaintingStyle.stroke,
      );
    }

    for (var i = 0; i < points.length; i++) {
      final pt = Offset(xOf(i), yOf(points[i].weightJin));
      if (i == selectedIdx) {
        canvas.drawCircle(pt, 7, Paint()..color = kInk.withValues(alpha: 0.14));
      }
      canvas.drawCircle(
        pt,
        i == selectedIdx ? 4.2 : 3.2,
        Paint()..color = kInk,
      );
      canvas.drawCircle(
        pt,
        i == selectedIdx ? 4.2 : 3.2,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.3,
      );
    }
  }

  void _drawDashedLine(Canvas canvas, Offset p1, Offset p2, Paint paint) {
    final total = (p2 - p1).distance;
    if (total <= 0) return;
    final dir = (p2 - p1) / total;
    var dist = 0.0;
    const dash = 4.0;
    const gap = 3.0;
    while (dist < total) {
      final next = min(total, dist + dash);
      canvas.drawLine(p1 + dir * dist, p1 + dir * next, paint);
      dist += dash + gap;
    }
  }

  @override
  bool shouldRepaint(covariant _WeightChartPainter oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.targetWeightJin != targetWeightJin ||
      oldDelegate.selectedIdx != selectedIdx;
}
