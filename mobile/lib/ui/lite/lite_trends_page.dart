import 'dart:math';
import 'package:flutter/material.dart';
import '../../models/delta_models.dart';
import '../../models/voice_persona.dart';
import '../widgets/shared_widgets.dart';
import '../widgets/voice_picker_sheet.dart';

class LiteTrendsPage extends StatefulWidget {
  final TrendsSnapshot trends;
  final List<EntryItem> entries;
  final UserProfile profile;
  final VoiceStyle voiceStyle;
  final ValueChanged<VoiceStyle> onVoiceStyleChanged;
  final VoidCallback onOpenAsk;

  const LiteTrendsPage({
    super.key,
    required this.trends,
    required this.entries,
    required this.profile,
    required this.voiceStyle,
    required this.onVoiceStyleChanged,
    required this.onOpenAsk,
  });

  @override
  State<LiteTrendsPage> createState() => _LiteTrendsPageState();
}

class _LiteTrendsPageState extends State<LiteTrendsPage> {
  int? _focusIdx;

  String _shortMd(String iso) {
    if (iso.length < 10) return iso;
    final mm = int.tryParse(iso.substring(5, 7)) ?? 0;
    final dd = int.tryParse(iso.substring(8, 10)) ?? 0;
    return '$mm月$dd日';
  }

  Future<void> _pickVoice() async {
    final picked = await showVoiceStylePickerSheet(
      context,
      current: widget.voiceStyle,
    );
    if (picked != null && picked != widget.voiceStyle) {
      widget.onVoiceStyleChanged(picked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final persona = VoicePersona(widget.voiceStyle);
    final pts = widget.trends.weightPoints;
    final lossJin = pts.length >= 2
        ? double.parse((pts.last.weightJin - pts.first.weightJin).toStringAsFixed(1))
        : null;

    // 7-day summary for the weekly letter
    final today = DateTime.tryParse(widget.trends.today.date) ?? DateTime.now();
    final cutoff = today.subtract(const Duration(days: 6));
    final recentEntries = widget.entries.where((e) {
      final dt = DateTime.tryParse(e.occurredDate);
      return dt != null && !dt.isBefore(cutoff) && e.status == EntryStatuses.confirmed;
    }).toList();
    final workouts7 = recentEntries.where((e) => e.kind == EntryKinds.workout).toList();
    final km7 = workouts7.fold<double>(0, (s, e) => s + (e.distanceKm ?? 0));
    final highNaDays7 = recentEntries
        .where((e) => e.kind == EntryKinds.meal && e.isHighSodium)
        .map((e) => e.occurredDate)
        .toSet()
        .length;

    // Calm 7-day breath rhythm
    final last7Days = widget.trends.calorieDays.length > 7
        ? widget.trends.calorieDays.sublist(widget.trends.calorieDays.length - 7)
        : widget.trends.calorieDays;
    final calmCount = last7Days.where((d) => d.intakeKcal <= d.budgetKcal).length;

    final activeIdx = pts.isEmpty
        ? null
        : (_focusIdx ?? pts.length - 1).clamp(0, pts.length - 1);
    final activePoint = activeIdx == null ? null : pts[activeIdx];
    final headlineParts = persona.trendHeadlineParts(lossJin: lossJin);

    return ListView(
      padding: const EdgeInsets.fromLTRB(22, 16, 22, 36),
      children: [
        Row(
          children: [
            Text(
              '过去 30 天',
              style: TextStyle(fontSize: 12.5, color: palette.muted),
            ),
            const Spacer(),
            InkWell(
              onTap: _pickVoice,
              borderRadius: BorderRadius.circular(99),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: palette.amberAccent,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      widget.voiceStyle.label,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: palette.sub,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Text.rich(
          TextSpan(
            children: [
              for (final seg in headlineParts)
                TextSpan(
                  text: seg.text,
                  style: TextStyle(
                    color: seg.isBold ? palette.emeraldAccent : palette.ink,
                    fontWeight: seg.isBold ? FontWeight.w700 : FontWeight.w600,
                  ),
                ),
            ],
          ),
          style: const TextStyle(
            fontSize: 25,
            height: 1.38,
            letterSpacing: -0.4,
            fontFeatures: kTabularFigures,
          ),
        ),
        const SizedBox(height: 10),
        Text(
          persona.trendSubline(null),
          style: TextStyle(fontSize: 13.5, height: 1.6, color: palette.sub),
        ),
        const SizedBox(height: 18),

        if (pts.length >= 2) ...[
          GestureDetector(
            onTapDown: (details) => _scrub(details.localPosition.dx, context, pts.length),
            onHorizontalDragUpdate: (details) =>
                _scrub(details.localPosition.dx, context, pts.length),
            child: SizedBox(
              height: 162,
              width: double.infinity,
              child: CustomPaint(
                painter: _CalmWeightPainter(
                  points: pts,
                  targetJin: widget.profile.targetWeightJin,
                  focusIdx: activeIdx ?? pts.length - 1,
                  lineColor: palette.emeraldAccent,
                  dotColor: palette.muted,
                  guideColor: palette.hairline,
                  labelColor: palette.muted,
                ),
              ),
            ),
          ),
          if (activePoint != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    '${_shortMd(activePoint.date)} · 均线 ${formatWeight(activePoint.movingAvg7Jin ?? activePoint.weightJin)}',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: palette.sub,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                  Text(
                    activePoint.bodyTags.isNotEmpty
                        ? activePoint.bodyTags.join(' / ')
                        : '晨重 ${formatWeight(activePoint.weightJin)}',
                    style: TextStyle(
                      fontSize: 12.5,
                      color: palette.muted,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ],
              ),
            ),
        ] else
          Container(
            height: 110,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: palette.surface,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Text(
              '记录满两天晨重后，这里会出现温柔的均线',
              style: TextStyle(fontSize: 13, color: palette.muted),
            ),
          ),

        const SizedBox(height: 28),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              '这一周的呼吸感',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: palette.sub,
              ),
            ),
            if (last7Days.isNotEmpty)
              Text(
                '${last7Days.length} 天里 $calmCount 天很从容',
                style: TextStyle(fontSize: 12, color: palette.muted),
              ),
          ],
        ),
        const SizedBox(height: 14),
        SizedBox(
          height: 68,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              for (final day in last7Days)
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      Container(
                        width: 16,
                        height: (day.intakeKcal / max(1, day.budgetKcal))
                            .clamp(0.18, 1.0) *
                            46,
                        decoration: BoxDecoration(
                          color: day.intakeKcal > day.budgetKcal
                              ? palette.amberAccent.withValues(alpha: 0.78)
                              : palette.cobaltAccent.withValues(alpha: 0.72),
                          borderRadius: BorderRadius.circular(99),
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        _shortDayChar(day.date),
                        style: TextStyle(fontSize: 11, color: palette.muted),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),

        const SizedBox(height: 28),
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            color: palette.surface,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '写给这周的你 · ${widget.voiceStyle.label}版',
                style: TextStyle(
                  fontSize: 11.5,
                  color: palette.muted,
                  letterSpacing: 0.5,
                ),
              ),
              const SizedBox(height: 10),
              Text(
                persona.weeklyLetter(
                  workoutKm7: km7,
                  workoutCount7: workouts7.length,
                  highSodiumDays7: highNaDays7,
                ),
                style: TextStyle(
                  fontSize: 14,
                  height: 1.75,
                  color: palette.ink,
                ),
              ),
              const SizedBox(height: 14),
              InkWell(
                onTap: widget.onOpenAsk,
                borderRadius: BorderRadius.circular(8),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Text(
                    '顺便回一句 ›',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: palette.amberAccent,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  void _scrub(double localX, BuildContext context, int count) {
    if (count <= 1) return;
    final box = context.findRenderObject() as RenderBox?;
    final width = (box?.size.width ?? 340) - 44;
    final usable = max(1.0, width - 20);
    final ratio = ((localX - 10) / usable).clamp(0.0, 1.0);
    final idx = (ratio * (count - 1)).round().clamp(0, count - 1);
    if (idx != _focusIdx) setState(() => _focusIdx = idx);
  }

  String _shortDayChar(String iso) {
    final dt = DateTime.tryParse(iso);
    if (dt == null) return '';
    const chars = ['一', '二', '三', '四', '五', '六', '日'];
    return chars[dt.weekday - 1];
  }
}

class _CalmWeightPainter extends CustomPainter {
  final List<WeightPoint> points;
  final double targetJin;
  final int focusIdx;
  final Color lineColor;
  final Color dotColor;
  final Color guideColor;
  final Color labelColor;

  _CalmWeightPainter({
    required this.points,
    required this.targetJin,
    required this.focusIdx,
    required this.lineColor,
    required this.dotColor,
    required this.guideColor,
    required this.labelColor,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (points.length < 2) return;
    const padX = 10.0;
    const padY = 18.0;
    final values = <double>[
      targetJin,
      for (final p in points) p.weightJin,
      for (final p in points) p.movingAvg7Jin ?? p.weightJin,
    ];
    final minV = values.reduce(min) - 0.8;
    final maxV = values.reduce(max) + 0.8;
    final span = max(1.0, maxV - minV);

    double xOf(int i) => padX + (i / (points.length - 1)) * (size.width - padX * 2);
    double yOf(double v) => padY + (1 - (v - minV) / span) * (size.height - padY * 2);

    // Dashed target line
    final targetY = yOf(targetJin);
    final dashPaint = Paint()
      ..color = guideColor
      ..strokeWidth = 1.2;
    for (double x = padX; x < size.width - padX; x += 8) {
      canvas.drawLine(Offset(x, targetY), Offset(min(x + 4, size.width - padX), targetY), dashPaint);
    }
    final tp = TextPainter(
      text: TextSpan(
        text: '目标 ${formatWeight(targetJin)}',
        style: TextStyle(fontSize: 10.5, color: labelColor, fontFeatures: kTabularFigures),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(size.width - padX - tp.width, targetY - tp.height - 4));

    // Smooth MA line & subtle fill
    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final y = yOf(points[i].movingAvg7Jin ?? points[i].weightJin);
      if (i == 0) {
        path.moveTo(xOf(i), y);
      } else {
        path.lineTo(xOf(i), y);
      }
    }
    final area = Path.from(path)
      ..lineTo(xOf(points.length - 1), size.height - padY)
      ..lineTo(xOf(0), size.height - padY)
      ..close();
    canvas.drawPath(
      area,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [lineColor.withValues(alpha: 0.20), lineColor.withValues(alpha: 0.0)],
        ).createShader(Rect.fromLTWH(0, padY, size.width, size.height - padY)),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = lineColor
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.6
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round,
    );

    // Subtle raw weight dots
    for (var i = 0; i < points.length; i++) {
      final active = i == focusIdx;
      canvas.drawCircle(
        Offset(xOf(i), yOf(points[i].weightJin)),
        active ? 4.8 : 2.3,
        Paint()..color = active ? lineColor : dotColor.withValues(alpha: 0.35),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _CalmWeightPainter oldDelegate) =>
      oldDelegate.points != points ||
      oldDelegate.focusIdx != focusIdx ||
      oldDelegate.targetJin != targetJin ||
      oldDelegate.lineColor != lineColor;
}
