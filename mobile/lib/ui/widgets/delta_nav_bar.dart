import 'package:flutter/material.dart';
import 'shared_widgets.dart';

/// Shared destination identifiers for both Full and Lite shells.
/// Order matches Delta 2.0 navigation: 今天 | 趋势 | (＋ 记一笔) | 复盘 | 我的.
enum DeltaNavTab {
  today(label: '今天', icon: Icons.today_outlined, activeIcon: Icons.today_rounded),
  trends(label: '趋势', icon: Icons.show_chart_rounded, activeIcon: Icons.show_chart_rounded),
  review(label: '复盘', icon: Icons.chat_bubble_outline_rounded, activeIcon: Icons.chat_bubble_rounded),
  me(label: '我的', icon: Icons.person_outline_rounded, activeIcon: Icons.person_rounded);

  final String label;
  final IconData icon;
  final IconData activeIcon;

  const DeltaNavTab({
    required this.label,
    required this.icon,
    required this.activeIcon,
  });
}

/// Breakpoint matching `docs/delta-2-dual.html` (`@media (max-width: 820px)`).
const double kDeltaWideBreakpoint = 820.0;

/// Full-width iOS-style mobile bottom navigation bar matching `delta-2-dual.html`.
/// - Flush to bottom and side edges; rounded top corners (`30`).
/// - Four destinations + raised circular center action (`55×55`, `+10` lift, `6px` ring).
/// - Entire raised portion stays inside hit-test bounds (no clipped taps).
/// - Safe area is consumed once at the bottom inside the card background.
class DeltaBottomNavBar extends StatelessWidget {
  final DeltaNavTab activeTab;
  final ValueChanged<DeltaNavTab> onSelectTab;
  final VoidCallback onTapRecord;

  const DeltaBottomNavBar({
    super.key,
    required this.activeTab,
    required this.onSelectTab,
    required this.onTapRecord,
  });

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    const barBodyHeight = 64.0;
    const liftHeight = 14.0; // reserves hit-test space for the raised center button
    final textScale = MediaQuery.textScalerOf(context).scale(1.0).clamp(1.0, 1.6);
    final labelExtra = (textScale - 1.0) * 14.0;
    final totalBarHeight = barBodyHeight + labelExtra;

    return SizedBox(
      height: liftHeight + totalBarHeight + bottomInset,
      child: Stack(
        alignment: Alignment.bottomCenter,
        clipBehavior: Clip.none,
        children: [
          // Full-width flush rounded card background reaching screen bottom edge.
          Positioned(
            left: 0,
            right: 0,
            top: liftHeight,
            bottom: 0,
            child: Container(
              key: const ValueKey('delta-bottom-nav-surface'),
              decoration: BoxDecoration(
                color: palette.card,
                borderRadius: BorderRadius.vertical(
                  top: Radius.circular(palette.navTopRadius),
                ),
                boxShadow: [
                  BoxShadow(
                    color: palette.navShadow,
                    blurRadius: 13,
                    offset: const Offset(0, -3),
                  ),
                ],
              ),
            ),
          ),

          // 4 tab buttons + center spacer inside the rounded bar body.
          Positioned(
            left: 8,
            right: 8,
            top: liftHeight + 4,
            bottom: bottomInset + 4,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: _navItem(context, palette, DeltaNavTab.today)),
                Expanded(child: _navItem(context, palette, DeltaNavTab.trends)),
                const SizedBox(width: 67), // 55 button + 6 ring on each side
                Expanded(child: _navItem(context, palette, DeltaNavTab.review)),
                Expanded(child: _navItem(context, palette, DeltaNavTab.me)),
              ],
            ),
          ),

          // Raised circular center "记一笔" action — 100% inside hit-test bounds.
          Positioned(
            top: 0,
            child: Semantics(
              button: true,
              label: '记一笔',
              excludeSemantics: true,
              onTap: onTapRecord,
              child: Tooltip(
                message: '记一笔',
                child: Material(
                  color: Colors.transparent,
                  shape: const CircleBorder(),
                  child: InkWell(
                    key: const ValueKey('delta-nav-record-btn'),
                    onTap: onTapRecord,
                    customBorder: const CircleBorder(),
                    child: Container(
                      width: 67, // 55 inner + 6 card-colored outer ring per side
                      height: 67,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: palette.card,
                        shape: BoxShape.circle,
                      ),
                      child: Container(
                        width: 55,
                        height: 55,
                        decoration: BoxDecoration(
                          color: palette.mainButton,
                          shape: BoxShape.circle,
                          boxShadow: [
                            BoxShadow(
                              color: palette.mainButtonShadow,
                              blurRadius: 0,
                              offset: const Offset(0, 4),
                            ),
                          ],
                        ),
                        child: Icon(
                          Icons.add_rounded,
                          size: 26,
                          color: palette.onMainButton,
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

  Widget _navItem(BuildContext context, DeltaPalette palette, DeltaNavTab tab) {
    final active = activeTab == tab;
    final color = active ? palette.accent : palette.muted;
    return Semantics(
      button: true,
      selected: active,
      label: tab.label,
      excludeSemantics: true,
      onTap: () => onSelectTab(tab),
      child: InkWell(
        key: ValueKey('delta-nav-tab-${tab.name}'),
        onTap: () => onSelectTab(tab),
        borderRadius: BorderRadius.circular(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                active ? tab.activeIcon : tab.icon,
                size: 22,
                color: color,
              ),
              const SizedBox(height: 3),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  tab.label,
                  maxLines: 1,
                  softWrap: false,
                  style: TextStyle(
                    fontSize: 11,
                    height: 1.15,
                    fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                    color: color,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Wide-screen top navigation bar matching `docs/delta-2-dual.html` desktop `.topbar`.
class DeltaTopNavBar extends StatelessWidget {
  final DeltaNavTab activeTab;
  final ValueChanged<DeltaNavTab> onSelectTab;
  final VoidCallback onTapRecord;
  final String? modeLabel;

  const DeltaTopNavBar({
    super.key,
    required this.activeTab,
    required this.onSelectTab,
    required this.onTapRecord,
    this.modeLabel,
  });

  @override
  Widget build(BuildContext context) {
    final palette = DeltaPalette.of(context);
    final textScale = MediaQuery.textScalerOf(context).scale(1.0);
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 960 || textScale >= 1.25;
        final ultraCompact = constraints.maxWidth < 900 && textScale >= 1.35;
        final showModeLabel = constraints.maxWidth >= 900 ||
            (constraints.maxWidth >= 820 && textScale < 1.2);
        final barPadH = ultraCompact ? 12.0 : (compact ? 16.0 : 24.0);
        final logoSize = ultraCompact ? 28.0 : 32.0;
        final brandFontSize = compact ? 17.5 : 19.0;
        final tabPadH = ultraCompact ? 10.0 : (compact ? 12.0 : 16.0);
        final tabGap = ultraCompact ? 2.0 : (compact ? 4.0 : 6.0);
        final tabInnerGap = ultraCompact ? 4.0 : 6.0;
        final recordPadH = ultraCompact ? 12.0 : (compact ? 14.0 : 18.0);

        return Container(
          key: const ValueKey('delta-top-nav-bar'),
          constraints: const BoxConstraints(minHeight: 68),
          padding: EdgeInsets.symmetric(horizontal: barPadH, vertical: 10),
          decoration: BoxDecoration(
            color: palette.card.withValues(alpha: 0.94),
            border: Border(bottom: BorderSide(color: palette.hairline)),
          ),
          child: Row(
            children: [
              DeltaLogoBadge(size: logoSize),
              SizedBox(width: ultraCompact ? 8 : 10),
              Text(
                'Delta',
                style: TextStyle(
                  fontSize: brandFontSize,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -0.4,
                  color: palette.ink,
                ),
              ),
              if (showModeLabel) ...[
                const SizedBox(width: 6),
                Text(
                  modeLabel ?? '轻迹',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: palette.sub,
                  ),
                ),
              ],
              const Spacer(),
              for (var i = 0; i < DeltaNavTab.values.length; i++) ...[
                if (i > 0) SizedBox(width: tabGap),
                _topTabButton(
                  palette,
                  DeltaNavTab.values[i],
                  horizontalPadding: tabPadH,
                  innerGap: tabInnerGap,
                ),
              ],
              const Spacer(),
              Semantics(
                button: true,
                label: '记一笔',
                excludeSemantics: true,
                onTap: onTapRecord,
                child: FilledButton.icon(
                  key: const ValueKey('delta-top-record-btn'),
                  onPressed: onTapRecord,
                  style: FilledButton.styleFrom(
                    backgroundColor: palette.primaryCtaBg,
                    foregroundColor: palette.onMainButton,
                    minimumSize: const Size(44, 44),
                    padding: EdgeInsets.symmetric(horizontal: recordPadH),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(22),
                    ),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 19),
                  label: const Text(
                    '记一笔',
                    style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _topTabButton(
    DeltaPalette palette,
    DeltaNavTab tab, {
    required double horizontalPadding,
    required double innerGap,
  }) {
    final active = activeTab == tab;
    return Semantics(
      button: true,
      selected: active,
      label: tab.label,
      excludeSemantics: true,
      onTap: () => onSelectTab(tab),
      child: InkWell(
        key: ValueKey('delta-top-tab-${tab.name}'),
        onTap: () => onSelectTab(tab),
        borderRadius: BorderRadius.circular(24),
        child: Container(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          padding: EdgeInsets.symmetric(horizontal: horizontalPadding),
          decoration: BoxDecoration(
            color: active ? palette.tint : Colors.transparent,
            borderRadius: BorderRadius.circular(24),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                active ? tab.activeIcon : tab.icon,
                size: 18,
                color: active ? palette.accent : palette.muted,
              ),
              SizedBox(width: innerGap),
              Text(
                tab.label,
                style: TextStyle(
                  fontSize: 14.5,
                  fontWeight: active ? FontWeight.w600 : FontWeight.w500,
                  color: active ? palette.accent : palette.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
