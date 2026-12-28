import 'package:flutter/material.dart';
import '../widgets/shared_widgets.dart';

class BodyStateTagStyle {
  final IconData icon;
  final Color fg;
  final Color bg;
  final Color border;

  const BodyStateTagStyle({
    required this.icon,
    required this.fg,
    required this.bg,
    required this.border,
  });
}

BodyStateTagStyle resolveBodyStateTagStyle(String tag, DeltaPalette palette) {
  final dark = palette.isDark;
  switch (tag.trim()) {
    case '晚睡':
      return BodyStateTagStyle(
        icon: Icons.bedtime_outlined,
        fg: dark ? const Color(0xFFC7D2FE) : const Color(0xFF4338CA),
        bg: dark
            ? const Color(0xFF312E81).withValues(alpha: 0.45)
            : const Color(0xFFEEF2FF),
        border: dark
            ? const Color(0xFF818CF8).withValues(alpha: 0.55)
            : const Color(0xFFC7D2FE),
      );
    case '酸痛':
      return BodyStateTagStyle(
        icon: Icons.bolt_rounded,
        fg: dark ? const Color(0xFFFDE68A) : const Color(0xFFB45309),
        bg: dark
            ? const Color(0xFF78350F).withValues(alpha: 0.42)
            : const Color(0xFFFFFBEB),
        border: dark
            ? const Color(0xFFF59E0B).withValues(alpha: 0.55)
            : const Color(0xFFFDE68A),
      );
    case '高钠':
      return BodyStateTagStyle(
        icon: Icons.soup_kitchen_outlined,
        fg: dark ? const Color(0xFFFDBA74) : const Color(0xFFC2410C),
        bg: dark
            ? const Color(0xFF7C2D12).withValues(alpha: 0.42)
            : const Color(0xFFFFF7ED),
        border: dark
            ? const Color(0xFFFB923C).withValues(alpha: 0.55)
            : const Color(0xFFFED7AA),
      );
    case '储水':
      return BodyStateTagStyle(
        icon: Icons.water_drop_outlined,
        fg: dark ? const Color(0xFF7DD3FC) : const Color(0xFF0369A1),
        bg: dark
            ? const Color(0xFF0C4A6E).withValues(alpha: 0.45)
            : const Color(0xFFF0F9FF),
        border: dark
            ? const Color(0xFF38BDF8).withValues(alpha: 0.55)
            : const Color(0xFFBAE6FD),
      );
    default:
      return BodyStateTagStyle(
        icon: Icons.label_outline_rounded,
        fg: palette.accent,
        bg: palette.tint,
        border: palette.accent.withValues(alpha: 0.42),
      );
  }
}

class BodyStateHintData {
  final String message;
  final IconData icon;
  final String? syncTag;

  const BodyStateHintData({
    required this.message,
    required this.icon,
    this.syncTag,
  });
}

BodyStateHintData? resolveBodyStateHint({
  required List<String> dayTags,
  required bool hasHighSodiumMeal,
  required bool isToday,
}) {
  if (hasHighSodiumMeal && !dayTags.contains('高钠')) {
    return const BodyStateHintData(
      message: '饮食含高钠 · 点此同步为「高钠」',
      icon: Icons.sync_rounded,
      syncTag: '高钠',
    );
  }
  final hasFluctuationTag = dayTags.any(
    (t) => t == '晚睡' || t == '高钠' || t == '储水',
  );
  if (hasFluctuationTag) {
    return BodyStateHintData(
      message: isToday ? '明早秤面可能因此波动' : '次日秤面可能因此波动',
      icon: Icons.waves_rounded,
    );
  }
  if (dayTags.contains('酸痛')) {
    return BodyStateHintData(
      message: isToday ? '恢复期体重可能短暂浮升' : '当天处于酸痛恢复期',
      icon: Icons.bolt_rounded,
    );
  }
  return null;
}

class DeltaBodyStateHintRow extends StatelessWidget {
  final BodyStateHintData hint;
  final ValueChanged<String>? onSyncTag;
  final EdgeInsetsGeometry padding;

  const DeltaBodyStateHintRow({
    super.key,
    required this.hint,
    this.onSyncTag,
    this.padding = EdgeInsets.zero,
  });

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final isActionable = hint.syncTag != null && onSyncTag != null;
    final style = isActionable
        ? resolveBodyStateTagStyle(hint.syncTag!, palette)
        : null;
    final rowContent = Row(
      mainAxisSize: isActionable ? MainAxisSize.min : MainAxisSize.max,
      children: [
        Icon(
          hint.icon,
          size: 13,
          color: isActionable ? style!.fg : palette.muted,
        ),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            hint.message,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: isActionable ? FontWeight.w600 : FontWeight.w400,
              color: isActionable ? style!.fg : palette.sub,
            ),
          ),
        ),
        if (isActionable) ...[
          const SizedBox(width: 2),
          Icon(Icons.chevron_right_rounded, size: 14, color: style!.fg),
        ],
      ],
    );

    return Padding(
      padding: padding,
      child: isActionable
          ? Align(
              alignment: Alignment.centerLeft,
              child: Material(
                type: MaterialType.transparency,
                child: InkWell(
                  key: const ValueKey('body-state-sync-hint'),
                  onTap: () => onSyncTag!(hint.syncTag!),
                  borderRadius: BorderRadius.circular(999),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 28),
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                    decoration: BoxDecoration(
                      color: style!.bg,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: style.border, width: 0.7),
                    ),
                    child: rowContent,
                  ),
                ),
              ),
            )
          : SizedBox(
              height: 22,
              child: Align(
                alignment: Alignment.centerLeft,
                child: rowContent,
              ),
            ),
    );
  }
}

class DeltaBodyStateStrip extends StatelessWidget {
  final List<String> dayTags;
  final List<String> tagOptions;
  final bool hasHighSodiumMeal;
  final bool isToday;
  final ValueChanged<String> onToggleTag;
  final VoidCallback? onManageTags;
  final EdgeInsetsGeometry padding;

  const DeltaBodyStateStrip({
    super.key,
    required this.dayTags,
    required this.tagOptions,
    this.hasHighSodiumMeal = false,
    this.isToday = true,
    required this.onToggleTag,
    this.onManageTags,
    this.padding = const EdgeInsets.fromLTRB(16, 0, 12, 2),
  });

  static bool hasVisibleHint({
    required List<String> dayTags,
    required bool hasHighSodiumMeal,
    bool isToday = true,
  }) =>
      resolveBodyStateHint(
        dayTags: dayTags,
        hasHighSodiumMeal: hasHighSodiumMeal,
        isToday: isToday,
      ) !=
      null;

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final chipTags = <String>[
      ...tagOptions,
      for (final t in dayTags)
        if (!tagOptions.contains(t)) t,
    ];
    final hint = resolveBodyStateHint(
      dayTags: dayTags,
      hasHighSodiumMeal: hasHighSodiumMeal,
      isToday: isToday,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: padding,
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Text(
                    '状态',
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w500,
                      color: palette.muted,
                    ),
                  ),
                ),
                for (var i = 0; i < chipTags.length; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  _chip(palette, chipTags[i], dayTags.contains(chipTags[i])),
                ],
                if (onManageTags != null) ...[
                  const SizedBox(width: 4),
                  Tooltip(
                    message: '管理状态标签',
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        key: const ValueKey('manage-body-tags-btn'),
                        onTap: onManageTags,
                        customBorder: const CircleBorder(),
                        child: SizedBox(
                          width: 44,
                          height: 44,
                          child: Center(
                            child: Container(
                              width: 28,
                              height: 28,
                              decoration: BoxDecoration(
                                color: palette.fill,
                                shape: BoxShape.circle,
                                border: Border.all(color: palette.hairline, width: 0.7),
                              ),
                              alignment: Alignment.center,
                              child: Icon(
                                Icons.tune_rounded,
                                size: 14,
                                color: palette.sub,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        if (hint != null)
          DeltaBodyStateHintRow(
            hint: hint,
            onSyncTag: onToggleTag,
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          ),
      ],
    );
  }

  Widget _chip(DeltaPalette palette, String tag, bool active) {
    final style = resolveBodyStateTagStyle(tag, palette);
    return Semantics(
      button: true,
      selected: active,
      label: tag,
      excludeSemantics: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          key: ValueKey('body-state-chip-$tag'),
          onTap: () => onToggleTag(tag),
          borderRadius: BorderRadius.circular(999),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            child: Center(
              widthFactor: 1.0,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: active ? style.bg : palette.fill,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: active ? style.border : palette.hairline,
                    width: active ? 1.0 : 0.7,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      style.icon,
                      size: 13.5,
                      color: active ? style.fg : palette.muted,
                    ),
                    const SizedBox(width: 4.5),
                    Text(
                      tag,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.15,
                        fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                        color: active ? style.fg : palette.sub,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
