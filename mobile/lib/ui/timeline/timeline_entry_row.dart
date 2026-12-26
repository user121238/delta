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
    final palette = DeltaPalette.of(context);
    final isDraft = entry.status == EntryStatuses.draft;
    final isPending = entry.status == EntryStatuses.pendingAi;
    final timeStr = entry.occurredAt.length >= 16 ? entry.occurredAt.substring(11, 16) : '--:--';

    final dotColor = switch (entry.kind) {
      EntryKinds.meal => palette.amberAccent,
      EntryKinds.workout => palette.cobaltAccent,
      EntryKinds.weight => palette.indigoAccent,
      _ => palette.ink,
    };

    final (metricStr, metricColor) = formatEntryMetric(entry);
    final displaySummary = _displayEntrySummary(entry);
    final detailLine = formatEntryDetailLine(entry);
    final trimmedComment = entry.aiComment.replaceAll('\n', ' ').trim();
    final hasRightVisual = entry.mediaUrls.isNotEmpty || entry.kind == EntryKinds.workout;
    final hasStatusTags = isDraft || isPending || entry.isHalved || entry.isHighSodium;
    final hasBothLines = detailLine.isNotEmpty && trimmedComment.isNotEmpty;

    return Container(
      key: ValueKey('delta-entry-row-${entry.id}'),
      decoration: isHighlighted
          ? BoxDecoration(
              color: palette.tint,
              borderRadius: BorderRadius.circular(palette.controlRadius),
            )
          : null,
      child: InkWell(
        onTap: onTap,
        onLongPress: () {
          HapticFeedback.mediumImpact();
          onLongPress();
        },
        borderRadius: BorderRadius.circular(palette.controlRadius * 0.6),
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
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w500,
                        color: palette.muted,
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
                        boxShadow: [
                          BoxShadow(
                            color: isHighlighted ? palette.tint : palette.canvas,
                            spreadRadius: 3,
                          ),
                        ],
                      ),
                    ),
                    if (!isLast)
                      Expanded(
                        child: Container(
                          width: 1,
                          margin: const EdgeInsets.only(top: 4),
                          color: palette.hairline,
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
                        : Border(bottom: BorderSide(color: palette.hairline, width: 0.9)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Row 1 (full width): Title left + Metric right — guarantees flush vertical alignment
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Expanded(
                            child: Text(
                              displaySummary,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: palette.ink,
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
                      if (hasStatusTags ||
                          detailLine.isNotEmpty ||
                          trimmedComment.isNotEmpty ||
                          hasRightVisual) ...[
                        const SizedBox(height: 5),
                        // Row 2: Compact body (<= 2 lines) + optional real media/route thumb
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  if (hasStatusTags) ...[
                                    Wrap(
                                      spacing: 6,
                                      runSpacing: 4,
                                      children: [
                                        if (isDraft)
                                          _inlineTag('AI 草稿 · 点此确认', palette.draftBg, palette.draftFg),
                                        if (isPending)
                                          _inlineTag('待整理', palette.draftBg, palette.draftFg),
                                        if (entry.isHalved) _inlineTag('÷2 折算', palette.fill, palette.sub),
                                        if (entry.isHighSodium)
                                          _inlineTag('高钠', palette.highSodiumBg, palette.danger),
                                      ],
                                    ),
                                    if (detailLine.isNotEmpty || trimmedComment.isNotEmpty)
                                      const SizedBox(height: 5),
                                  ],
                                  if (detailLine.isNotEmpty)
                                    Text(
                                      detailLine,
                                      maxLines: hasBothLines ? 1 : 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: kProseFontFamily,
                                        fontFamilyFallback: kProseFontFallback,
                                        fontSize: 13.5,
                                        height: 1.45,
                                        color: kSub,
                                      ),
                                    ),
                                  if (trimmedComment.isNotEmpty) ...[
                                    if (detailLine.isNotEmpty) const SizedBox(height: 3),
                                    Text(
                                      trimmedComment,
                                      maxLines: hasBothLines ? 1 : 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        fontFamily: kProseFontFamily,
                                        fontFamilyFallback: kProseFontFallback,
                                        fontSize: 12.5,
                                        height: 1.45,
                                        color: kMuted,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            if (hasRightVisual) _buildRightThumb(),
                          ],
                        ),
                      ],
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
                    style: TextStyle(
                      fontSize: 9,
                      fontWeight: FontWeight.w600,
                      color: kOnInk,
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

    return const SizedBox.shrink();
  }

  String _displayEntrySummary(EntryItem item) {
    final raw = item.summary.trim();
    if (item.kind != EntryKinds.weight || item.jin == null) return raw;
    final cleaned = raw
        .replaceAll(RegExp(r'\s*\d+(?:\.\d+)?\s*(?:斤|kg|KG)\s*$'), '')
        .replaceAll(RegExp(r'\s*[·•\-]\s*$'), '')
        .trim();
    if (cleaned.isEmpty) return '空腹晨重';
    if (cleaned == '晨重') return '空腹晨重';
    return cleaned;
  }

  Widget _inlineTag(String label, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(6)),
      child: Text(label, style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: fg)),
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
                    style: TextStyle(
                      fontSize: 15.5,
                      fontWeight: FontWeight.w600,
                      color: kInk,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${entry.occurredDate} · $timeStr',
                    style: TextStyle(
                      fontSize: 12,
                      color: kMuted,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: kHairline),
            ListTile(
              leading: Icon(Icons.edit_outlined, size: 20, color: kInk),
              title: Text('编辑', style: TextStyle(fontSize: 15, color: kInk)),
              onTap: () {
                Navigator.pop(ctx);
                onEdit();
              },
            ),
            ListTile(
              leading: Icon(Icons.copy_outlined, size: 20, color: kInk),
              title: Text('再记一次（复制到今天）', style: TextStyle(fontSize: 15, color: kInk)),
              onTap: () async {
                Navigator.pop(ctx);
                await onDuplicateToToday();
              },
            ),
            if (entry.kind == EntryKinds.meal)
              ListTile(
                leading: Icon(Icons.exposure_neg_2_rounded, size: 20, color: kInk),
                title: Text(
                  entry.isHalved ? '恢复整份（取消 ÷2）' : '÷2 双人份折半',
                  style: TextStyle(fontSize: 15, color: kInk),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  await onToggleHalve();
                },
              ),
            ListTile(
              leading: Icon(Icons.delete_outline_rounded, size: 20, color: kDanger),
              title: Text('移入回收站', style: TextStyle(fontSize: 15, color: kDanger)),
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
