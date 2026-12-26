import 'dart:math' as math;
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
    final isChestnut = palette.style == DeltaThemeStyle.chestnut;
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    final isDraft = entry.status == EntryStatuses.draft;
    final isPending = entry.status == EntryStatuses.pendingAi;
    final timeStr = entry.occurredAt.length >= 16 ? entry.occurredAt.substring(11, 16) : '--:--';

    final dotColor = switch (entry.kind) {
      EntryKinds.meal => palette.amberAccent,
      EntryKinds.workout => palette.cobaltAccent,
      EntryKinds.weight => palette.indigoAccent,
      _ => palette.muted,
    };

    final (metricStr, rawMetricColor) = formatEntryMetric(entry);
    final metricColor = (entry.kind == EntryKinds.meal && isChestnut && entry.knownKcal != null)
        ? palette.accent
        : rawMetricColor;
    final displaySummary = _displayEntrySummary(entry);
    final detailLine = formatEntryDetailLine(entry);
    final trimmedComment = entry.aiComment.replaceAll('\n', ' ').trim();
    final hasStatusTags = isDraft || isPending || entry.isHalved || entry.isHighSodium;

    if (isChestnut) {
      return _buildChestnutCard(
        context,
        palette,
        timeStr: timeStr,
        displaySummary: displaySummary,
        detailLine: detailLine,
        trimmedComment: trimmedComment,
        metricStr: metricStr,
        metricColor: metricColor,
        isDraft: isDraft,
        isPending: isPending,
        hasStatusTags: hasStatusTags,
      );
    }

    return _buildShanlanRow(
      context,
      palette,
      textScale: textScale,
      timeStr: timeStr,
      dotColor: dotColor,
      displaySummary: displaySummary,
      detailLine: detailLine,
      trimmedComment: trimmedComment,
      metricStr: metricStr,
      metricColor: metricColor,
      isDraft: isDraft,
      isPending: isPending,
      hasStatusTags: hasStatusTags,
    );
  }

  /// 轻迹 · 陪伴 — Individual floating rounded card per record, no timeline spine/dots.
  Widget _buildChestnutCard(
    BuildContext context,
    DeltaPalette palette, {
    required String timeStr,
    required String displaySummary,
    required String detailLine,
    required String trimmedComment,
    required String metricStr,
    required Color metricColor,
    required bool isDraft,
    required bool isPending,
    required bool hasStatusTags,
  }) {
    final subtitle = detailLine.isNotEmpty
        ? '$timeStr · $detailLine'
        : trimmedComment.isNotEmpty
            ? '$timeStr · $trimmedComment'
            : timeStr;

    return Container(
      key: ValueKey('delta-entry-row-${entry.id}'),
      margin: EdgeInsets.only(bottom: isLast ? 0 : 10),
      decoration: BoxDecoration(
        color: isHighlighted ? palette.tint : palette.card,
        borderRadius: BorderRadius.circular(palette.controlRadius),
        border: palette.cardBorder,
        boxShadow: palette.cardShadow,
      ),
      child: InkWell(
        onTap: onTap,
        onLongPress: () {
          HapticFeedback.mediumImpact();
          onLongPress();
        },
        borderRadius: BorderRadius.circular(palette.controlRadius),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Transform.rotate(
                angle: -0.05,
                child: _buildCategoryOrMediaTile(palette, size: 46, radius: 15),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      displaySummary,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: palette.ink,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: palette.sub,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                    if (hasStatusTags) ...[
                      const SizedBox(height: 5),
                      _statusTagsWrap(palette, isDraft, isPending),
                    ],
                  ],
                ),
              ),
              if (metricStr.isNotEmpty) ...[
                const SizedBox(width: 10),
                Text(
                  metricStr,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w700,
                    color: metricColor,
                    fontFeatures: kTabularFigures,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// 山岚 · 浮光 — Unified grouped surface with left timestamp, vertical rail & colored dot.
  Widget _buildShanlanRow(
    BuildContext context,
    DeltaPalette palette, {
    required double textScale,
    required String timeStr,
    required Color dotColor,
    required String displaySummary,
    required String detailLine,
    required String trimmedComment,
    required String metricStr,
    required Color metricColor,
    required bool isDraft,
    required bool isPending,
    required bool hasStatusTags,
  }) {
    final stackTimeAbove = textScale >= 1.35 || MediaQuery.sizeOf(context).width < 340;
    final timeColWidth = math.max(48.0, 44.0 * textScale.clamp(1.0, 1.34));
    final hasBothLines = detailLine.isNotEmpty && trimmedComment.isNotEmpty;

    final bodyContent = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (stackTimeAbove) ...[
          Text(
            timeStr,
            maxLines: 1,
            softWrap: false,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
              color: palette.muted,
              fontFeatures: kTabularFigures,
            ),
          ),
          const SizedBox(height: 2),
        ],
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            _buildCategoryOrMediaTile(palette, size: 42, radius: 13),
            const SizedBox(width: 11),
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
                  if (hasStatusTags) ...[
                    const SizedBox(height: 4),
                    _statusTagsWrap(palette, isDraft, isPending),
                  ],
                  if (detailLine.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      detailLine,
                      maxLines: hasBothLines ? 1 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: kProseFontFamily,
                        fontFamilyFallback: kProseFontFallback,
                        fontSize: 12.5,
                        height: 1.4,
                        color: palette.sub,
                      ),
                    ),
                  ],
                  if (trimmedComment.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      trimmedComment,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: kProseFontFamily,
                        fontFamilyFallback: kProseFontFallback,
                        fontSize: 12,
                        height: 1.35,
                        color: palette.muted,
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ],
    );

    return Container(
      key: ValueKey('delta-entry-row-${entry.id}'),
      decoration: isHighlighted
          ? BoxDecoration(
              color: palette.tint,
              borderRadius: BorderRadius.circular(palette.controlRadius * 0.6),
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
              if (!stackTimeAbove)
                SizedBox(
                  width: timeColWidth,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 15),
                    child: Align(
                      alignment: Alignment.topRight,
                      child: Text(
                        timeStr,
                        maxLines: 1,
                        softWrap: false,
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
              SizedBox(
                width: 22,
                child: Column(
                  children: [
                    const SizedBox(height: 20),
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: dotColor,
                        shape: BoxShape.circle,
                        boxShadow: [
                          BoxShadow(
                            color: isHighlighted ? palette.tint : palette.card,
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
              Expanded(
                child: Container(
                  padding: EdgeInsets.fromLTRB(0, 12, 12, isLast ? 12 : 12),
                  decoration: BoxDecoration(
                    border: isLast
                        ? null
                        : Border(bottom: BorderSide(color: palette.hairline, width: 0.9)),
                  ),
                  child: bodyContent,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statusTagsWrap(DeltaPalette palette, bool isDraft, bool isPending) {
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        if (isDraft) _inlineTag('AI 草稿 · 点此确认', palette.draftBg, palette.draftFg),
        if (isPending) _inlineTag('待整理', palette.draftBg, palette.draftFg),
        if (entry.isHalved) _inlineTag('÷2 折算', palette.fill, palette.sub),
        if (entry.isHighSodium) _inlineTag('高钠', palette.highSodiumBg, palette.danger),
      ],
    );
  }

  Widget _buildCategoryOrMediaTile(
    DeltaPalette palette, {
    required double size,
    required double radius,
  }) {
    if (entry.mediaUrls.isNotEmpty) {
      return Stack(
        clipBehavior: Clip.none,
        children: [
          LocalMediaThumb(
            media: media,
            relativeUrl: entry.mediaUrls.first,
            galleryUrls: entry.mediaUrls,
            size: size,
            borderRadius: radius,
          ),
          if (entry.mediaUrls.length > 1)
            Positioned(
              right: -2,
              bottom: -2,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: palette.ink.withValues(alpha: 0.78),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '${entry.mediaUrls.length}',
                  style: TextStyle(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w600,
                    color: palette.onInk,
                    fontFeatures: kTabularFigures,
                  ),
                ),
              ),
            ),
        ],
      );
    }

    final (icon, bg, fg) = switch (entry.kind) {
      EntryKinds.meal => (
          Icons.restaurant_rounded,
          palette.isDark ? palette.amberSoftBg : palette.tint,
          palette.amberAccent,
        ),
      EntryKinds.workout => (
          Icons.directions_bike_rounded,
          palette.isDark ? const Color(0xFF163838) : const Color(0xFFE3F5F1),
          palette.positive,
        ),
      EntryKinds.weight => (
          Icons.monitor_weight_outlined,
          palette.isDark ? const Color(0xFF2B2A4A) : const Color(0xFFECEBFF),
          palette.indigoAccent,
        ),
      _ => (
          Icons.edit_note_rounded,
          palette.fill,
          palette.sub,
        ),
    };

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(radius),
      ),
      child: Icon(icon, size: size * 0.48, color: fg),
    );
  }

  Widget _inlineTag(String label, Color bg, Color fg) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(999)),
      child: Text(
        label,
        style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: fg),
      ),
    );
  }

  String _displayEntrySummary(EntryItem item) {
    final raw = item.summary.trim();
    if (item.kind != EntryKinds.weight || item.jin == null) {
      if (raw.isNotEmpty) return raw;
      final r = item.rawText.replaceAll('\n', ' ').trim();
      if (r.isNotEmpty) return r.length > 18 ? '${r.substring(0, 18)}…' : r;
      return switch (item.kind) {
        EntryKinds.meal => '饮食记录',
        EntryKinds.workout => '运动记录',
        EntryKinds.weight => '体重记录',
        _ => '随记',
      };
    }
    final cleaned = raw
        .replaceAll(RegExp(r'\s*\d+(?:\.\d+)?\s*(?:斤|kg|KG)\s*$'), '')
        .replaceAll(RegExp(r'\s*[·•\-]\s*$'), '')
        .trim();
    if (cleaned.isEmpty || cleaned == '晨重') return '空腹晨重';
    return cleaned;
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
  final palette = DeltaPalette.of(context);
  final timeStr = entry.occurredAt.length >= 16 ? entry.occurredAt.substring(11, 16) : '--:--';
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: palette.card,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(palette.cardRadius)),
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
                  color: palette.hairline,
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
                      color: palette.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '${entry.occurredDate} · $timeStr',
                    style: TextStyle(
                      fontSize: 12,
                      color: palette.muted,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: palette.hairline),
            ListTile(
              leading: Icon(Icons.edit_outlined, size: 20, color: palette.ink),
              title: Text('编辑', style: TextStyle(fontSize: 15, color: palette.ink)),
              onTap: () {
                Navigator.pop(ctx);
                onEdit();
              },
            ),
            if (entry.status == EntryStatuses.confirmed)
              ListTile(
                leading: Icon(Icons.copy_outlined, size: 20, color: palette.ink),
                title: Text('再记一次（复制到今天）', style: TextStyle(fontSize: 15, color: palette.ink)),
                onTap: () async {
                  Navigator.pop(ctx);
                  await onDuplicateToToday();
                },
              ),
            if (entry.kind == EntryKinds.meal)
              ListTile(
                leading: Icon(Icons.exposure_neg_2_rounded, size: 20, color: palette.ink),
                title: Text(
                  entry.isHalved ? '恢复整份（取消 ÷2）' : '÷2 双人份折半',
                  style: TextStyle(fontSize: 15, color: palette.ink),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  await onToggleHalve();
                },
              ),
            ListTile(
              leading: Icon(Icons.delete_outline_rounded, size: 20, color: palette.danger),
              title: Text('移入回收站', style: TextStyle(fontSize: 15, color: palette.danger)),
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
