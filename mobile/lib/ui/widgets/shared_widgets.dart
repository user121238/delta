import 'package:flutter/material.dart';
import 'package:flutter_markdown_plus/flutter_markdown_plus.dart';
import '../../data/media_store.dart';

const Color kPaper = Color(0xFFF7F7F5);
const Color kInk = Color(0xFF18181B);
const Color kMuted = Color(0xFF71717A);
const Color kBorder = Color(0xFFE4E4E7);

String localTodayIso() => _fmtIso(DateTime.now());

String localOffsetIso(int deltaDays) =>
    _fmtIso(DateTime.now().add(Duration(days: deltaDays)));

String _fmtIso(DateTime dt) =>
    '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';

String formatDayHeading(String isoDate) {
  final today = localTodayIso();
  final yesterday = localOffsetIso(-1);
  if (isoDate.length < 10) return isoDate;
  final mm = int.tryParse(isoDate.substring(5, 7)) ?? 0;
  final dd = int.tryParse(isoDate.substring(8, 10)) ?? 0;
  final short = '$mm月$dd日';
  if (isoDate == today) return '$short · 今天';
  if (isoDate == yesterday) return '$short · 昨天';
  return short;
}

class DateFilterBar extends StatelessWidget {
  final String selectedDate;
  final ValueChanged<String> onSelectDate;
  final Set<String> activeDates;
  final String allLabel;

  const DateFilterBar({
    super.key,
    required this.selectedDate,
    required this.onSelectDate,
    required this.activeDates,
    this.allLabel = '全部日期',
  });

  @override
  Widget build(BuildContext context) {
    final today = localTodayIso();
    final yesterday = localOffsetIso(-1);
    final isCustom =
        selectedDate != 'all' && selectedDate != today && selectedDate != yesterday;

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          _pill(
            label: '今天',
            active: selectedDate == today,
            onTap: () => onSelectDate(today),
          ),
          const SizedBox(width: 6),
          _pill(
            label: '昨天',
            active: selectedDate == yesterday,
            onTap: () => onSelectDate(yesterday),
          ),
          const SizedBox(width: 6),
          _pill(
            icon: Icons.calendar_today_outlined,
            label: isCustom ? selectedDate.substring(5) : '日历',
            active: isCustom,
            onTap: () async {
              final initial = DateTime.tryParse(
                    selectedDate == 'all' ? today : selectedDate,
                  ) ??
                  DateTime.now();
              final picked = await showDatePicker(
                context: context,
                initialDate: initial,
                firstDate: DateTime(2024),
                lastDate: DateTime.now().add(const Duration(days: 30)),
                selectableDayPredicate: (_) => true,
              );
              if (picked != null) {
                onSelectDate(_fmtIso(picked));
              }
            },
          ),
          const SizedBox(width: 6),
          _pill(
            label: allLabel,
            active: selectedDate == 'all',
            onTap: () => onSelectDate('all'),
          ),
          if (activeDates.isNotEmpty) ...[
            const SizedBox(width: 10),
            Text(
              '有记录 ${activeDates.length} 天',
              style: const TextStyle(fontSize: 12, color: kMuted),
            ),
          ],
        ],
      ),
    );
  }

  Widget _pill({
    required String label,
    required bool active,
    required VoidCallback onTap,
    IconData? icon,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        height: 36,
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
          color: active ? kInk : const Color(0xFFEFEFF2),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 14, color: active ? Colors.white : kMuted),
              const SizedBox(width: 5),
            ],
            Text(
              label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                color: active ? Colors.white : kInk,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class MarkdownBubble extends StatelessWidget {
  final String content;
  final TextStyle? baseStyle;

  const MarkdownBubble({super.key, required this.content, this.baseStyle});

  @override
  Widget build(BuildContext context) {
    final style = baseStyle ??
        const TextStyle(fontSize: 15, height: 1.5, color: kInk);
    return MarkdownBody(
      data: content,
      selectable: true,
      styleSheet: MarkdownStyleSheet(
        p: style,
        strong: style.copyWith(fontWeight: FontWeight.w700),
        listBullet: style,
        h1: style.copyWith(fontSize: 15, fontWeight: FontWeight.w700),
        h2: style.copyWith(fontSize: 14, fontWeight: FontWeight.w700),
        h3: style.copyWith(fontSize: 13.5, fontWeight: FontWeight.w600),
        code: style.copyWith(
          fontFamily: 'monospace',
          fontSize: 12,
          backgroundColor: const Color(0xFFF4F4F5),
        ),
        blockquoteDecoration: BoxDecoration(
          border: Border(left: BorderSide(color: Colors.grey.shade400, width: 3)),
        ),
      ),
    );
  }
}

class LocalMediaThumb extends StatelessWidget {
  final MediaStore media;
  final String relativeUrl;
  final double size;
  final VoidCallback? onTap;

  const LocalMediaThumb({
    super.key,
    required this.media,
    required this.relativeUrl,
    this.size = 64,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final file = media.resolveFile(relativeUrl);
    return InkWell(
      onTap: onTap ??
          () {
            if (file != null && file.existsSync()) {
              showImageLightbox(context, file);
            }
          },
      borderRadius: BorderRadius.circular(10),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: const Color(0xFFF4F4F5),
            border: Border.all(color: kBorder),
            borderRadius: BorderRadius.circular(10),
          ),
          child: (file != null && file.existsSync())
              ? Image.file(file, fit: BoxFit.cover)
              : const Center(
                  child: Icon(Icons.broken_image_outlined, size: 20, color: kMuted),
                ),
        ),
      ),
    );
  }
}

Future<void> showImageLightbox(BuildContext context, dynamic imageFile) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.88),
    builder: (ctx) => GestureDetector(
      onTap: () => Navigator.of(ctx).pop(),
      child: Scaffold(
        backgroundColor: Colors.transparent,
        body: SafeArea(
          child: Stack(
            children: [
              Center(
                child: InteractiveViewer(
                  minScale: 0.8,
                  maxScale: 4.0,
                  child: Image.file(imageFile),
                ),
              ),
              Positioned(
                top: 12,
                right: 12,
                child: IconButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white.withValues(alpha: 0.2),
                  ),
                  icon: const Icon(Icons.close, color: Colors.white),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
