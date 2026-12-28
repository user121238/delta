import 'package:flutter/material.dart';
import '../widgets/shared_widgets.dart';

const List<(double, String)> kFontScalePresets = [
  (0.90, '较小'),
  (1.00, '标准'),
  (1.12, '偏大'),
  (1.25, '大号'),
  (1.38, '超大'),
];

String formatFontScaleLabel(double scale) {
  for (final p in kFontScalePresets) {
    if ((scale - p.$1).abs() < 0.03) return p.$2;
  }
  return '${(scale * 100).round()}%';
}

/// Shared dual-theme font scale picker used by both Full `SettingsPage` and Lite `LiteMePage`.
Future<double?> showFontScalePickerSheet(
  BuildContext context, {
  required double currentScale,
}) {
  var draft = currentScale;
  return showDeltaBottomSheet<double>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(
      builder: (sheetCtx, setSheetState) {
        final palette = DeltaPalette.of(sheetCtx);
        final nearestIdx =
            kFontScalePresets.indexWhere((p) => (draft - p.$1).abs() < 0.03);
        return SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '字体大小',
                      style: TextStyle(
                        fontSize: 16.5,
                        fontWeight: FontWeight.w600,
                        color: palette.ink,
                      ),
                    ),
                  ),
                  Text(
                    '${formatFontScaleLabel(draft)} · ${(draft * 100).round()}%',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: palette.accent,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: palette.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: palette.hairline),
                ),
                child: MediaQuery(
                  data: MediaQuery.of(sheetCtx).copyWith(
                    textScaler: TextScaler.linear(draft),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '字号预览 · 标准卡片',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: palette.ink,
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '午餐 · 鸡腿米饭  520 kcal',
                        style: TextStyle(
                          fontSize: 14,
                          color: palette.sub,
                          fontFeatures: kTabularFigures,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
              SliderTheme(
                data: SliderTheme.of(sheetCtx).copyWith(
                  activeTrackColor: palette.mainButton,
                  inactiveTrackColor: palette.hairline,
                  thumbColor: palette.mainButton,
                  overlayColor: palette.accent.withValues(alpha: 0.16),
                ),
                child: Slider(
                  value: draft.clamp(0.90, 1.38),
                  min: 0.90,
                  max: 1.38,
                  divisions: 16,
                  onChanged: (v) => setSheetState(
                    () => draft = double.parse(v.toStringAsFixed(2)),
                  ),
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (var i = 0; i < kFontScalePresets.length; i++)
                    InkWell(
                      onTap: () => setSheetState(
                        () => draft = kFontScalePresets[i].$1,
                      ),
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        constraints: const BoxConstraints(minHeight: 36),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 7,
                        ),
                        decoration: BoxDecoration(
                          color: nearestIdx == i
                              ? palette.primaryCtaBg
                              : palette.surface,
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(
                            color: nearestIdx == i
                                ? palette.primaryCtaBg
                                : palette.hairline,
                          ),
                        ),
                        child: Text(
                          kFontScalePresets[i].$2,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: nearestIdx == i
                                ? FontWeight.w600
                                : FontWeight.w500,
                            color: nearestIdx == i
                                ? palette.onMainButton
                                : palette.sub,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(ctx),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: palette.sub,
                        side: BorderSide(color: palette.hairline),
                        minimumSize: const Size(0, 46),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Text('取消'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.pop(ctx, draft),
                      style: FilledButton.styleFrom(
                        backgroundColor: palette.primaryCtaBg,
                        foregroundColor: palette.onMainButton,
                        minimumSize: const Size(0, 46),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Text(
                        '应用',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    ),
  );
}

/// Shared dual-theme weight unit picker (`jin` vs `kg`). Display-only change.
Future<String?> showWeightUnitPickerSheet(
  BuildContext context, {
  required String currentUnit,
}) {
  return showDeltaBottomSheet<String>(
    context: context,
    isScrollControlled: false,
    padding: const EdgeInsets.fromLTRB(20, 14, 20, 18),
    builder: (ctx) {
      final palette = DeltaPalette.of(ctx);
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '体重单位',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w600,
              color: palette.ink,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            '仅影响显示与输入，不会改写历史记录原值',
            style: TextStyle(fontSize: 12.5, color: palette.sub),
          ),
          const SizedBox(height: 10),
          for (final opt in const [
            ('jin', '斤'),
            ('kg', '公斤 (kg)'),
          ])
            InkWell(
              key: ValueKey('weight-unit-opt-${opt.$1}'),
              onTap: () => Navigator.pop(ctx, opt.$1),
              borderRadius: BorderRadius.circular(12),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 48),
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          opt.$2,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: currentUnit == opt.$1
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: palette.ink,
                          ),
                        ),
                      ),
                      if (currentUnit == opt.$1)
                        Icon(
                          Icons.check_rounded,
                          size: 20,
                          color: palette.accent,
                        ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      );
    },
  );
}

Widget settingsIosIconTile(
  IconData icon, [
  Color? bgColor,
  Color? fgColor,
]) {
  return Builder(
    builder: (context) {
      final palette = DeltaPalette.of(context);
      final isDanger = bgColor != null && bgColor == palette.danger;
      return Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: isDanger
              ? palette.danger.withValues(alpha: palette.isDark ? 0.22 : 0.12)
              : palette.settingsIconBg,
          borderRadius: BorderRadius.circular(11),
        ),
        child: Icon(
          icon,
          size: 18,
          color: isDanger ? palette.danger : (fgColor ?? palette.settingsIconFg),
        ),
      );
    },
  );
}

Widget settingsGroupHeader(String title) {
  return Builder(
    builder: (context) {
      final palette = DeltaPalette.of(context);
      return Padding(
        padding: const EdgeInsets.fromLTRB(28, 16, 20, 7),
        child: Text(
          title,
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: palette.sub,
            letterSpacing: 0.2,
          ),
        ),
      );
    },
  );
}

Widget settingsGroupedContainer({
  required List<Widget> children,
  EdgeInsetsGeometry margin = const EdgeInsets.symmetric(horizontal: 16),
}) {
  return Builder(
    builder: (context) {
      final palette = DeltaPalette.of(context);
      return Container(
        margin: margin,
        decoration: BoxDecoration(
          color: palette.card,
          borderRadius: BorderRadius.circular(palette.cardRadius),
          border: palette.cardBorder,
          boxShadow: palette.cardShadow,
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: children,
        ),
      );
    },
  );
}

/// Unified iOS-style grouped settings tile row shared between Full `SettingsPage`
/// and Lite `LiteMePage`. Ensures `>=48px` hit targets and graceful wrapping at
/// narrow widths (320px) and large text scales (1.4x / 1.5x).
Widget settingsTileRow({
  Key? key,
  required IconData icon,
  Color? iconBg,
  Color? iconFg,
  required String title,
  String? subtitle,
  String? trailingText,
  Color? trailingColor,
  bool showChevron = true,
  bool isDanger = false,
  VoidCallback? onTap,
}) {
  return Builder(
    builder: (context) {
      final palette = DeltaPalette.of(context);
      final textScale = MediaQuery.textScalerOf(context).scale(1.0);
      final narrow = MediaQuery.sizeOf(context).width < 360 || textScale >= 1.3;
      final titleColor = isDanger ? palette.danger : palette.ink;
      final effectiveIconBg = isDanger ? palette.danger : iconBg;

      final trailingWidget = (trailingText == null && !(showChevron && onTap != null))
          ? null
          : Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (trailingText != null)
                  Flexible(
                    child: Text(
                      trailingText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                        color: trailingColor ?? palette.muted,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                  ),
                if (showChevron && onTap != null) ...[
                  const SizedBox(width: 4),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: palette.muted,
                  ),
                ],
              ],
            );

      return InkWell(
        key: key,
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 56),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 11, 13, 11),
            child: Row(
              children: [
                settingsIosIconTile(icon, effectiveIconBg, iconFg),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          color: titleColor,
                        ),
                      ),
                      if (subtitle != null && subtitle.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: narrow ? 2 : 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.35,
                            color: palette.muted,
                          ),
                        ),
                      ],
                      if (narrow && trailingText != null) ...[
                        const SizedBox(height: 3),
                        Text(
                          trailingText,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: trailingColor ?? palette.accent,
                            fontFeatures: kTabularFigures,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (trailingWidget != null)
                  if (narrow) ...[
                    if (showChevron && onTap != null) ...[
                      const SizedBox(width: 6),
                      Icon(
                        Icons.chevron_right_rounded,
                        size: 18,
                        color: palette.muted,
                      ),
                    ],
                  ] else ...[
                    const SizedBox(width: 10),
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 168),
                      child: trailingWidget,
                    ),
                  ],
              ],
            ),
          ),
        ),
      );
    },
  );
}

Widget settingsSwitchRow({
  Key? key,
  required IconData icon,
  Color? iconBg,
  required String title,
  required String subtitle,
  required bool value,
  required ValueChanged<bool> onChanged,
}) {
  return Builder(
    builder: (context) {
      final palette = DeltaPalette.of(context);
      return ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 10, 10),
          child: Row(
            children: [
              settingsIosIconTile(icon, iconBg),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: palette.ink,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.35,
                        color: palette.muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Switch.adaptive(
                key: key,
                value: value,
                activeThumbColor: Colors.white,
                activeTrackColor: palette.positive,
                inactiveThumbColor: palette.muted,
                inactiveTrackColor: palette.surface,
                trackOutlineColor: WidgetStateProperty.resolveWith(
                  (states) => states.contains(WidgetState.selected)
                      ? Colors.transparent
                      : palette.hairline,
                ),
                onChanged: onChanged,
              ),
            ],
          ),
        ),
      );
    },
  );
}

Widget settingsSingleLineCell(
  String label,
  TextEditingController ctrl, {
  String? hint,
  bool boldValue = false,
  bool obscure = false,
  int maxLines = 1,
}) {
  return Builder(
    builder: (context) {
      final palette = DeltaPalette.of(context);
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: TextStyle(fontSize: 12, color: palette.muted)),
            const SizedBox(height: 6),
            TextField(
              controller: ctrl,
              obscureText: obscure,
              maxLines: obscure ? 1 : maxLines,
              style: TextStyle(
                fontSize: 16,
                height: maxLines > 1 ? 1.5 : 1.25,
                fontWeight: boldValue ? FontWeight.w500 : FontWeight.w400,
                color: palette.ink,
                fontFeatures: kTabularFigures,
              ),
              decoration: InputDecoration.collapsed(
                hintText: hint ?? '',
                hintStyle: TextStyle(fontSize: 14.5, color: palette.muted),
              ),
            ),
          ],
        ),
      );
    },
  );
}

Widget settingsNavRow({
  required String title,
  required Widget trailing,
  required VoidCallback? onTap,
}) {
  return Builder(
    builder: (context) {
      final palette = DeltaPalette.of(context);
      return InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 50),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Text(
                    title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15, color: palette.ink),
                  ),
                ),
                const SizedBox(width: 8),
                trailing,
              ],
            ),
          ),
        ),
      );
    },
  );
}

Widget settingsReadOnlyKvRow({
  required String label,
  required String value,
  bool boldValue = false,
  bool placeholder = false,
  VoidCallback? onTap,
}) {
  return Builder(
    builder: (context) {
      final palette = DeltaPalette.of(context);
      return InkWell(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 14, 12),
            child: Row(
              children: [
                SizedBox(
                  width: 108,
                  child: Text(
                    label,
                    style: TextStyle(fontSize: 14.5, color: palette.sub),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    value,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: TextStyle(
                      fontSize: 14.5,
                      fontWeight: boldValue ? FontWeight.w600 : FontWeight.w500,
                      color: placeholder ? palette.muted : palette.ink,
                      fontFeatures: kTabularFigures,
                    ),
                  ),
                ),
                if (onTap != null) ...[
                  const SizedBox(width: 4),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 18,
                    color: palette.muted,
                  ),
                ],
              ],
            ),
          ),
        ),
      );
    },
  );
}

String maskSecret(String raw) {
  final s = raw.trim();
  if (s.isEmpty) return '未配置';
  if (s.length <= 8) return '••••••••';
  return '${s.substring(0, 4)}••••${s.substring(s.length - 4)}';
}

PreferredSizeWidget settingsSubPageAppBar(
  BuildContext context, {
  required String title,
  List<Widget>? actions,
}) {
  final palette = DeltaPalette.of(context);
  return AppBar(
    backgroundColor: palette.card,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    scrolledUnderElevation: 0,
    titleSpacing: 0,
    leading: IconButton(
      onPressed: () => Navigator.of(context).pop(),
      icon: Icon(Icons.chevron_left_rounded, size: 26, color: palette.ink),
      tooltip: '返回',
    ),
    title: Text(
      title,
      style: TextStyle(
        fontSize: 17,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
        color: palette.ink,
      ),
    ),
    actions: actions,
    bottom: PreferredSize(
      preferredSize: const Size.fromHeight(1),
      child: Divider(height: 1, color: palette.hairline),
    ),
  );
}

PreferredSizeWidget settingsEditSubPageAppBar(
  BuildContext context, {
  required String title,
  required bool busy,
  required VoidCallback onSave,
}) {
  final palette = DeltaPalette.of(context);
  return AppBar(
    backgroundColor: palette.card,
    surfaceTintColor: Colors.transparent,
    elevation: 0,
    scrolledUnderElevation: 0,
    leadingWidth: 72,
    leading: TextButton(
      onPressed: busy ? null : () => Navigator.of(context).pop(),
      style: TextButton.styleFrom(minimumSize: const Size(44, 44)),
      child: Text('取消', style: TextStyle(fontSize: 15, color: palette.sub)),
    ),
    centerTitle: true,
    title: Text(
      title,
      style: TextStyle(
        fontSize: 16.5,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.2,
        color: palette.ink,
      ),
    ),
    actions: [
      TextButton(
        onPressed: busy ? null : onSave,
        style: TextButton.styleFrom(minimumSize: const Size(52, 44)),
        child: busy
            ? SizedBox(
                width: 15,
                height: 15,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: palette.accent,
                ),
              )
            : Text(
                '保存',
                style: TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w600,
                  color: palette.accent,
                ),
              ),
      ),
    ],
    bottom: PreferredSize(
      preferredSize: const Size.fromHeight(1),
      child: Divider(height: 1, color: palette.hairline),
    ),
  );
}
