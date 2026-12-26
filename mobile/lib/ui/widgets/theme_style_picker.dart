import 'package:flutter/material.dart';
import 'delta_theme.dart';
import 'wheel_pickers.dart';

/// Shared dual-theme style + light/dark mode picker used in both Full
/// `SettingsPage` and Lite `LiteMePage`. Changing style or brightness takes
/// effect immediately without rebuilding `Navigator` or resetting page state.
Future<void> showThemeStylePickerSheet(
  BuildContext context, {
  required DeltaThemeStyle currentStyle,
  required ThemeMode currentMode,
  required ValueChanged<DeltaThemeStyle> onStyleChanged,
  required ValueChanged<ThemeMode> onModeChanged,
}) {
  var draftStyle = currentStyle;
  var draftMode = currentMode;

  return showDeltaBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
    builder: (ctx) => StatefulBuilder(
      builder: (sheetCtx, setSheetState) {
        final palette = DeltaPalette.of(sheetCtx);
        final effectiveDark = switch (draftMode) {
          ThemeMode.dark => true,
          ThemeMode.light => false,
          ThemeMode.system =>
            MediaQuery.platformBrightnessOf(sheetCtx) == Brightness.dark,
        };

        return SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '外观与主题',
                style: TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w600,
                  color: palette.ink,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                '主题风格与深浅模式独立保存，切换不丢失当前页面与草稿',
                style: TextStyle(fontSize: 12.5, color: palette.sub),
              ),
              const SizedBox(height: 14),
              ThemeStylePreviewGrid(
                selectedStyle: draftStyle,
                isDark: effectiveDark,
                onSelect: (style) {
                  if (style == draftStyle) return;
                  setSheetState(() => draftStyle = style);
                  onStyleChanged(style);
                },
              ),
              const SizedBox(height: 16),
              Text(
                '明暗模式',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: palette.sub,
                ),
              ),
              const SizedBox(height: 8),
              _ModeSegmentedControl(
                selectedMode: draftMode,
                onSelect: (mode) {
                  if (mode == draftMode) return;
                  setSheetState(() => draftMode = mode);
                  onModeChanged(mode);
                },
              ),
            ],
          ),
        );
      },
    ),
  );
}

/// Two responsive visual preview cards showing the real palette, card radius,
/// surface tone, accent, and primary button of 山岚 · 浮光 vs 轻迹 · 陪伴.
class ThemeStylePreviewGrid extends StatelessWidget {
  final DeltaThemeStyle selectedStyle;
  final bool isDark;
  final ValueChanged<DeltaThemeStyle> onSelect;

  const ThemeStylePreviewGrid({
    super.key,
    required this.selectedStyle,
    required this.isDark,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    return LayoutBuilder(
      builder: (context, constraints) {
        final stackVertically = constraints.maxWidth < 310 || textScale >= 1.35;
        final cards = [
          for (final style in DeltaThemeStyle.values)
            _StylePreviewCard(
              style: style,
              previewPalette: DeltaPalette.resolve(style: style, isDark: isDark),
              selected: selectedStyle == style,
              onTap: () => onSelect(style),
            ),
        ];
        if (stackVertically) {
          return Column(
            children: [
              cards[0],
              const SizedBox(height: 12),
              cards[1],
            ],
          );
        }
        return Row(
          children: [
            Expanded(child: cards[0]),
            const SizedBox(width: 12),
            Expanded(child: cards[1]),
          ],
        );
      },
    );
  }
}

class _StylePreviewCard extends StatelessWidget {
  final DeltaThemeStyle style;
  final DeltaPalette previewPalette;
  final bool selected;
  final VoidCallback onTap;

  const _StylePreviewCard({
    required this.style,
    required this.previewPalette,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final activePalette = DeltaPalette.of(context);
    final p = previewPalette;
    return Semantics(
      button: true,
      selected: selected,
      label: '${style.label}，${style.tagline}',
      excludeSemantics: true,
      onTap: onTap,
      child: InkWell(
        key: ValueKey('theme-style-card-${style.code}'),
        onTap: onTap,
        borderRadius: BorderRadius.circular(p.cardRadius * 0.8),
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: p.canvas,
            borderRadius: BorderRadius.circular(p.cardRadius * 0.8),
            border: Border.all(
              color: selected ? activePalette.accent : p.hairline,
              width: selected ? 2.2 : 1.0,
            ),
            boxShadow: p.cardShadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Mini hero card + action preview reflecting exact theme tokens
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: p.card,
                  borderRadius: BorderRadius.circular(p.cardRadius * 0.6),
                  border: Border.all(color: p.hairline),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 24,
                          height: 8,
                          decoration: BoxDecoration(
                            color: p.tint,
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                        const Spacer(),
                        Container(
                          width: 18,
                          height: 18,
                          decoration: BoxDecoration(
                            color: p.mainButton,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: p.mainButtonShadow,
                                offset: const Offset(0, 2),
                              ),
                            ],
                          ),
                          child: Icon(
                            Icons.add_rounded,
                            size: 12,
                            color: p.onMainButton,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      '1,240',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        color: p.ink,
                        height: 1.1,
                        fontFeatures: kTabularFigures,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      width: double.infinity,
                      height: 6,
                      decoration: BoxDecoration(
                        color: p.fill,
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: FractionallySizedBox(
                        alignment: Alignment.centerLeft,
                        widthFactor: 0.62,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: p.accent,
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      style.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: p.ink,
                      ),
                    ),
                  ),
                  if (selected)
                    Icon(
                      Icons.check_circle_rounded,
                      size: 18,
                      color: activePalette.accent,
                    ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                style.tagline,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11.5, color: p.sub),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModeSegmentedControl extends StatelessWidget {
  final ThemeMode selectedMode;
  final ValueChanged<ThemeMode> onSelect;

  const _ModeSegmentedControl({
    required this.selectedMode,
    required this.onSelect,
  });

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    const items = [
      (ThemeMode.system, '跟随系统'),
      (ThemeMode.light, '浅色'),
      (ThemeMode.dark, '深色'),
    ];
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: palette.fill,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          for (final item in items)
            Expanded(
              child: Semantics(
                button: true,
                selected: selectedMode == item.$1,
                label: item.$2,
                excludeSemantics: true,
                onTap: () => onSelect(item.$1),
                child: InkWell(
                  key: ValueKey('theme-mode-seg-${item.$1.name}'),
                  onTap: () => onSelect(item.$1),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    constraints: const BoxConstraints(minHeight: 38),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: selectedMode == item.$1 ? palette.card : Colors.transparent,
                      borderRadius: BorderRadius.circular(10),
                      boxShadow: selectedMode == item.$1
                          ? [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: palette.isDark ? 0.2 : 0.06),
                                blurRadius: 4,
                                offset: const Offset(0, 1),
                              ),
                            ]
                          : null,
                    ),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        child: Text(
                          item.$2,
                          maxLines: 1,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: selectedMode == item.$1 ? FontWeight.w600 : FontWeight.w500,
                            color: selectedMode == item.$1 ? palette.accent : palette.sub,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
