import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../data/media_store.dart';
import '../../models/delta_models.dart';
import '../widgets/shared_widgets.dart';
import 'timeline_models.dart';

class TimelineEntryRow extends StatelessWidget {
  final EntryItem entry;
  final MediaStore media;
  final bool isLast;
  final bool isHighlighted;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const TimelineEntryRow({
    super.key,
    required this.entry,
    required this.media,
    required this.isLast,
    required this.isHighlighted,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final isDraft = entry.status == EntryStatuses.draft;
    final isPending = entry.status == EntryStatuses.pendingAi;
    final timeStr = entry.occurredAt.length >= 16 ? entry.occurredAt.substring(11, 16) : '--:--';

    final dotColor = switch (entry.kind) {
      EntryKinds.meal => kAmberAccent,
      EntryKinds.workout => kCobaltAccent,
      EntryKinds.weight => kIndigoAccent,
      _ => kInk,
    };

    final (metricStr, metricColor) = formatEntryMetric(entry);
    final detailLine = formatEntryDetailLine(entry);

    return Container(
      decoration: isHighlighted
          ? BoxDecoration(
              color: kSurface,
              borderRadius: BorderRadius.circular(12),
            )
          : null,
      child: InkWell(
        onTap: onTap,
        onLongPress: () {
          HapticFeedback.mediumImpact();
          onLongPress();
        },
        borderRadius: BorderRadius.circular(10),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Left Time Column
              SizedBox(
                width: 46,
                child: Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Align(
                    alignment: Alignment.topRight,
                    child: Text(
                      timeStr,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: kMuted,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                  ),
                ),
              ),

              // Center Rail (Dot + Vertical Hairline)
              SizedBox(
                width: 24,
                child: Column(
                  children: [
                    const SizedBox(height: 5),
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: dotColor,
                        shape: BoxShape.circle,
                        boxShadow: const [
                          BoxShadow(color: kCanvas, spreadRadius: 3),
                        ],
                      ),
                    ),
                    if (!isLast)
                      Expanded(
                        child: Container(
                          width: 1,
                          margin: const EdgeInsets.only(top: 4),
                          color: kHairline,
                        ),
                      ),
                  ],
                ),
              ),

              // Right Content Row
              Expanded(
                child: Container(
                  padding: EdgeInsets.only(bottom: isLast ? 4 : 16),
                  margin: EdgeInsets.only(bottom: isLast ? 0 : 14),
                  decoration: BoxDecoration(
                    border: isLast
                        ? null
                        : const Border(bottom: BorderSide(color: kHairline, width: 0.9)),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              crossAxisAlignment: CrossAxisAlignment.baseline,
                              textBaseline: TextBaseline.alphabetic,
                              children: [
                                Expanded(
                                  child: Text(
                                    entry.summary,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      color: kInk,
                                    ),
                                  ),
                                ),
                                if (metricStr.isNotEmpty) ...[
                                  const SizedBox(width: 8),
                                  Text(
                                    metricStr,
                                    style: TextStyle(
                                      fontSize: 14,
                                      fontWeight: FontWeight.w600,
                                      color: metricColor,
                                      fontFeatures: kTabularFigures,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                            if (isDraft || isPending || entry.isHalved || entry.isHighSodium) ...[
                              const SizedBox(height: 5),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                children: [
                                  if (isDraft)
                                    _inlineTag('AI 草稿 · 点此确认', const Color(0xFFFEF3C7),
                                        const Color(0xFF92400E)),
                                  if (isPending)
                                    _inlineTag('待联网解析', const Color(0xFFFEF3C7),
                                        const Color(0xFF92400E)),
                                  if (entry.isHalved) _inlineTag('÷2 折算', kSurface, kSub),
                                  if (entry.isHighSodium)
                                    _inlineTag('高钠', const Color(0xFFFFF1F2), kDanger),
                                ],
                              ),
                            ],
                            if (detailLine.isNotEmpty) ...[
                              const SizedBox(height: 5),
                              Text(
                                detailLine,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 14,
                                  height: 1.5,
                                  color: kSub,
                                ),
                              ),
                            ],
                            if (entry.aiComment.trim().isNotEmpty) ...[
                              const SizedBox(height: 5),
                              Text(
                                entry.aiComment.replaceAll('\n', ' ').trim(),
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13,
                                  height: 1.45,
                                  color: kMuted,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                      _buildRightThumb(),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildRightThumb() {
    if (entry.mediaUrls.isNotEmpty) {
      return Padding(
        padding: const EdgeInsets.only(left: 12),
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            LocalMediaThumb(
              media: media,
              relativeUrl: entry.mediaUrls.first,
              galleryUrls: entry.mediaUrls,
              size: 52,
              borderRadius: 12,
            ),
            if (entry.mediaUrls.length > 1)
              Positioned(
                right: -4,
                bottom: -4,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1.5),
                  decoration: BoxDecoration(
                    color: kInk,
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: kCanvas, width: 1.5),
                  ),
                  child: Text(
                    '+${entry.mediaUrls.length - 1}',
                    style: const TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w600,
                      color: Colors.white,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ),
              ),
          ],
        ),
      );
    }

    if (entry.kind == EntryKinds.workout) {
      return Container(
        margin: const EdgeInsets.only(left: 12),
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          color: kSurface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: kHairline),
        ),
        child: Center(
          child: WorkoutRouteThumb(seed: entry.id, width: 38, height: 26),
        ),
      );
    }

    if (entry.kind == EntryKinds.meal) {
      return Container(
        margin: const EdgeInsets.only(left: 12),
        width: 52,
        height: 52,
        decoration: BoxDecoration(
          color: kSurface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: kHairline),
        ),
        child: const Center(
          child: Icon(Icons.restaurant_rounded, size: 19, color: kAmberAccent),
        ),
      );
    }

    return const SizedBox.shrink();
  }

  Widget _inlineTag(String label, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Text(label, style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: fg)),
    );
  }
}

Future<void> showNodeQuickMenu({
  required BuildContext context,
  required EntryItem entry,
  required VoidCallback onEdit,
  required Future<void> Function() onDuplicateToToday,
  required Future<void> Function() onToggleHalve,
  required VoidCallback onDelete,
}) {
  final timeStr = entry.occurredAt.length >= 16 ? entry.occurredAt.substring(11, 16) : '--:--';
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: kCanvas,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (ctx) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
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
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 12, 8, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.summary,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: kInk,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${entry.occurredDate} · $timeStr',
                    style: const TextStyle(
                      fontSize: 12,
                      color: kMuted,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1, color: kHairline),
            ListTile(
              leading: const Icon(Icons.edit_outlined, size: 20, color: kInk),
              title: const Text('编辑', style: TextStyle(fontSize: 15, color: kInk)),
              onTap: () {
                Navigator.pop(ctx);
                onEdit();
              },
            ),
            ListTile(
              leading: const Icon(Icons.copy_outlined, size: 20, color: kInk),
              title: const Text('再记一次（复制到今天）', style: TextStyle(fontSize: 15, color: kInk)),
              onTap: () async {
                Navigator.pop(ctx);
                await onDuplicateToToday();
              },
            ),
            if (entry.kind == EntryKinds.meal)
              ListTile(
                leading: const Icon(Icons.exposure_neg_2_rounded, size: 20, color: kInk),
                title: Text(
                  entry.isHalved ? '恢复整份（取消 ÷2）' : '÷2 双人份折半',
                  style: const TextStyle(fontSize: 15, color: kInk),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  await onToggleHalve();
                },
              ),
            ListTile(
              leading: const Icon(Icons.delete_outline_rounded, size: 20, color: kDanger),
              title: const Text('移入回收站', style: TextStyle(fontSize: 15, color: kDanger)),
              onTap: () {
                Navigator.pop(ctx);
                onDelete();
              },
            ),
          ],
        ),
      ),
    ),
  );
}
